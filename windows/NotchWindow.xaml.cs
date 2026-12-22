using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace NotchMusic;

public partial class NotchWindow : Window
{
    private enum Page { Closed, NewSong, Home, Queue }

    private const double RowHeight = 42, HomeHeight = 176;
    private static readonly CultureInfo Thai = new("th-TH");

    private readonly NowPlaying _music;
    private readonly QueueClient _queue;
    private readonly nint _monitor;
    private readonly ObservableCollection<Song> _songs = [];
    private readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(500) };
    /// Changes the page a moment after the pointer moved, so passing by does nothing.
    private readonly DispatcherTimer _hover = new();
    private Action? _onHover;
    private readonly DispatcherTimer _newSong = new() { Interval = TimeSpan.FromSeconds(4) };
    /// The last song that played, to notice the next one.
    private string? _lastTitle;
    private Page _page = Page.Closed;
    private nint _handle;
    private bool _isPolling;
    /// Bumped by every pick, so an answer asked for before it is not shown after it.
    private int _revision;
    private bool _barsMove;

    private bool IsOpen => _page is Page.Home or Page.Queue;

    public NotchWindow(nint monitor, NowPlaying music, QueueClient queue)
    {
        InitializeComponent();
        (_monitor, _music, _queue) = (monitor, music, queue);
        _music.Changed += ShowMusic;
        Rows.ItemsSource = _songs;
        for (var i = 0; i < 4; i++)
            Bars.Children.Add(new Rectangle
            {
                Width = 2.5, Height = 12, RadiusX = 1.2, RadiusY = 1.2, Margin = new Thickness(0, 0, 2, 0),
                Fill = (Brush)FindResource("Glow"), RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new ScaleTransform(1, 0.25),
            });

        _hover.Tick += (_, _) => { _hover.Stop(); _onHover?.Invoke(); };
        _newSong.Tick += (_, _) => { _newSong.Stop(); if (_page == Page.NewSong) Show(Page.Closed); };
        _tick.Tick += (_, _) => Tick();
        SourceInitialized += (_, _) =>
        {
            _handle = new WindowInteropHelper(this).Handle;
            Native.StayInBackground(_handle);
            Place();
        };
        Loaded += (_, _) =>
        {
            ShowMusic();
            Tick();
            _tick.Start();
        };
    }

    protected override void OnClosed(EventArgs e)
    {
        _music.Changed -= ShowMusic;
        foreach (var timer in new[] { _tick, _hover, _newSong }) timer.Stop();
        _page = Page.Closed; // Ends the polling
        base.OnClosed(e);
    }

    public void Place() => Native.PlaceAtTop(_handle, _monitor, Width, Height);

    private void OnQuit(object sender, RoutedEventArgs e) => Application.Current.Shutdown();

    // ---- What is shown

    private void Tick()
    {
        var now = DateTime.Now;
        ClosedTime.Text = OpenTime.Text = now.ToString("HH:mm");
        Day.Text = now.ToString("ddd d", Thai);
        LongDay.Text = now.ToString("dddd d MMMM", Thai);
        if (_page == Page.Home) ShowPosition();

        var isCovered = !IsOpen && Native.IsFullScreen(_monitor);
        HitArea.Visibility = isCovered ? Visibility.Collapsed : Visibility.Visible;
    }

    private void ShowMusic()
    {
        var hasSong = _music.HasSong;
        SongTitle.Text = hasSong ? _music.Title : "ยังไม่มีเพลง";
        (NewTitle.Text, NewArtist.Text) = (_music.Title, _music.Artist);
        NewArtist.Visibility = _music.Artist == "" ? Visibility.Collapsed : Visibility.Visible;
        SongArtist.Text = hasSong ? _music.Artist : "เปิดเพลงแล้วจะขึ้นตรงนี้";
        PlayButton.Content = _music.IsPlaying ? "\uF8AE" : "\uF5B0";

        Brush cover = _music.Cover == null
            ? new SolidColorBrush(Color.FromArgb(26, 255, 255, 255))
            : new ImageBrush(_music.Cover) { Stretch = Stretch.UniformToFill };
        SmallCover.Background = NewCover.Background = BigCover.Background = cover;
        AuroraColor.Color = _music.Cover == null ? Colors.Transparent : Vivid(_music.Cover);

        SmallCover.Visibility = Bars.Visibility = hasSong ? Visibility.Visible : Visibility.Collapsed;
        Day.Visibility = hasSong ? Visibility.Collapsed : Visibility.Visible;
        MoveBars();
        ShowPosition();
        NoticeNewSong();
    }

    private void NoticeNewSong()
    {
        if (!_music.HasSong || !_music.IsPlaying || _music.Title == _lastTitle) return;
        var isFirst = _lastTitle == null; // Already playing when the notch started
        _lastTitle = _music.Title;
        if (isFirst || IsOpen) return;
        Show(Page.NewSong);
        _newSong.Stop();
        _newSong.Start();
    }

    private void ShowPosition()
    {
        var total = _music.Duration.TotalSeconds;
        Played.Width = total > 0 ? Track.ActualWidth * _music.Position.TotalSeconds / total : 0;
        Elapsed.Text = total > 0 ? Clock(_music.Position) : "";
        Total.Text = total > 0 ? Clock(_music.Duration) : "";
    }

    private static string Clock(TimeSpan t) => t.ToString(t.TotalHours >= 1 ? @"h\:mm\:ss" : @"m\:ss");

    /// The bars only move while they can be seen: every frame of a clear window costs the processor.
    private void MoveBars()
    {
        var move = _music.IsPlaying && _page == Page.Closed && SystemParameters.ClientAreaAnimation;
        if (move == _barsMove) return;
        _barsMove = move;
        for (var i = 0; i < Bars.Children.Count; i++)
        {
            var scale = (ScaleTransform)((Rectangle)Bars.Children[i]).RenderTransform;
            var animation = move
                ? new DoubleAnimation(0.25, 1, TimeSpan.FromMilliseconds(380 + i * 90))
                {
                    AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever,
                    EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut },
                }
                : null;
            if (animation != null) Timeline.SetDesiredFrameRate(animation, 15);
            scale.BeginAnimation(ScaleTransform.ScaleYProperty, animation);
        }
    }

    /// The strongest color of a cover, for the light behind the page.
    private static Color Vivid(BitmapSource cover)
    {
        var small = new FormatConvertedBitmap(
            new TransformedBitmap(cover, new ScaleTransform(8.0 / cover.PixelWidth, 8.0 / cover.PixelHeight)),
            PixelFormats.Bgr32, null, 0);
        var stride = small.PixelWidth * 4;
        var pixels = new byte[stride * small.PixelHeight];
        small.CopyPixels(pixels, stride, 0);
        var best = Enumerable.Range(0, pixels.Length / 4).MaxBy(i =>
            Math.Max(pixels[i * 4], Math.Max(pixels[i * 4 + 1], pixels[i * 4 + 2]))
            - Math.Min(pixels[i * 4], Math.Min(pixels[i * 4 + 1], pixels[i * 4 + 2])));
        return Color.FromArgb(120, pixels[best * 4 + 2], pixels[best * 4 + 1], pixels[best * 4]);
    }

    // ---- Opening and closing

    private void After(int milliseconds, Action action)
    {
        _onHover = action;
        _hover.Interval = TimeSpan.FromMilliseconds(milliseconds);
        _hover.Stop();
        _hover.Start();
    }

    private void OnEnter(object sender, MouseEventArgs e)
    {
        if (!IsOpen) After(90, () => Show(Page.Home));
        else _hover.Stop();
    }

    private void OnLeave(object sender, MouseEventArgs e) =>
        After(_page == Page.Queue ? 700 : 300, () => { if (!HitArea.IsMouseOver) Show(Page.Closed); });

    private void OnCoversEnter(object sender, MouseEventArgs e) => After(120, () => Show(Page.Queue));
    private void OnCoversLeave(object sender, MouseEventArgs e) { if (_page == Page.Home && HitArea.IsMouseOver) _hover.Stop(); }

    private void OnListEnter(object sender, MouseEventArgs e) => _hover.Stop();
    private void OnListLeave(object sender, MouseEventArgs e)
    {
        if (_page == Page.Queue && HitArea.IsMouseOver) After(250, () =>
        {
            // Home is lower. Shrinking away from the pointer would close the notch, so the queue stays then
            if (!List.IsMouseOver && Mouse.GetPosition(HitArea).Y < HomeHeight) Show(Page.Home);
        });
    }

    private void Show(Page page)
    {
        if (page == _page) return;
        var wasOpen = IsOpen;
        _page = page;
        var (width, height) = page switch { Page.Home => (720, HomeHeight), Page.Queue => (720.0, 300.0), Page.NewSong => (360, 56), _ => (150.0, 30.0) };
        // Opening overshoots a little and settles; closing just slides shut
        IEasingFunction ease = page == Page.Closed
            ? new QuarticEase { EasingMode = EasingMode.EaseOut }
            : new BackEase { Amplitude = 0.22, EasingMode = EasingMode.EaseOut };
        Animate(Island, WidthProperty, width, 360, ease);
        Animate(Island, HeightProperty, height, 360, ease);
        Fade(Capsule, page == Page.Closed);
        Fade(NewSong, page == Page.NewSong);
        Fade(Open, IsOpen);
        Fade(Home, page != Page.Queue);
        Fade(Queue, page == Page.Queue);
        Animate(Aurora, OpacityProperty, IsOpen ? 1 : 0, 300);
        MoveBars();
        ShowPosition();

        if (IsOpen && !wasOpen) _ = Poll();
        if (page == Page.Queue)
        {
            var current = _songs.ToList().FindIndex(s => s.IsCurrent);
            List.ScrollToVerticalOffset(Math.Max(0, current * RowHeight - (List.ActualHeight - RowHeight) / 2));
        }
    }

    private static void Fade(UIElement element, bool isShown)
    {
        element.IsHitTestVisible = isShown;
        Animate(element, OpacityProperty, isShown ? 1 : 0, isShown ? 260 : 120);
    }

    private static void Animate(UIElement element, DependencyProperty property, double to, int milliseconds, IEasingFunction? ease = null)
    {
        if (!SystemParameters.ClientAreaAnimation) milliseconds = 0;
        element.BeginAnimation(property, new DoubleAnimation(to, TimeSpan.FromMilliseconds(milliseconds)) { EasingFunction = ease });
    }

    private void OnIslandSize(object sender, SizeChangedEventArgs e)
    {
        // A capsule while small, with corners that stop growing once it is a page
        var radius = Math.Min(28, e.NewSize.Height / 2);
        Back.RadiusX = Back.RadiusY = Aurora.RadiusX = Aurora.RadiusY = Edge.RadiusX = Edge.RadiusY = radius;
        Open.Clip = new RectangleGeometry(new Rect((Open.Width - e.NewSize.Width) / 2, 0, e.NewSize.Width, e.NewSize.Height), radius, radius);
    }

    // ---- The song

    private async void OnToggle(object sender, RoutedEventArgs e) => await Try(_music.Toggle);
    private async void OnNext(object sender, RoutedEventArgs e) => await Try(_music.Next);
    private async void OnPrevious(object sender, RoutedEventArgs e) => await Try(_music.Previous);
    private async void OnSeek(object sender, MouseButtonEventArgs e)
    {
        var part = e.GetPosition(Track).X / Track.ActualWidth;
        await Try(() => _music.Seek(_music.Duration * Math.Clamp(part, 0, 1)));
    }

    /// The player may close at any moment. Its song then disappears by itself, so there is nothing to tell.
    private static async Task Try(Func<Task> action)
    {
        try { await action(); }
        catch (Exception e) { Debug.WriteLine(e); }
    }

    // ---- The queue

    private async void OnConnect(object sender, RoutedEventArgs e)
    {
        Say("กำลังรอ YouTube Music", "กดอนุญาตในหน้าต่างที่ขึ้นมา", null);
        await Poll(isAsked: true);
    }

    /// Runs while the notch is open. Stops at the first failure: each new try may show an approval prompt.
    private async Task Poll(bool isAsked = false)
    {
        if (_isPolling) return;
        if (!QueueClient.IsPlayerRunning) { Side.Visibility = Visibility.Collapsed; return; }
        Side.Visibility = Visibility.Visible;
        if (!_queue.WasConnected && !isAsked)
        {
            Say("คิวเพลง YouTube Music", "ดูและเลือกเพลงจากตรงนี้", "เชื่อมต่อ");
            return;
        }
        _isPolling = true;
        try
        {
            do
            {
                await Refresh();
                await Task.Delay(2000);
            } while (IsOpen);
        }
        catch (Exception e) { Fail(e); }
        finally { _isPolling = false; }
    }

    private async Task Refresh()
    {
        var revision = _revision;
        var songs = await _queue.GetQueue();
        if (revision == _revision) ShowQueue(songs);
    }

    private void ShowQueue(List<Song> songs)
    {
        // Changes only the rows that differ, so the list stays where the user scrolled it
        for (var i = 0; i < songs.Count; i++)
            if (i == _songs.Count) _songs.Add(songs[i]);
            else if (_songs[i] != songs[i]) _songs[i] = songs[i];
        while (_songs.Count > songs.Count) _songs.RemoveAt(_songs.Count - 1);

        QueueSong.DataContext = songs.Find(s => s.IsCurrent);
        var current = Math.Max(0, songs.FindIndex(s => s.IsCurrent));
        var next = songs.Skip(Math.Max(0, Math.Min(current, songs.Count - 6))).Take(6).ToList();
        if (Covers.ItemsSource is not List<Song> shown || !shown.SequenceEqual(next)) Covers.ItemsSource = next;
        Message.Visibility = Visibility.Collapsed;
        Covers.Visibility = Visibility.Visible;
    }

    private async void OnPick(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not Song picked) return;
        _revision++;
        // Shown at once; the player's own answer follows
        ShowQueue([.. _songs.Select(s => s with { IsCurrent = s.Index == picked.Index, IsPlayed = s.Index < picked.Index })]);
        try
        {
            await _queue.Play(picked.Index);
            await Task.Delay(400); // The player needs a moment before it reports the new song
            await Refresh();
        }
        catch (Exception error) { Fail(error); }
    }

    private void Fail(Exception e)
    {
        Debug.WriteLine(e);
        if (_page == Page.Queue) Show(Page.Home);
        if (e is NotAllowedException) Say("ยังไม่ได้รับอนุญาต", "กดลองใหม่ แล้วเลือกอนุญาตในหน้าต่างของ YouTube Music", "ลองใหม่");
        else if (e is TaskCanceledException) Say("YouTube Music ไม่ตอบ", "กดอนุญาตในหน้าต่างที่ขึ้นมา แล้วกดลองใหม่", "ลองใหม่");
        else Say("เชื่อมต่อคิวไม่ได้", "เปิด Plugins → API Server ใน YouTube Music และตั้ง Port เป็น 26538", "ลองใหม่");
    }

    private void Say(string title, string hint, string? button)
    {
        (MessageTitle.Text, MessageHint.Text, ConnectButton.Content) = (title, hint, button);
        ConnectButton.Visibility = button == null ? Visibility.Collapsed : Visibility.Visible;
        Covers.Visibility = Visibility.Collapsed;
        Message.Visibility = Visibility.Visible;
    }
}
