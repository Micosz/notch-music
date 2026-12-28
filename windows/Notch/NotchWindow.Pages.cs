using System.Diagnostics;
using System.Net;
using System.Net.Http;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace NotchMusic;

/// The pages beside the queue: listen again, search and artists.
public partial class NotchWindow
{
    private enum Tab { Queue, Again, Search, Artist }

    private const double RailStep = 56;
    private const string RecentsFile = "recent-searches.json";
    /// Kept between visits and shared by both monitors.
    private static List<string>? _recents;
    private static List<Pick> _lastPicks = [];

    private Tab _tab = Tab.Queue;
    /// The page an artist, album or playlist was opened from.
    private Tab _railTab = Tab.Queue;
    /// The album or playlist that is open, also while an artist opened from it is shown.
    private Pick? _list;
    private bool _showsList;
    private bool _fromHome;
    private readonly DispatcherTimer _railHover = new();
    private Tab _railTarget;
    private readonly DispatcherTimer _searchPause = new();
    /// Bumped by every page and search, so a late answer is not shown on another page.
    private int _visit;
    /// Typed and not yet used: the notch then stays open without the pointer.
    private bool _isTyping;

    private void SetUpPages()
    {
        List.MaskTarget = QueuePage;
        _railHover.Tick += (_, _) => { _railHover.Stop(); ShowTab(_railTarget); };
        _searchPause.Tick += (_, _) => { _searchPause.Stop(); _ = Search(); };
        Deactivated += (_, _) =>
        {
            _isTyping = false;
            if (IsOpen) CloseUnlessUsed();
        };
    }

    private void OnRailEnter(object sender, MouseEventArgs e)
    {
        // A short wait, so crossing the icons does not switch pages or take the keyboard
        _railTarget = TagOf<Tab>(sender);
        _railHover.Restart(200);
    }

    private void OnRailLeave(object sender, MouseEventArgs e) => _railHover.Stop();
    private void OnRailClick(object sender, RoutedEventArgs e) { _railHover.Stop(); ShowTab(TagOf<Tab>(sender)); }
    private void OnBack(object sender, RoutedEventArgs e)
    {
        if (_list != null && !_showsList) _ = OpenList(_list);
        else if (_fromHome) Show(Page.Home);
        else ShowTab(_railTab);
    }

    private void ShowTab(Tab tab, bool drifts = true)
    {
        if (tab == _tab && drifts) return;
        var from = tab > _tab ? 40 : -40;
        _tab = tab;
        if (tab != Tab.Artist) (_railTab, _list, _fromHome) = (tab, null, false);
        _visit++;
        Swap(QueuePage, tab == Tab.Queue, drifts, 0, tab == Tab.Queue ? from : -from);
        Swap(AgainPage, tab == Tab.Again, drifts, 0, tab == Tab.Again ? from : -from);
        Swap(SearchPage, tab == Tab.Search, drifts, 0, tab == Tab.Search ? from : -from);
        Swap(ArtistPage, tab == Tab.Artist, drifts, 0, tab == Tab.Artist ? from : -from);
        Motion.To(RailMark, TranslateTransform.YProperty, (int)_railTab * RailStep, Motion.Glide);
        Note(null);

        if (tab == Tab.Search) StartTyping(); else StopTyping();
        if (tab == Tab.Again) _ = LoadAgain();
    }

    /// Shown in the middle of a page: dancing bars while it loads, or why there is nothing.
    private void Note(string? text, bool isLoading = false)
    {
        PageNote.Text = text ?? "";
        PageBars.Visibility = isLoading ? Visibility.Visible : Visibility.Collapsed;
        PageBars.Moves = isLoading && !Motion.IsOff;
        if (text != null) Motion.Arrive(PageNote);
    }

    private async Task<T?> Load<T>(Func<Task<T>> request) where T : class
    {
        var visit = ++_visit;
        try
        {
            var answer = await request();
            if (visit != _visit) return null;
            Note(null);
            return answer;
        }
        catch (Exception e)
        {
            Debug.WriteLine(e);
            if (visit == _visit)
                Note(e is HttpRequestException { StatusCode: HttpStatusCode.NotFound }
                    ? "หน้านี้ต้องใช้ YouTube Music ตัวที่อยู่ในโปรเจกต์นี้" : "โหลดไม่สำเร็จ");
            return null;
        }
    }

    // ---- Listen again

