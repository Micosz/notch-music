using System.Diagnostics;
using System.Windows;
using System.Windows.Media;

namespace NotchMusic;

/// The heart that likes the song, only there for a song from YouTube Music.
public partial class NotchWindow
{
    private bool _isLiked;
    /// Bumped by every press and every new song, so an answer asked for before it is not shown after it.
    private int _likeRevision;

    /// Asked along with the queue while Home is open, so a like given in YouTube Music shows up too.
    private async Task ReadLike()
    {
        if (!_music.IsFromYouTubeMusic) return;
        var revision = _likeRevision;
        try
        {
            var isLiked = await _queue.IsLiked();
            if (revision != _likeRevision || !_music.IsFromYouTubeMusic) return;
            ShowLike(isLiked);
            Heart.Visibility = Visibility.Visible;
        }
        catch (Exception e) { Debug.WriteLine(e); Heart.Visibility = Visibility.Collapsed; }
    }

    private void ShowLike(bool isLiked)
    {
        if (isLiked == _isLiked) return;
        _isLiked = isLiked;
        Heart.Content = isLiked ? "\uEB52" : "\uEB51";
        Heart.ToolTip = isLiked ? "เลิกถูกใจ" : "ถูกใจ";
        if (isLiked) Heart.Foreground = new SolidColorBrush(Warm[0]); else Heart.ClearValue(ForegroundProperty);
        if (IsOpen && !_isVolumeOpen) Motion.Arrive(Heart, y: 0, scale: 0.4);
    }

    private async void OnHeart(object sender, RoutedEventArgs e)
    {
        _likeRevision++;
        ShowLike(!_isLiked); // At once; the next look at the player corrects it if it refused
        await Try(_queue.ToggleLike);
    }
}
