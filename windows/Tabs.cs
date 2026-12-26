using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
using System.Windows.Automation;
using Rect = System.Windows.Rect;

namespace NotchMusic;

/// A tab in a browser's window. Select brings it up there.
public record BrowserTab(string Name, bool IsCurrent, Action Select);

/// Reads the tabs of browsers the way screen readers do. What cannot be read is a window without tabs.
public static partial class Tabs
{
    private static readonly HashSet<string> Browsers = new(StringComparer.OrdinalIgnoreCase)
    {
        "chrome.exe", "msedge.exe", "brave.exe", "vivaldi.exe", "opera.exe", "arc.exe", "chromium.exe",
        "zen.exe", "firefox.exe", "librewolf.exe", "waterfox.exe", "floorp.exe",
    };

    public static bool IsBrowser(string program) => Browsers.Contains(System.IO.Path.GetFileName(program));

    /// Away from the window's thread, as it asks another program.
    public static Task<List<BrowserTab>> Of(nint window) => Task.Run(() =>
    {
        try { return Read(AutomationElement.FromHandle(window)); }
        // The window closed on the way, or does not answer
        catch (Exception e) when (IsGone(e)) { Debug.WriteLine(e); return []; }
    });

    private static List<BrowserTab> Read(AutomationElement window)
    {
        var asked = new CacheRequest { AutomationElementMode = AutomationElementMode.Full };
        foreach (var property in new[]
                 {
                     AutomationElement.ControlTypeProperty, AutomationElement.NameProperty, AutomationElement.ClassNameProperty,
                     AutomationElement.AutomationIdProperty, AutomationElement.BoundingRectangleProperty, SelectionItemPattern.IsSelectedProperty,
                 }) asked.Add(property);
        var tabs = new List<BrowserTab>();
        // Zen keeps the tabs of its other workspaces beside the ones it shows, so there a tab has to be within Shown
        var left = new Queue<(AutomationElement Part, Rect Shown)>([(window, Rect.Empty)]);
        using var _ = asked.Activate();
        // Far more than the frame of a browser has
        for (var looked = 0; looked < 600 && left.TryDequeue(out var next); looked++)
            foreach (AutomationElement child in next.Part.FindAll(TreeScope.Children, Condition.TrueCondition))
            {
                // Never into the page: it is large, may have tabs of its own, and being read would slow it down
                if (child.Cached.ControlType == ControlType.Document || child.Cached.ClassName == "Chrome_RenderWidgetHostHWND") continue;
                var place = child.Cached.BoundingRectangle;
                if (child.Cached.ControlType != ControlType.TabItem)
                {
                    left.Enqueue((child, child.Cached.AutomationId == "zen-tabs-wrapper" ? place : next.Shown));
                    continue;
                }
                if (!next.Shown.IsEmpty && !place.IsEmpty && (place.Left + place.Width / 2 < next.Shown.Left || place.Left + place.Width / 2 > next.Shown.Right)) continue;
                var name = NameOf(child.Cached.Name);
                if (name != "") tabs.Add(new BrowserTab(name, child.GetCachedPropertyValue(SelectionItemPattern.IsSelectedProperty) is true, () => Select(child)));
            }
        return tabs;
    }

    private static void Select(AutomationElement tab)
    {
        try { ((SelectionItemPattern)tab.GetCurrentPattern(SelectionItemPattern.Pattern)).Select(); }
        catch (Exception e) when (IsGone(e)) { Debug.WriteLine(e); } // Its window still comes forward
    }

    private static bool IsGone(Exception e) => e is ElementNotAvailableException or ElementNotEnabledException or InvalidOperationException or COMException or ArgumentException or TimeoutException;

    /// Chrome adds how much memory a tab uses, in the user's language.
    public static string NameOf(string name) => Memory().Replace(name, "").Trim();

    [GeneratedRegex(@" - [^-]+ - [\d.,]+\s?[KMG]?B$")]
    private static partial Regex Memory();
}
