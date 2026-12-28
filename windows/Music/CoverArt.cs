using System.Diagnostics;
using System.IO;
using System.Net.Http;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace NotchMusic;

/// Covers from the web, as the background of a Border. Fetched and unpacked away from the window's thread,
/// and no larger than they are shown: a page of full ones would hold up its own arrival.
public static class CoverArt
{
    private static readonly HttpClient Web = new() { Timeout = TimeSpan.FromSeconds(20) };
    private static readonly Dictionary<(string, int), Task<BitmapSource>> Known = [];

    public static readonly DependencyProperty UrlProperty = DependencyProperty.RegisterAttached(
        "Url", typeof(string), typeof(CoverArt), new PropertyMetadata(null, (place, e) => Show((Border)place, (string?)e.NewValue)));
    public static void SetUrl(Border place, string? url) => place.SetValue(UrlProperty, url);

    private static async void Show(Border place, string? url)
    {
        place.Background = null;
        // Sharp on a screen at 200 % too
        if (await Load(url, (int)place.Width * 2) is { } image && (string?)place.GetValue(UrlProperty) == url)
            place.Background = new ImageBrush(image) { Stretch = Stretch.UniformToFill };
    }

    /// Nothing when it cannot be had. For the window's thread.
    public static async Task<BitmapSource?> Load(string? url, int width)
    {
        // The address comes from a page. Any other kind could lead to a file, or to a computer that wants a password
        if (url?.StartsWith("https://", StringComparison.OrdinalIgnoreCase) != true) return null;
        if (!Known.TryGetValue((url, width), out var image))
        {
            if (Known.Count >= 200) Known.Clear();
            Known[(url, width)] = image = Task.Run(async () => Unpack(await Web.GetByteArrayAsync(url), width));
        }
        try { return await image; }
        catch (Exception e) { Debug.WriteLine(e); Known.Remove((url, width)); return null; } // Tried again the next time
    }

    public static BitmapSource Unpack(byte[] file, int width = 0)
    {
        var image = new BitmapImage();
        image.BeginInit();
        image.CacheOption = BitmapCacheOption.OnLoad;
        image.DecodePixelWidth = width;
        image.StreamSource = new MemoryStream(file);
        image.EndInit();
        image.Freeze();
        return image;
    }
}
