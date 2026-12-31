using System.Windows;
using System.Windows.Media;

namespace NotchMusic;

/// The moon of the logo. At startup its black pixels gather and become the notch, and in Home it fills up
/// while a song is on its way. The Mac draws the same in Moon.swift; the checks compare the two.
public static class Moon
{
    // ---- At startup

    /// From the first pixel to the last one in its place, in seconds.
    public const double Assembly = 2.45;
    /// How far the crescent's middle is below the screen's edge.
    public const double Depth = 150;
    private const double Cell = 5;

    /// The logo's crescent, in cells from its middle.
    public static readonly (int X, int Y)[] Crescent =
        [.. from y in Enumerable.Range(-10, 21) from x in Enumerable.Range(-10, 21)
            where x * x + y * y <= 104 && (x - 5) * (x - 5) + (y + 3) * (y + 3) > 62 select (x, y)];

    /// The black squares at a moment. They fly in, form the crescent, then fill a notch of this size.
    /// Measured from the middle of the notch's top.
    public static IEnumerable<Rect> Pixels(double time, Size filling)
    {
        var (columns, rows) = ((int)Math.Ceiling(filling.Width / Cell), (int)Math.Ceiling(filling.Height / Cell));
        // A capsule, round at both ends
        var corner = filling.Height / 2;
        var places = Enumerable.Range(0, columns * rows).Where(p =>
        {
            var (x, y) = ((p % columns + 0.5) * Cell, (p / columns + 0.5) * Cell);
            return Math.Max(0, corner - Math.Min(x, filling.Width - x)) is var beside && beside * beside + (y - corner) * (y - corner) <= corner * corner;
        });
        foreach (var (i, place) in places.Index())
        {
            var late = Random(i + 1700);
            var gathered = EaseOut((time - late * 0.45) / 0.75);
            if (gathered <= 0) continue;
            var risen = Smooth((time - 1.35 - Random(i + 2500) * 0.5) / 0.55);
            // Every cell of the crescent gets a first square before any gets a second
            var part = Crescent[i < Crescent.Length ? i * 7 % Crescent.Length : (int)(Random(i) * Crescent.Length)];
            var start = Random(i + 900) * 2 * Math.PI;
            var (angle, away) = (start + (1 - gathered) * 1.6, (150 + late * 170) * (1 - gathered));
            // Cut at the notch's edges, which rarely fall on whole cells
            var (left, top) = (place % columns * Cell, place / columns * Cell);
            var (width, height) = (Math.Min(Cell, filling.Width - left), Math.Min(Cell, filling.Height - top));
            var x = Mix(Math.Cos(angle) * away * 1.5 + part.X * Cell, left - filling.Width / 2, risen) + Math.Sin(risen * Math.PI) * (start - Math.PI) * 14;
            var y = Mix(Depth + Math.Sin(angle) * away + part.Y * Cell, top, risen);
            var grown = Math.Min(1, gathered * 3);
            // A little over each other, or the wallpaper shines through the seams
            yield return new Rect(x, y, (Mix(Cell, width, risen) + 0.5) * grown, (Mix(Cell, height, risen) + 0.5) * grown);
        }
    }

    /// How bright it is around the crescent.
    public static double Glow(double time) => Smooth((time - 0.7) / 0.4) * (1 - Smooth((time - 1.35) / 0.4)) * 0.55;

    // ---- Before a song

    /// The shortest time the moon is seen, for a player that answers at once.
    public const double Shortest = 0.5;
    /// From the song's first sound to the moon seen from its edge, when the cover turns up in its place.
    public const double Setting = 0.62;
    /// Cells from the middle to the edge.
    public const int Radius = 11;

    public enum Shade { None, Dark, Light, Crater }

    /// How full it is after waiting this long, never quite: from 0 for a new moon to 1 for a full one.
    public static double Phase(double waited, double sinceFull = 0) =>
        Mix(0.1 + 0.72 * (1 - Math.Exp(-waited / 3.2)), 1, Smooth(sinceFull / 0.35));

