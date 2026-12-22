using System.Runtime.InteropServices;
using System.Text;

namespace NotchMusic;

internal static class Native
{
    private const int GwlStyle = -16, GwlExStyle = -20;
    private const int WsCaption = 0x00C00000, WsExToolWindow = 0x80, WsExNoActivate = 0x08000000;

    [StructLayout(LayoutKind.Sequential)]
    private struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(nint window, int index);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(nint window, int index, int value);
    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint window, out Rect rect);
    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint window, uint flags);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassNameW(nint window, StringBuilder name, int size);

    /// Keeps the notch out of Alt+Tab, and the keyboard in the app the user is typing in.
    public static void StayInBackground(nint window) =>
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) | WsExToolWindow | WsExNoActivate);

    /// Whether a video or a game fills the screen the notch is on.
    public static bool IsCoveredByFullScreen(nint notch)
    {
        var front = GetForegroundWindow();
        var monitor = MonitorFromWindow(notch, 2);
        if (front == 0 || front == notch || MonitorFromWindow(front, 2) != monitor) return false;
        var name = new StringBuilder(64);
        GetClassNameW(front, name, name.Capacity);
        if (name.ToString() is "Progman" or "WorkerW") return false; // The desktop
        // A maximized window also fills the screen when the taskbar hides itself, but it keeps its title bar
        if ((GetWindowLongW(front, GwlStyle) & WsCaption) == WsCaption) return false;
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetWindowRect(front, out var r) || !GetMonitorInfoW(monitor, ref info)) return false;
        var m = info.Monitor;
        return r.Left <= m.Left && r.Top <= m.Top && r.Right >= m.Right && r.Bottom >= m.Bottom;
    }
}
