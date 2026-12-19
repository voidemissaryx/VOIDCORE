using System.IO;
using System.Text.Json;

namespace VOIDCORE.Windows.Features;

public sealed record ConnectionHistoryEntry(
    DateTime StartedAt,
    DateTime EndedAt,
    string Mode,
    bool Success,
    int DurationSeconds,
    string? Reason);

public static class ConnectionHistoryStore
{
    private static readonly string FilePath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "VOIDCORE", "connection-history.json");

    public static IReadOnlyList<ConnectionHistoryEntry> Load()
    {
        try
        {
            if (!File.Exists(FilePath)) return [];
            return JsonSerializer.Deserialize<List<ConnectionHistoryEntry>>(File.ReadAllText(FilePath))
                ?.OrderByDescending(x => x.StartedAt).Take(200).ToArray() ?? [];
        }
        catch { return []; }
    }

    public static void Add(ConnectionHistoryEntry entry)
    {
        var items = Load().ToList();
        items.Insert(0, entry);
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(items.Take(200),
            new JsonSerializerOptions { WriteIndented = true }));
    }

    public static void Clear()
    {
        if (File.Exists(FilePath)) File.Delete(FilePath);
    }
}