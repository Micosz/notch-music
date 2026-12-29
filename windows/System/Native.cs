using System.Runtime.InteropServices;
using System.Text;

namespace NotchMusic;

internal static class Native
{
    internal const int GwlExStyle = -20;
    private const int WsExTransparent = 0x20, WsExToolWindow = 0x80, WsExNoActivate = 0x08000000;

    private const int DwmCloaked = 14;
    private const uint SwpNoSize = 1, SwpNoZOrder = 4, SwpNoActivate = 0x10;

    private delegate bool OnMonitor(nint monitor, nint device, nint rect, nint data);
    private delegate bool OnWindow(nint window, nint data);

    [StructLayout(LayoutKind.Sequential)]
    internal struct Rect { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    internal struct MonitorInfo { public int Size; public Rect Monitor, Work; public uint Flags; }

    [DllImport("user32.dll")] internal static extern int GetWindowLongW(nint window, int index);
    [DllImport("user32.dll")] internal static extern int SetWindowLongW(nint window, int index, int value);
    [DllImport("user32.dll")] private static extern bool EnumDisplayMonitors(nint device, nint clip, OnMonitor action, nint data);
    [DllImport("user32.dll")] private static extern nint GetForegroundWindow();
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(nint window);
    [DllImport("user32.dll")] private static extern bool EnumWindows(OnWindow action, nint data);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(nint window);
    [DllImport("user32.dll")] private static extern uint GetDpiForWindow(nint window);
    [DllImport("user32.dll")] private static extern bool SetWindowPos(nint window, nint after, int x, int y, int width, int height, uint flags);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(nint window, int attribute, out int value, int size);
    [DllImport("user32.dll")] internal static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassNameW(nint window, StringBuilder name, int size);