    /// How wide it looks as it turns away once it is full.
    public static double Width(double sinceFull) => Math.Cos(Math.Clamp((sinceFull - 0.4) / (Setting - 0.4), 0, 1) * Math.PI / 2);

    public static Shade ShadeAt(int x, int y, double phase)
    {
        if (x * x + y * y > 126) return Shade.None;
        if (x <= Math.Cos(Math.PI * phase) * Math.Sqrt(126 - y * y) - 0.01) return Shade.Dark;
        var isCrater = (x + 4) * (x + 4) + (y + 3) * (y + 3) < 7 || (x - 4) * (x - 4) + (y - 4) * (y - 4) < 5 || (x - 2) * (x - 2) + (y + 6) * (y + 6) < 3;
        return isCrater ? Shade.Crater : Shade.Light;
    }

    // ---- Moving

    public static double Mix(double from, double to, double part) => from + (to - from) * part;
    public static double Smooth(double value) { var v = Math.Clamp(value, 0, 1); return v * v * (3 - 2 * v); }
    private static double EaseOut(double value) => 1 - Math.Pow(1 - Math.Clamp(value, 0, 1), 3);
    /// Always the same for the same number.
    private static double Random(int seed) { var v = Math.Sin(seed * 127.1 + 3.7) * 43758.5; return v - Math.Floor(v); }

    // ---- Drawing

    private static readonly Color Moonlight = Color.FromRgb(0xFF, 0xE9, 0xB8);
    public static readonly Brush Light = new SolidColorBrush(Moonlight);
    public static readonly Brush Dark = new SolidColorBrush(Color.FromRgb(0x1C, 0x21, 0x42));
    public static readonly Brush Crater = new SolidColorBrush(Color.FromRgb(0xF0, 0xC8, 0x77));
    public static readonly Brush Halo = new RadialGradientBrush(Moonlight, Color.FromArgb(0, 0xFF, 0xE9, 0xB8));

    static Moon() { foreach (var brush in new[] { Light, Dark, Crater, Halo }) brush.Freeze(); }

    /// As one shape, so no seams show between the squares.
    public static Geometry Shape(IEnumerable<Rect> squares)
    {
        var shape = new StreamGeometry { FillRule = FillRule.Nonzero };
        using (var pen = shape.Open())
            foreach (var square in squares)
            {
                pen.BeginFigure(square.TopLeft, true, true);
                pen.PolyLineTo([square.TopRight, square.BottomRight, square.BottomLeft], false, false);
            }
        shape.Freeze();
        return shape;
    }
}

/// Draws every frame, but only while it has something to show.
public abstract class MovingView : FrameworkElement
{
    protected MovingView()
    {
        IsHitTestVisible = false;
        Unloaded += (_, _) => Moves = false;
    }

    private bool _moves;
    protected bool Moves
    {
        get => _moves;
        set
        {
            if (value == _moves) return;
            _moves = value;
            if (value) CompositionTarget.Rendering += OnFrame; else CompositionTarget.Rendering -= OnFrame;
            InvalidateVisual();
        }
    }

    private void OnFrame(object? sender, EventArgs e) { InvalidateVisual(); Next(); }
    protected virtual void Next() { }
}

/// The pixels that become the closed notch.
public class AssemblingNotch : MovingView
{
    /// When they start to gather. Set once, as the app starts.
    public static DateTime Start { get; set; }
    public static bool IsTime => !Motion.IsOff && DateTime.UtcNow < Start.AddSeconds(Moon.Assembly);

    private Func<Size>? _size;
    private Action? _done;

    /// Room above a capsule, which floats.
    private const double Above = 6;

    public void Run(Func<Size> size, Action done)
    {
        (_size, _done) = (size, done);
        Moves = true;
    }

    private static double Time => (DateTime.UtcNow - Start).TotalSeconds;

