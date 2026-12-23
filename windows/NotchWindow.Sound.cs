using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;

namespace NotchMusic;

/// The page with a volume line for every app that has sound.
public partial class NotchWindow
{
    private const double SoundRow = 44;
    /// Half a row shows that there are more below.
    private const double SoundRowsShown = 5.5;

    private readonly ObservableCollection<AppSound> _sounds = [];
    private AppSound? _draggedSound;
    private bool _isReadingSounds;
    /// Bumped by every change, so a level read before it is not shown after it.
    private int _soundRevision;

    // Room for the tabs, the panel's edges and the notch's round corners
    private double SoundHeight => 38 + 10 + SoundRow * Math.Clamp(_sounds.Count, 1, SoundRowsShown) + 16;

    private void EnterSound()
    {
        SoundList.JumpTo(0);
        ArriveItems(SoundRows, 2);
        _ = ReadSounds();
    }

    /// Only asked while the page shows.
    private async Task ReadSounds()
    {
        if (_isReadingSounds) return;
        _isReadingSounds = true;
        try
        {
            var revision = _soundRevision;
            var found = await Mixer.Read();
            var looks = await AppList.LooksOf(found.Select(f => f.Id).Where(id => _sounds.All(s => s.Id != id)));
            var count = _sounds.Count;
            foreach (var gone in _sounds.Where(s => s != _draggedSound && found.All(f => f.Id != s.Id)).ToList()) _sounds.Remove(gone);
            foreach (var app in found)
            {
                var sound = _sounds.FirstOrDefault(s => s.Id == app.Id);
                if (sound == null) Place(sound = new AppSound(app.Id, looks[app.Id].Name, looks[app.Id].Icon));
                sound.Streams = app.Streams;
                if (revision == _soundRevision && !sound.IsSending) sound.Set(app.Level, app.IsMuted);
            }
            NoSound.Visibility = _sounds.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
            if (_sounds.Count == count || _page != Page.Sound) return;
            Motion.To(Island, HeightProperty, SoundHeight, Motion.Close);
            if (count == 0) ArriveItems(SoundRows);
        }
        catch (Exception e) { Debug.WriteLine(e); } // What was read before stays
        finally { _isReadingSounds = false; }
    }

    /// By name, so no line moves away from under the pointer when another app starts to play. Windows' own sounds come last.
    private void Place(AppSound sound)
    {
        var before = _sounds.TakeWhile(s => s.Id != Mixer.System && (sound.Id == Mixer.System || string.Compare(s.Name, sound.Name, StringComparison.OrdinalIgnoreCase) <= 0));
        _sounds.Insert(before.Count(), sound);
    }

    private void Change(AppSound sound, double level, bool isMuted)
    {
        _soundRevision++;
        sound.Set(level, isMuted);
        _ = Mixer.Send(sound);
    }

    private void OnSoundDown(object sender, MouseButtonEventArgs e)
    {
        var line = (FrameworkElement)sender;
        if (line.DataContext is not AppSound sound || !line.CaptureMouse()) return;
        _draggedSound = sound;
        OnSoundMove(sender, e);
    }

    private void OnSoundMove(object sender, MouseEventArgs e)
    {
        if (_draggedSound is not { } sound) return;
        // The line lies in the middle of a wider area, so both of its ends are easy to reach
        var line = (FrameworkElement)sender;
        Change(sound, (e.GetPosition(line).X - (line.ActualWidth - AppSound.Line) / 2) / AppSound.Line * 100, false);
    }

    private void OnSoundUp(object sender, MouseButtonEventArgs e) => ((UIElement)sender).ReleaseMouseCapture();
    private void OnSoundLost(object sender, MouseEventArgs e) => _draggedSound = null;

    private void OnSoundWheel(object sender, MouseWheelEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not AppSound sound) return;
        e.Handled = true; // Beside the line it scrolls the list
        Change(sound, (sound.IsMuted ? 0 : sound.Level) + 5 * e.Delta / 120.0, false);
    }

    private void OnSoundMute(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is AppSound sound) Change(sound, sound.Level, !sound.IsMuted);
    }
}