    /// Keeps the notch out of Alt+Tab, and the keyboard in the app the user is typing in.
    public static void StayInBackground(nint window) =>
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) | WsExToolWindow | WsExNoActivate);

    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);

    /// Also while another app has the keyboard.
    public static bool IsControlDown => GetAsyncKeyState(0x11) < 0;

    /// Lets the pointer through to what is below the window, or not.
    public static void LetPointerThrough(nint window, bool lets)
    {
        var style = GetWindowLongW(window, GwlExStyle);
        var wanted = lets ? style | WsExTransparent : style & ~WsExTransparent;
        if (wanted != style) SetWindowLongW(window, GwlExStyle, wanted);
    }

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

    /// Puts a window at the top centre of a monitor, no wider than the monitor. In real pixels, as monitors may differ in scale.
    public static void PlaceAtTop(nint window, nint monitor, double width, double height)
    {
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfoW(monitor, ref info)) return;
        var m = info.Monitor;
        // On the monitor first: only then does the window have that monitor's scale
        SetWindowPos(window, 0, m.Left, m.Top, 0, 0, SwpNoSize | SwpNoZOrder | SwpNoActivate);
        var scale = GetDpiForWindow(window) / 96.0;
        var (w, h) = (Math.Min((int)(width * scale), m.Right - m.Left), (int)(height * scale));
        SetWindowPos(window, 0, (m.Left + m.Right - w) / 2, m.Top, w, h, SwpNoZOrder | SwpNoActivate);
    }

    public static nint FrontWindow => GetForegroundWindow();

    public static void PutOnTop(nint window)
    {
        const int topmost = -1;
        const uint noMove = 2;
        SetWindowPos(window, topmost, 0, 0, 0, 0, SwpNoSize | noMove | SwpNoActivate);
    }

    // ---- Other apps' windows

    [DllImport("user32.dll")] private static extern nint GetWindow(nint window, uint relation);
    [DllImport("user32.dll")] private static extern int GetWindowTextLengthW(nint window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetWindowTextW(nint window, StringBuilder text, int size);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(nint window, out uint process);
    [DllImport("user32.dll")] private static extern nint GetAncestor(nint window, uint which);
    [DllImport("user32.dll")] private static extern bool IsZoomed(nint window);
    [DllImport("user32.dll")] private static extern bool GetWindowRect(nint window, out Rect rect);
    [DllImport("user32.dll")] internal static extern nint MonitorFromWindow(nint window, uint otherwise);
    [DllImport("user32.dll")] private static extern bool IsIconic(nint window);
    [DllImport("user32.dll")] private static extern bool ShowWindowAsync(nint window, int how);
    [DllImport("user32.dll")] private static extern bool PostMessageW(nint window, uint message, nint a, nint b);
    [DllImport("kernel32.dll")] private static extern nint OpenProcess(uint access, bool inherits, uint process);
    [DllImport("advapi32.dll")] private static extern bool OpenProcessToken(nint process, uint access, out nint token);
    [DllImport("advapi32.dll")] private static extern bool GetTokenInformation(nint token, int kind, out int value, int size, out int length);
    [DllImport("kernel32.dll")] private static extern bool CloseHandle(nint handle);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern int GetApplicationUserModelId(nint process, ref int length, StringBuilder id);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern nint FindWindowExW(nint parent, nint after, string kind, string? title);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern bool QueryFullProcessImageNameW(nint process, uint flags, StringBuilder path, ref int size);

    /// The windows the taskbar would show, from front to back.
    public static List<AppWindow> AppWindows()
    {
        var found = new List<AppWindow>();
        var programs = new Dictionary<uint, string>();
        EnumWindows((window, _) =>
        {
            const int owner = 4, appWindow = 0x40000;
            var style = GetWindowLongW(window, GwlExStyle);
            if (!IsWindowVisible(window) || GetWindowTextLengthW(window) == 0) return true;
            if ((style & appWindow) == 0 && ((style & (WsExToolWindow | WsExNoActivate)) != 0 || GetWindow(window, owner) != 0)) return true;
            if (DwmGetWindowAttribute(window, DwmCloaked, out var cloaked, 4) == 0 && cloaked != 0) return true;
            GetWindowThreadProcessId(window, out var process);
            if (!programs.TryGetValue(process, out var program)) programs[process] = program = ProgramOf(process);
            var name = new StringBuilder(64);
            GetClassNameW(window, name, name.Capacity);
            var isFolder = name.ToString() == "CabinetWClass";
            // The rest of Explorer is the desktop. Store apps all share one frame, which says nothing about the app
            var file = System.IO.Path.GetFileName(program).ToLowerInvariant();
            if (program == "" || (file == "explorer.exe" && !isFolder) || file == "applicationframehost.exe") return true;
            found.Add(new AppWindow(window, process, program, isFolder));
            return true;
        }, 0);
        return found;
    }

    /// Whose window this is, and the app's id when it is from the Store. Null for the desktop, the notch and what is no app's.
    public static (AppWindow Window, string StoreId)? AppOf(nint window)
    {
        const uint rootOwner = 3;
        window = GetAncestor(window, rootOwner);
        if (window == 0 || !IsWindowVisible(window) || GetWindowTextLengthW(window) == 0) return null;
        GetWindowThreadProcessId(window, out var process);
        var program = ProgramOf(process);
        // Store apps share one frame, and the app itself is a window in it
        if (System.IO.Path.GetFileName(program).Equals("ApplicationFrameHost.exe", StringComparison.OrdinalIgnoreCase))
        {
            var inside = FindWindowExW(window, 0, "Windows.UI.Core.CoreWindow", null);
            if (inside == 0) return null;
            GetWindowThreadProcessId(inside, out process);
            program = ProgramOf(process);
        }
        if (program == "" || process == Environment.ProcessId) return null;
        var name = new StringBuilder(64);
        GetClassNameW(window, name, name.Capacity);
        var isFolder = name.ToString() == "CabinetWClass";
        // The rest of Explorer is the desktop and the taskbar
        if (!isFolder && System.IO.Path.GetFileName(program).Equals("explorer.exe", StringComparison.OrdinalIgnoreCase)) return null;
        return (new AppWindow(window, process, program, isFolder), StoreIdOf(process));
    }

    private static string StoreIdOf(uint process)
    {
        const uint limited = 0x1000;
        var handle = OpenProcess(limited, false, process);
        if (handle == 0) return "";
        var id = new StringBuilder(256);
        var length = id.Capacity;
        var isStore = GetApplicationUserModelId(handle, ref length, id) == 0;
        CloseHandle(handle);
        return isStore ? id.ToString() : "";
    }

    /// Whether a window fills this monitor, full screen or maximized, and so has something of its own where the notch is.
    public static bool IsFilled(nint monitor)
    {
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetMonitorInfoW(monitor, ref info)) return false;
        var (isFilled, m) = (false, info.Monitor);
        EnumWindows((window, _) =>
        {
            if (!IsWindowVisible(window) || IsIconic(window) || MonitorFromWindow(window, 0) != monitor) return true;
            // Not the desktop, nor what other programs lay over the screen
            if ((GetWindowLongW(window, GwlExStyle) & (WsExToolWindow | WsExNoActivate)) != 0) return true;
            if (DwmGetWindowAttribute(window, DwmCloaked, out var cloaked, 4) == 0 && cloaked != 0) return true;
            isFilled = IsZoomed(window) || Covers(window, m);
            return !isFilled;
        }, 0);
        return isFilled;
    }

    private static bool Covers(nint window, Rect m) =>
        GetWindowRect(window, out var w) && w.Left <= m.Left && w.Top <= m.Top && w.Right >= m.Right && w.Bottom >= m.Bottom;

    /// Whether the window in front is full screen on this monitor, such as a game.
    public static bool IsFullScreen(nint monitor)
    {
        const int gwlStyle = -16, sizeFrame = 0x40000;
        var front = GetForegroundWindow();
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (front == 0 || MonitorFromWindow(front, 0) != monitor || !GetMonitorInfoW(monitor, ref info)) return false;
        // Not the desktop, which has the size of the screen too
        if ((GetWindowLongW(front, GwlExStyle) & (WsExToolWindow | WsExNoActivate)) != 0) return false;
        // A maximized window covers a monitor without a taskbar, but keeps the frame of a window
        return Covers(front, info.Monitor) && !(IsZoomed(front) && (GetWindowLongW(front, gwlStyle) & sizeFrame) != 0);
    }

    public static string ProgramOf(uint process)
    {
        const uint limited = 0x1000;
        var handle = OpenProcess(limited, false, process);
        if (handle == 0) return "";
        var path = new StringBuilder(1024);
        var size = path.Capacity;
        var isRead = QueryFullProcessImageNameW(handle, 0, path, ref size);
        CloseHandle(handle);
        return isRead ? path.ToString() : "";
    }

    public static string TitleOf(nint window)
    {
        var title = new StringBuilder(200);
        GetWindowTextW(window, title, title.Capacity);
        return title.ToString();
    }

    /// Whether the program runs as administrator and the notch does not. Windows then lets the notch neither fold nor close its windows.
    public static bool IsOutOfReach(uint process)
    {
        const uint limited = 0x1000, query = 8;
        const int elevation = 20;
        if (Environment.IsPrivilegedProcess) return false;
        var handle = OpenProcess(limited, false, process);
        if (handle == 0) return false;
        var isElevated = 0;
        if (OpenProcessToken(handle, query, out var token))
        {
            GetTokenInformation(token, elevation, out isElevated, 4, out _);
            CloseHandle(token);
        }
        CloseHandle(handle);
        return isElevated != 0;
    }

    /// Also when it is a dialog of the window that is in front.
    public static bool IsInFront(nint window)
    {
        const uint rootOwner = 3;
        var front = GetForegroundWindow();
        return front == window || GetAncestor(front, rootOwner) == window;
    }

    public static bool IsFolded(nint window) => IsIconic(window);

    /// Not when it was closed, or hidden to the tray. A folded one still is.
    public static bool IsShown(nint window) => IsWindowVisible(window);

    /// Down to the taskbar. The window in front goes last, so that the keyboard goes on to another app and not to the next of these.
    public static void Fold(IEnumerable<nint> frontToBack)
    {
        const int minimize = 6, minimizeQuietly = 7;
        var windows = frontToBack.ToList();
        for (var i = windows.Count - 1; i >= 0; i--) ShowWindowAsync(windows[i], i == 0 ? minimize : minimizeQuietly);
    }

    public static void BringForward(nint window)
    {
        const int restore = 9;
        if (IsIconic(window)) ShowWindowAsync(window, restore);
        SetForegroundWindow(window);
    }

    public static void AskToClose(nint window)
    {
        const uint close = 0x10;
        PostMessageW(window, close, 0, 0);
    }
}