    protected override void Next()
    {
        if (Time < Moon.Assembly) return;
        Moves = false;
        _done?.Invoke();
    }

    protected override void OnRender(DrawingContext drawing)
    {
        if (!Moves || Time <= 0) return;
        drawing.PushTransform(new TranslateTransform(ActualWidth / 2, Above));
        drawing.PushOpacity(Moon.Glow(Time));
        drawing.DrawEllipse(Moon.Halo, null, new Point(0, Moon.Depth), 115, 115);
        drawing.Pop();
        drawing.DrawGeometry(Brushes.Black, null, Moon.Shape(Moon.Pixels(Time, _size!())));
        drawing.Pop();
    }
}

/// Stands in the cover's place while a song is on its way.
public class MoonView : MovingView
{
    private DateTime _start, _fullAt;
    private Action? _set;

    public bool IsWaiting { get; private set; }
    /// Whether it waits for a song that has not come yet.
    public bool IsFilling => IsWaiting && _fullAt == DateTime.MaxValue;

    public void Rise()
    {
        (_start, _fullAt, _set, IsWaiting) = (DateTime.UtcNow, DateTime.MaxValue, null, true);
        Moves = true;
    }

    /// Becomes full and turns away, then the cover can turn up.
    public void Fill(Action set)
    {
        if (!IsFilling) return;
        var soonest = _start.AddSeconds(Moon.Shortest);
        (_fullAt, _set) = (DateTime.UtcNow > soonest ? DateTime.UtcNow : soonest, set);
    }

    public void Stop() => IsWaiting = Moves = false;

    protected override void Next()
    {
        if (_fullAt == DateTime.MaxValue || DateTime.UtcNow < _fullAt.AddSeconds(Moon.Setting)) return;
        Stop();
        _set?.Invoke();
    }

    protected override void OnRender(DrawingContext drawing)
    {
        if (!Moves) return;
        var (waited, full) = ((DateTime.UtcNow - _start).TotalSeconds, Math.Max(0, (DateTime.UtcNow - _fullAt).TotalSeconds));
        var (size, isStill) = (ActualHeight, Motion.IsOff);
        var cell = size / 24.5;
        drawing.PushTransform(new TranslateTransform(ActualWidth / 2, size / 2));
        for (var star = 0; star < 9 && !isStill; star++)
        {
            var (angle, reach) = (star * 0.7 + waited * 0.12, size * (0.57 + star % 3 * 0.05));
            drawing.PushOpacity(Math.Max(0, (0.35 + 0.65 * Math.Sin(waited * 2 + star * 2)) * Math.Min(1, waited * 2)));
            drawing.DrawRectangle(Moon.Light, null, new Rect(Math.Cos(angle) * reach, Math.Sin(angle) * reach * 0.94, 2.5, 2.5));
            drawing.Pop();
        }
        drawing.PushOpacity(Math.Min(1, full * 4) * 0.6);
        drawing.DrawEllipse(Moon.Halo, null, new Point(), size * 0.7, size * 0.7);
        drawing.Pop();
        var grown = isStill ? 1 : 0.6 + 0.4 * Moon.Smooth(waited / 0.35);
        drawing.PushTransform(new ScaleTransform(grown * (isStill ? 1 : Moon.Width(full)), grown));
        var phase = Moon.Phase(waited, full);
        var cells = from y in Enumerable.Range(-Moon.Radius, 2 * Moon.Radius + 1)
                    from x in Enumerable.Range(-Moon.Radius, 2 * Moon.Radius + 1)
                    group new Rect((x - 0.5) * cell, (y - 0.5) * cell, cell, cell) by Moon.ShadeAt(x, y, phase);
        foreach (var part in cells)
            if (part.Key != Moon.Shade.None)
                drawing.DrawGeometry(part.Key switch { Moon.Shade.Dark => Moon.Dark, Moon.Shade.Light => Moon.Light, _ => Moon.Crater }, null, Moon.Shape(part));
        drawing.Pop();
        drawing.Pop();
    }
}
