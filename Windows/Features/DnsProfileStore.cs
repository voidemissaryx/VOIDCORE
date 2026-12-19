using System.IO;
using System.Text.Json;

namespace VOIDCORE.Windows.Features;

public sealed record DnsProfile(string Type, string[] Servers)
{
    public static DnsProfile Default { get; } = new("DoH", ["https://1.1.1.1/dns-query", "https://1.0.0.1/dns-query"]);
}

public static class DnsProfileStore
{
    private static readonly string PathName = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "VOIDCORE", "dns-profile.json");

    public static DnsProfile Load()
    {
        try
        {
            if (!File.Exists(PathName)) return DnsProfile.Default;
            var profile = JsonSerializer.Deserialize<DnsProfile>(File.ReadAllText(PathName));
            return profile is { Servers.Length: > 0 } ? profile : DnsProfile.Default;
        }
        catch { return DnsProfile.Default; }
    }

    public static void Save(DnsProfile profile)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(PathName)!);
        File.WriteAllText(PathName, JsonSerializer.Serialize(profile,
            new JsonSerializerOptions { WriteIndented = true }));
    }

    public static void Clear()
    {
        if (File.Exists(PathName)) File.Delete(PathName);
    }
}