using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace NotchMusic;

/// Asks for a folder's name, over the notch.
public class NameBox : Window
{
    private readonly TextBox _text;

    private NameBox(Window owner, string name)
    {
        (Owner, WindowStartupLocation) = (owner, WindowStartupLocation.CenterOwner);
        (WindowStyle, AllowsTransparency, Background) = (WindowStyle.None, true, Brushes.Transparent);
        (ShowInTaskbar, Topmost, SizeToContent, ResizeMode) = (false, true, SizeToContent.WidthAndHeight, ResizeMode.NoResize);
        FontFamily = owner.FontFamily;
        _text = new TextBox
        {
            Text = name, MaxLength = 40, Width = 220, FontSize = 14, Foreground = Brushes.White, CaretBrush = Brushes.White, BorderThickness = new Thickness(0),
            Background = Brushes.Transparent, SelectionBrush = new SolidColorBrush(Color.FromRgb(0xFF, 0x4F, 0x9A)),
        };
        Content = new Border
        {
            CornerRadius = new CornerRadius(14), Padding = new Thickness(14, 10, 14, 10), BorderThickness = new Thickness(1),
            Background = new SolidColorBrush(Color.FromRgb(0x2A, 0x2A, 0x2E)), BorderBrush = new SolidColorBrush(Color.FromArgb(0xC0, 0xFF, 0x4F, 0x9A)),
            Child = new StackPanel
            {
                Children =
                {
                    new TextBlock { Text = "ชื่อโฟลเดอร์ (Enter เพื่อบันทึก)", FontSize = 11, Foreground = new SolidColorBrush(Color.FromArgb(0xB0, 255, 255, 255)), Margin = new Thickness(2, 0, 0, 5) },
                    _text,
                },
            },
        };
        ContentRendered += (_, _) => { Activate(); _text.Focus(); _text.SelectAll(); };
        PreviewKeyDown += (_, e) =>
        {
            if (e.Key == Key.Enter) Finish(true);
            if (e.Key == Key.Escape) Finish(false);
        };
        // A click elsewhere keeps what was typed
        Deactivated += (_, _) => Finish(true);
    }

    private bool _isDone;

    private void Finish(bool isKept)
    {
        if (_isDone || !IsLoaded) return;
        _isDone = true;
        DialogResult = isKept;
    }

    /// The new name, or null when it stays as it was.
    public static string? Ask(Window owner, string name)
    {
        var box = new NameBox(owner, name);
        var isKept = box.ShowDialog() == true;
        var text = box._text.Text.Replace('\\', ' ').Replace('\t', ' ').Trim();
        return isKept && text != "" && text != name ? text : null;
    }
}
