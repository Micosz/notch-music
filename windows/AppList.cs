using System.Collections.Concurrent;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NotchMusic;

/// An app or, with Items, a folder of them. Path is what opens it, Target the program behind it when known.
public record AppItem(string Path, string Name, ImageSource? Icon, string Target = "", string Arguments = "", List<AppItem>? Items = null);

public record AppWindow(nint Handle, uint Process, string Program, bool IsFolder);

/// The shortcuts of the user's Start menu. Read ahead of time, as names and icons take too long while a page opens.
public static class AppList
{
    public static readonly string Folder = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
    public const string Explorer = "File Explorer.lnk";
    /// Windows' own tools, together in one folder at the end.
    private static readonly string[] Tools = ["Accessibility", "Accessories", "Administrative Tools", "Maintenance", "System Tools", "Windows PowerShell"];
    /// As large as the bar shows an icon on a screen at 150 %.
    private const int IconPixels = 120;

    private static readonly ConcurrentDictionary<string, AppItem> Programs = new(StringComparer.OrdinalIgnoreCase);
    private static string _seen = "";
    private static int _isReading;

    public static List<AppItem> Items { get; private set; } = [];
    public static event Action? Changed;

    /// Looks for changes in the folder. Most times there are none.
    public static async Task Refresh()
    {
        if (Interlocked.Exchange(ref _isReading, 1) == 1) return;
        try
        {
            var items = await OnOwnThread(() =>
            {
                var kept = Kept.Where(File.Exists).Select(f => new FileInfo(f)).ToList();
                var files = Files();
                var seen = string.Join('\n', files.Concat(kept).Select(f => $"{f.FullName}|{f.LastWriteTimeUtc.Ticks}"));
                if (seen == _seen) return null;
                var read = Arrange(files.Select(f => (System.IO.Path.GetRelativePath(Folder, f.FullName), ReadOnce(f))).Concat(kept.Select(f => (f.Name, ReadOnce(f)))), FolderIcon);
                _seen = seen;
                return read;
            });
            if (items == null) return;
            Items = Sort(items, Order);
            Changed?.Invoke();
        }
        catch (Exception e) { Debug.WriteLine(e); } // The apps read before stay
        finally { _isReading = 0; }
    }

    // ---- Apps kept in the bar that have no shortcut in the folder

    private static string Saved = System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NotchMusic");
    private static List<string> Kept { get; set; } = ReadList("kept-apps.json");

    public static bool IsKept(string path) => Kept.Contains(path, StringComparer.OrdinalIgnoreCase);

    public static void Keep(string path, bool isKept)
    {
        Kept = [.. Kept.Where(k => !k.Equals(path, StringComparison.OrdinalIgnoreCase)), .. isKept ? new[] { path } : []];
        WriteList("kept-apps.json", Kept);
        _ = Refresh();
    }

    // ---- The user's own order

    private static List<string> Order { get; set; } = ReadList("app-order.json");

    /// Remembers how the apps of the row or of one folder were put. Only the order within each of them counts.
    public static void SaveOrder(IEnumerable<string> paths)
    {
        var moved = paths.ToList();
        Order = [.. Order.Except(moved, StringComparer.OrdinalIgnoreCase), .. moved];
        WriteList("app-order.json", Order);
        Items = Sort(Items, Order);
        Changed?.Invoke();
    }

    /// Those never moved, such as a new app, come after the others.
    public static List<AppItem> Sort(List<AppItem> items, List<string> order)
    {
        int Place(AppItem item) => order.FindIndex(p => p.Equals(item.Path, StringComparison.OrdinalIgnoreCase)) is var at and >= 0 ? at : int.MaxValue;
        return [.. items.OrderBy(Place).Select(i => i.Items == null ? i : i with { Items = [.. i.Items.OrderBy(Place)] })];
    }

    private static void WriteList(string file, List<string> list)
    {
        try
        {
            Directory.CreateDirectory(Saved);
            File.WriteAllText(System.IO.Path.Combine(Saved, file), JsonSerializer.Serialize(list));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Debug.WriteLine(e); }
    }

    private static List<string> ReadList(string file)
    {
        var path = System.IO.Path.Combine(Saved, file);
        try { return File.Exists(path) ? JsonSerializer.Deserialize<List<string>>(File.ReadAllText(path)) ?? [] : []; }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { Debug.WriteLine(e); return []; }
    }

