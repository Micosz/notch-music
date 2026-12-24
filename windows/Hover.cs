using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;

namespace NotchMusic;

/// Lets a trigger in the page set a size, place or opacity that is then moved to instead of jumped to.
public static class Hover
{
    private static readonly BackEase Bounce = new() { Amplitude = 0.9 };
    private static readonly QuadraticEase Soft = new();

    public static readonly DependencyProperty SizeProperty = Add("Size", 1, (element, from, to) =>
    {
        var scale = Own<ScaleTransform>(element);
        // Down at once when pressed, and up again with a longer swing
        var (time, ease) = to < 1 ? (90, Soft) : from < 1 ? (400, Bounce) : (250, to > 1 ? (IEasingFunction)Bounce : Soft);
        Motion.Run(scale, ScaleTransform.ScaleXProperty, to, TimeSpan.FromMilliseconds(time), ease);
        Motion.Run(scale, ScaleTransform.ScaleYProperty, to, TimeSpan.FromMilliseconds(time), ease);
    });
    public static readonly DependencyProperty ThicknessProperty = Add("Thickness", 1, (element, _, to) =>
        Motion.Run(Own<ScaleTransform>(element), ScaleTransform.ScaleYProperty, to, TimeSpan.FromMilliseconds(250), to > 1 ? Bounce : Soft));
    public static readonly DependencyProperty ShiftProperty = Add("Shift", 0, (element, _, to) =>
        Motion.Run(Own<TranslateTransform>(element), TranslateTransform.XProperty, to, TimeSpan.FromMilliseconds(250), to > 0 ? Bounce : Soft));
    public static readonly DependencyProperty LightProperty = Add("Light", 0, (element, _, to) => Motion.Fade(element, to, to > 0 ? 150 : 250));

    public static void SetSize(UIElement element, double value) => element.SetValue(SizeProperty, value);
    public static void SetThickness(UIElement element, double value) => element.SetValue(ThicknessProperty, value);
    public static void SetShift(UIElement element, double value) => element.SetValue(ShiftProperty, value);
    public static void SetLight(UIElement element, double value) => element.SetValue(LightProperty, value);

    private static DependencyProperty Add(string name, double rest, Action<UIElement, double, double> move) => DependencyProperty.RegisterAttached(
        name, typeof(double), typeof(Hover), new PropertyMetadata(rest, (element, e) => move((UIElement)element, (double)e.OldValue, (double)e.NewValue)));

    private static T Own<T>(UIElement element) where T : Transform, new()
    {
        if (element.RenderTransform is T { IsFrozen: false } own) return own;
        element.RenderTransformOrigin = new Point(0.5, 0.5);
        var made = new T();
        element.RenderTransform = made;
        return made;
    }
}
