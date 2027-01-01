using System.Diagnostics;
using System.Net.Http;
using System.Text.Json;

namespace NotchMusic;

/// <param name="Language">Of the lines. Null when there are none.</param>
public record Captions(string VideoId, string? Language, List<TimedLine> Lines)
{
    /// Null for an empty answer: nothing is loaded in the player.
    public static Captions? Read(byte[] json)
    {
        if (json.Length == 0) return null;
        using var answer = JsonDocument.Parse(json);
        var root = answer.RootElement;
        return root.At("videoId").String() is not { } video ? null : new Captions(video, root.At("languageCode").String(),
            [.. root.At("lines").Items().Select(l => l.Deserialize<TimedLine>(JsonSerializerOptions.Web)!)]);
    }
}

/// The captions of the video or the lyrics of the song that plays. One for all monitors. All members are for the UI thread.
public class Subtitles
{
    private const string File = "subtitles-off.json";

    public event Action? Changed;
    public TimedText Text { get; private set; } = TimedText.None;
    public bool IsOn { get; private set; } = Saved.Read(File).Count == 0;

    private readonly NowPlaying _music;
    private readonly QueueClient _queue;
    private (bool, string, string) _song;
    private TimeSpan _duration;
    private List<FoundLyrics>? _found;
    /// Bumped by every song, so an answer for the one before is not shown.
    private int _revision;

    public Subtitles(NowPlaying music, QueueClient queue)
    {
        (_music, _queue) = (music, queue);
        music.Changed += Notice;
    }

    public void Toggle()
    {
        IsOn = !IsOn;
        Saved.Write(File, IsOn ? [] : ["off"]);
        _ = Load();
    }

    private void Notice()
    {
        var song = (_music.IsFromYouTubeMusic, _music.Title, _music.Artist);
        var isOther = song != _song;
        // A song and its video can have the same name
        if (!isOther && (_music.Duration - _duration).Duration() <= TimeSpan.FromSeconds(2)) return;
        (_song, _duration) = (song, _music.Duration);
        if (isOther) _found = null;
        if (isOther || _music.IsFromYouTubeMusic) _ = Load();
        else PickLyrics();
    }

    private async Task Load()
    {
        var revision = ++_revision;
        Show(TimedText.None);
        if (!IsOn || !_music.HasSong) return;
        // The name of a song and its length come one after the other
        await Task.Delay(300);
        if (revision != _revision) return;

        var (title, artist) = (_music.Title, _music.Artist);
        if (_music.IsFromYouTubeMusic && _queue.WasConnected && QueueClient.IsPlayerRunning
            && await Ask(() => _queue.GetCaptions(title)) is { Lines.Count: > 0 } captions)
        {
            if (revision != _revision) return;
            Show(new TimedText(captions.Lines, []));
            if (captions.Language?.StartsWith("th", StringComparison.Ordinal) == true) return;
            var thai = await Ask(() => _queue.GetThaiCaptions(captions.VideoId));
            if (revision == _revision && thai != null) Show(new TimedText(captions.Lines, thai.Lines));
            return;
        }
        if (revision != _revision) return;
        var found = _found ?? await Ask(() => FoundLyrics.Search(title, artist));
        if (revision != _revision) return;
        _found = found;
        PickLyrics();
    }

    private void PickLyrics()
    {
        if (!IsOn || _found == null) return;
        var lines = FoundLyrics.LinesIn(_found, _music.Duration.TotalSeconds);
        if (lines.SequenceEqual(Text.Lines)) return;
        Show(new TimedText(lines, []));
        if (lines.Count > 0 && !ThaiTranslator.IsMostlyThai(lines))
            _ = TranslateLyrics(lines, _revision);
    }

    private async Task TranslateLyrics(List<TimedLine> lines, int revision)
    {
        List<TimedLine> thai = [];
        for (var i = 0; i < lines.Count; i += 25)
        {
            if (!IsOn || revision != _revision) return;
            var batch = lines.GetRange(i, Math.Min(25, lines.Count - i));
            var part = await Ask(() => ThaiTranslator.TranslateBatch(batch));
            if (!IsOn || revision != _revision) return;
            if (part == null) continue;
            thai.AddRange(part);
            Show(new TimedText(lines, [.. thai]));
        }
    }

    private void Show(TimedText text)
    {
        Text = text;
        Changed?.Invoke();
    }

    /// Null when it fails, also when the player is too old to have captions. The rest of the notch does without.
    private static async Task<T?> Ask<T>(Func<Task<T?>> question) where T : class
    {
        try { return await question(); }
        catch (Exception e) when (e is HttpRequestException or JsonException or OperationCanceledException or NotAllowedException)
        {
            Debug.WriteLine(e);
            return null;
        }
    }
}