    private static List<FileInfo> Files() => new DirectoryInfo(Folder)
        .EnumerateFiles("*", new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true })
        .Where(f => f.Extension.ToLowerInvariant() is ".lnk" or ".url" or ".appref-ms")
        .OrderBy(f => f.FullName, StringComparer.OrdinalIgnoreCase).ToList();

    /// Apps by name, then folders, then Windows' tools. Like the Start menu, a folder with one app is just that app.
    public static List<AppItem> Arrange(IEnumerable<(string File, AppItem App)> found, Func<List<AppItem>, ImageSource?> folderIcon)
    {
        var known = new HashSet<string>();
        var groups = new Dictionary<string, List<AppItem>>(StringComparer.OrdinalIgnoreCase);
        // Those outside a folder first, so a second shortcut to the same app inside one is the one dropped
        foreach (var (file, app) in found.OrderBy(f => f.File.Contains('\\')))
        {
            var group = file.Contains('\\') ? file[..file.IndexOf('\\')] : "";
            if (Tools.Contains(group == "" ? System.IO.Path.GetFileNameWithoutExtension(file) : group)) group = "\\tools";
            if (group.Equals("Startup", StringComparison.OrdinalIgnoreCase) || IsUninstaller(app)) continue;
            if (!known.Add($"{app.Name}|{app.Target}".ToLowerInvariant())) continue;
            if (!groups.TryGetValue(group, out var list)) groups[group] = list = [];
            list.Add(app);
        }
        static List<AppItem> ByName(IEnumerable<AppItem> apps) => [.. apps.OrderBy(a => a.Name, StringComparer.Create(CultureInfo.CurrentCulture, true))];
        AppItem Group(string path, string name, List<AppItem> apps) => new(path, name, folderIcon(apps), Items: apps);

        var folders = groups.Where(g => g.Key is not ("" or "\\tools")).ToList();
        var items = ByName(groups.GetValueOrDefault("", []).Concat(folders.Where(f => f.Value.Count == 1).Select(f => f.Value[0])));
        items.AddRange(ByName(folders.Where(f => f.Value.Count > 1).Select(f => Group(f.Key, f.Key, ByName(f.Value)))));
        if (groups.TryGetValue("\\tools", out var tools)) items.Add(Group("\\tools", "เครื่องมือ Windows", ByName(tools)));
        return items;
    }

    private static bool IsUninstaller(AppItem app) =>
        app.Name.StartsWith("Uninstall", StringComparison.OrdinalIgnoreCase) || app.Name.StartsWith("ถอนการติดตั้ง", StringComparison.Ordinal)
        || System.IO.Path.GetFileName(app.Target).StartsWith("unins", StringComparison.OrdinalIgnoreCase);

    /// Reading an icon takes a while, so only new and changed shortcuts are read again.
    private static readonly ConcurrentDictionary<string, AppItem> Known = new(StringComparer.OrdinalIgnoreCase);
    private static AppItem ReadOnce(FileInfo file) => Known.GetOrAdd($"{file.FullName}|{file.LastWriteTimeUtc.Ticks}", _ => Read(file.FullName));

    private static AppItem Read(string file)
    {
        var (name, icon) = Look(file);
        if (file.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) return ReadProgram(file);
        var (target, arguments) = file.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) ? Shell.ReadLink(file) : ("", "");
        if (file.EndsWith(".url", StringComparison.OrdinalIgnoreCase)) icon = SteamIcon(file) ?? icon;
        return new AppItem(file, name ?? System.IO.Path.GetFileNameWithoutExtension(file), icon, target, arguments);
    }

    /// Steam sometimes loses the icon file its shortcut names, but keeps a small picture of each game elsewhere.
    private static ImageSource? SteamIcon(string file)
    {
        const string game = "URL=steam://rungameid/", icon = "IconFile=", games = @"\steam\games\";
        var lines = File.ReadAllLines(file);
        var id = lines.FirstOrDefault(l => l.StartsWith(game, StringComparison.OrdinalIgnoreCase))?[game.Length..].Trim();
        var named = lines.FirstOrDefault(l => l.StartsWith(icon, StringComparison.OrdinalIgnoreCase))?[icon.Length..].Trim();
        if (id == null || named == null || File.Exists(named)) return null;
        var steam = named.LastIndexOf(games, StringComparison.OrdinalIgnoreCase);
        var folder = steam < 0 ? "" : System.IO.Path.Combine(named[..steam], "appcache", "librarycache", id);
        // Named after its contents, unlike the large pictures
        var picture = !Directory.Exists(folder) ? null
            : Directory.EnumerateFiles(folder, "*.jpg").FirstOrDefault(f => System.IO.Path.GetFileNameWithoutExtension(f).Length == 40);
        if (picture == null) return null;
        var image = new BitmapImage();
        image.BeginInit();
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.UriSource = new Uri(picture);
        image.EndInit();
        return Draw(canvas =>
        {
            Plate(canvas);
            canvas.PushClip(new RectangleGeometry(new Rect(28, 28, 64, 64), 12, 12));
            canvas.DrawImage(image, new Rect(28, 28, 64, 64));
        });
    }

    // ---- What is open

    /// Whether a window's program is the shortcut's. Some shortcuts start a helper that runs the same
    /// program from a folder below it, named after the version.
    public static bool Runs(string target, string program)
    {
        if (target == "") return false;
        if (target.Equals(program, StringComparison.OrdinalIgnoreCase)) return true;
        return System.IO.Path.GetFileName(target).Equals(System.IO.Path.GetFileName(program), StringComparison.OrdinalIgnoreCase)
            && program.StartsWith(System.IO.Path.GetDirectoryName(target) + "\\", StringComparison.OrdinalIgnoreCase);
    }

    public static bool Owns(AppItem app, AppWindow window)
    {
        if (app.Items != null) return app.Items.Any(i => Owns(i, window));
        if (window.IsFolder) return System.IO.Path.GetFileName(app.Path) == Explorer;
        if (!Runs(app.Target, window.Program)) return false;
        // A launcher's shortcut to one of its games is not open just because the launcher is
        return app.Arguments == "" || !Items.SelectMany(i => i.Items ?? [i]).Any(i => i.Arguments == "" && i.Target.Equals(app.Target, StringComparison.OrdinalIgnoreCase));
    }

    /// The open windows from front to back, and the apps of those that have no shortcut in the folder.
    public static Task<(List<AppWindow> Windows, List<AppItem> Others)> Running()
    {
        var items = Items;
        return OnOwnThread(() =>
        {
            var windows = Native.AppWindows();
            var others = windows.Where(w => !w.IsFolder && !items.Any(i => Owns(i, w))).Select(w => w.Program)
                .Distinct(StringComparer.OrdinalIgnoreCase).Order(StringComparer.OrdinalIgnoreCase)
                .Select(p => Programs.GetOrAdd(p, ReadProgram)).ToList();
            return (windows, others);
        });
    }

    /// The names and icons of programs, as the bar shows them.
    public static Task<Dictionary<string, AppItem>> LooksOf(IEnumerable<string> programs)
    {
        var (items, wanted) = (Items.SelectMany(i => i.Items ?? [i]).ToList(), programs.ToList());
        if (wanted.Count == 0) return Task.FromResult(new Dictionary<string, AppItem>());
        return OnOwnThread(() => wanted.ToDictionary(p => p, p =>
        {
            if (p == Mixer.System) return new AppItem(p, "เสียงระบบ Windows", Look(System.IO.Path.Combine(Environment.SystemDirectory, "SndVol.exe")).Icon);
            // Some have no file to look at, only a name
            return items.Find(i => i.Arguments == "" && Runs(i.Target, p)) ?? (File.Exists(p) ? Programs.GetOrAdd(p, ReadProgram) : new AppItem(p, p, null));
        }));
    }

    private static AppItem ReadProgram(string program)
    {
        string? name = null;
        try { name = FileVersionInfo.GetVersionInfo(program).FileDescription; }
        catch (IOException) { } // Gone since: its file name is enough
        if (string.IsNullOrWhiteSpace(name)) name = System.IO.Path.GetFileNameWithoutExtension(program);
        return new AppItem(program, name.Trim(), Look(program).Icon, program);
    }

    // ---- Icons

    /// Games often have a plain square picture. Rounded, it goes with the rest.
    private static (string? Name, ImageSource? Icon) Look(string file)
    {
        var (name, icon) = Shell.Look(file, IconPixels);
        if (icon == null || !Shell.IsSquare(icon)) return (name, icon);
        return (name, Draw(canvas =>
        {
            canvas.PushClip(new RectangleGeometry(new Rect(4, 4, 112, 112), 26, 26));
            canvas.DrawImage(icon, new Rect(4, 4, 112, 112));
        }));
    }

    /// The first four apps on a small tile, like the folders of a phone.
    private static ImageSource FolderIcon(List<AppItem> apps) => Draw(canvas =>
    {
        Plate(canvas);
        for (var i = 0; i < Math.Min(4, apps.Count); i++)
            if (apps[i].Icon is { } icon) canvas.DrawImage(icon, new Rect(20 + i % 2 * 42, 20 + i / 2 * 42, 38, 38));
    });

    private static void Plate(DrawingContext canvas) => canvas.DrawRoundedRectangle(
        new LinearGradientBrush(Color.FromArgb(0x42, 255, 255, 255), Color.FromArgb(0x24, 255, 255, 255), 90),
        new Pen(new SolidColorBrush(Color.FromArgb(0x30, 255, 255, 255)), 1.5), new Rect(8, 8, 104, 104), 26, 26);

    private static ImageSource Draw(Action<DrawingContext> draw)
    {
        var visual = new DrawingVisual();
        RenderOptions.SetBitmapScalingMode(visual, BitmapScalingMode.HighQuality);
        using (var canvas = visual.RenderOpen()) draw(canvas);
        var image = new RenderTargetBitmap(IconPixels, IconPixels, 96, 96, PixelFormats.Pbgra32);
        image.Render(visual);
        image.Freeze();
        return image;
    }

    /// The shell's own parts want a thread of their kind, and the window's must stay free to animate.
    private static Task<T> OnOwnThread<T>(Func<T> work)
    {
        var done = new TaskCompletionSource<T>(TaskCreationOptions.RunContinuationsAsynchronously);
        var thread = new Thread(() =>
        {
            try { done.SetResult(work()); }
            catch (Exception e) { done.SetException(e); }
        }) { IsBackground = true, Priority = ThreadPriority.BelowNormal };
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        return done.Task;
    }
}
