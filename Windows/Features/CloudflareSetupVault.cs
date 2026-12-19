using System.Security.Cryptography;
using System.IO;
using System.Text;
using System.Text.Json;

namespace VOIDCORE.Windows.Features;

public sealed record WindowsCloudflareProfile(
    string Token, string AccountId, string AccountName, string Email, string Uuid,
    string WorkerHost, string PagesHost, RegisteredTunnelAccount Warp, RegisteredTunnelAccount Masque);

public static class CloudflareSetupVault
{
    private static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "VOIDCORE");
    private static readonly string FilePath = Path.Combine(Folder, "cloudflare-setup.dat");
    private static readonly byte[] Entropy = Encoding.UTF8.GetBytes("VOIDCORE-Windows-Cloudflare-Setup-v1");

    public static void Save(WindowsCloudflareProfile profile)
    {
        Directory.CreateDirectory(Folder);
        var json = JsonSerializer.SerializeToUtf8Bytes(profile);
        var protectedBytes = ProtectedData.Protect(json, Entropy, DataProtectionScope.CurrentUser);
        var temp = FilePath + ".tmp";
        File.WriteAllBytes(temp, protectedBytes);
        File.Move(temp, FilePath, overwrite: true);
        CryptographicOperations.ZeroMemory(json);
    }

    public static WindowsCloudflareProfile? Load()
    {
        if (!File.Exists(FilePath)) return null;
        var encrypted = File.ReadAllBytes(FilePath);
        var json = ProtectedData.Unprotect(encrypted, Entropy, DataProtectionScope.CurrentUser);
        try { return JsonSerializer.Deserialize<WindowsCloudflareProfile>(json); }
        finally { CryptographicOperations.ZeroMemory(json); }
    }
}
