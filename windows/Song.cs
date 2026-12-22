using System.Text.Json;

namespace NotchMusic;

/// <param name="Index">Its place in its list. For the queue this is the player's own index, which PATCH /queue expects.</param>
/// <param name="PlaylistId">The list the song was shown in, so playing it continues with that list.</param>
public record Song(int Index, string Title, string Artist, string Length, string? Cover, bool IsCurrent, bool IsPlayed,
    string? VideoId = null, string? ArtistId = null, string? PlaylistId = null)
{
    /// Reads the answer of GET /queue. Follows QueueResponse in the Mac app.
    public static List<Song> ParseQueue(string json)
    {
        var songs = new List<Song>();
        if (string.IsNullOrWhiteSpace(json)) return songs; // 204: the player has no queue yet
        using var document = JsonDocument.Parse(json);

        var index = -1;
        foreach (var item in document.RootElement.At("items").Items())
        {
            index++; // Counts unreadable items too, so indexes still match the player's queue
            var song = item.At("playlistPanelVideoRenderer");
            if (song.ValueKind == JsonValueKind.Undefined)
                song = item.At("playlistPanelVideoWrapperRenderer", "primaryRenderer", "playlistPanelVideoRenderer");
            if (song.ValueKind != JsonValueKind.Object) continue;
            songs.Add(new Song(index, song.At("title").Text(), song.At("shortBylineText").Text(), song.At("lengthText").Text(),
                song.At("thumbnail").Cover(), song.At("selected").ValueKind == JsonValueKind.True, false,
                song.At("videoId").String(), song.At("longBylineText").ArtistId()));
        }

        var current = songs.FindIndex(s => s.IsCurrent);
        for (var i = 0; i < current; i++) songs[i] = songs[i] with { IsPlayed = true };
        return songs;
    }
}
