using System.ComponentModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace NotchMusic;

/// The page that opens apps.
public partial class NotchWindow
{
    private const double BelowTabs = 34, AppsRoom = 1420;

    private List<AppWindow> _windows = [];
    private List<AppItem> _others = [];
    private AppItem? _folder;
    private bool _isLooking, _hasMenu;
    /// Opens and closes folders a moment after the pointer came to an icon, so passing by does nothing.
    private readonly DispatcherTimer _folderHover = new();
    private AppItem? _folderTarget;
    /// The app whose windows are shown below the bar.
    private AppItem? _shown;

    private int AppCount => AppList.Items.Count + _others.Count + 1;
    private double AppsWidth => Math.Clamp(DockGrid.For(AppCount, AppsBar.Room).Width + 60, NotchShape.Strip, ActualWidth - 40);
    private double BarHeight => Math.Max(126, DockGrid.For(AppCount, AppsBar.Room).Height + 60);
    private double AppsHeight => BelowTabs + BarHeight + (_folder != null ? FolderBar.Height : _shown != null ? WindowArea.FullHeight : 0);

    // An open folder is a part of the notch's outline, and may still be there a moment after it closed
    private bool _hasDrop;
    private static readonly DependencyProperty DropLeftProperty = DropSide("DropLeft"), DropRightProperty = DropSide("DropRight");
    private static DependencyProperty DropSide(string name) => DependencyProperty.Register(
        name, typeof(double), typeof(NotchWindow), new PropertyMetadata(0.0, (window, _) => ((NotchWindow)window).Reshape()));

    private NotchShape.Drop? DropNow(double width, double height)
    {
        var top = _page switch { Page.Home => HomeHeight, Page.Sound => SoundHeight, _ => BelowTabs + BarHeight };
        if (_folder == null && _shown == null && height <= top + 1) _hasDrop = false;
        // Its sides are measured in the page, which is wider than the island on the way
        var from = (Open.Width - width) / 2;
        return _hasDrop ? new(top, (double)GetValue(DropLeftProperty) - from, (double)GetValue(DropRightProperty) - from) : null;
    }

    private void SetUpApps()
    {
        AppsBar.Room = FolderBar.Room = Math.Min(AppsRoom, Width - 100);
        AppList.Changed += ShowApps;
        RecentApps.Changed += ShowRecentApps;
        ShowRecentApps();
        AppsBar.PointedAt += PointAt;
        _folderHover.Tick += (_, _) => { _folderHover.Stop(); if (_folderTarget is { Items: null }) ShowWindowsOf(_folderTarget); else OpenFolder(_folderTarget); };
        WindowArea.Picked += GoTo;
        WindowArea.Resized += () => { if (_shown != null && _page == Page.Apps) Motion.To(Island, HeightProperty, AppsHeight, Motion.Glide); };
        AppsBar.Picked += PickApp;
        FolderBar.Picked += PickApp;
        AppsBar.DragStarted += () => { _folderHover.Stop(); OpenFolder(null); };
        AppsBar.Moved += OnAppMoved;
        FolderBar.Moved += (_, apps) => { Panel.SetZIndex(FolderArea, 0); AppList.SaveOrder(apps.Select(a => a.Path)); };
        AppsBar.Takes = (app, taker) => app != AppList.Adder && taker != AppList.Adder && taker.Path != _folder?.Path && (app.Items == null || taker.Items != null);
        AppsBar.DroppedOn += PutTogether;
        // Before the icons above, which it is carried over
        FolderBar.DragStarted += () => { _folderHover.Stop(); Panel.SetZIndex(FolderArea, 1); };
        FolderBar.CarriedOut += OnCarriedOut;
        foreach (var bar in new[] { AppsBar, FolderBar })
        {
            bar.MenuAsked += ShowMenu;
            bar.CanClose = app => _windows.Where(w => AppList.Owns(app, w)).ToList() is { Count: > 0 } open && !open.Any(w => Native.IsOutOfReach(w.Process));
            bar.CloseAsked += CloseApp;
        }
        _ = LookAtApps();
    }

