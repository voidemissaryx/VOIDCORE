using System.IO;
using System.Text.Json;

namespace VOIDCORE.Windows.Features;

public sealed record SavedProxyProfile(string Id, string Name, string Link);

public static class ProxyProfileStore
{
    private static readonly string FilePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VOIDCORE", "v2ray-profiles.json");
    public static List<SavedProxyProfile> Load()
    {
        try { return File.Exists(FilePath) ? JsonSerializer.Deserialize<List<SavedProxyProfile>>(File.ReadAllText(FilePath)) ?? [] : []; }
        catch { return []; }
    }
    public static void Save(IEnumerable<SavedProxyProfile> profiles)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(profiles, new JsonSerializerOptions { WriteIndented = true }));
    }
}