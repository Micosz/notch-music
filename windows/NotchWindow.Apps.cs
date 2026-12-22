using System.ComponentModel;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace NotchMusic;

/// The page that opens apps.
public partial class NotchWindow
{
    private const double AppsHeight = 160, NarrowWidth = 720;

    private List<AppWindow> _windows = [];
    private List<AppItem> _others = [];
    private AppItem? _folder;
    private bool _isLooking, _hasMenu;
    /// Set as a folder opens under the pointer, so a double click does not also start an app in it.
    private DateTime _folderSince;

    private double AppsWidth => Math.Clamp((AppList.Items.Count + _others.Count) * DockWave.Slot + 2 * DockWave.Push + 46, NarrowWidth, ActualWidth - 20);

    private void SetUpApps()
    {
        AppList.Changed += ShowApps;
        AppsBar.Picked += PickApp;
        FolderBar.Picked += PickApp;
        AppsBar.MenuAsked += ShowMenu;
        FolderBar.MenuAsked += ShowMenu;
        _ = LookAtApps();
    }

    private bool IsRunning(AppItem app) => _windows.Any(w => AppList.Owns(app, w));

    private void ShowApps()
    {
        AppsBar.Room = FolderBar.Room = AppsWidth - 28;
        AppsBar.Show(AppList.Items, _others, IsRunning);
        if (_folder != null) ShowFolderApps(_folder);
        if (_page != Page.Apps) return;
        Motion.To(Island, WidthProperty, AppsWidth, Motion.Glide);
    }

    private void ShowFolderApps(AppItem folder) =>
        FolderBar.Show([new AppItem("\\back", "กลับ", AppList.BackIcon), .. folder.Items!], [], IsRunning);

    private void EnterApps(bool drifts)
    {
        _folder = null;
        SwapBars(false);
        ShowApps();
        Apps.IsHitTestVisible = true;
        Motion.Fade(Apps, 1, drifts ? 160 : 0);
        AppsBar.Arrive();
        _ = AppList.Refresh();
        _ = LookAtApps();
    }

    private void LeaveApps(bool drifts)
    {
        Apps.IsHitTestVisible = false;
        Motion.Fade(Apps, 0, drifts ? 120 : 0);
    }

    private void SwapBars(bool isFolder)
    {
        var (shown, hidden) = isFolder ? (FolderBar, AppsBar) : (AppsBar, FolderBar);
        shown.IsHitTestVisible = true;
        hidden.IsHitTestVisible = false;
        Motion.Fade(shown, 1, 0);
        Motion.Fade(hidden, 0, 110);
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
        }
        catch (Exception e) { Debug.WriteLine(e); }
        finally { _isLooking = false; }
    }

    private void PickApp(AppItem app)
    {
        if (DateTime.Now - _folderSince < TimeSpan.FromMilliseconds(300)) return;
        if (app.Path == "\\back") { OpenFolder(null); return; }
        if (app.Items != null) { OpenFolder(app); return; }
        OpenApp(app);
    }

    private void OpenFolder(AppItem? folder)
    {
        _folderSince = DateTime.Now;
        _folder = folder;
        SwapBars(folder != null);
        if (folder == null) { AppsBar.Arrive(); return; }
        FolderBar.Anchor = AppsBar.PointerAt.X;
        ShowFolderApps(folder);
        FolderBar.Arrive();
    }

    /// Brings an open app forward, the next window of it when it is in front already, or starts it.
    private void OpenApp(AppItem app)
    {
        var bar = _folder == null ? AppsBar : FolderBar;
        var open = Native.AppWindows().Where(w => AppList.Owns(app, w)).ToList();
        if (open.Count > 0)
        {
            bar.Bounce(app, 1);
            Native.BringForward((Native.IsInFront(open[0].Handle) ? open[^1] : open[0]).Handle);
            return;
        }
        bar.Bounce(app, 3);
        var path = app.Path;
        // Starting may take a second, and the bounce should not wait for it
        _ = Task.Run(() =>
        {
            try { using var _ = Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }); }
            catch (Win32Exception e) { Debug.WriteLine(e); } // Windows has told the user, or the user declined
        });
    }

    // ---- The menu

    private void ShowMenu(AppItem app)
    {
        var menu = new ContextMenu { PlacementTarget = this };
        void Add(string text, Action action)
        {
            var item = new MenuItem { Header = text };
            item.Click += (_, _) => action();
            menu.Items.Add(item);
        }
        Add("เปิด", () => PickApp(app));
        var open = app.Items != null ? [] : Native.AppWindows().Where(w => AppList.Owns(app, w)).ToList();
        if (open.Count > 0)
        {
            // Lets the app ask about unsaved work first
            Add("ปิดแอป", () => open.ForEach(w => Native.AskToClose(w.Handle)));
            // Explorer is also the desktop and the taskbar
            if (!open[0].IsFolder) Add("บังคับปิด", () => Quit(open));
        }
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
    }

    private void OnMenuClosed(object sender, RoutedEventArgs e)
    {
        _hasMenu = false;
        if (!_isTyping) Native.GiveKeyboardBack(_handle);
        if (!HitArea.IsMouseOver) After(300, CloseUnlessUsed);
    }

    // ---- The two icons above the pages

    private void OnTopTabEnter(object sender, MouseEventArgs e)
    {
        var page = Enum.Parse<Page>((string)((FrameworkElement)sender).Tag);
        After(140, () => Show(page));
    }

    private void OnTopTabLeave(object sender, MouseEventArgs e) { if (HitArea.IsMouseOver) _hover.Stop(); }
    private void OnTopTabClick(object sender, RoutedEventArgs e) { _hover.Stop(); Show(Enum.Parse<Page>((string)((FrameworkElement)sender).Tag)); }
}