    private bool IsRunning(AppItem app) => _windows.Any(w => AppList.Owns(app, w));

    private void OnAppMoved(AppItem moved, List<AppItem> apps)
    {
        apps.Remove(AppList.Adder);
        if (moved == AppList.Adder) { ShowApps(); return; } // Back to the end
        // An open app put among those that stay wants to stay too
        var isKept = _others.Contains(moved) && apps.SkipWhile(a => a != moved).Skip(1).Any(a => !_others.Contains(a));
        AppList.SaveOrder(apps.Where(a => !_others.Contains(a) || (isKept && a == moved)).Select(a => a.Path));
        if (isKept) _ = AppList.Keep(moved.Path, true);
    }

    /// An app let go on a folder goes into it. On another app, the two make a new folder.
    private void PutTogether(AppItem app, AppItem taker)
    {
        // Only those in the row's own list can be in a folder
        foreach (var open in new[] { app, taker }.Where(_others.Contains).ToList()) _ = AppList.Keep(open.Path, true);
        if (taker.Items != null) { AppList.Put([app], taker.Path); return; }
        var name = AppList.NewFolder();
        AppList.Put([taker, app], name);
        // Once the mouse is done with the icon
        Dispatcher.InvokeAsync(() => AskName(name), DispatcherPriority.Background);
    }

    /// An app on its way out of the open folder, over the row above.
    private void OnCarriedOut(AppItem app, Point at, bool isLetGo)
    {
        var isAbove = AppsBar.PointFromScreen(at).Y < AppsBar.ActualHeight;
        var (taker, before) = AppsBar.Aim(isAbove ? app : null, at);
        if (!isLetGo) return;
        AppsBar.Aim(null, at);
        Panel.SetZIndex(FolderArea, 0);
        if (taker != null) { PutTogether(app, taker); return; }
        var row = AppList.Items.Select(i => i.Path).ToList();
        row.Insert(Math.Min(before, row.Count), app.Path);
        AppList.Put([app], "");
        // The folder may be gone with it, and its last app in the row in its place
        var now = AppList.Items.Select(i => i.Path).ToList();
        if (row.All(p => now.Contains(p, StringComparer.OrdinalIgnoreCase))) { AppList.SaveOrder(row); return; }
        now.Remove(app.Path);
        now.Insert(Math.Min(before, now.Count), app.Path);
        AppList.SaveOrder(now);
    }

    private void AskName(string folder)
    {
        if (AppList.Items.Find(i => i.Path == folder) is not { Items: not null } item) return;
        _hasMenu = true;
        Native.TakeKeyboard(_handle);
        try { if (NameBox.Ask(this, item.Name) is { } name) AppList.Rename(item, name); }
        finally
        {
            _hasMenu = false;
            if (!_isTyping) Native.GiveKeyboardBack(_handle);
            if (!HitArea.IsMouseOver) After(600, CloseUnlessUsed);
        }
    }

    private void ShowApps()
    {
        // One that was just kept is in both until the open apps are looked at again
        _others.RemoveAll(o => AppList.IsKept(o.Path) && AppList.Items.Any(i => i.Path.Equals(o.Path, StringComparison.OrdinalIgnoreCase)));
        AppsBar.Height = BarHeight;
        AppsBar.Show([.. AppList.Items, .. _others, AppList.Adder], IsRunning);
        if (_folder != null) OpenFolder(AppList.Items.Find(i => i.Path == _folder.Path), isUpdate: true);
        if (_page != Page.Apps) return;
        Motion.To(Island, WidthProperty, AppsWidth, Motion.Close);
        Motion.To(Island, HeightProperty, AppsHeight, Motion.Close);
    }

    private void EnterApps(bool drifts)
    {
        OpenFolder(null);
        ShowApps();
        Apps.IsHitTestVisible = true;
        Motion.Fade(Apps, 1, drifts ? 160 : 0);
        AppsBar.Arrive();
        _ = AppList.Refresh();
        _ = LookAtApps();
    }

