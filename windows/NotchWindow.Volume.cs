using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace NotchMusic;

/// A speaker that stretches into a volume line while the pointer is on it, like VolumeControlView in the Mac app.
/// It is YouTube Music's own volume, so it is only there for a song from YouTube Music.
public partial class NotchWindow
{
    private readonly DispatcherTimer _volumeHover = new();
    private Volume _volume = new(-100, false);
    private bool _isVolumeOpen, _isVolumeDragging;
    /// The newest level asked for that the player has not been told yet.
    private double? _wantedVolume;
    private bool _isSendingVolume;

    private void SetUpVolume() => _volumeHover.Tick += (_, _) =>
    {
        _volumeHover.Stop();
        OpenVolume(VolumeArea.IsMouseOver);
    };

    private async Task ReadVolume()
    {
        var canChange = _music.IsFromYouTubeMusic && _queue.WasConnected && QueueClient.IsPlayerRunning;
        VolumeArea.Visibility = canChange ? Visibility.Visible : Visibility.Collapsed;
        if (!canChange) return;
        try
        {
            var volume = await _queue.GetVolume();
            // The answer is whole numbers of loudness, so a place on the slider comes back a little off
            var isSame = volume.IsMuted == _volume.IsMuted && Math.Abs(volume.Level - _volume.Level) <= 4;
            if (!isSame && !_isVolumeDragging && !_isSendingVolume) ShowVolume(volume);
        }
        catch (Exception e) { Debug.WriteLine(e); VolumeArea.Visibility = Visibility.Collapsed; }
    }

    private void ShowVolume(Volume volume)
    {
        _volume = volume;
        var level = volume.IsMuted ? 0 : volume.Level;
        Speaker.Content = level switch { 0 => "\uE74F", < 33 => "\uE993", < 66 => "\uE994", _ => "\uE995" };
        VolumeText.Text = $"{level:0}";
        Motion.Run(VolumeLevel, WidthProperty, VolumeLine.Width * level / 100, TimeSpan.FromMilliseconds(90), null);
    }

    /// The buttons step aside, because the line lies where they are.
    private void OpenVolume(bool isOpen)
    {
        if (isOpen == _isVolumeOpen || _isVolumeDragging) return;
        _isVolumeOpen = isOpen;
        Fade(VolumeSlide, isOpen);
        Fade(Buttons, !isOpen);
        Motion.To(VolumeStretch, ScaleTransform.ScaleXProperty, isOpen ? 1 : 0.3, Motion.Glide);
        if (isOpen) _ = ReadVolume();
    }

    // Short waits, so just passing over the speaker does not hide the play button
    private void OnVolumeEnter(object sender, MouseEventArgs e) => WaitForVolume(120);
    private void OnVolumeLeave(object sender, MouseEventArgs e) => WaitForVolume(200);

    private void WaitForVolume(int milliseconds)
    {
        _volumeHover.Stop();
        _volumeHover.Interval = TimeSpan.FromMilliseconds(milliseconds);
        _volumeHover.Start();
    }

    private void OnVolumeDown(object sender, MouseButtonEventArgs e)
    {
        _isVolumeDragging = VolumeSlide.CaptureMouse();
        OnVolumeMove(sender, e);
    }

    private void OnVolumeMove(object sender, MouseEventArgs e)
    {
        if (_isVolumeDragging) ChangeVolume(e.GetPosition(VolumeLine).X / VolumeLine.Width * 100);
    }

    private void OnVolumeUp(object sender, MouseButtonEventArgs e) => VolumeSlide.ReleaseMouseCapture();

    private void OnVolumeLost(object sender, MouseEventArgs e)
    {
        _isVolumeDragging = false;
        WaitForVolume(200);
    }

    private void OnVolumeWheel(object sender, MouseWheelEventArgs e)
    {
        e.Handled = true;
        ChangeVolume((_volume.IsMuted ? 0 : _volume.Level) + 5 * e.Delta / 120.0);
    }

    private async void OnSpeaker(object sender, RoutedEventArgs e)
    {
        ShowVolume(_volume with { IsMuted = !_volume.IsMuted });
        await Try(_queue.ToggleMute);
    }

    private void ChangeVolume(double level)
    {
        level = Math.Round(Math.Clamp(level, 0, 100));
        ShowVolume(new Volume(level, false));
        _wantedVolume = level;
        if (!_isSendingVolume) _ = SendVolume();
    }

    /// One request at a time, always with the newest level, so a drag does not flood the player.
    private async Task SendVolume()
    {
        _isSendingVolume = true;
        try
        {
            while (_wantedVolume is { } level)
            {
                _wantedVolume = null;
                await _queue.SetVolume(level);
                await Task.Delay(80);
            }
        }
        catch (Exception e) { Debug.WriteLine(e); _wantedVolume = null; }
        finally { _isSendingVolume = false; }
    }
}
