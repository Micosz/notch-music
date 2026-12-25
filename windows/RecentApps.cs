using System.Diagnostics;

namespace NotchMusic;

/// The apps the user went to last, newest first. The same for the notches of all monitors.
public static class RecentApps
{
    public const int Most = 6;
    private const string SavedAs = "recent-apps.json";
    private static List<string> _paths = Saved.Read(SavedAs);
    private static nint _seen;
    private static bool _isLooking;

    public static List<AppItem> Items { get; private set; } = [];
    public static event Action? Changed;

    /// Their names and icons come from the list of all apps, which is read a moment after the start.
    static RecentApps() => AppList.Changed += () => _ = Show();

    /// Puts an app first. The others move back, and the last one makes room.
    public static List<string> Add(List<string> paths, string path) =>
        [.. paths.Where(p => !p.Equals(path, StringComparison.OrdinalIgnoreCase)).Prepend(path).Take(Most)];

    public static void Clear()
    {
        _paths = [];
        Saved.Write(SavedAs, _paths);
        _ = Show();
    }

    /// Told again and again which window is in front, as a new one may not say yet whose it is.
    public static async Task Notice(nint front)
    {
        if (front == _seen || _isLooking || AppList.Items.Count == 0) return;
        _isLooking = true;
        try
        {
            if (Native.AppOf(front) is not { } window) return;
            _seen = front;
            var app = await AppList.AppOf(window.Window, window.StoreId);
            if (app == null || app.Path.Equals(_paths.FirstOrDefault(), StringComparison.OrdinalIgnoreCase)) return;
            _paths = Add(_paths, app.Path);
            Saved.Write(SavedAs, _paths);
            await Show();
        }
        catch (Exception e) { Debug.WriteLine(e); }
        finally { _isLooking = false; }
    }

    private static async Task Show()
    {
        try
        {
            var paths = _paths;
            var items = await AppList.At(paths);
            if (paths != _paths) return; // Cleared or added to meanwhile
            Items = items;
            Changed?.Invoke();
        }
        catch (Exception e) { Debug.WriteLine(e); }
    }
}
