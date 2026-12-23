using System.Runtime.InteropServices;
using System.Windows;

namespace NotchMusic;

/// Draws a window into its icon in the notch when it folds, and out of it when it comes back.
/// Windows only knows the way to the taskbar. So the window itself is see-through while Windows moves it,
/// and a live picture of it, which Windows draws as it does those of the taskbar, goes to the icon instead.
internal static class Swoop
{
    public const int Length = 300;
    /// How long Windows' own movement takes. The window must not be seen before.
    private const int Hidden = 480;

    private const int GwlStyle = -16, GwlExStyle = -20, WsCaption = 0xC00000, WsExLayered = 0x80000;

    [StructLayout(LayoutKind.Sequential)]
    private struct Box { public int Left, Top, Right, Bottom; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Picture { public uint Flags; public Box To, From; public byte Opacity; public int IsVisible, OnlyInside; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MonitorInfo { public int Size; public Box Monitor, Work; public uint Flags; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Placement { public int Size, Flags, Show, MinX, MinY, MaxX, MaxY; public Box Normal; }

    [StructLayout(LayoutKind.Sequential)]
    private struct Message { public nint Window; public uint Id; public nint A, B; public uint Time; public int X, Y, Private; }

    [DllImport("user32.dll")] private static extern int GetWindowLongW(nint window, int index);
    [DllImport("user32.dll")] private static extern int SetWindowLongW(nint window, int index, int value);
    [DllImport("user32.dll")] private static extern bool SetLayeredWindowAttributes(nint window, uint color, byte opacity, uint flags);
    [DllImport("user32.dll")] private static extern bool GetLayeredWindowAttributes(nint window, out uint color, out byte opacity, out uint flags);
    [DllImport("user32.dll")] private static extern bool IsHungAppWindow(nint window);
    [DllImport("user32.dll")] private static extern bool GetWindowPlacement(nint window, ref Placement placement);
    [DllImport("user32.dll")] private static extern nint MonitorFromWindow(nint window, uint otherwise);
    [DllImport("user32.dll")] private static extern bool GetMonitorInfoW(nint monitor, ref MonitorInfo info);
    [DllImport("user32.dll")] private static extern int GetSystemMetrics(int index);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern nint CreateWindowExW(int exStyle, string kind, string name, uint style, int x, int y, int width, int height, nint parent, nint menu, nint instance, nint data);
    [DllImport("user32.dll")] private static extern bool DestroyWindow(nint window);
    [DllImport("user32.dll")] private static extern bool PeekMessageW(out Message message, nint window, uint first, uint last, uint remove);
    [DllImport("user32.dll")] private static extern nint DispatchMessageW(ref Message message);
    [DllImport("dwmapi.dll")] private static extern int DwmGetWindowAttribute(nint window, int attribute, out Box value, int size);
    [DllImport("dwmapi.dll")] private static extern int DwmRegisterThumbnail(nint target, nint source, out nint picture);
    [DllImport("dwmapi.dll")] private static extern int DwmUnregisterThumbnail(nint picture);
    [DllImport("dwmapi.dll")] private static extern int DwmUpdateThumbnailProperties(nint picture, ref Picture how);
    [DllImport("dwmapi.dll")] private static extern int DwmFlush();

    private const uint ByOpacity = 2;

    private static readonly HashSet<nint> Moving = [];

    public static bool IsMoving(nint window) { lock (Moving) return Moving.Contains(window); }

    /// Where the picture is, from the window (0) to the icon (1), and how much of it is seen.
    public static (Rect Place, double Opacity) At(Rect window, Rect icon, double part)
    {
        var way = part * part * (3 - 2 * part);
        var end = Math.Min(icon.Width / window.Width, icon.Height / window.Height);
        var size = 1 + (end - 1) * way;
        var (width, height) = (window.Width * size, window.Height * size);
        double Middle(double from, double to) => from + (to - from) * way;
        var x = Middle(window.X + window.Width / 2, icon.X + icon.Width / 2);
        var y = Middle(window.Y + window.Height / 2, icon.Y + icon.Height / 2);
        return (new Rect(x - width / 2, y - height / 2, width, height), Math.Clamp((1 - part) / 0.25, 0, 1));
    }

    /// Whether these windows can be shown this way. Games and others that fill the screen are left alone, as are windows with a transparency of their own.
    public static bool Suits(List<nint> windows) => !Motion.IsOff && SystemParameters.MinimizeAnimation && windows.All(window =>
    {
        if (IsHungAppWindow(window)) return false;
        // Some, such as Claude's, could be see-through but are not
        if (IsLayered(window) && !(GetLayeredWindowAttributes(window, out _, out var opacity, out var flags) && opacity == 255 && flags == ByOpacity)) return false;
        if ((GetWindowLongW(window, GwlStyle) & WsCaption) == WsCaption) return true;
        var placement = new Placement { Size = Marshal.SizeOf<Placement>() };
        var info = new MonitorInfo { Size = Marshal.SizeOf<MonitorInfo>() };
        if (!GetWindowPlacement(window, ref placement) || !GetMonitorInfoW(MonitorFromWindow(window, 2), ref info)) return false;
        var (w, m) = (placement.Normal, info.Monitor);
        return w.Right - w.Left < m.Right - m.Left || w.Bottom - w.Top < m.Bottom - m.Top;
    });

