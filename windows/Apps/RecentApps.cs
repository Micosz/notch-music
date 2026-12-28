using System.Diagnostics;

namespace NotchMusic;

/// The apps the user opened last, newest first. The same for the notches of all monitors.
public static class RecentApps
{
    public const int Most = 6;
    private const string SavedAs = "recent-apps.json";
    private static List<string> _paths = Saved.Read(SavedAs);
    private static nint _seen;
    /// A window or more of every open app. An app that comes to the front and is not among them was just opened.
    private static List<AppWindow>? _open;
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
        if (_isLooking || AppList.Items.Count == 0) return;
        _isLooking = true;
        try
        {
            _open ??= Native.AppWindows();
            ForgetClosed(_open);
            if (front == _seen) return;
            _seen = 0;
            if (Native.AppOf(front) is not { } window) return;
            _seen = front;
            // Going back to an app that is open leaves the order, also when it only came forward as another one closed
            if (_open.Any(w => IsSame(w, window.Window))) return;
            _open.Add(window.Window);
            var app = await AppList.AppOf(window.Window, window.StoreId);
            if (app == null || app.Path.Equals(_paths.FirstOrDefault(), StringComparison.OrdinalIgnoreCase)) return;
            _paths = Add(_paths, app.Path);
            Saved.Write(SavedAs, _paths);
            await Show();
        }
        catch (Exception e) { Debug.WriteLine(e); }
        finally { _isLooking = false; }
    }

    private static bool IsSame(AppWindow a, AppWindow b) => a.Program.Equals(b.Program, StringComparison.OrdinalIgnoreCase);

    /// An app without a window counts as closed, also when it goes on in the tray.
    private static void ForgetClosed(List<AppWindow> open)
    {
        foreach (var gone in open.Where(w => !Native.IsShown(w.Handle)).ToList())
        {
            open.Remove(gone);
            // It may have another window that was not in front yet
            if (!open.Any(w => IsSame(w, gone)) && Native.AppWindows().Find(w => IsSame(w, gone)) is { } other) open.Add(other);
        }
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
