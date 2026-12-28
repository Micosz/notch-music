using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

namespace NotchMusic;

/// One window in the list of an app's windows: its title, whether it is in front, and a button that closes it.
public class WindowLine : DockPanel
{
    public event Action? Closed;

    public WindowLine(string title, ImageSource? icon, bool isInFront, bool isFolded)
    {
        Width = 300;
        var cross = new Path
        {
            Data = Geometry.Parse("M0,0 L7,7 M7,0 L0,7"), Stroke = Brushes.White, StrokeThickness = 1.4, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
        };
        var rest = new SolidColorBrush(Color.FromArgb(1, 255, 255, 255));
        var close = new Border { Width = 22, Height = 22, CornerRadius = new CornerRadius(11), Background = rest, Child = cross, ToolTip = "ปิดหน้าต่างนี้", Margin = new Thickness(8, -3, -6, -3) };
        close.MouseEnter += (_, _) => close.Background = new SolidColorBrush(Color.FromRgb(0xE8, 0x3B, 0x4E));
        close.MouseLeave += (_, _) => close.Background = rest;
        // The line itself would bring the window forward
        close.MouseLeftButtonDown += (_, e) => e.Handled = true;
        close.MouseLeftButtonUp += (_, e) => { e.Handled = true; Closed?.Invoke(); };
        SetDock(close, Dock.Right);
        Children.Add(close);
        var image = new Image { Source = icon, Width = 18, Height = 18, Margin = new Thickness(0, -2, 9, -2) };
        RenderOptions.SetBitmapScalingMode(image, BitmapScalingMode.HighQuality);
        Children.Add(image);
        Children.Add(new TextBlock
        {
            Text = title, TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center,
            FontWeight = isInFront ? FontWeights.SemiBold : FontWeights.Normal, Opacity = isFolded ? 0.6 : 1,
        });
        System.Windows.Automation.AutomationProperties.SetName(this, title);
    }
}
