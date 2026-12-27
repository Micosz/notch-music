using System.Windows;
using System.Windows.Media;
using System.Windows.Threading;

namespace NotchMusic;

/// The subtitles or lyrics on the music page, and the button that turns them on and off.
public partial class NotchWindow
{
    private readonly Subtitles _subtitles;
    private readonly DispatcherTimer _nextLine = new() { Interval = TimeSpan.FromMilliseconds(250) };
    private List<string> _shownLines = [];

    private void SetUpSubtitles()
    {
        _nextLine.Tick += (_, _) => ShowLines();
        _subtitles.Changed += ShowSubtitles;
        ShowSubtitles();
    }

    private void OnSubtitles(object sender, RoutedEventArgs e) => _subtitles.Toggle();

    private void ShowSubtitles()
    {
        SubtitlesButton.ToolTip = _subtitles.IsOn ? "ปิดซับและเนื้อเพลง" : "เปิดซับและเนื้อเพลง";
        SubtitlesButton.Foreground = _subtitles.IsOn ? Brushes.White : (Brush)FindResource("Faint");
        SubtitlesButton.Opacity = _subtitles.IsOn ? 1 : 0.6;
        SubtitleArea.Visibility = _subtitles.Text.Lines.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        FollowSubtitles();
    }

    /// Has no width until it is first shown, and another one beside a wide cover.
    private void OnSubtitleRoom(object sender, SizeChangedEventArgs e)
    {
        if (!e.WidthChanged) return;
        _shownLines = [];
        FollowSubtitles();
    }

    /// Only looks for the next line while it can be seen and comes by itself.
    private void FollowSubtitles()
    {
        var isSeen = _page == Page.Home && _subtitles.Text.Lines.Count > 0;
        _nextLine.IsEnabled = isSeen && _music.IsPlaying;
        if (isSeen) ShowLines();
    }

    private void ShowLines()
    {
        var width = SubtitleArea.ActualWidth;
        var lines = _subtitles.Text.ShownAt(_music.Position.TotalSeconds, width > 0 ? Math.Clamp((int)(width / 6.4), 20, 44) : 44);
        if (lines.SequenceEqual(_shownLines)) return;
        // Alone, a long line may take the place of the other
        var isAlone = lines.Count == 1;
        FirstLine.TextWrapping = isAlone ? TextWrapping.Wrap : TextWrapping.NoWrap;
        FirstLine.MaxWidth = isAlone && width > 0 ? width : double.PositiveInfinity;
        foreach (var (index, block) in new[] { FirstLine, SecondLine }.Index())
        {
            var text = lines.ElementAtOrDefault(index) ?? "";
            var isNew = text != _shownLines.ElementAtOrDefault(index);
            block.Text = text;
            if (isNew && text != "") Motion.Arrive(block, y: 5, scale: 1);
        }
        _shownLines = lines;
    }
}
