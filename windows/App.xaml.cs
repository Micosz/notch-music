using System.Diagnostics;
using System.Windows;
using Microsoft.Win32;

namespace NotchMusic;

public partial class App : Application
{
    private Mutex? _onlyOne;
    private NowPlaying? _music;
    private Subtitles? _subtitles;
    private readonly QueueClient _queue = new();
    private List<nint> _monitors = [];

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        _onlyOne = new Mutex(true, "NotchMusic", out var isFirst);
        if (!isFirst) { Shutdown(); return; }
        ShutdownMode = ShutdownMode.OnExplicitShutdown;
        _music = new NowPlaying(Dispatcher);
        _subtitles = new Subtitles(_music, _queue);
        // A moment later, as everything else is busy starting too
        AssemblingNotch.Start = DateTime.UtcNow.AddSeconds(1);
        ShowOnEveryMonitor();
        _ = AppList.Refresh();
        SystemEvents.DisplaySettingsChanged += (_, _) => Dispatcher.InvokeAsync(ShowOnEveryMonitor);
        try { await _music.Start(); }
        catch (Exception error) { Debug.WriteLine(error); } // Without it the capsule is still a clock
    }

    private void ShowOnEveryMonitor()
    {
        var monitors = Native.Monitors();
        if (monitors.SequenceEqual(_monitors))
        {
            foreach (NotchWindow window in Windows.OfType<NotchWindow>()) window.Place();
            return;
        }
        _monitors = monitors;
        foreach (var window in Windows.OfType<NotchWindow>().ToList()) window.Close();
        foreach (var monitor in monitors) new NotchWindow(monitor, _music!, _queue, _subtitles!).Show();
    }
}
