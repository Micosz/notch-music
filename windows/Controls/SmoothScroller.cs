using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace NotchMusic;

/// Glides instead of jumping, and fades an edge only where there is more to scroll to.
public class SmoothScroller : ScrollViewer
{
    /// Lets an animation scroll, for which there is only a method.
    private static readonly DependencyProperty OffsetProperty = DependencyProperty.Register(
        "Offset", typeof(double), typeof(SmoothScroller), new PropertyMetadata(0.0, (view, e) => ((SmoothScroller)view).Apply((double)e.NewValue)));

    private readonly GradientStop _start = new(Colors.Black, 0), _end = new(Colors.Black, 1);
    private readonly LinearGradientBrush _mask;
    private double _target;

    public SmoothScroller()
    {
        VerticalScrollBarVisibility = ScrollBarVisibility.Hidden;
        Focusable = false;
        Background = new SolidColorBrush(Color.FromArgb(1, 255, 255, 255));
        _mask = new LinearGradientBrush { GradientStops = { _start, new(Colors.Black, 0), new(Colors.Black, 1), _end } };
        Loaded += (_, _) => (MaskTarget ?? this).OpacityMask = _mask;
    }

    public bool IsHorizontal { get; set; }
    /// What fades with the list, when something else moves along with it.
    public UIElement? MaskTarget { get; set; }

    private double Now => IsHorizontal ? HorizontalOffset : VerticalOffset;
    private double End => IsHorizontal ? ScrollableWidth : ScrollableHeight;

    public void JumpTo(double offset)
    {
        BeginAnimation(OffsetProperty, null);
        _target = Math.Max(0, offset);
        Apply(_target);
    }

    private void Apply(double offset)
    {
        if (IsHorizontal) ScrollToHorizontalOffset(offset); else ScrollToVerticalOffset(offset);
    }

    protected override void OnMouseWheel(MouseWheelEventArgs e)
    {
        e.Handled = true;
        _target = Math.Clamp(_target - e.Delta, 0, End);
        BeginAnimation(OffsetProperty, new DoubleAnimation(Now, _target, TimeSpan.FromMilliseconds(Motion.IsOff ? 0 : 320))
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut },
        });
    }

    protected override void OnScrollChanged(ScrollChangedEventArgs e)
    {
        base.OnScrollChanged(e);
        var size = IsHorizontal ? ViewportWidth : ViewportHeight;
        if (size <= 0) return;
        _mask.StartPoint = new Point(0, 0);
        _mask.EndPoint = IsHorizontal ? new Point(1, 0) : new Point(0, 1);
        const double fade = 18;
        _start.Color = Color.FromArgb((byte)(255 * (1 - Math.Clamp(Now / fade, 0, 1))), 0, 0, 0);
        _end.Color = Color.FromArgb((byte)(255 * (1 - Math.Clamp((End - Now) / fade, 0, 1))), 0, 0, 0);
        _mask.GradientStops[1].Offset = fade / size;
        _mask.GradientStops[2].Offset = 1 - fade / size;
    }
}
