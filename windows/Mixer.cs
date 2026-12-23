using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Media;

namespace NotchMusic;

/// One app in the volume mixer. An app may have several streams, and those that can be heard move together.
public class AppSound(string id, string name, ImageSource? icon) : INotifyPropertyChanged
{
    /// How long the line of a full volume is.
    public const double Line = 300;

    private double _level;
    private bool _isMuted;

    public string Id { get; } = id;
    public string Name { get; } = name;
    public ImageSource? Icon { get; } = icon;
    /// 0 to 100, as in Windows' own mixer.
    public double Level => _level;
    public bool IsMuted => _isMuted;

    public double Filled => _isMuted ? 0 : Line * _level / 100;
    public string Text => $"{(_isMuted ? 0 : _level):0}";
    public string Glyph => (_isMuted ? 0 : _level) switch { 0 => "\uE74F", < 33 => "\uE993", < 66 => "\uE994", _ => "\uE995" };

    internal List<Mixer.IVolume> Streams = [];
    /// Asked for and not yet passed on to Windows.
    internal bool IsChanged, IsSending;

    public event PropertyChangedEventHandler? PropertyChanged;

    public void Set(double level, bool isMuted)
    {
        level = Math.Round(Math.Clamp(level, 0, 100));
        if (level == _level && isMuted == _isMuted) return;
        (_level, _isMuted) = (level, isMuted);
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(null)); // All of them
    }
}

/// Windows' volume mixer: the volume each app has of its own. Windows remembers it for the next time the app runs.
public static class Mixer
{
    public const string System = "\\system";

    private record Stream(string Id, uint Process, bool Plays, bool IsMain, IVolume Volume);
    internal record Found(string Id, uint Process, List<IVolume> Streams, double Level, bool IsMuted);

    /// Off the window's thread, where these objects may also be used from any other such thread.
    internal static Task<List<Found>> Read() => Task.Run(() =>
    {
        var streams = new List<Stream>();
        var all = (IDevices)new Devices();
        all.EnumAudioEndpoints(0, 1, out var devices); // Outputs that are connected
        var main = "";
        try { all.GetDefaultAudioEndpoint(0, 1, out var device); device.GetId(out main); }
        catch (COMException e) { Debug.WriteLine(e); } // There is none
        devices.GetCount(out var count);
        for (var i = 0u; i < count; i++)
            try { ReadDevice(devices, i, main, streams); }
            catch (COMException e) { Debug.WriteLine(e); } // Unplugged just now. The others are still there
        return streams.GroupBy(s => s.Id, StringComparer.OrdinalIgnoreCase).Select(app =>
        {
            // An app has a volume for each device it ever played on. Only the one that is heard counts, and the others are left alone
            var heard = app.GroupBy(s => s.Plays ? 2 : s.IsMain ? 1 : 0).MaxBy(g => g.Key)!.ToList();
            var first = heard[0];
            first.Volume.GetMasterVolume(out var level);
            first.Volume.GetMute(out var isMuted);
            return new Found(app.Key, first.Process, [.. heard.Select(s => s.Volume)], level * 100, isMuted);
        }).ToList();
    });

    private static void ReadDevice(IDeviceList devices, uint index, string main, List<Stream> streams)
    {
        const int all = 23, plays = 1, isOver = 2;
        devices.Item(index, out var device);
        device.GetId(out var name);
        var kind = typeof(ISessions).GUID;
        device.Activate(ref kind, all, 0, out var manager);
        ((ISessions)manager).GetSessionEnumerator(out var sessions);
        sessions.GetCount(out var count);
        for (var i = 0; i < count; i++)
        {
            sessions.GetSession(i, out var session);
            session.GetState(out var state);
            if (state == isOver) continue;
            session.GetProcessId(out var process);
            var id = session.IsSystemSoundsSession() == 0 ? System : IdOf(process);
            if (id != "") streams.Add(new Stream(id, process, state == plays, name == main, (IVolume)session));
        }
    }

    /// A program's file, or only its name where Windows does not tell the file.
    private static string IdOf(uint process)
    {
        if (Native.ProgramOf(process) is { Length: > 0 } program) return program;
        try { using var running = Process.GetProcessById((int)process); return running.ProcessName; }
        catch (Exception e) when (e is ArgumentException or InvalidOperationException) { return ""; } // Closed just now
    }

    /// Passes a level on, always the newest one, so a drag does not pile up.
    public static async Task Send(AppSound sound)
    {
        sound.IsChanged = true;
        if (sound.IsSending) return;
        sound.IsSending = true;
        try
        {
            while (sound.IsChanged)
            {
                sound.IsChanged = false;
                var (streams, level, isMuted) = (sound.Streams, (float)(sound.Level / 100), sound.IsMuted);
                await Task.Run(() =>
                {
                    foreach (var stream in streams)
                        try
                        {
                            stream.SetMasterVolume(level, 0);
                            stream.SetMute(isMuted, 0);
                        }
                        catch (COMException e) { Debug.WriteLine(e); } // This stream ended
                });
            }
        }
        finally { sound.IsSending = false; }
    }

    // ---- Windows' audio interfaces. Methods that are not used are only there to keep the order

    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] private class Devices;

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDevices
    {
        void EnumAudioEndpoints(int flow, int states, out IDeviceList devices);
        void GetDefaultAudioEndpoint(int flow, int role, out IDevice device);
    }

    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDeviceList { void GetCount(out uint count); void Item(uint index, out IDevice device); }

    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface IDevice
    {
        void Activate(ref Guid kind, int context, nint options, [MarshalAs(UnmanagedType.IUnknown)] out object part);
        void OpenPropertyStore();
        void GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    }

    [ComImport, Guid("77AA99A0-1BD6-484F-8BC7-2C654C9A9B6F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ISessions { void GetAudioSessionControl(); void GetSimpleAudioVolume(); void GetSessionEnumerator(out ISessionList sessions); }

    [ComImport, Guid("E2F5BB11-0570-40CA-ACDD-3AA01277DEE8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ISessionList { void GetCount(out int count); void GetSession(int index, [MarshalAs(UnmanagedType.Interface)] out ISession session); }

    [ComImport, Guid("BFB7FF88-7239-4FC9-8FA2-07C950BE9C6D"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    private interface ISession
    {
        void GetState(out int state);
        void GetDisplayName(); void SetDisplayName(); void GetIconPath(); void SetIconPath(); void GetGroupingParam(); void SetGroupingParam();
        void RegisterAudioSessionNotification(); void UnregisterAudioSessionNotification(); void GetSessionIdentifier(); void GetSessionInstanceIdentifier();
        void GetProcessId(out uint process);
        [PreserveSig] int IsSystemSoundsSession();
    }

    [ComImport, Guid("87CE5498-68D6-44E5-9215-6DA47EF883D8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IVolume
    {
        void SetMasterVolume(float level, nint context);
        void GetMasterVolume(out float level);
        void SetMute([MarshalAs(UnmanagedType.Bool)] bool isMuted, nint context);
        void GetMute([MarshalAs(UnmanagedType.Bool)] out bool isMuted);
    }
}
