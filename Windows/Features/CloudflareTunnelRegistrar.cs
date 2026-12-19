using System.Net.Http;
using System.Net.Http.Json;
using System.Numerics;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace VOIDCORE.Windows.Features;

public sealed record RegisteredTunnelAccount(string Protocol, string PrivateKey, string PublicKey, string Address, string? Ipv4 = null, string? Ipv6 = null, string[]? Endpoints = null);

/// <summary>Registers device-side WARP and MASQUE identities with Cloudflare.</summary>
public sealed class CloudflareTunnelRegistrar
{
    private const string WarpUrl = "https://api.cloudflareclient.com/v0a4005/reg";
    private const string MasqueUrl = "https://api.cloudflareclient.com/v0a4471/reg";
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromSeconds(35) };

    public async Task<RegisteredTunnelAccount> RegisterWarpAsync(CancellationToken ct = default)
    {
        var privateBytes = RandomNumberGenerator.GetBytes(32);
        privateBytes[0] &= 248; privateBytes[31] &= 127; privateBytes[31] |= 64;
        var publicBytes = X25519(privateBytes, BasePoint());
        var payload = new {
            install_id = "", fcm_token = "", tos = DateTime.UtcNow.ToString("O"),
            type = "Android", model = "PC", locale = "en_US", warp_enabled = true,
            key = Convert.ToBase64String(publicBytes)
        };
        using var request = new HttpRequestMessage(HttpMethod.Post, WarpUrl);
        request.Headers.TryAddWithoutValidation("User-Agent", "insomnia/13.0.2");
        request.Content = JsonContent.Create(payload);
        using var response = await _http.SendAsync(request, ct);
        var json = await ReadResponseAsync(response, ct, "WARP registration");
        var config = json["config"] ?? throw new InvalidOperationException("Cloudflare returned an incomplete WARP response.");
        var iface = config["interface"];
        var peer = config["peers"]?[0];
        var addresses = iface?["addresses"];
        var ipv6 = addresses?["v6"]?.GetValue<string>() ?? "";
        var publicKey = peer?["public_key"]?.GetValue<string>() ?? "";
        var endpoints = ReadEndpoints(peer?["endpoint"], 2408);
        if (ipv6.Length == 0 || publicKey.Length == 0) throw new InvalidOperationException("Cloudflare returned incomplete WARP account details.");
        return new RegisteredTunnelAccount("WARP", Convert.ToBase64String(privateBytes), publicKey, ipv6, addresses?["v4"]?.GetValue<string>(), ipv6, endpoints);
    }

    public async Task<RegisteredTunnelAccount> RegisterMasqueAsync(CancellationToken ct = default)
    {
        var registrationKey = RandomNumberGenerator.GetBytes(32);
        var registrationBody = new {
            key = Convert.ToBase64String(registrationKey), install_id = "", fcm_token = "",
            tos = DateTime.UtcNow.ToString("O"), model = "PC",
            serial_number = Convert.ToHexString(RandomNumberGenerator.GetBytes(8)).ToLowerInvariant(),
            os_version = "", key_type = "curve25519", tunnel_type = "wireguard", locale = "en_US"
        };
        using var first = new HttpRequestMessage(HttpMethod.Post, MasqueUrl);
        first.Headers.TryAddWithoutValidation("User-Agent", "WARP for Android");
        first.Headers.TryAddWithoutValidation("CF-Client-Version", "a-6.35-4471");
        first.Content = JsonContent.Create(registrationBody);
        using var firstResponse = await _http.SendAsync(first, ct);
        var registration = await ReadResponseAsync(firstResponse, ct, "MASQUE registration");
        var id = registration["id"]?.GetValue<string>() ?? throw new InvalidOperationException("Cloudflare did not return a MASQUE registration ID.");
        var auth = registration["token"]?.GetValue<string>() ?? throw new InvalidOperationException("Cloudflare did not return a MASQUE registration token.");

        using var ecdsa = ECDsa.Create(ECCurve.NamedCurves.nistP256);
        var privateKey = ecdsa.ExportECPrivateKey();
        var publicKey = ecdsa.ExportSubjectPublicKeyInfo();
        using var patch = new HttpRequestMessage(HttpMethod.Patch, $"{MasqueUrl}/{Uri.EscapeDataString(id)}");
        patch.Headers.TryAddWithoutValidation("User-Agent", "WARP for Android");
        patch.Headers.TryAddWithoutValidation("CF-Client-Version", "a-6.35-4471");
        patch.Headers.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", auth);
        patch.Content = JsonContent.Create(new { key = Convert.ToBase64String(publicKey), key_type = "secp256r1", tunnel_type = "masque" });
        using var patchResponse = await _http.SendAsync(patch, ct);
        var enrolled = await ReadResponseAsync(patchResponse, ct, "MASQUE enrollment");
        var config = enrolled["config"];
        var addresses = config?["interface"]?["addresses"];
        var peer = config?["peers"]?[0];
        var ipv4 = addresses?["v4"]?.GetValue<string>() ?? "";
        var ipv6 = addresses?["v6"]?.GetValue<string>() ?? "";
        var cloudflareKey = peer?["public_key"]?.GetValue<string>() ?? "";
        var endpoints = ReadEndpoints(peer?["endpoint"], 443);
        if (cloudflareKey.Length == 0 || ipv4.Length == 0 || ipv6.Length == 0)
            throw new InvalidOperationException("Cloudflare returned incomplete MASQUE account details.");
        return new RegisteredTunnelAccount("MASQUE", Convert.ToBase64String(privateKey), cloudflareKey, ipv4, ipv4, ipv6, endpoints);
    }

    private static async Task<JsonNode> ReadResponseAsync(HttpResponseMessage response, CancellationToken ct, string operation)
    {
        var raw = await response.Content.ReadAsStringAsync(ct);
        JsonNode? json;
        try { json = JsonNode.Parse(raw); } catch { json = null; }
        if (!response.IsSuccessStatusCode)
            throw new InvalidOperationException($"{operation} failed (HTTP {(int)response.StatusCode}).");
        return json ?? throw new InvalidOperationException($"{operation}: unexpected Cloudflare response.");
    }

    private static string[] ReadEndpoints(JsonNode? endpoint, int defaultPort)
    {
        if (endpoint is not JsonObject obj) return [];
        var ports = obj["ports"]?.AsArray().Select(p => p?.GetValue<int>() ?? defaultPort).ToArray() ?? [defaultPort];
        var addresses = new[] { obj["v4"]?.GetValue<string>(), obj["v6"]?.GetValue<string>() }
            .Where(s => !string.IsNullOrWhiteSpace(s))
            .Select(s => s!.Substring(0, s.LastIndexOf(':')));
        return addresses.SelectMany(ip => ports.Select(port => $"{ip}:{port}")).ToArray();
    }

    private static byte[] BasePoint() => [9, .. new byte[31]];

    // RFC 7748 Montgomery ladder for X25519.
    private static byte[] X25519(byte[] scalar, byte[] uBytes)
    {
        var k = (byte[])scalar.Clone();
        k[0] &= 248; k[31] &= 127; k[31] |= 64;
        var u = (byte[])uBytes.Clone(); u[31] &= 127;
        var p = (BigInteger.One << 255) - 19;
        var x1 = new BigInteger(u, isUnsigned: true, isBigEndian: false) % p;
        BigInteger x2 = 1, z2 = 0, x3 = x1, z3 = 1;
        var n = new BigInteger(k, isUnsigned: true, isBigEndian: false);
        var swap = 0;
        for (var t = 254; t >= 0; t--)
        {
            var kt = (int)((n >> t) & BigInteger.One);
            swap ^= kt;
            if (swap == 1) { (x2, x3) = (x3, x2); (z2, z3) = (z3, z2); }
            swap = kt;
            var a = Mod(x2 + z2, p); var aa = Mod(a * a, p);
            var b = Mod(x2 - z2, p); var bb = Mod(b * b, p);
            var e = Mod(aa - bb, p);
            var c = Mod(x3 + z3, p); var d = Mod(x3 - z3, p);
            var da = Mod(d * a, p); var cb = Mod(c * b, p);
            x3 = Mod((da + cb) * (da + cb), p);
            var diff = Mod(da - cb, p);
            z3 = Mod(x1 * diff * diff, p);
            x2 = Mod(aa * bb, p);
            z2 = Mod(e * (aa + 121665 * e), p);
        }
        if (swap == 1) { (x2, x3) = (x3, x2); (z2, z3) = (z3, z2); }
        var result = Mod(x2 * BigInteger.ModPow(z2, p - 2, p), p);
        return result.ToByteArray(isUnsigned: true, isBigEndian: false).Concat(new byte[32]).Take(32).ToArray();
    }

    private static BigInteger Mod(BigInteger value, BigInteger p) { var r = value % p; return r.Sign < 0 ? r + p : r; }
}
