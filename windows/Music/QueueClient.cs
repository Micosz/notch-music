using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;

namespace NotchMusic;

public class NotAllowedException : Exception;

/// <param name="Level">Where YouTube Music's own slider stands, from 0 to 100. Also kept while muted.</param>
public record Volume(double Level, bool IsMuted)
{
    /// The speaker that goes with a level.
    public static string Glyph(double level) => level switch { 0 => "\uE74F", < 33 => "\uE993", < 66 => "\uE994", _ => "\uE995" };

    /// The player is told the slider's place but answers with the loudness, which rises slowly at first:
    /// 17 on the slider is a loudness of 4, and 50 is 20. This turns a loudness back into the slider's place.
    public static double PlaceOf(double loudness) => Math.Round(100 * Math.Log(1 + 15 * loudness / 100, 16));
}

/// Talks to the API Server plugin of YouTube Music.
public class QueueClient
{
    // The player is on this computer, so a proxy would only be in the way and see the token
    private readonly HttpClient _http = new(new HttpClientHandler { UseProxy = false })
    {
        BaseAddress = new Uri("http://127.0.0.1:26538"),
        // The first request waits while the user reads the approval prompt
        Timeout = TimeSpan.FromSeconds(60),
    };
    private string? _token;

    // Not "connected", which older versions left behind for a name that is no longer allowed
    private static readonly string Marker = Path.Combine(Saved.Folder, "allowed");
    private static readonly string Id = ClientId.Load(Path.Combine(Saved.Folder, "client-id"), Environment.MachineName);
    /// YouTube Music's own player mixes up the answers of searches that overlap.
    private readonly SemaphoreSlim _oneSearch = new(1);

    /// Set after the first success, so opening the notch never shows the approval prompt by surprise.
    public bool WasConnected { get; private set; } = File.Exists(Marker);

    public static bool IsPlayerRunning
    {
        get
        {
            var found = Process.GetProcessesByName("YouTube Music");
            foreach (var process in found) process.Dispose();
            return found.Length > 0;
        }
    }

    public async Task<List<Song>> GetQueue()
    {
        var answer = await Send(HttpMethod.Get, "/queue");
        var songs = await Task.Run(() => Song.ParseQueue(answer)); // A long queue is about a megabyte
        Remember(true);
        return songs;
    }

    public async Task Play(int index)
    {
        await Send(HttpMethod.Patch, "/queue", new { index });
        // Picking a song while paused should start it
        await Send(HttpMethod.Post, "/play");
    }

    /// The song it stopped at.
    public Task Resume() => Send(HttpMethod.Post, "/play");

    public Task Remove(int index) => Send(HttpMethod.Delete, $"/queue/{index}");

    public Task AddNext(string videoId) =>
        Send(HttpMethod.Post, "/queue", new { videoId, insertPosition = "INSERT_AFTER_CURRENT_VIDEO" });

    public async Task<Volume> GetVolume()
    {
        using var answer = JsonDocument.Parse(await Send(HttpMethod.Get, "/volume"));
        var volume = answer.RootElement;
        return new Volume(Volume.PlaceOf(volume.GetProperty("state").GetDouble()), volume.GetProperty("isMuted").GetBoolean());
    }

    public Task SetVolume(double level) => Send(HttpMethod.Post, "/volume", new { volume = level });
    public Task ToggleMute() => Send(HttpMethod.Post, "/toggle-mute");

    /// The captions of the song with this title, which may still be on its way to the player. Null when it does not come.
    public async Task<Captions?> GetCaptions(string title)
    {
        string? video = null;
        for (var i = 0; i < 5; i++)
        {
            if (i > 0) await Task.Delay(1000);
            var json = await Send(HttpMethod.Get, "/song");
            if (json.Length == 0) continue; // Nothing is loaded in the player yet
            using var song = JsonDocument.Parse(json);
            video = song.RootElement.At("videoId").String();
            if (song.RootElement.At("title").String() == title || song.RootElement.At("alternativeTitle").String() == title) break;
        }
        // Some videos have another name in the player. By now it is the one that plays
        return video == null ? null : await GetCaptions("/captions", video);
    }

    /// YouTube may still have to translate them, which can take most of a minute.
    public Task<Captions?> GetThaiCaptions(string videoId) => GetCaptions("/captions/thai", videoId);

