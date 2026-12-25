using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Text;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NotchMusic;

/// What Windows itself shows for a file: its name, its icon and where a shortcut leads.
internal static class Shell
{
    [ComImport, Guid("43826d1e-e718-42ee-bc55-a1e261c37bfe"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItem
    {
        void BindToHandler();
        void GetParent();
        [PreserveSig] int GetDisplayName(uint kind, [MarshalAs(UnmanagedType.LPWStr)] out string name);
    }

    [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellItemImageFactory { [PreserveSig] int GetImage(Size size, int flags, out nint bitmap); }

    [ComImport, Guid("000214F9-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IShellLinkW
    {
        [PreserveSig] int GetPath([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder path, int size, nint data, uint flags);
        void GetIDList();
        void SetIDList();
        void GetDescription();
        void SetDescription();
        void GetWorkingDirectory();
        void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string folder);
        [PreserveSig] int GetArguments([Out, MarshalAs(UnmanagedType.LPWStr)] StringBuilder arguments, int size);
        void SetArguments();
        void GetHotkey();
        void SetHotkey();
        void GetShowCmd();
        void SetShowCmd();
        void GetIconLocation();
        void SetIconLocation();
        void SetRelativePath();
        void Resolve();
        void SetPath([MarshalAs(UnmanagedType.LPWStr)] string path);
    }

    [StructLayout(LayoutKind.Sequential)] private struct Size { public int Width, Height; }

    [StructLayout(LayoutKind.Sequential)]
    private struct BitmapHeader
    {
        public int Size, Width, Height;
        public short Planes, Bits;
        public int Compression, ImageSize, XPerMeter, YPerMeter, Used, Important;
    }

    [DllImport("shell32.dll", CharSet = CharSet.Unicode)]
    private static extern int SHCreateItemFromParsingName(string path, nint context, in Guid kind, [MarshalAs(UnmanagedType.Interface)] out object? item);
    [DllImport("gdi32.dll")] private static extern bool DeleteObject(nint thing);
    [DllImport("gdi32.dll")] private static extern int GetDIBits(nint canvas, nint bitmap, uint start, uint lines, byte[] pixels, ref BitmapHeader header, uint usage);
    [DllImport("user32.dll")] private static extern nint GetDC(nint window);
    [DllImport("user32.dll")] private static extern int ReleaseDC(nint window, nint canvas);

    public static (string? Name, BitmapSource? Icon) Look(string file, int pixels)
    {
        if (SHCreateItemFromParsingName(file, 0, typeof(IShellItem).GUID, out var item) != 0 || item == null) return (null, null);
        try
        {
            var name = ((IShellItem)item).GetDisplayName(0, out var shown) == 0 ? shown : null;
            var icon = Icon((IShellItemImageFactory)item, pixels);
            // Windows puts an icon that is too small into a frame. Asked for its own size, it comes without
            foreach (var smaller in new[] { 64, 48, 32 })
                if (icon != null && IsFramed(icon)) icon = Icon((IShellItemImageFactory)item, smaller) ?? icon;
            return (name, icon);
        }
        finally { Marshal.ReleaseComObject(item); }
    }

    private static BitmapSource? Icon(IShellItemImageFactory item, int pixels)
    {
        const int iconOnly = 4;
        if (item.GetImage(new Size { Width = pixels, Height = pixels }, iconOnly, out var bitmap) != 0) return null;
        try { return Copy(bitmap, pixels); }
        finally { DeleteObject(bitmap); }
    }

    /// A faint line all along the edge with nothing behind it.
    private static bool IsFramed(BitmapSource icon)
    {
        var (size, middle) = (icon.PixelWidth, icon.PixelWidth / 2);
        (int, int)[] edge = [(0, middle), (size - 1, middle), (middle, 0), (middle, size - 1)], inside = [(6, 6), (size - 7, 6), (6, size - 7), (size - 7, size - 7), (6, middle)];
        return edge.All(p => Alpha(icon, p.Item1, p.Item2) > 25) && inside.All(p => Alpha(icon, p.Item1, p.Item2) == 0);
    }

    public static bool IsSquare(BitmapSource icon)
    {
        var last = icon.PixelWidth - 1;
        (int, int)[] corners = [(0, 0), (last, 0), (0, last), (last, last)];
        return corners.All(p => Alpha(icon, p.Item1, p.Item2) > 250);
    }

    private static byte Alpha(BitmapSource icon, int x, int y)
    {
        var pixel = new byte[4];
        icon.CopyPixels(new System.Windows.Int32Rect(x, y, 1, 1), pixel, 4, 0);
        return pixel[3];
    }

    /// WPF's own conversion loses the clear parts.
    private static BitmapSource? Copy(nint bitmap, int size)
    {
        var header = new BitmapHeader { Size = Marshal.SizeOf<BitmapHeader>(), Width = size, Height = -size, Planes = 1, Bits = 32 };
        var pixels = new byte[size * size * 4];
        var canvas = GetDC(0);
        var lines = GetDIBits(canvas, bitmap, 0, (uint)size, pixels, ref header, 0);
        ReleaseDC(0, canvas);
        if (lines == 0) return null;
        var image = BitmapSource.Create(size, size, 96, 96, PixelFormats.Pbgra32, null, pixels, size * 4);
        image.Freeze();
        return image;
    }

    /// Where Windows lists every app. Followed by an app's id it can be opened like a file.
    public const string Apps = @"shell:AppsFolder\";

    /// The apps from the Store, which have no shortcut anywhere.
    public static List<(string Id, string Name)> StoreApps()
    {
        var found = new List<(string, string)>();
        dynamic? shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!);
        try
        {
            foreach (var app in shell!.NameSpace(Apps.TrimEnd('\\')).Items())
            {
                string id = app.Path;
                // The others go by their program or a name of their own, and have a shortcut
                if (id.Contains('!') && !id.Contains('\\')) found.Add((id, (string)app.Name));
                Marshal.ReleaseComObject(app);
            }
        }
        catch (Exception e) when (e is COMException or Microsoft.CSharp.RuntimeBinder.RuntimeBinderException) { System.Diagnostics.Debug.WriteLine(e); } // Only the shortcuts then
        finally { Marshal.ReleaseComObject(shell!); }
        return found;
    }

    public static void WriteLink(string file, string target)
    {
        var link = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046"))!)!;
        try
        {
            ((IShellLinkW)link).SetPath(target);
            ((IShellLinkW)link).SetWorkingDirectory(System.IO.Path.GetDirectoryName(target) ?? "");
            ((IPersistFile)link).Save(file, true);
        }
        finally { Marshal.ReleaseComObject(link); }
    }

    public static (string Target, string Arguments) ReadLink(string file)
    {
        var link = Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("00021401-0000-0000-C000-000000000046"))!)!;
        try
        {
            ((IPersistFile)link).Load(file, 0);
            var (target, arguments) = (new StringBuilder(1024), new StringBuilder(4096));
            ((IShellLinkW)link).GetPath(target, target.Capacity, 0, 0);
            ((IShellLinkW)link).GetArguments(arguments, arguments.Capacity);
            return (target.ToString(), arguments.ToString().Trim());
        }
        catch (COMException) { return ("", ""); } // Still opens, only without a dot
        finally { Marshal.ReleaseComObject(link); }
    }
}
