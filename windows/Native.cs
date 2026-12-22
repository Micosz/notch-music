using System.Runtime.InteropServices;
using System.Text;

namespace NotchMusic;

internal static class Native
{
    private const int GwlStyle = -16, GwlExStyle = -20;
    private const int WsCaption = 0x00C00000, WsExToolWindow = 0x80, WsExTransparent = 0x20, WsExNoActivate = 0x08000000;

    private const int DwmCloaked = 14;
    private const uint SwpNoSize = 1, SwpNoZOrder = 4, SwpNoActivate = 0x10;

    private delegate bool OnMonitor(nint monitor, nint device, nint rect, nint data);
    private delegate bool OnWindow(nint window, nint data);

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(nint window, int index);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(nint window, int index, int value);
    [DllImport("user32.dll")] private static extern bool EnumDisplayMonitors(nint device, nint clip, OnMonitor action, nint data);
    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] private static extern bool EnumWindows(OnWindow action, nint data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(nint window);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(nint window, int attribute, out int value, int size);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint window, out Rect rect);
    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint window, uint flags);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassNameW(nint window, StringBuilder name, int size);

    /// Keeps the notch out of Alt+Tab, and the keyboard in the app the user is typing in.
    public static void StayInBackground(nint window) =>
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) | WsExToolWindow | WsExNoActivate);

    private static nint _typedBefore;

    /// Windows may refuse this for a mere hover. A click in the box then does it, as the window no longer declines it.
    public static void TakeKeyboard(nint window)
    {
        var front = GetForegroundWindow();
        if (front != window) _typedBefore = front;
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) & ~WsExNoActivate);
        SetForegroundWindow(window);
    }

    /// Back to the app the user was typing in, unless they already went elsewhere.
    public static void GiveKeyboardBack(nint window)
    {
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) | WsExNoActivate);
        if (GetForegroundWindow() == window && _typedBefore != 0) SetForegroundWindow(_typedBefore);
    }

    public static List<nint> Monitors()
    {
        var found = new List<nint>();
        EnumDisplayMonitors(0, 0, (monitor, _, _, _) => { found.Add(monitor); return true; }, 0);
        return found;
    }

    /// Puts a window at the top centre of a monitor. In real pixels, as monitors may differ in scale.
    public static void PlaceAtTop(nint window, nint monitor, double width, double height)
    {
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfoW(monitor, ref info)) return;
        var m = info.Monitor;
        // On the monitor first: only then does the window have that monitor's scale
        SetWindowPos(window, 0, m.Left, m.Top, 0, 0, SwpNoSize | SwpNoZOrder | SwpNoActivate);
        var scale = GetDpiForWindow(window) / 96.0;
        var (w, h) = ((int)(width * scale), (int)(height * scale));
        SetWindowPos(window, 0, (m.Left + m.Right - w) / 2, m.Top, w, h, SwpNoZOrder | SwpNoActivate);
    }

    /// Whether a video or a game fills a monitor. Looks at every window, as the user may be typing on the other monitor.
    public static bool IsFullScreen(nint monitor)
    {
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfoW(monitor, ref info)) return false;
        var isFull = false;
        // From the front to the back. The first window that fills the monitor decides.
        EnumWindows((window, _) =>
        {
            if (!IsWindowVisible(window) || MonitorFromWindow(window, 2) != monitor) return true;
            // Overlays such as those of graphics drivers are clear and lie over everything
            if ((GetWindowLongW(window, GwlExStyle) & (WsExToolWindow | WsExNoActivate | WsExTransparent)) != 0) return true;
            if (DwmGetWindowAttribute(window, DwmCloaked, out var cloaked, 4) == 0 && cloaked != 0) return true;
            if (!GetWindowRect(window, out var r) || !Covers(r, info.Work)) return true;
            var name = new StringBuilder(64);
            GetClassNameW(window, name, name.Capacity);
            // A maximized window also fills the screen when the taskbar hides itself, but it keeps its title bar
            isFull = name.ToString() is not ("Progman" or "WorkerW") && Covers(r, info.Monitor)
                && (GetWindowLongW(window, GwlStyle) & WsCaption) != WsCaption;
            return false;
        }, 0);
        return isFull;
    }

    private static bool Covers(Rect r, Rect area) =>
        r.Left <= area.Left && r.Top <= area.Top && r.Right >= area.Right && r.Bottom >= area.Bottom;
}
