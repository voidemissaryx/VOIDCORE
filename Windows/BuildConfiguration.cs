using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace VOIDCORE.Windows;

internal static class BuildConfiguration
{
    // Obfuscation at rest only: this key is part of the client and is not a server secret.
    private const string KeyHex = "9f4a2c7d1b6e8035a8d2f1c4970be65d3a9f8c2e6b1d7045c8a3e9f2b6d1057c4";
    private const string ConfigFileName = "supabase.bin";

    internal static (string Url, string PublishableKey) Load()
    {
        var path = Path.Combine(AppContext.BaseDirectory, ConfigFileName);
        if (!File.Exists(path))
            throw new InvalidOperationException("Encrypted Supabase configuration is missing.");

        var payload = File.ReadAllBytes(path);
        if (payload.Length < 29)
            throw new InvalidOperationException("Encrypted Supabase configuration is invalid.");

        var nonce = payload.AsSpan(0, 12);
        var tag = payload.AsSpan(12, 16);
        var ciphertext = payload.AsSpan(28);
        var plaintext = new byte[ciphertext.Length];
        var key = Convert.FromHexString(KeyHex);

        try
        {
            using var aes = new AesGcm(key, 16);
            aes.Decrypt(nonce, ciphertext, tag, plaintext);
            using var document = JsonDocument.Parse(plaintext);
            var root = document.RootElement;
            var url = root.GetProperty("url").GetString()?.TrimEnd('/');
            var publishableKey = root.GetProperty("publishableKey").GetString();

            if (string.IsNullOrWhiteSpace(url) || string.IsNullOrWhiteSpace(publishableKey))
                throw new InvalidOperationException("Supabase configuration is incomplete.");
            if (!url.StartsWith("https://", StringComparison.OrdinalIgnoreCase) || publishableKey.Length < 20)
                throw new InvalidOperationException("Supabase configuration is invalid.");

            return (url, publishableKey);
        }
        catch (CryptographicException ex)
        {
            throw new InvalidOperationException("Could not decrypt the Supabase configuration.", ex);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(key);
            CryptographicOperations.ZeroMemory(plaintext);
        }
    }
}