    /// Runs on a thread of its own, which the notch waits for when it closes, so that no window stays see-through.
    public static void Start(List<nint> frontToBack, Rect icon, List<nint> notches, bool folds, Action move)
    {
        lock (Moving) Moving.UnionWith(frontToBack);
        new Thread(() =>
        {
            try { Run(frontToBack, icon, notches, folds, move); }
            finally { lock (Moving) Moving.ExceptWith(frontToBack); }
        }).Start();
    }

    private static void Run(List<nint> frontToBack, Rect icon, List<nint> notches, bool folds, Action move)
    {
        // Never clicked, and without a surface of their own: only the pictures are seen
        const int topmost = 8, clickThrough = 0x20, toolWindow = 0x80, noSurface = 0x200000, noActivate = 0x08000000;
        const uint popup = 0x80000000, visible = 0x10000000;
        var (left, top) = (GetSystemMetrics(76), GetSystemMetrics(77));
        nint Stage() => CreateWindowExW(topmost | clickThrough | toolWindow | noSurface | noActivate | WsExLayered, "Static", "", popup | visible,
            left, top, GetSystemMetrics(78), GetSystemMetrics(79), 0, 0, 0, 0);
        // One behind the notch, where a large window belongs, and one before it, where the icon is
        var behind = Stage();
        notches.ForEach(Native.PutOnTop);
        var before = Stage();
        var pictures = new List<(nint Window, nint Behind, nint Before)>();
        var hidden = new List<(nint Window, bool WasLayered)>();
        try
        {
            // The last one registered is drawn on top
            foreach (var window in Enumerable.Reverse(frontToBack))
            {
                if (DwmRegisterThumbnail(behind, window, out var first) != 0) continue;
                if (DwmRegisterThumbnail(before, window, out var second) != 0) { DwmUnregisterThumbnail(first); continue; }
                pictures.Add((window, first, second));
            }

            var places = new Dictionary<nint, Rect>();
            bool Look(nint window)
            {
                const int frame = 9;
                if (Native.IsFolded(window) || DwmGetWindowAttribute(window, frame, out Box box, 16) != 0 || box.Right <= box.Left || box.Bottom <= box.Top) return false;
                places[window] = new Rect(box.Left, box.Top, box.Right - box.Left, box.Bottom - box.Top);
                return true;
            }
            void Draw(double part)
            {
                foreach (var (window, first, second) in pictures)
                {
                    if (!places.TryGetValue(window, out var from)) continue;
                    var (place, opacity) = At(from, icon, part);
                    var box = new Box { Left = (int)Math.Round(place.Left) - left, Top = (int)Math.Round(place.Top) - top, Right = (int)Math.Round(place.Right) - left, Bottom = (int)Math.Round(place.Bottom) - top };
                    Show(first, box, opacity);
                    // Comes out before the notch little by little, as it would jump there otherwise
                    Show(second, box, opacity * Math.Clamp((part - 0.45) / 0.3, 0, 1));
                }
                NextFrame();
            }

            if (folds)
            {
                foreach (var (window, _, _) in pictures) Look(window);
                // The picture first, the window away after: nothing blinks
                Draw(0);
                NextFrame();
            }
            foreach (var (window, _, _) in pictures) { hidden.Add((window, IsLayered(window))); Hide(window); }
            var time = System.Diagnostics.Stopwatch.StartNew();
            move();
            if (!folds)
            {
                // Its place is only known once it is back, which an app that is busy may take a moment for
                while (time.ElapsedMilliseconds < 250 && pictures.Count(p => Look(p.Window)) < pictures.Count) NextFrame();
            }
            var start = time.Elapsed.TotalMilliseconds;
            for (var part = 0.0; part < 1;)
            {
                part = Math.Min(1, (time.Elapsed.TotalMilliseconds - start) / Length);
                if (!folds) foreach (var (window, _, _) in pictures) Look(window);
                Draw(folds ? part : 1 - part);
            }
            while (time.ElapsedMilliseconds < Hidden)
            {
                // It may be moved already
                if (!folds) foreach (var (window, _, _) in pictures) Look(window);
                Draw(folds ? 1 : 0);
            }
        }
        finally
        {
            foreach (var (window, wasLayered) in hidden) Unhide(window, wasLayered);
            NextFrame();
            NextFrame();
            foreach (var (_, first, second) in pictures) { DwmUnregisterThumbnail(first); DwmUnregisterThumbnail(second); }
            DestroyWindow(behind);
            DestroyWindow(before);
        }
    }

    private static void Show(nint picture, Box place, double opacity)
    {
        const uint to = 1, seen = 4, shown = 8;
        var how = new Picture { Flags = to | seen | shown, To = place, Opacity = (byte)Math.Round(255 * opacity), IsVisible = opacity > 0 ? 1 : 0 };
        DwmUpdateThumbnailProperties(picture, ref how);
    }

    private static bool IsLayered(nint window) => (GetWindowLongW(window, GwlExStyle) & WsExLayered) != 0;

    private static void Hide(nint window)
    {
        SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) | WsExLayered);
        SetLayeredWindowAttributes(window, 0, 0, ByOpacity);
    }

    private static void Unhide(nint window, bool wasLayered)
    {
        SetLayeredWindowAttributes(window, 0, 255, ByOpacity);
        if (!wasLayered) SetWindowLongW(window, GwlExStyle, GetWindowLongW(window, GwlExStyle) & ~WsExLayered);
    }

    private static void NextFrame()
    {
        const uint remove = 1;
        while (PeekMessageW(out var message, 0, 0, 0, remove)) DispatchMessageW(ref message);
        if (DwmFlush() != 0) Thread.Sleep(8);
    }
}
