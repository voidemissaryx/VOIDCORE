using System.Net.Http;
using System.Text.Json;

namespace VOIDCORE.Windows.Features;

public sealed record PublicIpInfo(string Address, string? Country, string? City);

public sealed class PublicIpService
{
    private static readonly HttpClient Client = new() { Timeout = TimeSpan.FromSeconds(10) };

    public async Task<PublicIpInfo> GetAsync(CancellationToken cancellationToken = default)
    {
        using var response = await Client.GetAsync("https://ipapi.co/json/", cancellationToken);
        response.EnsureSuccessStatusCode();
        await using var stream = await response.Content.ReadAsStreamAsync(cancellationToken);
        using var document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        var root = document.RootElement;
        var ip = root.TryGetProperty("ip", out var ipValue) ? ipValue.GetString() : null;
        if (string.IsNullOrWhiteSpace(ip))
            throw new InvalidOperationException("The public IP service returned no IP address.");
        var country = root.TryGetProperty("country_name", out var countryValue) ? countryValue.GetString() : null;
        var city = root.TryGetProperty("city", out var cityValue) ? cityValue.GetString() : null;
        return new PublicIpInfo(ip, country, city);
    }
}