    private async Task LoadAgain()
    {
        Shelf.ItemsSource = _lastPicks;
        ArriveItems(Shelf);
        if (_lastPicks.Count == 0) Note(null, isLoading: true);
        var picks = await Load(_queue.ListenAgain);
        if (picks == null) { if (_lastPicks.Count > 0) Note(null); return; }
        if (picks.Count == 0) { Note("ยังไม่มีเพลงให้ฟังอีกครั้ง"); return; }
        if (picks.SequenceEqual(_lastPicks)) return;
        Shelf.ItemsSource = _lastPicks = picks;
        ArriveItems(Shelf);
    }

    private void OnShelfPick(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not Pick pick) return;
        if (pick.ArtistId != null) _ = OpenArtist(new Artist(pick.ArtistId, pick.Title, pick.Cover));
        else if (pick.ListId != null) _ = OpenList(pick);
        else _ = PlayNew(() => _queue.Watch(pick.VideoId, pick.PlaylistId, pick.Params));
    }

    // ---- Artist, album or playlist

    private Task OpenArtist(Artist artist, bool drifts = true)
    {
        _showsList = false;
        return OpenSongs(artist.Name, () => _queue.PopularSongs(artist.Id), "ไม่มีเพลงยอดนิยม", drifts);
    }

    private Task OpenList(Pick list)
    {
        _list = list;
        _showsList = true;
        return OpenSongs(list.Title, () => _queue.ListSongs(list), "ไม่มีรายชื่อเพลงให้ดู");
    }

    private async Task OpenSongs(string name, Func<Task<List<Song>>> request, string ifNone, bool drifts = true)
    {
        ArtistName.Text = name;
        PopularLabel.Visibility = _showsList ? Visibility.Collapsed : Visibility.Visible;
        PlayAll.Visibility = _showsList ? Visibility.Visible : Visibility.Collapsed;
        ArtistSongs.ItemsSource = null;
        ArtistList.JumpTo(0);
        ShowTab(Tab.Artist, drifts);
        Note(null, isLoading: true);
        var songs = await Load(request);
        if (songs == null) return;
        ArtistSongs.ItemsSource = songs;
        ArriveItems(ArtistSongs);
        if (songs.Count == 0) Note(ifNone);
    }

    private void OnPlayAll(object sender, RoutedEventArgs e)
    {
        if (_list is { } list) _ = PlayNew(() => _queue.Watch(list.VideoId, list.PlaylistId, list.Params));
    }

    private void OnArtist(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not Song { ArtistId: { } id } song) return;
        e.Handled = true; // Not a click on the song
        _ = OpenArtist(new Artist(id, song.Artist, null));
    }

    private void OnTopArtist(object sender, MouseButtonEventArgs e)
    {
        if (TopArtist.DataContext is not Artist artist) return;
        Remember();
        _ = OpenArtist(artist);
    }

    private Artist? HomeArtist() =>
        _music.HasSong && _music.IsFromYouTubeMusic && Side.Visibility == Visibility.Visible && Message.Visibility != Visibility.Visible
            ? Song.ArtistOf(_songs, _music.Title, _music.Artist)
            : null;

    private void UpdateHomeArtist()
    {
        var canOpen = HomeArtist() != null;
        SongArtist.Cursor = canOpen ? Cursors.Hand : null;
        SongArtist.Tag = canOpen ? "Link" : null;
    }

    private void OnHomeArtist(object sender, MouseButtonEventArgs e)
    {
        if (HomeArtist() is not { } artist) return;
        _hover.Stop();
        Show(Page.Queue, startTab: Tab.Artist);
        _fromHome = true;
        _ = OpenArtist(artist, drifts: false);
    }

    // ---- Search

    private void StartTyping()
    {
        ShowRecents();
        Native.TakeKeyboard(_handle);
        SearchBox.Focus();
        SearchBox.SelectAll();
        if (SearchBox.Text.Trim() != "" && Results.ItemsSource == null) _ = Search();
    }

    private void StopTyping()
    {
        _isTyping = false;
        _searchPause.Stop();
        Native.GiveKeyboardBack(_handle);
    }

    private void OnSearchText(object sender, TextChangedEventArgs e)
    {
        _isTyping = SearchBox.Text != "";
        SearchHint.Visibility = ClearSearch.Visibility = Visibility.Collapsed;
        (_isTyping ? (UIElement)ClearSearch : SearchHint).Visibility = Visibility.Visible;
        _visit++; // The answer to what was typed before is no longer wanted
        _searchPause.Stop();
        ShowRecents();
        if (SearchBox.Text.Trim() == "") { ShowResults(null, null); Note(null); }
        else _searchPause.Restart(350); // Waits for a pause in typing
    }

    private void OnSearchKey(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter) Remember();
        if (e.Key == Key.Escape) Show(Page.Closed);
    }

    private void OnClearSearch(object sender, RoutedEventArgs e) { SearchBox.Text = ""; SearchBox.Focus(); }

    private async Task Search()
    {
        var query = SearchBox.Text.Trim();
        if (Results.ItemsSource == null) Note(null, isLoading: true);
        var found = await Load(async () => Tuple.Create(await _queue.Search(query)));
        if (found == null) { ShowResults(null, null); return; }
        var (artist, songs) = found.Item1;
        ShowResults(artist, songs);
        if (artist == null && songs.Count == 0) Note($"ไม่เจอ “{query}”");
    }

    private void ShowResults(Artist? artist, List<Song>? songs)
    {
        TopArtist.DataContext = artist;
        TopArtist.Visibility = artist == null ? Visibility.Collapsed : Visibility.Visible;
        Results.ItemsSource = songs;
        ResultList.JumpTo(0);
        if (artist != null) Motion.Arrive(TopArtist);
        if (songs != null) ArriveItems(Results, 1);
    }

    private void ShowRecents()
    {
        _recents ??= Saved.Read(RecentsFile);
        Recents.ItemsSource = _recents;
        RecentPanel.Visibility = SearchBox.Text.Trim() == "" && _recents.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnRecent(object sender, MouseButtonEventArgs e)
    {
        if ((sender as FrameworkElement)?.DataContext is not string query) return;
        SearchBox.Text = query;
        SearchBox.CaretIndex = query.Length;
    }

    private void OnClearRecents(object sender, RoutedEventArgs e) => SaveRecents([]);

    /// Saved when a result is used or Enter is pressed, not for every letter typed.
    private void Remember()
    {
        _isTyping = false;
        var query = SearchBox.Text.Trim();
        if (query != "") SaveRecents([query, .. (_recents ?? []).Where(r => !r.Equals(query, StringComparison.OrdinalIgnoreCase)).Take(7)]);
    }

    private void SaveRecents(List<string> recents)
    {
        _recents = recents;
        ShowRecents();
        Saved.Write(RecentsFile, recents);
    }

    // ---- Playing

    private void PickSong(Song song)
    {
        if (_tab == Tab.Artist) { _ = PlayNew(() => _queue.Watch(song.VideoId, song.PlaylistId, null)); return; }
        Remember();
        _ = PlayNext(song);
    }

    /// Replaces the queue, like pressing play on it in YouTube Music, and shows the new one.
    private async Task PlayNew(Func<Task> start)
    {
        var visit = _visit;
        var before = _songs.ToList();
        Motion.Fade(PageArea, 0.4, 160);
        try
        {
            await start();
            await WaitForQueue(songs => songs.Count > 0 && !songs.SequenceEqual(before));
            if (visit == _visit) ShowTab(Tab.Queue);
            ScrollToCurrent();
        }
        catch (Exception e)
        {
            Debug.WriteLine(e);
            Note(e is HttpRequestException { StatusCode: HttpStatusCode.NotFound }
                ? "เล่นจากหน้านี้ต้องใช้ YouTube Music ตัวที่อยู่ในโปรเจกต์นี้" : "เล่นไม่สำเร็จ");
        }
        finally { Motion.Fade(PageArea, 1, 200); }
    }

    /// Plays a song now and keeps the rest of the queue after it.
    private async Task PlayNext(Song song)
    {
        if (song.VideoId == null || _songs.Any(s => s.IsCurrent && s.VideoId == song.VideoId)) return;
        if (!_songs.Any(s => s.IsCurrent)) { await PlayNew(() => _queue.Watch(song.VideoId, null, null)); return; }
        try
        {
            var count = _songs.Count;
            await _queue.AddNext(song.VideoId);
            if (!await WaitForQueue(songs => songs.Count > count)) return;
            var current = CurrentRow;
            if (current >= 0 && current + 1 < _songs.Count) await PlayFromQueue(_songs[current + 1]);
        }
        catch (Exception e) { Debug.WriteLine(e); Note("เล่นไม่สำเร็จ"); }
    }

    /// The player answers before it has changed its queue, so this looks again for a few seconds.
    private async Task<bool> WaitForQueue(Func<List<Song>, bool> isReady)
    {
        for (var i = 0; i < 12; i++)
        {
            await Task.Delay(400);
            var songs = await _queue.GetQueue();
            if (!isReady(songs)) continue;
            _revision++;
            ShowQueue(songs);
            return true;
        }
        return false;
    }
}
