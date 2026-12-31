using System.Windows;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace NotchMusic;

/// Bars that dance while a song plays.
public class Bars : StackPanel
{
    private bool _moves;

    public Bars()
    {
        Orientation = Orientation.Horizontal;
        VerticalAlignment = VerticalAlignment.Center;
        Height = 12;
        var glow = new LinearGradientBrush(Color.FromRgb(0xFF, 0x4F, 0x9A), Color.FromRgb(0xFF, 0x8A, 0x3D), 90);
        for (var i = 0; i < 4; i++)
            Children.Add(new Rectangle
            {
                Width = 2.5, RadiusX = 1.2, RadiusY = 1.2, Margin = new Thickness(0, 0, 2, 0), Fill = glow,
                RenderTransformOrigin = new Point(0.5, 0.5), RenderTransform = new ScaleTransform(1, 0.25),
            });
    }

    public Brush Fill { set { foreach (var bar in Children.OfType<Rectangle>()) bar.Fill = value; } }

    /// Only while they can be seen: every frame of a clear window costs the processor.
    public bool Moves
    {
        set
        {
            if (value == _moves) return;
            _moves = value;
            for (var i = 0; i < Children.Count; i++)
            {
                var scale = (ScaleTransform)Children[i].RenderTransform;
                if (!value) { Motion.To(scale, ScaleTransform.ScaleYProperty, 0.25, Motion.Glide); continue; }
                var dance = new DoubleAnimation(0.25, 1, TimeSpan.FromMilliseconds(380 + i * 90))
                {
                    AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever,
                    EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut },
                };
                Timeline.SetDesiredFrameRate(dance, 20);
                scale.BeginAnimation(ScaleTransform.ScaleYProperty, dance);
            }
        }
    }
}

/// A clock whose digits roll when they change.
public class RollingText : StackPanel
{
    private string _text = "";

    public RollingText() => Orientation = Orientation.Horizontal;

    public string Text
    {
        set
        {
            if (value == _text) return;
            if (value.Length != Children.Count)
            {
                Children.Clear();
                foreach (var _ in value) Children.Add(new Grid { ClipToBounds = true });
                _text = new string('\0', value.Length);
            }
            for (var i = 0; i < value.Length; i++)
                if (value[i] != _text[i]) Roll((Grid)Children[i], value[i], _text[i] == '\0' ? -1 : value.Length - 1 - i);
            _text = value;
        }
    }

    private static void Roll(Grid cell, char to, int order)
    {
        var next = new TextBlock { Text = to.ToString() };
        Typography.SetNumeralAlignment(next, FontNumeralAlignment.Tabular);
        var last = cell.Children.Count > 0 ? cell.Children[^1] : null;
        cell.Children.Clear();
        if (last != null) cell.Children.Add(last);
        cell.Children.Add(next);
        if (last == null || order < 0) return;
        if (Motion.IsOff) { cell.Children.Remove(last); return; }
        var height = cell.ActualHeight > 0 ? cell.ActualHeight : 18;
        var (from, away) = (new TranslateTransform(0, height), new TranslateTransform());
        (next.RenderTransform, last.RenderTransform) = (from, away);
        Motion.To(from, TranslateTransform.YProperty, 0, Motion.Glide, order * 0.05);
        Motion.To(away, TranslateTransform.YProperty, -height, Motion.Glide, order * 0.05);
        Motion.Fade(last, 0, 260, order * 0.05);
    }
}

/// A line of text that slides away when another takes its place.
public class SlidingText : Grid
{
    private string? _text;

    public string Text
    {
        set
        {
            if (value == _text) return;
            var isFirst = _text == null;
            _text = value;
            var last = Children.Count > 0 ? Children[^1] : null;
            Children.Clear();
            var next = new TextBlock { Text = value, TextTrimming = TextTrimming.CharacterEllipsis, HorizontalAlignment = TextAt };
            if (last != null && !Motion.IsOff) { Children.Add(last); Motion.Leave(last, x: -24); }
            Children.Add(next);
            if (!isFirst) Motion.Arrive(next, x: 24, y: 0, scale: 1);
        }
    }

    public HorizontalAlignment TextAt { get; set; } = HorizontalAlignment.Left;
}

/// A cover that turns over for the next song and leans towards the pointer.
public class CoverView : Grid
{
    private static readonly Brush Empty = new SolidColorBrush(Color.FromArgb(26, 255, 255, 255));

