using System.Collections.Concurrent;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NotchMusic;

/// An app or, with Items, a folder of them. Path is what opens it, Target the program behind it when known.
public record AppItem(string Path, string Name, ImageSource? Icon, string Target = "", string Arguments = "", List<AppItem>? Items = null);

public record AppWindow(nint Handle, uint Process, string Program, bool IsFolder);

/// Everything in the Start menu: the shortcuts of this user, those of all users, and the apps from the Store. Read ahead of time, as names and icons take too long while a page opens.
public static class AppList
{
    public static readonly string Folder = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
    private static readonly string Common = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);
    public const string Explorer = "File Explorer.lnk";
    /// Those that come with Windows, together in one folder.
    private const string FromMicrosoft = "แอป Microsoft", WindowsTools = "เครื่องมือ Windows";
    /// Windows' own tools, together in one folder at the end.
    private static readonly string[] Tools = ["Accessibility", "Accessories", "Administrative Tools", "Maintenance", "System Tools", "Windows PowerShell"];
    /// As large as the bar shows an icon on a screen at 150 %.
    private const int IconPixels = 120;

    private static readonly ConcurrentDictionary<string, AppItem> Programs = new(StringComparer.OrdinalIgnoreCase);
    private static string _seen = "";
    private static int _isReading;

    public static List<AppItem> Items { get; private set; } = [];
    public static event Action? Changed;

    /// Looks for changes, such as a new app. Most times there are none.
    public static async Task Refresh()
    {
        if (Interlocked.Exchange(ref _isReading, 1) == 1) return;
        try
        {
            var items = await OnOwnThread(() =>
            {
                var store = StoreApps();
                // One from the Store was kept by its program, in a folder named after the version. Its own entry stays when it is updated
                var kept = Kept.Where(f => File.Exists(f) && !store.Any(s => Runs(s.Id, f))).Select(f => new FileInfo(f)).ToList();
                var (files, common) = (Files(Folder), Files(Common));
                var seen = string.Join('\n', files.Concat(common).Concat(kept).Select(f => $"{f.FullName}|{f.LastWriteTimeUtc.Ticks}").Concat(store.Select(s => s.Id)));
                if (seen == _seen) return null;
                IEnumerable<(string, AppItem)> In(string root, List<FileInfo> links) => links.Select(f => (System.IO.Path.GetRelativePath(root, f.FullName), ReadOnce(f)));
                var read = Arrange([
                    .. In(Folder, files), .. kept.Select(f => (f.Name, ReadOnce(f))), .. In(Common, common).Where(f => !IsReading(f.Item2)),
                    .. store.Select(s => (IsFromMicrosoft(s.Id) ? $"{FromMicrosoft}\\{s.Name}" : s.Name, Known.GetOrAdd(s.Id, _ => ReadStoreApp(s.Id, s.Name))))], FolderIcon);
                _seen = seen;
                return read;
            });
            if (items == null) return;
            _found = items;
            Items = Placed();
            Changed?.Invoke();
        }
        catch (Exception e) { Debug.WriteLine(e); } // The apps read before stay
        finally { _isReading = 0; }
    }

    // ---- Apps kept in the bar itself

    private static List<string> Kept = Saved.Read("kept-apps.json");

    public static bool IsKept(string path) => Kept.Contains(path, StringComparer.OrdinalIgnoreCase);

    /// Whether taking a kept app out of the bar changes anything. Some have their place there anyway.
    public static bool IsOnlyKept(string path) => IsKept(path) && !string.Equals(System.IO.Path.GetDirectoryName(path), Common, StringComparison.OrdinalIgnoreCase);

    public static Task Keep(string path, bool isKept)
    {
        Kept = [.. Kept.Where(k => !k.Equals(path, StringComparison.OrdinalIgnoreCase)), .. isKept ? new[] { path } : []];
        Saved.Write("kept-apps.json", Kept);
        return Refresh();
    }

    /// The last icon of the row, which adds a program by hand.
    public static readonly AppItem Adder = new("\\add", "เพิ่มแอปเอง", Draw(canvas =>
    {
        Plate(canvas);
        var pen = new Pen(Brushes.White, 7) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        canvas.DrawLine(pen, new Point(60, 42), new Point(60, 78));
        canvas.DrawLine(pen, new Point(42, 60), new Point(78, 60));
    }));

    private static List<string> Added = Saved.Read("added-apps.json");

    /// Whether the notch itself made this shortcut, and so may delete it.
    public static bool IsAdded(string path) => Added.Contains(path, StringComparer.OrdinalIgnoreCase);

    /// Puts a shortcut to a program in the user's Start menu, where Windows finds it as well. Returns where it is.
    public static async Task<string> AddShortcut(string file)
    {
        var isLink = System.IO.Path.GetExtension(file).ToLowerInvariant() is ".lnk" or ".url";
        var name = file.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) ? await OnOwnThread(() => ReadProgram(file).Name) : System.IO.Path.GetFileNameWithoutExtension(file);
        name = string.Join(" ", name.Split(System.IO.Path.GetInvalidFileNameChars(), StringSplitOptions.RemoveEmptyEntries)).Trim(' ', '.');
        if (name == "") name = System.IO.Path.GetFileNameWithoutExtension(file);
        var ending = isLink ? System.IO.Path.GetExtension(file) : ".lnk";
        var path = System.IO.Path.Combine(Folder, name + ending);
        for (var i = 2; File.Exists(path); i++) path = System.IO.Path.Combine(Folder, $"{name} ({i}){ending}");
        if (isLink) File.Copy(file, path); else Shell.WriteLink(path, file);
        Added = [.. Added, path];
        Saved.Write("added-apps.json", Added);
        await RefreshFor(path);
        return path;
    }

    public static Task DeleteShortcut(string path)
    {
        if (!IsAdded(path)) return Task.CompletedTask;
        File.Delete(path);
        Added = [.. Added.Where(a => !a.Equals(path, StringComparison.OrdinalIgnoreCase))];
        Saved.Write("added-apps.json", Added);
        return Refresh();
    }

    /// Another look may be under way that began before the file was there.
    private static async Task RefreshFor(string path)
    {
        for (var i = 0; i < 20 && Find(path) == null; i++)
        {
            await Refresh();
            if (Find(path) == null) await Task.Delay(300);
        }
    }

    // ---- Folders the user made

    /// As the Start menu has them.
    private static List<AppItem> _found = [];
    private static Dictionary<string, string> Places = Saved.Read("app-folders.json").Select(l => l.Split('\t')).Where(p => p.Length == 2)
        .GroupBy(p => p[0], StringComparer.OrdinalIgnoreCase).ToDictionary(g => g.Key, g => g.Last()[1], StringComparer.OrdinalIgnoreCase);

    private static List<AppItem> Placed() => Sort(AppFolders.Apply(_found, Places, (path, apps) => new AppItem(path, NameOf(path), FolderIcon(apps), Items: apps)), Order);

    private static string NameOf(string folder) => folder == "\\tools" ? WindowsTools : folder;

    /// Puts apps into a folder, or into the row. A folder that is put into another is emptied into it.
    public static void Put(IEnumerable<AppItem> apps, string folder)
    {
        foreach (var app in apps)
        {
            foreach (var one in app.Items ?? [app]) Places[one.Path] = folder;
            if (app.Items != null && folder != "") Follow(app.Path, folder);
        }
        SavePlaces();
    }

    /// What comes later to a folder that is no more goes where its apps went.
    private static void Follow(string folder, string to)
    {
        foreach (var (key, _) in Places.Where(p => p.Value.Equals(folder, StringComparison.OrdinalIgnoreCase)).ToList()) Places[key] = to;
        if (_found.Any(f => f.Path.Equals(folder, StringComparison.OrdinalIgnoreCase))) Places[AppFolders.AllOf(folder)] = to;
    }

    public static void Rename(AppItem folder, string name)
    {
        // Back to what the Start menu calls it
        if (name == WindowsTools) name = "\\tools";
        Order = [.. Order.Select(p => p.Equals(folder.Path, StringComparison.OrdinalIgnoreCase) ? name : p)];
        Put([folder], name);
    }

    public static string NewFolder()
    {
        const string name = "โฟลเดอร์ใหม่";
        bool IsTaken(string n) => Places.Values.Concat(Items.Select(i => i.Path)).Contains(n, StringComparer.OrdinalIgnoreCase);
        return Enumerable.Range(1, 999).Select(i => i == 1 ? name : $"{name} {i}").First(n => !IsTaken(n));
    }

    private static void SavePlaces()
    {
        Saved.Write("app-folders.json", [.. Places.Select(p => $"{p.Key}\t{p.Value}")]);
        var before = Items;
        Items = Placed();
        SaveOrder(AppFolders.Reorder(before, Items));
    }

    /// The app that a file opens, when the row or a folder has it already.
    public static AppItem? Find(string file)
    {
        var (target, arguments) = !file.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) ? (file, "") : File.Exists(file) ? Shell.ReadLink(file) : ("", "");
        return Items.SelectMany(i => i.Items ?? [i]).FirstOrDefault(i => i.Path.Equals(file, StringComparison.OrdinalIgnoreCase)
            || (target != "" && i.Target.Equals(target, StringComparison.OrdinalIgnoreCase) && i.Arguments == arguments));
    }

    // ---- The user's own order

    private static List<string> Order = Saved.Read("app-order.json");

    /// Remembers how the apps of the row or of one folder were put. Only the order within each of them counts.
    public static void SaveOrder(IEnumerable<string> paths)
    {
        var moved = paths.ToList();
        Order = Reordered(Order, moved);
        Saved.Write("app-order.json", Order);
        Items = Sort(Items, Order);
        Changed?.Invoke();
    }

    /// A Store app may still be known by its program, which would keep it where that was.
    public static List<string> Reordered(List<string> order, List<string> moved)
    {
        var ids = moved.Where(m => m.StartsWith(Shell.Apps, StringComparison.OrdinalIgnoreCase)).Select(m => m[Shell.Apps.Length..]).ToList();
        return [.. order.Except(moved, StringComparer.OrdinalIgnoreCase).Where(p => !ids.Any(id => Runs(id, p))), .. moved];
    }

    /// Those never moved, such as a new app, come after the others.
    public static List<AppItem> Sort(List<AppItem> items, List<string> order)
    {
        int Place(AppItem item) => order.FindIndex(p => p.Equals(item.Path, StringComparison.OrdinalIgnoreCase) || (IsStoreId(item.Target) && Runs(item.Target, p))) is var at and >= 0 ? at : int.MaxValue;
        return [.. items.OrderBy(Place).Select(i => i.Items == null ? i : i with { Items = [.. i.Items.OrderBy(Place)] })];
    }

    private static List<FileInfo> Files(string root) => new DirectoryInfo(root)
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
        if (groups.TryGetValue("\\tools", out var tools)) items.Add(Group("\\tools", WindowsTools, ByName(tools)));
        return items;
    }

    private static bool IsUninstaller(AppItem app) =>
        app.Name.StartsWith("Uninstall", StringComparison.OrdinalIgnoreCase) || app.Name.StartsWith("ถอนการติดตั้ง", StringComparison.Ordinal)
        || System.IO.Path.GetFileName(app.Target).StartsWith("unins", StringComparison.OrdinalIgnoreCase);

    /// Manuals, licences, web pages and folders, which installers put beside their app.
    public static bool IsReading(AppItem app)
    {
        if (app.Path.EndsWith(".url", StringComparison.OrdinalIgnoreCase))
            try { return File.ReadLines(app.Path).Any(l => l.StartsWith("URL=http", StringComparison.OrdinalIgnoreCase)); }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { return false; }
        if (System.IO.Path.GetExtension(app.Target).ToLowerInvariant() is ".html" or ".htm" or ".chm" or ".txt" or ".pdf" or ".url") return true;
        // A program that is only there to show something
        if (app.Arguments != "" && System.IO.Path.GetFileName(app.Target).ToLowerInvariant() is "notepad.exe" or "explorer.exe") return true;
        return Directory.Exists(app.Target);
    }

    // ---- Apps from the Store. They have an id, which names their package and the app in it, and no file

    private static List<(string Id, string Name)> _store = [];
    private static DateTime _storeRead;

    /// Asking Windows for them takes it half a second, which is too much for every time the page opens.
    private static List<(string Id, string Name)> StoreApps()
    {
        if (DateTime.UtcNow - _storeRead < TimeSpan.FromMinutes(5)) return _store;
        var found = Shell.StoreApps();
        if (found.Count > 0) (_store, _storeRead) = (found, DateTime.UtcNow);
        return _store;
    }

    private static bool IsStoreId(string target) => target.Contains('!') && !target.Contains('\\');

    /// The id's publisher, which is the same for all that Microsoft makes and for the parts of Windows.
    private static bool IsFromMicrosoft(string id) => id.Contains("_8wekyb3d8bbwe!", StringComparison.OrdinalIgnoreCase) || id.Contains("_cw5n1h2txyewy!", StringComparison.OrdinalIgnoreCase);

    private static AppItem ReadStoreApp(string id, string name) => new(Shell.Apps + id, name, Look(Shell.Apps + id).Icon, id);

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
        if (IsStoreId(target))
        {
            // The package's folder is Name_Version_Kind__Publisher, and the id starts with Name_Publisher
            const string folder = @"\WindowsApps\";
            var at = program.IndexOf(folder, StringComparison.OrdinalIgnoreCase);
            var package = at < 0 ? [] : program[(at + folder.Length)..].Split('\\')[0].Split('_');
            return package.Length == 5 && $"{package[0]}_{package[4]}".Equals(target[..target.IndexOf('!')], StringComparison.OrdinalIgnoreCase);
        }
        if (target.Equals(program, StringComparison.OrdinalIgnoreCase)) return true;
        if (IsHelper(target, program)) return true;
        return System.IO.Path.GetFileName(target).Equals(System.IO.Path.GetFileName(program), StringComparison.OrdinalIgnoreCase)
            && program.StartsWith(System.IO.Path.GetDirectoryName(target) + "\\", StringComparison.OrdinalIgnoreCase);
    }

    /// Some show their windows from a program of their own, such as Steam from steamwebhelper. It lies below the app and carries
    /// its name. The folder alone would not do, as Steam's games are below it too.
    private static bool IsHelper(string target, string program) =>
        System.IO.Path.GetDirectoryName(target) is { Length: > 3 } folder && program.StartsWith(folder + "\\", StringComparison.OrdinalIgnoreCase)
        && !System.IO.Path.GetDirectoryName(program)!.Equals(folder, StringComparison.OrdinalIgnoreCase)
        && target.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)
        && System.IO.Path.GetFileName(program).StartsWith(System.IO.Path.GetFileNameWithoutExtension(target), StringComparison.OrdinalIgnoreCase);

    public static bool Owns(AppItem app, AppWindow window)
    {
        if (app.Items != null) return app.Items.Any(i => Owns(i, window));
        if (window.IsFolder) return System.IO.Path.GetFileName(app.Path) == Explorer;
        if (!Runs(app.Target, window.Program)) return false;
        // A launcher's shortcut to one of its games is not open just because the launcher is
        return app.Arguments == "" || !Items.SelectMany(i => i.Items ?? [i]).Any(i => i.Arguments == "" && i.Target.Equals(app.Target, StringComparison.OrdinalIgnoreCase));
    }

    /// The open windows from front to back, and the apps of those that are not in the Start menu.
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

    /// The app a window belongs to. Null for parts of Windows that are no apps, such as the Start menu itself.
    public static Task<AppItem?> AppOf(AppWindow window, string storeId)
    {
        var items = Items.SelectMany(i => i.Items ?? [i]).ToList();
        var known = items.Find(i => storeId != "" && i.Path.Equals(Shell.Apps + storeId, StringComparison.OrdinalIgnoreCase))
            ?? items.Find(i => i.Arguments == "" && Owns(i, window)) ?? items.Find(i => Owns(i, window));
        var windows = Environment.GetFolderPath(Environment.SpecialFolder.Windows) + "\\";
        if (known != null || storeId != "" || window.Program.StartsWith(windows, StringComparison.OrdinalIgnoreCase)) return Task.FromResult(known);
        return OnOwnThread<AppItem?>(() => Programs.GetOrAdd(window.Program, ReadProgram));
    }

    /// The apps with these paths. Those that are gone are left out.
    public static Task<List<AppItem>> At(List<string> paths)
    {
        var items = Items.SelectMany(i => i.Items ?? [i]).ToList();
        // A program remembered before its app was known by it opens as that app
        AppItem? Known(string path) => items.Find(i => i.Path.Equals(path, StringComparison.OrdinalIgnoreCase)) ?? items.Find(i => i.Arguments == "" && Runs(i.Target, path));
        if (paths.All(p => Known(p) != null)) return Task.FromResult(paths.Select(p => Known(p)!).Distinct().ToList());
        return OnOwnThread(() => paths
            .Select(p => Known(p) ?? (p.EndsWith(".exe", StringComparison.OrdinalIgnoreCase) && File.Exists(p) ? Programs.GetOrAdd(p, ReadProgram) : null))
            .OfType<AppItem>().Distinct().ToList());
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
