using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.Net.Http;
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
    private enum Page { Closed, NewSong, Home, Queue, Apps, Sound }

    private const double RowHeight = 42, PageWidth = 840, HomeHeight = 204, QueueHeight = 300;
    private static readonly CultureInfo Thai = new("th-TH");

    private readonly NowPlaying _music;
    private readonly QueueClient _queue;
    private readonly nint _monitor;
    private readonly ObservableCollection<Song> _songs = [];
    private readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(500) };
    /// Changes the page a moment after the pointer moved, so passing by does nothing.
    private readonly DispatcherTimer _hover = new();
    private Action? _onHover;
    private readonly DispatcherTimer _newSong = new();
    /// The last song that played, to notice the next one.
    private string? _lastTitle;
    private Page _page = Page.Closed;
    private nint _handle, _front;
    private bool _isPolling;
    /// Bumped by every pick, so an answer asked for before it is not shown after it.
    private int _revision;
    private BitmapSource? _cover;
    private string? _coverTitle;
    private Song? _queueSong;
    /// The colors of the bars, whatever the cover: a cover's own could turn the page a cold blue.
    private static readonly Color[] Warm = [Color.FromRgb(0xFF, 0x4F, 0x9A), Color.FromRgb(0xFF, 0x8A, 0x3D), Color.FromRgb(0xFF, 0x6B, 0x7A)];
    /// Slow enough for few frames. Stops when nothing plays or the notch is closed, and goes on from there.
    private readonly DispatcherTimer _drift = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(40) };
    private double _driftTime;
    private bool _isDragging;
    /// Whether the room the list had below the song still counts as the notch.
    private bool _holdsBelow;
    /// Whether no window fills the monitor, so that the closed notch may be larger and tell more.
    private bool _hasRoom;
    private bool _hadSong;
    private bool _celebrates;

    private bool IsOpen => _page is Page.Home or Page.Queue or Page.Apps or Page.Sound;

    public NotchWindow(nint monitor, NowPlaying music, QueueClient queue, Subtitles subtitles)
    {
        InitializeComponent();
        (_monitor, _music, _queue, _subtitles) = (monitor, music, queue, subtitles);
        _music.Changed += ShowMusic;
        Rows.ItemsSource = _songs;
        SoundRows.ItemsSource = _sounds;
        foreach (var (blob, color) in Blobs.Zip(Warm))
        {
            Color Faded(byte alpha) => Color.FromArgb(alpha, color.R, color.G, color.B);
            blob.Fill = new RadialGradientBrush { GradientStops = { new(Faded(82), 0), new(Faded(26), 0.5), new(Faded(0), 1) } };
        }
        KnobGlow.Color = Warm[0];
        Drift();
        SetUpPages();
        SetUpApps();
        SetUpVolume();
        SetUpSubtitles();
        _drift.Tick += (_, _) => { _driftTime += _drift.Interval.TotalSeconds; Drift(); };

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
            Assemble();
        };
    }

    /// The pixels of a crescent become the closed notch, but never over a game or a film.
    private void Assemble()
    {
        if (!AssemblingNotch.IsTime || Native.IsFullScreen(_monitor)) return;
        HitArea.Visibility = Visibility.Hidden;
        Assembly.Run(() => new Size(SizeNow.Width, SizeNow.Height), () =>
        {
            HitArea.Visibility = Visibility.Visible;
            // Pulled down as the last pixels hit it
            IslandSize.ScaleY = 1.22;
            LeanOut(1);
            if (_page == Page.Closed) Motion.Arrive(_hasRoom ? Roomy : Capsule, 7, y: 0, scale: 1);
        });
    }

    protected override void OnClosed(EventArgs e)
    {
        _music.Changed -= ShowMusic;
        _subtitles.Changed -= ShowSubtitles;
        AppList.Changed -= ShowApps;
        RecentApps.Changed -= ShowRecentApps;
        foreach (var timer in new[] { _tick, _hover, _newSong, _drift, _railHover, _searchPause, _folderHover, _volumeHover, _nextLine }) timer.Stop();
        _page = Page.Closed; // Ends the polling
        base.OnClosed(e);
    }

    public void Place() => Native.PlaceAtTop(_handle, _monitor, 1520, Height);

    private void OnQuit(object sender, RoutedEventArgs e) => Application.Current.Shutdown();

    // ---- What is shown

    private void Tick()
    {
        var now = DateTime.Now;
        ClosedTime.Text = OpenTime.Text = RoomyTime.Text = RoomyClock.Text = now.ToString("HH:mm");
        LongDay.Text = RoomyDate.Text = now.ToString("dddd d MMMM", Thai);
        if (_page == Page.Home || (_page == Page.Closed && _hasRoom)) ShowPosition();
        if (_page == Page.Apps) _ = LookAtApps();
        if (_page == Page.Sound) _ = ReadSounds();
        if (_page is Page.Closed or Page.NewSong) LookForRoom();
        Celebrate(PetScene.IsPartyTime(now));
        // Over a game the notch is only looked at, unless Ctrl is held to reach it
        Native.LetPointerThrough(_handle, !IsOpen && Native.IsFullScreen(_monitor) && !Native.IsControlDown);

        // A game that comes to the front may also want to be on top of everything
        var front = Native.FrontWindow;
        _ = RecentApps.Notice(front);
        if (front == _front || _hasMenu) return;
        _front = front;
        Native.PutOnTop(_handle);
    }

    /// The cat and the dog are only seen in the open notch, so it opens by itself for the New Year,
    /// but never over a game or a film.
    private void Celebrate(bool isTime)
    {
        if (isTime == _celebrates) return;
        if (!isTime) { _celebrates = false; if (_page == Page.Home) CloseUnlessUsed(); return; }
        if (_page != Page.Closed || !_hasRoom || Motion.IsOff) return;
        _celebrates = true;
        Show(Page.Home);
    }

    private void ShowMusic()
    {
        var hasSong = _music.HasSong;
        if (SongMoon.IsFilling && _music.IsPlaying) SongMoon.Fill(() => { BigCover.Opacity = 1; BigCover.TurnUp(); });
        SongTitle.Text = hasSong ? _music.Title : SongMoon.IsFilling ? "กำลังเปิด YouTube Music" : "ยังไม่มีเพลง";
        (NewTitle.Text, NewArtist.Text) = (RoomyTitle.Text, RoomyArtist.Text) = (_music.Title, _music.Artist);
        RoomyArtist.Visibility = NewArtist.Visibility = _music.Artist == "" ? Visibility.Collapsed : Visibility.Visible;
        SongArtist.Text = hasSong ? _music.Artist : SongMoon.IsFilling ? "รอสักครู่" : "กดเล่นเพื่อเปิด YouTube Music";
        var glyph = _music.IsPlaying ? "\uF8AE" : "\uF5B0";
        if (PlayButton.Content as string != glyph)
        {
            PlayButton.Content = glyph;
            if (IsOpen) Motion.Arrive(PlayButton, y: 0, scale: 0.4);
        }

        // Another player took over, or YouTube Music came back
        if (_page == Page.Home && _music.IsFromYouTubeMusic != (VolumeArea.Visibility == Visibility.Visible)) _ = ReadVolume();

        // Pausing reads the same cover again, which must not turn it over
        var isOther = _music.Title != _coverTitle;
        if (isOther || !ReferenceEquals(_cover, _music.Cover))
        {
            var turns = isOther && _coverTitle != null;
            (_cover, _coverTitle) = (_music.Cover, _music.Title);
            foreach (var view in new[] { SmallCover, RoomyCover, NewCover, BigCover }) view.Show(_cover, turns);
            // The closed notch makes room for a wide cover, and the names keep theirs
            (RoomySong.Width, NewSong.Width) = (372 + RoomyCover.Extra, 360 + NewCover.Extra);
            if (!IsOpen) Resize(Motion.Close);
        }

        ClosedSong.Visibility = RoomySong.Visibility = hasSong ? Visibility.Visible : Visibility.Collapsed;
        ClosedTime.Visibility = RoomyDay.Visibility = hasSong ? Visibility.Collapsed : Visibility.Visible;
        if (hasSong != _hadSong && _page == Page.Closed) { Resize(Motion.Close); ShowClosed(); }
        _hadSong = hasSong;
        MoveLights();
        ShowPosition();
        NoticeNewSong();
        UpdateHomeArtist();
    }

    private void NoticeNewSong()
    {
        if (!_music.HasSong || !_music.IsPlaying || _music.Title == _lastTitle) return;
        var isFirst = _lastTitle == null; // Already playing when the notch started
        _lastTitle = _music.Title;
        if (isFirst || IsOpen) return;
        Show(Page.NewSong);
        _newSong.Restart(4000);
    }

    private void ShowPosition()
    {
        if (_isDragging) return;
        var total = _music.Duration.TotalSeconds;
        if (_page == Page.Home)
        {
            // Glides to where the song will be at the next look, so the bar never ticks. Unseen, it would still draw every frame
            var next = _music.Position + (_music.IsPlaying ? _tick.Interval : TimeSpan.Zero);
            MoveKnob(total > 0 ? Math.Min(1, next.TotalSeconds / total) : 0, _tick.Interval);
        }
        // In steps too small to see. Gliding would draw every frame, all day long
        RoomyTrack.Visibility = total > 0 ? Visibility.Visible : Visibility.Collapsed;
        RoomyPlayed.Width = total > 0 ? RoomyTrack.ActualWidth * Math.Clamp(_music.Position.TotalSeconds / total, 0, 1) : 0;
        Elapsed.Text = total > 0 ? Clock(_music.Position) : "";
        Total.Text = total > 0 ? Clock(_music.Duration) : "";
    }

    private void MoveKnob(double part, TimeSpan time)
    {
        var x = Track.ActualWidth * part;
        Motion.Run(Played, WidthProperty, x, time, null);
        Motion.Run(Knob, Canvas.LeftProperty, x, time, null);
    }

    private static string Clock(TimeSpan t) => t.ToString(t.TotalHours >= 1 ? @"h\:mm\:ss" : @"m\:ss");

    private IEnumerable<Rectangle> Blobs => Aurora.Children.OfType<Rectangle>().Take(3);

    private void MoveLights()
    {
        var plays = _music.IsPlaying && !Motion.IsOff;
        CapsuleBars.Moves = plays && _page == Page.Closed && !_hasRoom;
        RoomyBars.Moves = plays && _page == Page.Closed && _hasRoom;
        NewBars.Moves = plays && _page == Page.NewSong;
        RowBars.Moves = plays && _page == Page.Queue;
        _drift.IsEnabled = plays && IsOpen;
        Pets.Moves = _page == Page.Home;
        FollowSubtitles();
    }

    /// The same paths as the Mac's aurora, each light with its own pace.
    private void Drift()
    {
        var index = 0;
        foreach (var blob in Blobs)
        {
            var angle = _driftTime / (20 - index * 3) * 2 * Math.PI;
            var phase = index++ * 2.1;
            var brush = (RadialGradientBrush)blob.Fill;
            brush.Center = brush.GradientOrigin = new Point(0.5 + 0.42 * Math.Sin(angle + phase), 0.95 + 0.22 * Math.Cos(angle * 2 + phase));
            brush.RadiusX = 0.34 + 0.05 * Math.Sin(angle + phase);
            brush.RadiusY = brush.RadiusX * 2.6;
        }
    }

    private void RunLight()
    {
        if (Motion.IsOff) return;
        static LinearGradientBrush Beam(Color color) => new()
        {
            StartPoint = new Point(-0.6, 0), EndPoint = new Point(0, 0),
            GradientStops = { new(Color.FromArgb(0, color.R, color.G, color.B), 0), new(color, 0.5), new(Color.FromArgb(0, color.R, color.G, color.B), 1) },
        };
        Light.Visibility = Visibility.Visible;
        foreach (var (line, color) in new[] { (LightGlow, Warm[0]), (LightCore, Colors.White) })
        {
            var beam = Beam(color);
            line.Stroke = beam;
            PointAnimation Move(double to) => new(new Point(to, 0), TimeSpan.FromSeconds(1.1))
            {
                BeginTime = TimeSpan.FromSeconds(0.12), EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut },
            };
            var end = Move(1.65);
            end.Completed += (_, _) => { if (ReferenceEquals(LightCore.Stroke, beam)) Light.Visibility = Visibility.Collapsed; };
            beam.BeginAnimation(LinearGradientBrush.StartPointProperty, Move(1.05));
            beam.BeginAnimation(LinearGradientBrush.EndPointProperty, end);
        }
    }

    // ---- Opening and closing

    private void After(int milliseconds, Action action)
    {
        _onHover = action;
        _hover.Restart(milliseconds);
    }

    private void OnEnter(object sender, MouseEventArgs e)
    {
        if (IsOpen) { _hover.Stop(); return; }
        // Leans out to meet the pointer before it opens
        LeanOut(1.07);
        After(90, () => Show(Page.Home));
    }

    private void OnLeave(object sender, MouseEventArgs e)
    {
        LeanOut(1);
        HoldBelow(false);
        After(_page == Page.Home ? 300 : 700, CloseUnlessUsed);
    }

    private void CloseUnlessUsed()
    {
        if (!HitArea.IsMouseOver && !_isTyping && !_hasMenu) Show(Page.Closed);
    }

    private void LeanOut(double size) => Motion.Size(IslandSize, size, Motion.Pop);

    private void OnCoversEnter(object sender, MouseEventArgs e) => After(120, () => Show(Page.Queue));
    private void OnCoversLeave(object sender, MouseEventArgs e) { if (_page == Page.Home && HitArea.IsMouseOver) _hover.Stop(); }

    private void OnListEnter(object sender, MouseEventArgs e) => _hover.Stop();
    private void OnListLeave(object sender, MouseEventArgs e) => LeaveList();

    /// Back to the song once the pointer is no longer on the list.
    private void LeaveList()
    {
        if (_page == Page.Queue && HitArea.IsMouseOver && !PageArea.IsMouseOver) After(250, () =>
        {
            if (_page != Page.Queue || PageArea.IsMouseOver || _isTyping || _hasMenu) return;
            // Home ends higher up. Shrinking away from the pointer would close the notch, so what was below still counts until it moves on
            var isBelow = Mouse.GetPosition(HitArea).Y >= HomeHeight;
            Show(Page.Home);
            HoldBelow(isBelow);
        });
    }

    private void HoldBelow(bool holds)
    {
        if (holds == _holdsBelow) return;
        _holdsBelow = holds;
        Reshape();
    }

    private void OnMove(object sender, MouseEventArgs e)
    {
        if (_holdsBelow && e.GetPosition(HitArea).Y < HomeHeight) HoldBelow(false);
    }

    private (double Width, double Height) SizeNow => _page switch
    {
        Page.Home => (PageWidth, HomeHeight), Page.Queue => (PageWidth, QueueHeight), Page.Apps => (AppsWidth, AppsHeight), Page.Sound => (PageWidth, SoundHeight),
        Page.NewSong => _hasRoom ? (404 + NewCover.Extra, 64) : (360 + NewCover.Extra, 56),
        _ => !_hasRoom ? (_music.HasSong ? 64 + SmallCover.Extra : 64, 30) : _music.HasSong ? (372 + RoomyCover.Extra, 52) : (250, 38),
    };

    private void Resize(Spring spring)
    {
        var (width, height) = SizeNow;
        Motion.To(Island, WidthProperty, width, spring);
        Motion.To(Island, HeightProperty, height, spring);
    }

    /// Larger while no window fills the screen, and out of the way of one that does.
    private void LookForRoom()
    {
        var hasRoom = !Native.IsFilled(_monitor);
        if (hasRoom == _hasRoom) return;
        _hasRoom = hasRoom;
        if (_page != Page.Closed) return;
        Resize(hasRoom ? Motion.Open : Motion.Close);
        ShowClosed();
        MoveLights();
        ShowPosition();
    }

    private void ShowClosed()
    {
        Fade(Capsule, _page == Page.Closed && !_hasRoom);
        Fade(Roomy, _page == Page.Closed && _hasRoom);
        Motion.Fade(Aurora, IsOpen ? 1 : _page == Page.Closed && _hasRoom && _music.HasSong ? 0.7 : 0, IsOpen ? 700 : 200);
    }

    private void Show(Page page, Tab? startTab = null)
    {
        if (page == _page) return;
        HoldBelow(false);
        if (page == Page.Closed) _hasRoom = !Native.IsFilled(_monitor);
        var (wasOpen, wasApps) = (IsOpen, _page == Page.Apps);
        _page = page;
        var spring = page == Page.Closed ? Motion.Close : Motion.Open;
        LeanOut(1);
        Resize(spring);
        Motion.To(this, AttachedProperty, IsOpen ? 1 : 0, spring);
        ShowClosed();
        Fade(NewSong, page == Page.NewSong);
        Fade(Open, IsOpen);
        // Between the two open pages, one drifts out as the other drifts in
        if (IsOpen)
        {
            Swap(Home, page == Page.Home, wasOpen, -40);
            Swap(Queue, page == Page.Queue, wasOpen, 40);
            Swap(Sound, page == Page.Sound, wasOpen, 40);
            if (page == Page.Apps) EnterApps(wasOpen);
            else if (wasApps || Apps.IsHitTestVisible) LeaveApps(wasOpen);
            Motion.To(TopMark, TranslateTransform.XProperty, page switch { Page.Apps => 42, Page.Sound => 84, _ => 0 }, Motion.Glide);
        }
        // Each visit starts at the queue. This also gives the keyboard back
        if (startTab == null) ShowTab(Tab.Queue, drifts: false);
        if (page == Page.Home) _ = ReadVolume();
        if (page == Page.Sound) EnterSound();
        MoveLights();
        ShowPosition();

        if (page == Page.NewSong) ArriveAll(NewCover, NewTitle, NewArtist, NewBars);
        if (IsOpen && !wasOpen)
        {
            RunLight();
            ArriveAll(BigCoverPlace, TopTabs, LongDay, SongTitle, SongArtist, Track, Controls, OpenTime);
            if (Message.IsVisible) Motion.Arrive(Message, 5);
            ArriveItems(RecentAppIcons, 1);
            ArriveItems(Covers, 4);
            _ = Poll();
        }
        if (page != Page.Queue) return;
        if (startTab == null)
        {
            var current = ScrollToCurrent();
            for (var i = Math.Max(0, current - 5); i < Math.Min(_songs.Count, current + 6); i++)
                if (Rows.ItemContainerGenerator.ContainerFromIndex(i) is UIElement row) Motion.Arrive(row, Math.Abs(i - current));
        }
        ArriveAll(Rail);
    }

    /// Of the song in the queue that plays, or -1.
    private int CurrentRow => _songs.ToList().FindIndex(s => s.IsCurrent);

    private int ScrollToCurrent()
    {
        var current = Math.Max(0, CurrentRow);
        List.JumpTo(current * RowHeight - (List.ActualHeight - RowHeight) / 2);
        List.UpdateLayout();
        return current;
    }

    private static void Fade(UIElement element, bool isShown)
    {
        element.IsHitTestVisible = isShown;
        Motion.Fade(element, isShown ? 1 : 0, isShown ? 260 : 120);
    }

    private static void Swap(UIElement element, bool isShown, bool drifts, double x, double y = 0)
    {
        if (element.IsHitTestVisible == isShown) return;
        if (!drifts || Motion.IsOff)
        {
            element.RenderTransform = null;
            element.IsHitTestVisible = isShown;
            Motion.Fade(element, isShown ? 1 : 0, 0);
            return;
        }
        element.IsHitTestVisible = isShown;
        if (isShown) Motion.Arrive(element, x: x, y: y, scale: 0.97);
        else Motion.Leave(element, x, y);
    }

    private static void ArriveAll(params UIElement[] elements)
    {
        for (var i = 0; i < elements.Length; i++) Motion.Arrive(elements[i], i);
    }

    private static void ArriveItems(ItemsControl list, int order = 0)
    {
        list.UpdateLayout();
        for (var i = 0; i < Math.Min(list.Items.Count, 12); i++)
            if (list.ItemContainerGenerator.ContainerFromIndex(i) is UIElement item) Motion.Arrive(item, order + i);
    }

    /// How far the island has gone from a capsule that floats, 0, to a notch that hangs from the screen's edge, 1.
    private static readonly DependencyProperty AttachedProperty = DependencyProperty.Register(
        "Attached", typeof(double), typeof(NotchWindow), new PropertyMetadata(0.0, (window, _) => ((NotchWindow)window).Reshape()));

    private void OnIslandSize(object sender, SizeChangedEventArgs e) => Reshape();

    private void Reshape()
    {
        var (width, height, part) = (Island.ActualWidth, Island.ActualHeight, Math.Clamp((double)GetValue(AttachedProperty), 0, 1));
        if (width <= 0 || height <= 0) return;
        HitArea.Padding = new Thickness(0, 6 * (1 - part), 0, _holdsBelow ? Math.Max(0, QueueHeight - height) : 0);
        // Reaches the screen's edge above the capsule. The open notch is only where it can be seen
        HitArea.Background = part > 0.5 && !_holdsBelow ? null : Barely;
        var drop = DropNow(width, height);
        var shape = NotchShape.Draw(width, height, part, drop);
        foreach (var path in new[] { Back, Edge, LightGlow, LightCore }) path.Data = shape;
        Aurora.Clip = shape;
        Open.Clip = NotchShape.Draw(width, height, part, drop, (Open.Width - width) / 2);
    }

    private static readonly Brush Barely = new SolidColorBrush(Color.FromArgb(1, 0, 0, 0));

    // ---- The song

    private async void OnToggle(object sender, RoutedEventArgs e) => await Try(_music.HasSong ? _music.Toggle : StartPlayer);

    /// Opens YouTube Music if it is closed, and plays the song it stopped at. Its window stays as its own settings say.
    private async Task StartPlayer()
    {
        if (SongMoon.IsWaiting) return;
        if (!QueueClient.IsPlayerRunning)
        {
            var player = AppList.Items.SelectMany(a => a.Items ?? [a]).FirstOrDefault(a => a.Name == "YouTube Music");
            if (player == null) return;
            using var _ = Process.Start(new ProcessStartInfo(player.Path) { UseShellExecute = true });
        }
        BigCover.Opacity = 0;
        SongMoon.Rise();
        ShowMusic();
        try
        {
            // The player answers before its page can play, so ask until the song does
            for (var i = 0; i < 30 && SongMoon.IsFilling; i++)
            {
                try { await _queue.Resume(); }
                catch (HttpRequestException e) { Debug.WriteLine(e); }
                await Task.Delay(1000);
            }
        }
        finally
        {
            if (SongMoon.IsFilling)
            {
                SongMoon.Stop();
                BigCover.Opacity = 1;
                ShowMusic();
            }
        }
    }
    private async void OnNext(object sender, RoutedEventArgs e) => await Try(_music.Next);
    private async void OnPrevious(object sender, RoutedEventArgs e) => await Try(_music.Previous);

    private void OnTrackEnter(object sender, MouseEventArgs e) => ShowKnob(true);
    private void OnTrackLeave(object sender, MouseEventArgs e) { if (!_isDragging) ShowKnob(false); }

    private void ShowKnob(bool isShown)
    {
        Motion.Fade(Knob, isShown ? 1 : 0, 160);
        Motion.Size(KnobSize, isShown ? 1 : 0.4, Motion.Pop);
        Motion.To(TrackSize, ScaleTransform.ScaleYProperty, isShown ? 1.6 : 1, Motion.Pop);
    }

    private void OnTrackDown(object sender, MouseButtonEventArgs e)
    {
        if (_music.Duration <= TimeSpan.Zero) return;
        _isDragging = Track.CaptureMouse();
        OnTrackMove(sender, e);
    }

    private void OnTrackMove(object sender, MouseEventArgs e)
    {
        if (!_isDragging) return;
        var part = PartOfTrack(e);
        MoveKnob(part, TimeSpan.FromMilliseconds(60));
        Elapsed.Text = Clock(_music.Duration * part);
    }

    private async void OnTrackUp(object sender, MouseButtonEventArgs e)
    {
        if (!_isDragging) return;
        _isDragging = false;
        var part = PartOfTrack(e);
        Track.ReleaseMouseCapture();
        if (!Track.IsMouseOver) ShowKnob(false);
        await Try(() => _music.Seek(_music.Duration * part));
    }

    private double PartOfTrack(MouseEventArgs e) => Math.Clamp(e.GetPosition(Track).X / Track.ActualWidth, 0, 1);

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
        if (!QueueClient.IsPlayerRunning) { Side.Visibility = Visibility.Collapsed; UpdateHomeArtist(); return; }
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

        ShowQueueSong(songs);
        var current = Math.Max(0, songs.FindIndex(s => s.IsCurrent));
        var next = songs.Skip(Math.Max(0, Math.Min(current, songs.Count - 6))).Take(6).ToList();
        if (Covers.ItemsSource is not List<Song> shown || !shown.SequenceEqual(next))
        {
            Covers.ItemsSource = next;
            if (_page == Page.Home) ArriveItems(Covers);
        }
        Message.Visibility = Visibility.Collapsed;
        Covers.Visibility = Visibility.Visible;
        UpdateHomeArtist();
    }

    private void ShowQueueSong(List<Song> songs)
    {
        var row = songs.FindIndex(s => s.IsCurrent);
        var wasShown = Highlight.Visibility == Visibility.Visible;
        Highlight.Visibility = row < 0 ? Visibility.Hidden : Visibility.Visible;
        if (row < 0) return;
        Motion.Run(HighlightRow, TranslateTransform.YProperty, row * RowHeight, wasShown ? Motion.Glide.Duration : TimeSpan.Zero, Motion.Glide);

        var song = songs[row];
        if (_queueSong is { } last && last.Title == song.Title && last.Cover == song.Cover) return;
        QueueTitle.Text = song.Title;
        var turns = _queueSong != null;
        _queueSong = song;
        _ = ShowCover();

        async Task ShowCover()
        {
            var cover = await CoverArt.Load(song.Cover, (int)QueueCover.Side * 2);
            if (ReferenceEquals(song, _queueSong)) QueueCover.Show(cover, turns);
        }
    }

    private void OnScrolled(object sender, ScrollChangedEventArgs e) => HighlightScroll.Y = -e.VerticalOffset;

    private async void OnPick(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not Song picked) return;
        if (_tab == Tab.Queue) await PlayFromQueue(picked); else PickSong(picked);
    }

    private async Task PlayFromQueue(Song picked)
    {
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

    private void OnSongMenu(object sender, MouseButtonEventArgs e)
    {
        if (_tab != Tab.Queue || (sender as FrameworkElement)?.DataContext is not Song { IsCurrent: false } song) return;
        e.Handled = true; // Not the notch's own menu
        var item = new MenuItem { Header = "ลบออกจากคิว" };
        item.Click += async (_, _) => await RemoveFromQueue(song);
        var menu = new ContextMenu { PlacementTarget = this, Items = { item } };
        menu.Opened += OnMenuOpened;
        menu.Closed += OnMenuClosed;
        menu.IsOpen = true;
    }

    private async Task RemoveFromQueue(Song song)
    {
        _revision++;
        try
        {
            // The queue may have changed under the open menu, and the player removes by place alone
            var now = (await _queue.GetQueue()).Find(s => s.Index == song.Index);
            if (now is { IsCurrent: false } && now.VideoId == song.VideoId)
            {
                await _queue.Remove(song.Index);
                await Task.Delay(200); // The player needs a moment before it reports the shorter queue
            }
            _revision++;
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
        UpdateHomeArtist();
    }
}
