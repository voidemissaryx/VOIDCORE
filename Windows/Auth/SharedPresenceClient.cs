using System.Net.Http;
using System.IO;
using System.Net.Http.Json;
using System.Net.Http.Json;
using System.Security.Cryptography;
using System.Text.Json;

namespace VOIDCORE.Windows.Auth;

public sealed class SharedPresenceClient : IDisposable
{
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(10) };
    private readonly string _baseUrl;
    private readonly string _publishableKey;
    private readonly string _sessionPath;
    private readonly string _deviceIdPath;
    private string? _accessToken;
    private string? _refreshToken;
    private DateTimeOffset _expiresAt;

    public bool IsSignedIn => !string.IsNullOrEmpty(_refreshToken);
    public string DeviceId { get; }

    public SharedPresenceClient()
    {
        var configPath = Path.Combine(AppContext.BaseDirectory, "supabase.json");
        if (!File.Exists(configPath))
            throw new InvalidOperationException("Supabase config is missing. Build VOIDCORE with SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.");
        using var config = JsonDocument.Parse(File.ReadAllText(configPath));
        _baseUrl = config.RootElement.GetProperty("url").GetString()?.TrimEnd('/')
            ?? throw new InvalidOperationException("Supabase URL is missing.");
        _publishableKey = config.RootElement.GetProperty("publishableKey").GetString()
            ?? throw new InvalidOperationException("Supabase publishable key is missing.");
        if (!_baseUrl.StartsWith("https://", StringComparison.OrdinalIgnoreCase) || _publishableKey.Length < 20)
            throw new InvalidOperationException("Supabase configuration is invalid.");
        var dataDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VOIDCORE");
        Directory.CreateDirectory(dataDir);
        _sessionPath = Path.Combine(dataDir, "session.dat");
        _deviceIdPath = Path.Combine(dataDir, "presence-device-id");
        DeviceId = LoadOrCreateDeviceId();
        LoadSession();
    }

    private string LoadOrCreateDeviceId()
    {
        if (File.Exists(_deviceIdPath) && Guid.TryParse(File.ReadAllText(_deviceIdPath), out var existing))
            return existing.ToString("D");
        var id = Guid.NewGuid().ToString("D");
        File.WriteAllText(_deviceIdPath, id);
        return id;
    }

    public async Task SignUpAsync(string username, string email, string password)
    {
        username = username.Trim();
        email = email.Trim();
        if (!System.Text.RegularExpressions.Regex.IsMatch(username, @"^[A-Za-z0-9_]{3,24}$"))
            throw new InvalidOperationException("Username must be 3–24 characters using letters, numbers or underscores.");
        if (!System.Text.RegularExpressions.Regex.IsMatch(email, @"^[A-Z0-9.!#$%&'*+/=?^_`{|}~-]+@gmail\.com$", System.Text.RegularExpressions.RegexOptions.IgnoreCase))
            throw new InvalidOperationException("Use a valid @gmail.com address.");
        if (password.Length < 8) throw new InvalidOperationException("Password must be at least 8 characters.");

        using (var availability = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/rest/v1/rpc/is_voidcore_username_available"))
        {
            availability.Headers.TryAddWithoutValidation("apikey", _publishableKey);
            availability.Content = JsonContent.Create(new { p_username = username });
            using var check = await _http.SendAsync(availability);
            var available = await check.Content.ReadAsStringAsync();
            if (!check.IsSuccessStatusCode || !string.Equals(available.Trim(), "true", StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException(check.IsSuccessStatusCode ? "This username is already taken." : "Could not verify username availability.");
        }

        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/auth/v1/signup?redirect_to=voidcore%3A%2F%2Fauth-callback");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Content = JsonContent.Create(new { email, password, data = new { username } });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException(ReadAuthError(doc.RootElement));
    }

    public async Task VerifySignUpAsync(string email, string code)
    {
        if (!System.Text.RegularExpressions.Regex.IsMatch(code.Trim(), @"^[0-9]{6}$"))
            throw new InvalidOperationException("Enter the 6-digit code from your email.");
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/auth/v1/verify");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Content = JsonContent.Create(new { email = email.Trim(), token = code.Trim(), type = "signup" });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException(ReadAuthError(doc.RootElement));
        ApplySession(doc.RootElement);
        SaveSession();
    }

    public async Task ResendSignUpCodeAsync(string email)
    {
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/auth/v1/resend?redirect_to=voidcore%3A%2F%2Fauth-callback");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Content = JsonContent.Create(new { type = "signup", email = email.Trim() });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException(ReadAuthError(doc.RootElement));
    }

    private static string ReadAuthError(JsonElement root)
    {
        foreach (var key in new[] { "msg", "message", "error_description", "error" })
            if (root.TryGetProperty(key, out var value) && value.ValueKind == JsonValueKind.String)
                return value.GetString() ?? "Authentication failed.";
        return "Authentication failed. Please try again.";
    }

    private static void ValidateGmail(string email)
    {
        var normalized = email.Trim();
        if (!normalized.EndsWith("@gmail.com", StringComparison.OrdinalIgnoreCase) ||
            normalized.Length <= "@gmail.com".Length ||
            normalized.Any(char.IsWhiteSpace))
            throw new InvalidOperationException("Enter a valid @gmail.com address.");
    }

    private async Task<JsonElement> SendAuthRequestAsync(string path, object payload, string? bearer = null, HttpMethod? method = null)
    {
        using var request = new HttpRequestMessage(method ?? HttpMethod.Post, $"{_baseUrl}{path}");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        if (!string.IsNullOrEmpty(bearer)) request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {bearer}");
        request.Content = JsonContent.Create(payload);
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(body) ? "{}" : body);
        if (!response.IsSuccessStatusCode) throw new InvalidOperationException(ReadAuthError(doc.RootElement));
        return doc.RootElement.Clone();
    }

    public async Task SendSignInCodeAsync(string email)
    {
        ValidateGmail(email);
        await SendAuthRequestAsync("/auth/v1/otp", new { email = email.Trim(), create_user = false });
    }

    public async Task VerifySignInCodeAsync(string email, string code)
    {
        ValidateGmail(email);
        if (!System.Text.RegularExpressions.Regex.IsMatch(code.Trim(), @"^[0-9]{6}$"))
            throw new InvalidOperationException("Enter the 6-digit sign-in code.");
        var data = await SendAuthRequestAsync("/auth/v1/verify", new { email = email.Trim(), token = code.Trim(), type = "email" });
        ApplySession(data);
        SaveSession();
    }

    public async Task SendPasswordResetAsync(string email)
    {
        ValidateGmail(email);
        await SendAuthRequestAsync("/auth/v1/recover?redirect_to=voidcore%3A%2F%2Fauth-callback", new { email = email.Trim() });
    }

    public async Task ResetPasswordWithCodeAsync(string email, string code, string newPassword)
    {
        ValidateGmail(email);
        if (!System.Text.RegularExpressions.Regex.IsMatch(code.Trim(), @"^[0-9]{6}$"))
            throw new InvalidOperationException("Enter the 6-digit recovery code.");
        if (newPassword.Length < 8) throw new InvalidOperationException("Use at least 8 characters for your new password.");
        var session = await SendAuthRequestAsync("/auth/v1/verify", new { email = email.Trim(), token = code.Trim(), type = "recovery" });
        ApplySession(session);
        SaveSession();
        var token = await GetAccessTokenAsync();
        await SendAuthRequestAsync("/auth/v1/user", new { password = newPassword }, token, HttpMethod.Put);
    }

    public async Task SignInAsync(string email, string password)
    {
        if (string.IsNullOrWhiteSpace(email) || string.IsNullOrEmpty(password))
            throw new InvalidOperationException("Enter your VOIDCORE account email and password.");
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/auth/v1/token?grant_type=password");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Content = JsonContent.Create(new { email = email.Trim(), password });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
        {
            var root = doc.RootElement;
            var message = root.TryGetProperty("msg", out var msg) ? msg.GetString()
                : root.TryGetProperty("message", out var m) ? m.GetString()
                : root.TryGetProperty("error_description", out var desc) ? desc.GetString()
                : "Sign-in failed. Check your credentials and email verification.";
            throw new InvalidOperationException(message ?? "Sign-in failed.");
        }
        if (doc.RootElement.TryGetProperty("user", out var user) &&
            user.TryGetProperty("email_confirmed_at", out var confirmed) &&
            confirmed.ValueKind == JsonValueKind.Null)
            throw new InvalidOperationException("Email is not verified. Verify your address, then sign in again.");
        ApplySession(doc.RootElement);
        SaveSession();
    }

    private void ApplySession(JsonElement data)
    {
        _accessToken = data.GetProperty("access_token").GetString();
        _refreshToken = data.GetProperty("refresh_token").GetString();
        var seconds = data.TryGetProperty("expires_in", out var expires) ? expires.GetInt32() : 3600;
        _expiresAt = DateTimeOffset.UtcNow.AddSeconds(Math.Max(60, seconds));
        if (string.IsNullOrEmpty(_accessToken) || string.IsNullOrEmpty(_refreshToken))
            throw new InvalidOperationException("Supabase did not return a complete session.");
    }

    private async Task<string> GetAccessTokenAsync()
    {
        if (!string.IsNullOrEmpty(_accessToken) && DateTimeOffset.UtcNow < _expiresAt.AddMinutes(-1))
            return _accessToken;
        if (string.IsNullOrEmpty(_refreshToken))
            throw new InvalidOperationException("Sign in to your VOIDCORE account first.");
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/auth/v1/token?grant_type=refresh_token");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Content = JsonContent.Create(new { refresh_token = _refreshToken });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
        {
            ClearSession();
            throw new InvalidOperationException("Your VOIDCORE session expired. Sign in again.");
        }
        ApplySession(doc.RootElement);
        SaveSession();
        return _accessToken!;
    }

    public async Task SetPresenceAsync(bool online)
    {
        var token = await GetAccessTokenAsync();
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/functions/v1/admin-users");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {token}");
        request.Content = JsonContent.Create(new { action = "presence", online, deviceId = DeviceId, platform = "windows" });
        using var response = await _http.SendAsync(request);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException($"Presence update failed ({(int)response.StatusCode}). Deploy the shared Supabase migration and Edge Function.");
    }

    public async Task<int> GetOnlineCountAsync()
    {
        var token = await GetAccessTokenAsync();
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/functions/v1/admin-users");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {token}");
        request.Content = JsonContent.Create(new { action = "online-count" });
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var doc = JsonDocument.Parse(body);
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException("Could not retrieve shared connected-user count.");
        return doc.RootElement.TryGetProperty("count", out var count) ? count.GetInt32() : 0;
    }

    private void LoadSession()
    {
        if (!File.Exists(_sessionPath)) return;
        try
        {
            var encrypted = File.ReadAllBytes(_sessionPath);
            var plain = ProtectedData.Unprotect(encrypted, null, DataProtectionScope.CurrentUser);
            using var doc = JsonDocument.Parse(plain);
            var root = doc.RootElement;
            _accessToken = root.GetProperty("accessToken").GetString();
            _refreshToken = root.GetProperty("refreshToken").GetString();
            _expiresAt = DateTimeOffset.FromUnixTimeSeconds(root.GetProperty("expiresAt").GetInt64());
        }
        catch { ClearSession(); }
    }

    private void SaveSession()
    {
        var json = JsonSerializer.SerializeToUtf8Bytes(new {
            accessToken = _accessToken, refreshToken = _refreshToken, expiresAt = _expiresAt.ToUnixTimeSeconds()
        });
        File.WriteAllBytes(_sessionPath, ProtectedData.Protect(json, null, DataProtectionScope.CurrentUser));
    }

    private void ClearSession()
    {
        _accessToken = _refreshToken = null;
        _expiresAt = DateTimeOffset.MinValue;
        try { if (File.Exists(_sessionPath)) File.Delete(_sessionPath); } catch { }
    }

    public async Task SignOutAsync()
    {
        if (IsSignedIn) { try { await SetPresenceAsync(false); } catch { } }
        ClearSession();
    }

    public void Dispose() => _http.Dispose();
}
