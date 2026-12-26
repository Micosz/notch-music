using System.Globalization;
using System.Net.Http;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.RegularExpressions;
using Windows.Data.Text;

namespace NotchMusic;

/// A caption, or a line of a song, with its times in seconds.
public record TimedLine(double Start, double End, string Text);

/// What is said or sung, and the same in Thai. Follows TimedText in the Mac app.
public record TimedText(IReadOnlyList<TimedLine> Lines, IReadOnlyList<TimedLine> Thai)
{
    public static readonly TimedText None = new([], []);

    /// The original line and the Thai one below it. Just one when they are the same, none while nothing is said.
    /// <param name="room">About how many Latin letters fit on one line.</param>
    public List<string> ShownAt(double time, int room = 44)
    {
        List<TimedLine> due = [.. new[] { Lines, Thai }.Select(l => l.LastOrDefault(line => line.Start <= time)).OfType<TimedLine>().Where(l => time < l.End)];
        if (due.Count == 2 && due[0].Text == due[1].Text) due.RemoveAt(1);
        // Alone, a line has the room of both
        if (due.Count == 1) room *= 2;
        var parts = due.Select(l => (WidthOf(l.Text) + room - 1) / room).DefaultIfEmpty(1).Max();
        return [.. due.Select(l => PartOf(l, time, parts))];
    }

    /// Chinese, Japanese and Korean letters are twice as wide.
    private static int WidthOf(string text) =>
        StringInfo.ParseCombiningCharacters(text).Sum(i => char.IsSurrogate(text[i]) || text[i] >= 0x1100 ? 2 : 1);

    /// A line too long to read at once is shown in turns, cut between words.
    private static string PartOf(TimedLine line, double time, int count)
    {
        if (count <= 1) return line.Text;
        var letters = StringInfo.ParseCombiningCharacters(line.Text);
        var words = WordsOf(line.Text);
        int Cut(int index) => words.MinBy(w => Math.Abs(w - letters[letters.Length * index / count]));
        // The last line of a song has no end
        var progress = (time - line.Start) / Math.Min(line.End - line.Start, 10);
        var turn = Math.Min((int)(progress * count), count - 1);
        var from = turn == 0 ? 0 : Cut(turn);
        var to = turn == count - 1 ? line.Text.Length : Cut(turn + 1);
        return line.Text[from..to].Trim();
    }

    /// Where the words begin, also in languages without spaces.
    private static List<int> WordsOf(string text)
    {
        var language = text.Any(c => c is >= '\u0E00' and <= '\u0E7F') ? "th"
            : text.Any(c => c is >= '\u3040' and <= '\u30FF') ? "ja"
            : text.Any(c => c is >= '\u4E00' and <= '\u9FFF') ? "zh" : "und";
        return [0, .. new WordsSegmenter(language).GetTokens(text).Select(w => (int)w.SourceTextSegment.StartPosition)];
    }
}

/// One answer of LRCLIB, which often knows several versions of a song.
public partial record FoundLyrics(double? Duration, string? SyncedLyrics)
{
    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(30) };

    public static async Task<List<FoundLyrics>?> Search(string title, string artist) =>
        await Http.GetFromJsonAsync<List<FoundLyrics>>("https://lrclib.net/api/search"
            + $"?track_name={Uri.EscapeDataString(title)}&artist_name={Uri.EscapeDataString(artist)}", JsonSerializerOptions.Web);

    /// The lines of the version that is as long as the song. Another version would be out of step.
    public static List<TimedLine> LinesIn(IEnumerable<FoundLyrics> found, double duration) =>
        found.Where(f => f.Duration is { } length && Math.Abs(length - duration) <= 2)
            .Select(f => LinesOf(f.SyncedLyrics ?? "")).FirstOrDefault(lines => lines.Count > 0) ?? [];

    /// Reads "[01:02.34] words". A time without words ends the line before it.
    public static List<TimedLine> LinesOf(string lyrics)
    {
        var marks = lyrics.Split('\n').SelectMany(line =>
        {
            var text = Time.Replace(line, "").Trim();
            // A repeated line can have all its times in front
            return Time.Matches(line).Select(m => (Start: Number(m.Groups[1]) * 60 + Number(m.Groups[2]), Text: text));
        }).OrderBy(m => m.Start).ToList();
        return [.. marks.Select((m, i) => new TimedLine(m.Start, i + 1 < marks.Count ? marks[i + 1].Start : double.PositiveInfinity, m.Text))
            .Where(l => l.Text != "")];
    }

    private static double Number(Group digits) => double.Parse(digits.Value, CultureInfo.InvariantCulture);

    [GeneratedRegex(@"\[([0-9]+):([0-9]{2}(?:\.[0-9]+)?)\]")]
    private static partial Regex Time { get; }
}
