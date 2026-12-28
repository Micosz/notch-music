using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Threading;

namespace NotchMusic;

/// A spring with the same two numbers as SwiftUI's, so the movements match the Mac's.
public class Spring(double response, double damping) : IEasingFunction
{
    /// Long enough to come to rest.
    public TimeSpan Duration { get; } = TimeSpan.FromSeconds(6.9 * response / (2 * Math.PI * damping));

    public double Ease(double part)
    {
        if (part >= 1) return 1;
        var speed = 2 * Math.PI / response;
        var time = part * Duration.TotalSeconds;
        var fall = Math.Exp(-damping * speed * time);
        if (damping >= 1) return 1 - fall * (1 + speed * time);
        var swing = speed * Math.Sqrt(1 - damping * damping);
        return 1 - fall * (Math.Cos(swing * time) + damping * speed / swing * Math.Sin(swing * time));
    }
}

/// The movements shared by the whole notch. All settle for a plain change when Windows' animations are off.
public static class Motion
{
    /// Small things: buttons, knobs.
    public static readonly Spring Pop = new(0.34, 0.58);
    /// Large things: pages, highlights, titles.
    public static readonly Spring Glide = new(0.45, 0.78);
    public static readonly Spring Open = new(0.46, 0.7);
    public static readonly Spring Close = new(0.45, 1);

    public static bool IsOff => !SystemParameters.ClientAreaAnimation;

    public static void To(IAnimatable target, DependencyProperty property, double to, Spring spring, double delay = 0) =>
        Run(target, property, to, spring.Duration, spring, delay);

    public static void Size(ScaleTransform target, double to, Spring spring, double delay = 0)
    {
        To(target, ScaleTransform.ScaleXProperty, to, spring, delay);
        To(target, ScaleTransform.ScaleYProperty, to, spring, delay);
    }

    public static void Fade(UIElement target, double to, int milliseconds, double delay = 0) =>
        Run(target, UIElement.OpacityProperty, to, TimeSpan.FromMilliseconds(milliseconds), null, delay);

    public static void Run(IAnimatable target, DependencyProperty property, double to, TimeSpan time, IEasingFunction? ease, double delay = 0) =>
        target.BeginAnimation(property, new DoubleAnimation(to, IsOff ? TimeSpan.Zero : time)
        {
            EasingFunction = ease, BeginTime = TimeSpan.FromSeconds(IsOff ? 0 : delay),
        });

    /// Comes into place out of a blur. Called with an order, things follow one another.
    public static void Arrive(UIElement target, int order = 0, double x = 0, double y = 12, double scale = 0.9)
    {
        if (IsOff) return;
        var delay = Math.Min(order, 10) * 0.04;
        var size = new ScaleTransform(scale, scale);
        var place = new TranslateTransform(x, y);
        target.RenderTransformOrigin = new Point(0.5, 0.5);
        target.RenderTransform = new TransformGroup { Children = { size, place } };
        // The value to wait with: until its delay is over an animation shows what was there before
        target.BeginAnimation(UIElement.OpacityProperty, null);
        target.Opacity = 0;
        Size(size, 1, Glide, delay);
        To(place, TranslateTransform.XProperty, 0, Glide, delay);
        To(place, TranslateTransform.YProperty, 0, Glide, delay);
        Fade(target, 1, 260, delay);
        Unblur(target, delay);
    }

    /// Waits anew, however long it has waited already.
    public static void Restart(this DispatcherTimer timer, int milliseconds)
    {
        timer.Stop();
        timer.Interval = TimeSpan.FromMilliseconds(milliseconds);
        timer.Start();
    }

    /// Leaves into a blur.
    public static void Leave(UIElement target, double x = 0, double y = 0)
    {
        var place = new TranslateTransform();
        target.RenderTransform = place;
        To(place, TranslateTransform.XProperty, x, Glide);
        To(place, TranslateTransform.YProperty, y, Glide);
        Fade(target, 0, 140);
    }

    private static void Unblur(UIElement target, double delay)
    {
        var blur = new BlurEffect { Radius = 12, RenderingBias = RenderingBias.Performance };
        target.Effect = blur;
        var clear = new DoubleAnimation(0, TimeSpan.FromMilliseconds(260)) { BeginTime = TimeSpan.FromSeconds(delay) };
        // An effect costs as long as it is there, even at zero, and makes text soft
        clear.Completed += (_, _) => { if (ReferenceEquals(target.Effect, blur)) target.Effect = null; };
        blur.BeginAnimation(BlurEffect.RadiusProperty, clear);
    }
}