    private void LeaveApps(bool drifts)
    {
        _folderHover.Stop();
        OpenFolder(null);
        Apps.IsHitTestVisible = false;
        Motion.Fade(Apps, 0, drifts ? 120 : 0);
    }

    /// Which apps are open. Only asked while the page shows.
    private async Task LookAtApps()
    {
        if (_isLooking) return;
        _isLooking = true;
        try
        {
            var (windows, others) = await AppList.Running();
            var isSame = windows.Select(w => w.Program).ToHashSet().SetEquals(_windows.Select(w => w.Program)) && others.SequenceEqual(_others);
            (_windows, _others) = (windows, others);
            if (!isSame) ShowApps();
            // One of the windows shown closed, or another opened
            if (_shown != null && !_hasMenu && !WindowsToShow(_shown).Select(w => w.Handle).ToHashSet().SetEquals(WindowArea.Handles)) ShowWindowsOf(_shown);
        }
        catch (Exception e) { Debug.WriteLine(e); }
        finally { _isLooking = false; }
    }

    private void PickApp(AppItem app) => PickApp(app, folds: true);

    private void PickApp(AppItem app, bool folds)
    {
        if (app == AppList.Adder) { Dispatcher.InvokeAsync(AddByHand); return; }
        if (app.Items == null) { OpenApp(app, folds); return; }
        _folderHover.Stop();
        OpenFolder(app == _folder ? null : app);
    }

    // ---- The recent ones, on the first page

    private void ShowRecentApps()
    {
        if (RecentAppIcons.ItemsSource is List<AppItem> shown && shown.SequenceEqual(RecentApps.Items)) return;
        RecentAppIcons.ItemsSource = RecentApps.Items;
        RecentAppsArea.Visibility = RecentApps.Items.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        if (_page == Page.Home) ArriveItems(RecentAppIcons);
    }

    private void OnRecentApp(object sender, MouseButtonEventArgs e)
    {
        if (sender is not FrameworkElement { DataContext: AppItem app } icon) return;
        OpenApp(app, folds: true, new Rect(icon.PointToScreen(new Point(0, 0)), icon.PointToScreen(new Point(icon.ActualWidth, icon.ActualHeight))));
    }

    private void OnClearRecentApps(object sender, RoutedEventArgs e) => RecentApps.Clear();

    private static bool _isAdding;

    /// Lets the user choose a program that is in no Start menu, and puts a shortcut to it there.
    private async Task AddByHand()
    {
        if (_isAdding) return;
        _isAdding = true;
        try
        {
            var dialog = new Microsoft.Win32.OpenFileDialog
            {
                Title = "เลือกโปรแกรมที่จะเพิ่มใน notch", Filter = "โปรแกรมและ shortcut|*.exe;*.lnk;*.url;*.bat;*.cmd",
                // The shortcut itself, as it may start the program in a way of its own
                DereferenceLinks = false,
            };
            Show(Page.Closed); // It would lie over the dialog
            Native.TakeKeyboard(_handle); // Or Windows opens the dialog behind the other windows
            bool isChosen;
            try { isChosen = dialog.ShowDialog() == true; }
            finally { Native.GiveKeyboardBack(_handle); }
            if (!isChosen) return;
            var path = AppList.Find(dialog.FileName)?.Path ?? await AppList.AddShortcut(dialog.FileName);
            Show(Page.Apps);
            if (AppList.Find(path) is { } added)
            {
                if (AppList.Items.Find(i => i.Items?.Contains(added) == true) is { } folder) OpenFolder(folder);
                AppsBar.Bounce(added, 3);
                FolderBar.Bounce(added, 3);
            }
            if (!HitArea.IsMouseOver) After(3500, CloseUnlessUsed);
        }
        catch (Exception e) { Debug.WriteLine(e); }
        finally { _isAdding = false; }
    }

