using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace NotchMusic;

/// An app's windows as boxes side by side. Pointing at a browser's box drops its tabs below as a list.
public class WindowDrop : StackPanel
{
    private const double BoxHeight = 84, BoxWidth = 236, Between = 8, RowHeight = 34, Edge = 14, Above = 10;
    private static readonly Color Quiet = Color.FromRgb(0x1C, 0x1C, 0x1F), Lit = Color.FromRgb(0x3A, 0x3A, 0x40);

    private class Box
    {
        public required AppWindow Window;
        public required Border View;
        public required TextBlock Title, Count;
        public List<BrowserTab> Tabs = [];
    }

    private readonly UniformGrid _row = new() { Rows = 1, Height = BoxHeight, Margin = new Thickness(-Between / 2, 0, -Between / 2, 0) };
    private readonly StackPanel _tabs = new();
    private readonly SmoothScroller _list;
    /// Opens a box a moment after the pointer came to it, so passing by does nothing.
    private readonly DispatcherTimer _hover = new();
    private List<Box> _boxes = [];
    private Box? _open, _target;

    public WindowDrop()
    {
        _list = new SmoothScroller { Content = _tabs, Margin = new Thickness(0, Above, 0, 0) };
        Children.Add(_row);
        Children.Add(_list);
        _hover.Tick += (_, _) => { _hover.Stop(); if (_target is { } box) Open(box); };
        Unloaded += (_, _) => _hover.Stop();
    }

    /// Told the window, and the tab when one was clicked.
    public event Action<AppWindow, BrowserTab?>? Picked;
    /// The list below the boxes became longer or shorter.
    public event Action? Resized;

    /// The most it may take of the height. Longer lists scroll.
    public double Room { get; set; } = 340;

    public IEnumerable<nint> Handles => _boxes.Select(b => b.Window.Handle);
    /// With the room below it.
    public double FullHeight => BoxHeight + Edge + (_open is { Tabs.Count: > 0 } ? Above + _list.Height : 0);
    private int MostRows => Math.Clamp((int)((Room - BoxHeight - Edge - Above) / RowHeight), 1, 6);

    /// Under the middle of the icon, as far as the sides of the bar allow. Gives where the notch has to reach.
    public (double Left, double Right) Show(List<AppWindow> windows, double middle, double from, double to)
    {
        _hover.Stop();
        (_open, _target) = (null, null);
        _row.Children.Clear();
        _tabs.Children.Clear();
        _boxes = [.. windows.Select((window, i) => Add(window, i + 1))];
        var isBrowser = Tabs.IsBrowser(windows[0].Program);
        Width = Math.Min(Math.Max(windows.Count * BoxWidth, isBrowser ? 440 : 0), to - from - 2 * Edge);
        var left = Math.Clamp(middle - Width / 2, from + Edge, to - Edge - Width);
        Margin = new Thickness(left, Margin.Top, 0, 0);
        for (var i = 0; i < _boxes.Count; i++) Motion.Arrive(_boxes[i].View, i, y: -16);
        if (isBrowser) foreach (var box in _boxes) Read(box);
        return (left - Edge, left + Width + Edge);
    }

    private async void Read(Box box)
    {
        var tabs = await Tabs.Of(box.Window.Handle);
        if (!_boxes.Contains(box) || tabs.Count == 0) return;
        box.Tabs = tabs;
        box.Count.Text = $"{tabs.Count} แท็บ";
        // Without the browser's own name after it
        if (tabs.Find(t => t.IsCurrent) is { } current) box.Title.Text = current.Name;
        // With one window there is nothing to choose first. The pointer may also be waiting for them
        if (_boxes.Count == 1 || box == _open) { _open = null; Open(box); }
    }

    private Box Add(AppWindow window, int number)
    {
        TextBlock Small(string text) => new() { Text = text, FontSize = 11, Foreground = new SolidColorBrush(Color.FromArgb(0xBF, 255, 255, 255)) };
        var count = Small("");
        var top = new DockPanel();
        DockPanel.SetDock(count, Dock.Right);
        top.Children.Add(count);
        top.Children.Add(Small($"หน้าต่าง {number}"));
        DockPanel.SetDock(top, Dock.Top);
        var inside = new DockPanel();
        inside.Children.Add(top);
        var title = new TextBlock
        {
            Text = Native.TitleOf(window.Handle), FontSize = 13, FontWeight = FontWeights.Medium, TextWrapping = TextWrapping.Wrap,
            TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Bottom, MaxHeight = 38,
        };
        inside.Children.Add(title);
        var view = new Border
        {
            Child = inside, Background = new SolidColorBrush(Quiet), CornerRadius = new CornerRadius(14), Padding = new Thickness(13, 9, 13, 10),
            Margin = new Thickness(Between / 2, 0, Between / 2, 0), Cursor = Cursors.Hand,
        };
        var box = new Box { Window = window, View = view, Title = title, Count = count };
        view.MouseEnter += (_, _) => { _target = box; _hover.Restart(_open == null ? 90 : 160); };
        view.MouseLeave += (_, _) => _hover.Stop();
        view.MouseLeftButtonUp += (_, _) => Picked?.Invoke(window, null);
        _row.Children.Add(view);
        return box;
    }

    private void Open(Box box)
    {
        if (box == _open) return;
        if (_open != null) Light(_open.View, Quiet);
        _open = box;
        Light(box.View, Lit);
        _tabs.Children.Clear();
        _list.Height = Math.Min(box.Tabs.Count, MostRows) * RowHeight;
        for (var i = 0; i < box.Tabs.Count; i++)
        {
            var row = Row(box.Window, box.Tabs[i]);
            _tabs.Children.Add(row);
            if (i < MostRows) Motion.Arrive(row, i, y: -10, scale: 0.97);
        }
        _list.JumpTo((box.Tabs.FindIndex(t => t.IsCurrent) - MostRows + 1) * RowHeight);
        Resized?.Invoke();
    }

    private Border Row(AppWindow window, BrowserTab tab)
    {
        var line = new DockPanel();
        line.Children.Add(new Ellipse { Width = 6, Height = 6, Fill = Brushes.White, Opacity = tab.IsCurrent ? 1 : 0.28, Margin = new Thickness(0, 0, 11, 0), VerticalAlignment = VerticalAlignment.Center });
        line.Children.Add(new TextBlock
        {
            Text = tab.Name, FontSize = 13, FontWeight = tab.IsCurrent ? FontWeights.SemiBold : FontWeights.Normal,
            TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center,
        });
        var rest = new SolidColorBrush(Color.FromArgb(1, 255, 255, 255));
        var row = new Border { Child = line, Height = RowHeight - 2, Margin = new Thickness(0, 0, 0, 2), Padding = new Thickness(13, 0, 13, 0), CornerRadius = new CornerRadius(10), Background = rest, Cursor = Cursors.Hand };
        row.MouseEnter += (_, _) => row.Background = new SolidColorBrush(Color.FromRgb(0x2C, 0x2C, 0x30));
        row.MouseLeave += (_, _) => row.Background = rest;
        row.MouseLeftButtonUp += (_, _) => Picked?.Invoke(window, tab);
        return row;
    }

    private static void Light(Border view, Color color) =>
        view.Background.BeginAnimation(SolidColorBrush.ColorProperty, new ColorAnimation(color, TimeSpan.FromMilliseconds(Motion.IsOff ? 0 : 180)));
}
