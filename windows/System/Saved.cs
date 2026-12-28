using System.Diagnostics;
using System.IO;
using System.Text.Json;

namespace NotchMusic;

/// What the notch remembers, each list in a file of its own. Failing to only costs the memory of it.
public static class Saved
{
    public static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "NotchMusic");

    public static List<string> Read(string file)
    {
        var path = Path.Combine(Folder, file);
        try { return File.Exists(path) ? JsonSerializer.Deserialize<List<string>>(File.ReadAllText(path)) ?? [] : []; }
        catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException) { Debug.WriteLine(e); return []; }
    }

    public static void Write(string file, List<string> list)
    {
        try
        {
            Directory.CreateDirectory(Folder);
            File.WriteAllText(Path.Combine(Folder, file), JsonSerializer.Serialize(list));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Debug.WriteLine(e); }
    }
}