    private readonly Border _image = new() { Background = Empty, RenderTransformOrigin = new Point(0.5, 0.5) };
    private readonly Border _light = new() { Opacity = 0, IsHitTestVisible = false };
    private readonly RadialGradientBrush _shine = new(Color.FromArgb(90, 255, 255, 255), Color.FromArgb(0, 255, 255, 255)) { RadiusX = 0.8, RadiusY = 0.8 };
    private readonly ScaleTransform _turn = new(), _size = new();
    private readonly SkewTransform _turnLean = new(), _lean = new();
    private ImageSource? _source;

    public CoverView()
    {
        _light.Background = _shine;
        _image.Child = _light;
        _image.RenderTransform = new TransformGroup { Children = { _turn, _turnLean } };
        RenderTransformOrigin = new Point(0.5, 0.5);
        RenderTransform = new TransformGroup { Children = { _size, _lean } };
        Children.Add(_image);
    }

    /// The side of a square cover. Others keep their own shape: a tall one its height, a wide one no more width than Wide.
    public double Side { get => _side; set { _side = value; Frame = new Size(value, value); (Width, Height) = (value, value); } }
    private double _side;
    public double Wide { get; set; }
    /// The size it has or is on its way to.
    public Size Frame { get; private set; }
    /// How much wider it is than a square one.
    public double Extra => Frame.Width - Side;

    public double Corner { set => _image.CornerRadius = _light.CornerRadius = new CornerRadius(value); }
    public bool Leans { get; set; }

    public void Show(ImageSource? source, bool turns)
    {
        if (ReferenceEquals(source, _source) && !turns) return;
        _source = source;
        Fit();
        if (!turns || Motion.IsOff || !IsVisible) { Swap(); return; }
        var away = new DoubleAnimation(0, TimeSpan.FromMilliseconds(130)) { EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseIn } };
        away.Completed += (_, _) =>
        {
            Swap();
            TurnUp();
        };
        _turn.BeginAnimation(ScaleTransform.ScaleXProperty, away);
        Motion.Run(_turnLean, SkewTransform.AngleYProperty, 10, TimeSpan.FromMilliseconds(130), null);
    }

    /// Turns from its edge to its face.
    public void TurnUp()
    {
        if (Motion.IsOff) return;
        _turn.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0, 1, new Spring(0.5, 0.6).Duration) { EasingFunction = new Spring(0.5, 0.6) });
        _turnLean.BeginAnimation(SkewTransform.AngleYProperty, null);
        _turnLean.AngleY = -10;
        Motion.To(_turnLean, SkewTransform.AngleYProperty, 0, new Spring(0.5, 0.6));
    }

    private void Fit()
    {
        var frame = CoverFrame.For(_source?.Width / _source?.Height ?? 1, Side, Wide);
        if (frame == Frame) return;
        Frame = frame;
        if (IsVisible)
        {
            Motion.To(this, WidthProperty, frame.Width, Motion.Glide);
            Motion.To(this, HeightProperty, frame.Height, Motion.Glide);
            return;
        }
        BeginAnimation(WidthProperty, null);
        BeginAnimation(HeightProperty, null);
        (Width, Height) = (frame.Width, frame.Height);
    }

    // Reads the latest, as another cover may have come during the turn
    private void Swap() => _image.Background = _source == null ? Empty : new ImageBrush(_source) { Stretch = Stretch.UniformToFill };

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        if (!Leans || Motion.IsOff) return;
        var at = e.GetPosition(this);
        var (x, y) = (Math.Clamp(at.X / ActualWidth, 0, 1), Math.Clamp(at.Y / ActualHeight, 0, 1));
        _shine.Center = _shine.GradientOrigin = new Point(x, y);
        Lean((0.5 - x) * 9, (y - 0.5) * 9, 1.05, 1);
    }

    protected override void OnMouseLeave(MouseEventArgs e)
    {
        base.OnMouseLeave(e);
        if (Leans) Lean(0, 0, 1, 0);
    }

    private void Lean(double x, double y, double size, double light)
    {
        Motion.To(_lean, SkewTransform.AngleXProperty, x, Motion.Pop);
        Motion.To(_lean, SkewTransform.AngleYProperty, y, Motion.Pop);
        Motion.Size(_size, size, Motion.Pop);
        Motion.Fade(_light, light, 160);
    }
}
