using System.Text.Json;
using System.Text.RegularExpressions;

namespace NotchMusic;

/// A card on the "listen again" shelf: a song, album, playlist or artist.
/// <param name="ListId">The page with the songs of an album or playlist.</param>
public record Pick(string Title, string Subtitle, string? Cover, string? VideoId, string? PlaylistId, string? Params, string? ArtistId, string? ListId = null)
{
    public bool IsArtist => ArtistId != null;
    /// Opens a page instead of playing.
    public bool IsPage => ArtistId != null || ListId != null;
}

public record Artist(string Id, string Name, string? Cover);

/// Reads YouTube Music's own pages, like YouTubeMusicPages in the Mac app. They are deeply nested
/// and change often, so parts are looked up by name instead of by their full path.
public static partial class Pages
{
    [GeneratedRegex(@"^[\d:]+:\d\d$")] private static partial Regex Length();

    /// Song rows of a search or artist page.
    public static List<Song> Songs(JsonElement page)
    {
        var songs = new List<Song>();
        foreach (var row in page.All("musicResponsiveListItemRenderer"))
        {
            var columns = row.At("flexColumns").Items().Select(c => c.First("text")).ToList();
            if (row.At("playlistItemData", "videoId").String() is not { } video || columns.Count < 2) continue;
            // Search packs "artist • album • 3:27" in one column; artist pages keep the length on its own
            var details = columns[1].Text().Split(" • ");
            var length = row.At("fixedColumns").Items().Select(c => c.First("text").Text()).FirstOrDefault()
                ?? details.LastOrDefault(d => Length().IsMatch(d)) ?? "";
            songs.Add(new Song(songs.Count, columns[0].Text(), details[0], length, row.At("thumbnail").Cover(), false, false,
                video, columns[1].ArtistId(), columns[0].First("watchEndpoint").At("playlistId").String()));
        }
        return songs;
    }

    /// The artist shown as the top result, if the search matched one.
    public static Artist? TopArtist(JsonElement page)
    {
        var card = page.First("musicCardShelfRenderer");
        return card.At("title").ArtistId() is { } id ? new Artist(id, card.At("title").Text(), card.At("thumbnail").Cover()) : null;
    }

    /// Home's first shelf that carries the account's own name above it is "listen again".
    public static List<Pick> ListenAgain(JsonElement page)
    {
        var shelves = page.All("musicCarouselShelfRenderer").ToList();
        var shelf = shelves.Find(s => s.At("header").All("strapline").Any());
        if (shelf.ValueKind == JsonValueKind.Undefined) shelf = shelves.FirstOrDefault();
        var picks = new List<Pick>();
        foreach (var card in shelf.All("musicTwoRowItemRenderer"))
        {
            var play = card.At("thumbnailOverlay").First("playNavigationEndpoint");
            var target = play.At("watchEndpoint");
            if (target.ValueKind == JsonValueKind.Undefined) target = play.At("watchPlaylistEndpoint");
            var canPlay = target.ValueKind != JsonValueKind.Undefined;
            var artist = canPlay ? null : card.At("navigationEndpoint").ArtistId();
            // "VL" playlists and "MPRE" albums. Mixes and podcasts have no list of songs to read, so those still play
            var list = card.At("navigationEndpoint", "browseEndpoint", "browseId").String() is { } id
                && (id.StartsWith("VL", StringComparison.Ordinal) || id.StartsWith("MPRE", StringComparison.Ordinal)) ? id : null;
            if (!canPlay && artist == null) continue;
            picks.Add(new Pick(card.At("title").Text(), card.At("subtitle").Text(), card.At("thumbnailRenderer").Cover(),
                target.At("videoId").String(), target.At("playlistId").String(), target.At("params").String(), artist, list));
        }
        return picks;
    }

    /// The songs of an album or playlist. Album rows leave out what they all share.
    public static List<Song> List(JsonElement page, Pick pick)
    {
        var shelf = page.First("musicPlaylistShelfRenderer");
        if (shelf.ValueKind == JsonValueKind.Undefined) shelf = page.First("musicShelfRenderer");
        var by = page.First("musicResponsiveHeaderRenderer").At("straplineTextOne");
        return [.. Songs(shelf).Select(s => s with
        {
            Artist = s.Artist == "" ? by.Text() : s.Artist,
            ArtistId = s.Artist == "" ? by.ArtistId() : s.ArtistId,
            Cover = s.Cover ?? pick.Cover,
            PlaylistId = s.PlaylistId ?? pick.PlaylistId,
        })];
    }

    /// An artist page's popular songs, and where their full list is.
    public static (List<Song> Songs, string? More, string? Params) Popular(JsonElement page)
    {
        var shelf = page.First("musicShelfRenderer");
        var more = shelf.At("bottomEndpoint", "browseEndpoint");
        return (Songs(shelf), more.At("browseId").String(), more.At("params").String());
    }

    // ---- Looking things up. Whatever is missing is an Undefined element, which every step accepts.

    public static JsonElement At(this JsonElement element, params string[] path)
    {
        foreach (var name in path)
            if (element.ValueKind != JsonValueKind.Object || !element.TryGetProperty(name, out element)) return default;
        return element;
    }

    /// Every value stored under a name at any depth, in page order.
    public static IEnumerable<JsonElement> All(this JsonElement element, string name)
    {
        if (element.ValueKind == JsonValueKind.Object)
            return element.TryGetProperty(name, out var found) ? [found] : element.EnumerateObject().SelectMany(p => p.Value.All(name));
        return element.Items().SelectMany(e => e.All(name));
    }

    public static JsonElement First(this JsonElement element, string name) => element.All(name).FirstOrDefault();

    public static IEnumerable<JsonElement> Items(this JsonElement element) =>
        element.ValueKind == JsonValueKind.Array ? element.EnumerateArray() : Enumerable.Empty<JsonElement>();

    public static string? String(this JsonElement element) =>
        element.ValueKind == JsonValueKind.String ? element.GetString() : null;

    public static string Text(this JsonElement element) =>
        string.Concat(element.At("runs").Items().Select(r => r.At("text").String()));

    public static string? ArtistId(this JsonElement element) =>
        element.All("browseId").Select(String).FirstOrDefault(id => id?.StartsWith("UC") == true);

    public static string? Cover(this JsonElement element)
    {
        var covers = element.First("thumbnails").Items().ToList();
        var big = covers.FindIndex(c => c.At("width") is { ValueKind: JsonValueKind.Number } w && w.GetDouble() >= 140);
        return covers.Count == 0 ? null : covers[big >= 0 ? big : covers.Count - 1].At("url").String();
    }
}
