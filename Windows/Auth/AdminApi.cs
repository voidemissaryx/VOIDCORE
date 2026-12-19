using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;

namespace VOIDCORE.Windows.Auth;

public sealed partial class SharedPresenceClient
{
    public async Task<JsonElement> AdminRequestAsync(string functionName, object payload)
    {
        if (string.IsNullOrWhiteSpace(functionName) ||
            !System.Text.RegularExpressions.Regex.IsMatch(functionName, "^[a-z0-9-]+$"))
            throw new ArgumentException("Invalid admin function name.", nameof(functionName));

        var token = await GetAccessTokenAsync();
        using var request = new HttpRequestMessage(HttpMethod.Post, $"{_baseUrl}/functions/v1/{functionName}");
        request.Headers.TryAddWithoutValidation("apikey", _publishableKey);
        request.Headers.TryAddWithoutValidation("Authorization", $"Bearer {token}");
        request.Content = JsonContent.Create(payload);
        using var response = await _http.SendAsync(request);
        var body = await response.Content.ReadAsStringAsync();
        using var document = JsonDocument.Parse(string.IsNullOrWhiteSpace(body) ? "{}" : body);
        if (!response.IsSuccessStatusCode)
        {
            var root = document.RootElement;
            var message = root.TryGetProperty("error", out var error) ? error.ToString()
                : root.TryGetProperty("message", out var msg) ? msg.ToString()
                : $"Admin request failed ({(int)response.StatusCode}).";
            throw new InvalidOperationException(message);
        }
        return document.RootElement.Clone();
    }
}