    private async Task<Captions?> GetCaptions(string path, string videoId)
    {
        for (var i = 0; i < 5; i++)
        {
            if (i > 0) await Task.Delay(1000);
            var json = await Send(HttpMethod.Get, path);
            // Those of a long podcast are large
            if (await Task.Run(() => Captions.Read(json)) is { } found && found.VideoId == videoId) return found;
        }
        return null;
    }

    // /browse and /watch exist only in the player of this repository

    public Task Watch(string? videoId, string? playlistId, string? @params) =>
        Send(HttpMethod.Post, "/watch", Body(("videoId", videoId), ("playlistId", playlistId), ("params", @params)));

    public Task<List<Pick>> ListenAgain() => Fetch("/browse", Pages.ListenAgain, ("browseId", "FEmusic_home"));

    /// The first hundred at most, which is how many come in one answer.
    public Task<List<Song>> ListSongs(Pick list) => Fetch("/browse", page => Pages.List(page, list), ("browseId", list.ListId));

    public async Task<(Artist? Artist, List<Song> Songs)> Search(string query)
    {
        await _oneSearch.WaitAsync();
        try
        {
            // The filter is YouTube Music's own "Songs" chip
            var songs = await Fetch("/search", Pages.Songs, ("query", query), ("params", "EgWKAQIIAWoKEAkQBRAKEAMQBA=="));
            return (await Fetch("/search", Pages.TopArtist, ("query", query)), songs);
        }
        finally { _oneSearch.Release(); }
    }

    public async Task<List<Song>> PopularSongs(string artistId)
    {
        var (songs, more, @params) = await Fetch("/browse", Pages.Popular, ("browseId", artistId));
        if (more == null) return songs;
        try
        {
            var all = await Fetch("/browse", Pages.Songs, ("browseId", more), ("params", @params));
            return all.Count > 0 ? all : songs;
        }
        catch (HttpRequestException e) { Debug.WriteLine(e); return songs; } // The first few are better than none
    }

    /// Pages are large, so they are read away from the UI thread.
    private async Task<T> Fetch<T>(string path, Func<JsonElement, T> read, params (string, string?)[] body)
    {
        var json = await Send(HttpMethod.Post, path, Body(body));
        return await Task.Run(() =>
        {
            using var page = JsonDocument.Parse(json);
            return read(page.RootElement);
        });
    }

    /// Without the empty ones, which the player refuses.
    private static Dictionary<string, string> Body(params (string Name, string? Value)[] parts) =>
        parts.Where(p => p.Value != null).ToDictionary(p => p.Name, p => p.Value!);

    private async Task<byte[]> Send(HttpMethod method, string path, object? body = null)
    {
        var hadToken = _token != null;
        try { return await SendOnce(method, path, body); }
        // The saved token expired. A denied prompt has no saved token, so it is not asked twice.
        catch (NotAllowedException) when (hadToken) { return await SendOnce(method, path, body); }
        catch (NotAllowedException) { Remember(false); throw; }
    }

    private async Task<byte[]> SendOnce(HttpMethod method, string path, object? body)
    {
        if (_token == null)
        {
            using var answer = await _http.PostAsync($"/auth/{Id}", null);
            using var json = JsonDocument.Parse(await Read(answer));
            _token = json.RootElement.GetProperty("accessToken").GetString();
        }
        using var request = new HttpRequestMessage(method, "/api/v1" + path);
        request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", _token);
        if (body != null) request.Content = JsonContent.Create(body);
        using var response = await _http.SendAsync(request);
        return await Read(response);
    }

    private async Task<byte[]> Read(HttpResponseMessage response)
    {
        if (response.StatusCode is HttpStatusCode.Unauthorized or HttpStatusCode.Forbidden)
        {
            _token = null;
            throw new NotAllowedException();
        }
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadAsByteArrayAsync();
    }

    private void Remember(bool connected)
    {
        if (WasConnected == connected) return;
        WasConnected = connected;
        try
        {
            if (!connected) { File.Delete(Marker); return; }
            Directory.CreateDirectory(Saved.Folder);
            File.WriteAllText(Marker, "");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            Debug.WriteLine(e); // Only costs one more press on Connect next time
        }
    }
}
