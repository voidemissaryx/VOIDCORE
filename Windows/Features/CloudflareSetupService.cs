using System.Net.Http;
using System.IO;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace VOIDCORE.Windows.Features;

public sealed record CloudflareAccount(string Id, string Name);
public sealed record CloudflareIdentity(string Email, IReadOnlyList<CloudflareAccount> Accounts);

/// <summary>Cloudflare API client used by the first-run setup wizard.</summary>
public sealed class CloudflareSetupService : IDisposable
{
    private const string Api = "https://api.cloudflare.com/client/v4";
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(90) };
    private string _token = "";

    public static string TokenCreationUrl =>
        "https://dash.cloudflare.com/profile/api-tokens?name=VOIDCORE-VPN";

    public void SetToken(string input)
    {
        var value = input.Trim();
        var bearer = value.LastIndexOf("Bearer", StringComparison.OrdinalIgnoreCase);
        if (bearer >= 0) value = value[(bearer + 6)..].Trim().Trim('"', '\'');
        value = new string(value.Where(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-').ToArray());
        if (value.Length < 30) throw new InvalidOperationException("That doesn't look like a Cloudflare API token.");
        if (value.Length == 37 && value.All(Uri.IsHexDigit))
            throw new InvalidOperationException("Global API Keys are not supported. Create an API Token instead.");
        _token = value;
    }

    private async Task<JsonNode?> SendAsync(HttpMethod method, string path, object? body = null, CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(_token)) throw new InvalidOperationException("Enter and verify a Cloudflare API token first.");
        using var request = new HttpRequestMessage(method, Api + path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _token);
        if (body is not null) request.Content = new StringContent(JsonSerializer.Serialize(body), Encoding.UTF8, "application/json");
        using var response = await _http.SendAsync(request, ct);
        var raw = await response.Content.ReadAsStringAsync(ct);
        JsonNode? json;
        try { json = JsonNode.Parse(raw); } catch { json = null; }
        if (!response.IsSuccessStatusCode || json?["success"]?.GetValue<bool>() != true)
        {
            var errors = json?["errors"]?.AsArray().Select(e => e?["message"]?.GetValue<string>()).Where(s => !string.IsNullOrWhiteSpace(s));
            throw new InvalidOperationException(errors is null ? $"Cloudflare API error {(int)response.StatusCode}." : string.Join("; ", errors!));
        }
        return json["result"]?.DeepClone();
    }

    public async Task<CloudflareIdentity> VerifyAsync(CancellationToken ct = default)
    {
        var user = await SendAsync(HttpMethod.Get, "/user", ct: ct);
        var email = user?["email"]?.GetValue<string>() ?? "";
        var accounts = await SendAsync(HttpMethod.Get, "/accounts?per_page=50", ct: ct);
        var list = accounts?.AsArray().Select(a => new CloudflareAccount(
            a?["id"]?.GetValue<string>() ?? "",
            a?["name"]?.GetValue<string>() ?? "Cloudflare account"))
            .Where(a => a.Id.Length > 0).ToArray() ?? [];
        if (list.Length == 0) throw new InvalidOperationException("The token is valid, but no Cloudflare accounts are accessible.");
        return new CloudflareIdentity(email, list);
    }

    public async Task<(string WorkerHost, string PagesHost)> DeployAsync(
        string accountId, string uuid, IProgress<string>? progress = null, CancellationToken ct = default)
    {
        var workerPath = Path.Combine(AppContext.BaseDirectory, "Assets", "worker.js");
        if (!File.Exists(workerPath)) throw new FileNotFoundException("The bundled VOIDCORE Worker script is missing.", workerPath);
        var script = await File.ReadAllTextAsync(workerPath, ct);
        var env = Convert.ToBase64String(Encoding.UTF8.GetBytes(JsonSerializer.Serialize(new { v = 1, id = uuid, pips = Array.Empty<string>(), fb = "" })));
        var suffix = Guid.NewGuid().ToString("N")[..10];
        var workerName = "voidcore-" + suffix;
        var pagesName = "voidcore-" + Guid.NewGuid().ToString("N")[..10];

        progress?.Report("Checking Cloudflare Workers subdomain…");
        var sub = await SendAsync(HttpMethod.Get, $"/accounts/{accountId}/workers/subdomain", ct: ct);
        var subdomain = sub?["subdomain"]?.GetValue<string>();
        if (string.IsNullOrWhiteSpace(subdomain))
        {
            subdomain = "voidcore-" + Guid.NewGuid().ToString("N")[..10];
            sub = await SendAsync(HttpMethod.Put, $"/accounts/{accountId}/workers/subdomain", new { subdomain }, ct);
            subdomain = sub?["subdomain"]?.GetValue<string>() ?? subdomain;
        }

        progress?.Report("Deploying Cloudflare Worker…");
        var metadata = JsonSerializer.Serialize(new {
            main_module = "worker.js",
            compatibility_date = DateTime.UtcNow.ToString("yyyy-MM-dd"),
            bindings = new[] { new { type = "plain_text", name = "ENV", text = env } }
        });
        using (var form = new MultipartFormDataContent())
        {
            var meta = new StringContent(metadata);
            meta.Headers.ContentType = new MediaTypeHeaderValue("application/json");
            var js = new StringContent(script);
            js.Headers.ContentType = new MediaTypeHeaderValue("application/javascript+module");
            form.Add(meta, "metadata");
            form.Add(js, "worker.js", "worker.js");
            using var req = new HttpRequestMessage(HttpMethod.Put, $"{Api}/accounts/{accountId}/workers/scripts/{workerName}") { Content = form };
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _token);
            using var res = await _http.SendAsync(req, ct);
            await EnsureSuccessAsync(res, ct);
        }
        await SendAsync(HttpMethod.Post, $"/accounts/{accountId}/workers/scripts/{workerName}/subdomain",
            new { enabled = true, previews_enabled = false }, ct);
        var workerHost = $"{workerName}.{subdomain}.workers.dev";

        progress?.Report("Creating Cloudflare Pages project…");
        var config = new {
            compatibility_date = DateTime.UtcNow.ToString("yyyy-MM-dd"),
            env_vars = new { ENV = new { type = "plain_text", value = env } }
        };
        var project = await SendAsync(HttpMethod.Post, $"/accounts/{accountId}/pages/projects",
            new { name = pagesName, production_branch = "main", deployment_configs = new { production = config } }, ct);
        var pagesHost = project?["subdomain"]?.GetValue<string>() ?? pagesName + ".pages.dev";

        progress?.Report("Uploading Pages deployment…");
        using (var form = new MultipartFormDataContent())
        {
            form.Add(new StringContent("{}"), "manifest");
            form.Add(new StringContent("main"), "branch");
            var js = new StringContent(script);
            js.Headers.ContentType = new MediaTypeHeaderValue("application/javascript");
            form.Add(js, "_worker.js", "_worker.js");
            using var req = new HttpRequestMessage(HttpMethod.Post, $"{Api}/accounts/{accountId}/pages/projects/{pagesName}/deployments") { Content = form };
            req.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _token);
            using var res = await _http.SendAsync(req, ct);
            await EnsureSuccessAsync(res, ct);
        }
        progress?.Report("Worker and Pages deployments completed.");
        return (workerHost, pagesHost);
    }

    private static async Task EnsureSuccessAsync(HttpResponseMessage response, CancellationToken ct)
    {
        var raw = await response.Content.ReadAsStringAsync(ct);
        JsonNode? json;
        try { json = JsonNode.Parse(raw); } catch { json = null; }
        if (!response.IsSuccessStatusCode || json?["success"]?.GetValue<bool>() != true)
        {
            var errors = json?["errors"]?.AsArray().Select(e => e?["message"]?.GetValue<string>()).Where(s => !string.IsNullOrWhiteSpace(s));
            throw new InvalidOperationException(errors is null ? $"Cloudflare API error {(int)response.StatusCode}." : string.Join("; ", errors!));
        }
    }

    public void Dispose() => _http.Dispose();
}
