using System.Diagnostics;
using System.IO;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Windows.Media.Control;
using Session = Windows.Media.Control.GlobalSystemMediaTransportControlsSession;
using Manager = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager;
using Status = Windows.Media.Control.GlobalSystemMediaTransportControlsSessionPlaybackStatus;

namespace NotchMusic;

/// The song Windows itself reports, from any player. Needs no set-up. All members are for the UI thread.
public class NowPlaying(Dispatcher ui)
{
    public event Action? Changed;
    public string Title { get; private set; } = "";
    public string Artist { get; private set; } = "";
    public BitmapSource? Cover { get; private set; }
    public bool IsPlaying { get; private set; }
    public TimeSpan Duration { get; private set; }
    public bool IsFromYouTubeMusic => _session != null && IsYouTubeMusic(_session);
    public bool HasSong => _session != null && Title != "";

    private Manager? _manager;
    private Session? _session;
    private List<Session> _watched = [];
    private int _revision;
    /// The last cover read, with the file it came from.
    private (byte[] File, BitmapSource Image)? _read;
    private TimeSpan _position;
    private DateTimeOffset _positionAt;
    /// Podcasts are often played faster.
    private double _speed = 1;

    public TimeSpan Position
    {
        get
        {
            // Players report the position now and then; the time since is added here
            var now = IsPlaying ? _position + (DateTimeOffset.Now - _positionAt) * _speed : _position;
            return now < TimeSpan.Zero ? TimeSpan.Zero : now > Duration ? Duration : now;
        }
    }

    public async Task Start()
    {
        _manager = await Manager.RequestAsync();
        _manager.SessionsChanged += (_, _) => ui.InvokeAsync(Watch);
        Watch();
    }

    public async Task Toggle() { if (_session != null) await _session.TryTogglePlayPauseAsync(); }
    public async Task Next() { if (_session != null) await _session.TrySkipNextAsync(); }
    public async Task Previous() { if (_session != null) await _session.TrySkipPreviousAsync(); }

    public async Task Seek(TimeSpan to)
    {
        if (_session == null) return;
        (_position, _positionAt) = (to, DateTimeOffset.Now);
        Changed?.Invoke();
        await _session.TryChangePlaybackPositionAsync(to.Ticks);
    }

    private void Watch()
    {
        foreach (var session in _watched)
        {
            session.PlaybackInfoChanged -= OnChange;
            session.MediaPropertiesChanged -= OnChange;
            session.TimelinePropertiesChanged -= OnTimeline;
        }
        _watched = [.. _manager!.GetSessions()];
        foreach (var session in _watched)
        {
            session.PlaybackInfoChanged += OnChange;
            session.MediaPropertiesChanged += OnChange;
            session.TimelinePropertiesChanged += OnTimeline;
        }
        _ = Refresh();
    }

    private void OnChange(Session session, object args) => ui.InvokeAsync(Refresh);

    private void OnTimeline(Session session, object args) => ui.InvokeAsync(() =>
    {
        if (session.SourceAppUserModelId != _session?.SourceAppUserModelId) return;
        try { ReadTimeline(session); } catch (Exception e) { Debug.WriteLine(e); return; }
        Changed?.Invoke();
    });

    /// YouTube Music while it plays, then anything that plays, then YouTube Music, then what Windows picks.
    private Session? Pick() =>
        _watched.FirstOrDefault(s => IsYouTubeMusic(s) && Plays(s))
        ?? _watched.FirstOrDefault(Plays)
        ?? _watched.FirstOrDefault(IsYouTubeMusic)
        ?? _manager!.GetCurrentSession();

    private static bool IsYouTubeMusic(Session s) =>
        s.SourceAppUserModelId.Replace(' ', '-').Contains("youtube-music", StringComparison.OrdinalIgnoreCase);

    private static bool Plays(Session s) => s.GetPlaybackInfo()?.PlaybackStatus == Status.Playing;

    private async Task Refresh()
    {
        var revision = ++_revision;
        try
        {
            var session = Pick();
            var song = session == null ? null : await session.TryGetMediaPropertiesAsync();
            var cover = song?.Thumbnail == null ? null : await ReadCover(song);
            if (revision != _revision) return; // Something newer is on its way
            _session = session;
            Title = song?.Title ?? "";
            Artist = song?.Artist ?? "";
            Cover = cover;
            IsPlaying = session != null && Plays(session);
            if (session != null) ReadTimeline(session);
        }
        catch (Exception e)
        {
            // The player closed while it was being asked. SessionsChanged follows and reads again.
            Debug.WriteLine(e);
            return;
        }
        Changed?.Invoke();
    }

    private void ReadTimeline(Session session)
    {
        _speed = session.GetPlaybackInfo()?.PlaybackRate ?? 1;
        var timeline = session.GetTimelineProperties();
        Duration = timeline.EndTime - timeline.StartTime;
        (_position, _positionAt) = (timeline.Position - timeline.StartTime, timeline.LastUpdatedTime);
    }

    /// Players report the same cover again for every pause, and unpacking it takes a while.
    private async Task<BitmapSource?> ReadCover(GlobalSystemMediaTransportControlsSessionMediaProperties song)
    {
        try
        {
            using var source = await song.Thumbnail.OpenReadAsync();
            using var copy = new MemoryStream();
            await source.AsStreamForRead().CopyToAsync(copy);
            var file = copy.ToArray();
            if (_read is not { } last || !file.AsSpan().SequenceEqual(last.File))
                _read = last = (file, await Task.Run(() => CoverArt.Unpack(file)));
            return last.Image;
        }
        catch (Exception e)
        {
            Debug.WriteLine(e); // A song without its cover is still worth showing
            return null;
        }
    }
}
