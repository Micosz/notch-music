using System.Text.Json;

namespace NotchMusic;

/// <param name="Index">The player's own index, which PATCH /queue expects.</param>
public record Song(int Index, string Title, string Artist, string Length, string? Cover, bool IsCurrent, bool IsPlayed)
{
    /// Reads the answer of GET /queue. Follows QueueResponse in the Mac app.
    public static List<Song> ParseQueue(string json)
    {
        var songs = new List<Song>();
        if (string.IsNullOrWhiteSpace(json)) return songs; // 204: the player has no queue yet
        using var document = JsonDocument.Parse(json);
        if (Get(document.RootElement, "items") is not { ValueKind: JsonValueKind.Array } items) return songs;

        var index = -1;
        foreach (var item in items.EnumerateArray())
        {
            index++; // Counts unreadable items too, so indexes still match the player's queue
            var found = Get(item, "playlistPanelVideoRenderer")
                ?? Get(item, "playlistPanelVideoWrapperRenderer", "primaryRenderer", "playlistPanelVideoRenderer");
            if (found is not { } song) continue;
            songs.Add(new Song(index, Text(song, "title"), Text(song, "shortBylineText"), Text(song, "lengthText"),
                CoverUrl(song), Get(song, "selected")?.ValueKind == JsonValueKind.True, false));
        }

        var current = songs.FindIndex(s => s.IsCurrent);
        for (var i = 0; i < current; i++) songs[i] = songs[i] with { IsPlayed = true };
        return songs;
    }

    private static JsonElement? Get(JsonElement element, params string[] path)
    {
        foreach (var name in path)
            if (element.ValueKind != JsonValueKind.Object || !element.TryGetProperty(name, out element)) return null;
        return element;
    }

    private static string Text(JsonElement song, string name) =>
        Get(song, name, "runs") is { ValueKind: JsonValueKind.Array } runs
            ? string.Concat(runs.EnumerateArray().Select(r => Get(r, "text")?.GetString()))
            : "";

    private static string? CoverUrl(JsonElement song)
    {
        if (Get(song, "thumbnail", "thumbnails") is not { ValueKind: JsonValueKind.Array } covers) return null;
        var all = covers.EnumerateArray().ToList();
        var big = all.FindIndex(c => Get(c, "width") is { ValueKind: JsonValueKind.Number } w && w.GetDouble() >= 140);
        return all.Count == 0 ? null : Get(all[big >= 0 ? big : all.Count - 1], "url")?.GetString();
    }
}