    private void PointAt(AppItem? app)
    {
        _folderHover.Stop();
        // Nothing: the pointer may be on its way down into the folder
        if (app == null || app == _folder || app.Path == _shown?.Path) return;
        _folderTarget = app.Items != null || WindowsToShow(app).Count > 0 ? app : null;
        var isOpen = _folder != null || _shown != null;
        if (_folderTarget == null && !isOpen) return;
        // Longer to close than to open, as the way down can lead over the next icon
        _folderHover.Restart(_folderTarget == null || _shown != null ? 450 : 220);
    }

    /// Drops a folder's apps out below the bar, or takes them away.
    private void OpenFolder(AppItem? folder, bool isUpdate = false)
    {
        _shown = null;
        WindowArea.IsHitTestVisible = false;
        Motion.Fade(WindowArea, 0, 120);
        _folder = folder;
        AppsBar.Hold(folder);
        FolderArea.IsHitTestVisible = folder != null;
        if (folder == null) Motion.Fade(FolderArea, 0, 120);
        else
        {
            if (!isUpdate) FolderBar.Anchor = AppsBar.WhereIs(folder);
            FolderArea.Margin = new Thickness(0, BarHeight, 0, 0);
            FolderBar.Height = DockGrid.For(folder.Items!.Count, FolderBar.Room).Height + 46;
            FolderArea.Height = FolderBar.Height;
            FolderBar.Show(folder.Items!, IsRunning);
            ReachDown(FolderBar.Extent);
            Motion.Fade(FolderArea, 1, 160);
            if (!isUpdate) FolderBar.Arrive(drops: true);
        }
        if (_page == Page.Apps && !isUpdate)
            Motion.To(Island, HeightProperty, AppsHeight, Motion.Glide);
    }

    /// Widens the outline below the bar for what drops out of it.
    private void ReachDown((double Left, double Right) sides)
    {
        var time = _hasDrop ? Motion.Glide.Duration : TimeSpan.Zero;
        _hasDrop = true;
        Motion.Run(this, DropLeftProperty, sides.Left, time, Motion.Glide);
        Motion.Run(this, DropRightProperty, sides.Right, time, Motion.Glide);
    }

    /// Those there is something to choose from: several windows, or a browser's tabs.
    private List<AppWindow> WindowsToShow(AppItem app)
    {
        var open = _windows.Where(w => AppList.Owns(app, w)).ToList();
        return open.Count > 1 || (open.Count == 1 && Tabs.IsBrowser(open[0].Program)) ? open : [];
    }

    /// Drops the app's windows out below the bar, or takes them away when there is nothing to choose from any more.
    private void ShowWindowsOf(AppItem app)
    {
        var windows = WindowsToShow(app);
        OpenFolder(null);
        if (windows.Count == 0 || _page != Page.Apps) return;
        _shown = app;
        AppsBar.Hold(app);
        var side = (Open.Width - AppsWidth) / 2;
        WindowArea.Margin = new Thickness(0, BarHeight, 0, 0);
        WindowArea.Room = Apps.Height - BarHeight;
        // Always in the same order, or the boxes would change places whenever another window comes forward
        ReachDown(WindowArea.Show([.. windows.OrderBy(w => w.Handle)], AppsBar.WhereIs(app), side, side + AppsWidth));
        WindowArea.IsHitTestVisible = true;
        Motion.Fade(WindowArea, 1, 160);
        Motion.To(Island, HeightProperty, AppsHeight, Motion.Glide);
    }

    private async void GoTo(AppWindow window, BrowserTab? tab)
    {
        Show(Page.Closed); // Out of the way of what was asked for
        if (tab != null) await Task.Run(tab.Select);
        Native.BringForward(window.Handle);
    }

    /// The windows that a click folded, from front to back, so that the next click brings back the same ones. For the notches of all monitors.
    private static readonly Dictionary<string, List<nint>> Folded = [];

