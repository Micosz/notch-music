using System.Diagnostics;
using System.IO;
using System.Security.Cryptography;

namespace NotchMusic;

/// The name this computer connects to YouTube Music with, also shown when it asks whether to allow it.
/// An allowed name gets in without a question, so it must be impossible to guess.
public static class ClientId
{
    public static string Load(string file, string computer)
    {
        try
        {
            if (File.Exists(file) && File.ReadAllText(file) is { Length: > 0 } saved) return saved;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Debug.WriteLine(e); }

        var id = $"notchWindows-{string.Concat(computer.Where(char.IsAsciiLetterOrDigit))}-{RandomNumberGenerator.GetHexString(32, true)}";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file)!);
            File.WriteAllText(file, id);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            Debug.WriteLine(e); // Only costs one more approval next time
        }
        return id;
    }
}