    /// Starts an app or brings it forward. Folds it away when it is in front already, as the taskbar does.
    private void OpenApp(AppItem app, bool folds, Rect? from = null)
    {
        var open = OpenOf(app);
        var isOutOfReach = open.Any(w => Native.IsOutOfReach(w.Process));
        if (isOutOfReach && open.Find(w => !Native.IsFolded(w.Handle)) is { } seen)
        {
            Bounce(1);
            Native.BringForward(seen.Handle);
            return;
        }
        // One that is folded and out of reach, such as Task Manager, comes back by itself when it is started again
        if (open.Count > 0 && !isOutOfReach)
        {
            var windows = open.Select(w => w.Handle).ToList();
            // Which of them is the user's to say
            if (folds && windows.Count > 1) { ShowWindows(app, open); return; }
            // Still on its way from the last click
            if (windows.Any(Swoop.IsMoving)) return;
            var icon = from ?? (_folder?.Items?.Contains(app) == true ? FolderBar : AppsBar).OnScreen(app);
            var shown = windows.Where(w => !Native.IsFolded(w)).ToList();
            var front = shown.Find(Native.IsInFront);
            if (front != 0 && folds)
            {
                Folded[app.Path] = shown;
                var order = shown.OrderBy(w => w != front).ToList();
                Move(order, true, () => Native.Fold(order));
                _ = BounceLater();
                return;
            }
            Bounce(1);
            if (shown.Count > 0) { Native.BringForward(front != 0 ? front : shown[0]); return; }
            var back = Folded.GetValueOrDefault(app.Path, []).Where(windows.Contains).DefaultIfEmpty(windows[0]).ToList();
            Move(back, false, () => { foreach (var window in Enumerable.Reverse(back)) Native.BringForward(window); });
            return;

            void Move(List<nint> which, bool isFolding, Action move)
            {
                if (icon is { } place && Swoop.Suits(which)) Swoop.Start(which, place, [.. Application.Current.Windows.OfType<NotchWindow>().Select(w => w._handle)], isFolding, move);
                else move();
            }
            // As the window lands in it
            async Task BounceLater() { await Task.Delay(Swoop.Length - 40); Bounce(1); }
        }
        Bounce(3);
        var path = app.Path;
        void Bounce(int times) { AppsBar.Bounce(app, times); FolderBar.Bounce(app, times); }
        // Starting may take a second, and the bounce should not wait for it
        _ = Task.Run(() =>
        {
            try { using var _ = Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }); }
            catch (Win32Exception e) { Debug.WriteLine(e); } // Windows has told the user, or the user declined
        });
    }

    // ---- The windows of one app

    /// Closes the app's window. With several, the user says which.
    private void CloseApp(AppItem app)
    {
        var open = OpenOf(app);
        if (open.Count > 1) ShowWindows(app, open);
        else if (open.Count == 1) Close(open);
    }

    private static List<AppWindow> OpenOf(AppItem app) => Native.AppWindows().Where(w => AppList.Owns(app, w)).ToList();

    /// Lets the app ask about unsaved work first. One that is still there after a moment does so, and has to be seen.
    private async void Close(List<AppWindow> windows)
    {
        windows.ForEach(w => Native.AskToClose(w.Handle));
        await Task.Delay(1200);
        var left = Native.AppWindows().Find(o => windows.Any(w => w.Handle == o.Handle && w.Process == o.Process));
        if (left != null && !Native.IsInFront(left.Handle)) Native.BringForward(left.Handle);
        if (_page == Page.Apps) _ = LookAtApps();
    }

    /// A line for each window, as the taskbar shows them. A click brings it forward, its button closes it.
    private void ShowWindows(AppItem app, List<AppWindow> windows)
    {
        var menu = new ContextMenu { PlacementTarget = this };
        var left = windows.ToList();
        void Add(object header, Action action)
        {
            var item = new MenuItem { Header = header };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        foreach (var window in windows)
        {
            var line = new WindowLine(Native.TitleOf(window.Handle), app.Icon, Native.IsInFront(window.Handle), Native.IsFolded(window.Handle));
            Add(line, () => Native.BringForward(window.Handle));
            var item = menu.Items[^1];
            line.Closed += () =>
            {
                menu.Items.Remove(item);
                left.Remove(window);
                if (left.Count == 0) menu.IsOpen = false;
                Close([window]);
            };
        }
        if (windows.Any(w => !Native.IsFolded(w.Handle)))
            Add("ย่อทั้งหมด", () => Native.Fold(left.Where(w => !Native.IsFolded(w.Handle)).OrderBy(w => !Native.IsInFront(w.Handle)).Select(w => w.Handle)));
        Add("ปิดทั้งหมด", () => Close(left));
        OpenMenu(menu);
    }

    // ---- The menu

    private void ShowMenu(AppItem app)
    {
        if (app == AppList.Adder) return;
        var menu = new ContextMenu { PlacementTarget = this };
        void Add(string text, Action action)
        {
            var item = new MenuItem { Header = text };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        if (app.Items == null || app != _folder) Add("เปิด", () => PickApp(app, folds: false));
        var open = app.Items != null ? [] : OpenOf(app);
        if (open.Count > 0)
        {
            // Lets the app ask about unsaved work first
            if (!open.Any(w => Native.IsOutOfReach(w.Process))) Add("ปิดแอป", () => Close(open));
            // Explorer is also the desktop and the taskbar
            if (!open[0].IsFolder) Add("บังคับปิด", () => Quit(open));
        }
        if (_others.Contains(app)) Add("เก็บไว้ในแถบ", () => _ = AppList.Keep(app.Path, true));
        if (AppList.IsOnlyKept(app.Path)) Add("เอาออกจากแถบ", () => _ = AppList.Keep(app.Path, false));
        if (AppList.IsAdded(app.Path)) Add("ลบ shortcut ที่เพิ่มไว้", () => _ = AppList.DeleteShortcut(app.Path));
        if (app.Items != null)
        {
            Add("เปลี่ยนชื่อ", () => Dispatcher.InvokeAsync(() => AskName(app.Path), DispatcherPriority.Background));
            Add("แยกออกมาทั้งหมด", () => AppList.Put([app], ""));
        }
        else if (_folder?.Items?.Contains(app) == true) Add("เอาออกจากโฟลเดอร์", () => AppList.Put([app], ""));
        if (menu.Items.Count > 0) OpenMenu(menu);
    }

    private void OpenMenu(ContextMenu menu)
    {
        menu.Opened += OnMenuOpened;
        menu.Closed += OnMenuClosed;
        menu.IsOpen = true;
    }

    private static void Quit(List<AppWindow> windows)
    {
        foreach (var window in windows.DistinctBy(w => w.Process))
            try
            {
                using var process = Process.GetProcessById((int)window.Process);
                // The number may belong to another program by now
                if (Native.ProgramOf(window.Process) == window.Program) process.Kill();
            }
            catch (Exception e) when (e is ArgumentException or InvalidOperationException or Win32Exception) { Debug.WriteLine(e); }
    }

    /// The notch stays open under its menu. A click elsewhere only closes the menu of an app that is in front.
    private void OnMenuOpened(object sender, RoutedEventArgs e)
    {
        _hasMenu = true;
        Native.TakeKeyboard(_handle);
        // Taking the keyboard lifts the notch above everything, its own menu included
        if (PresentationSource.FromVisual((Visual)sender) is HwndSource menu) Native.PutOnTop(menu.Handle);
    }

    private void OnMenuClosed(object sender, RoutedEventArgs e)
    {
        _hasMenu = false;
        if (!_isTyping) Native.GiveKeyboardBack(_handle);
        if (!HitArea.IsMouseOver) After(300, CloseUnlessUsed);
    }

    // ---- The icons above the pages

    private static T TagOf<T>(object sender) where T : struct => Enum.Parse<T>((string)((FrameworkElement)sender).Tag);

    private void OnTopTabEnter(object sender, MouseEventArgs e)
    {
        var page = TagOf<Page>(sender);
        After(140, () => Show(page));
    }

    private void OnTopTabLeave(object sender, MouseEventArgs e) 
    {
        if (!HitArea.IsMouseOver) return;
        _hover.Stop();
        LeaveList(); // It was on its way out of the list, and only passed by here
    }
    private void OnTopTabClick(object sender, RoutedEventArgs e) { _hover.Stop(); Show(TagOf<Page>(sender)); }
}
