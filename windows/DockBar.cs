using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace NotchMusic;

/// How the icons move, with the same numbers as the Mac's. The spot under the pointer itself never moves,
/// so the icon being pointed at does not slide away.
public static class DockWave
{
    public const double Slot = 62, Growth = 0.4, Reach = 150, Push = Growth * Reach / 2;

    public static double Scale(double distance) =>
        Math.Abs(distance) < Reach ? 1 + Growth / 2 * (1 + Math.Cos(Math.PI * distance / Reach)) : 1;

    /// The growth added up between the pointer and the icon.
    public static double Shift(double distance) => Math.Abs(distance) < Reach
        ? Growth / 2 * (distance + Reach / Math.PI * Math.Sin(Math.PI * distance / Reach))
        : distance < 0 ? -Push : Push;

    /// Like a dock, the icons shrink when there are many.
    public static double SlotFor(int count, double width) => Math.Min(Slot, (width - 2 * Push) / Math.Max(1, count));
}

/// A row of icons that grow near the pointer. Moves them by transforms in one loop, so nothing is laid out again.
public class DockBar : Canvas
{
    private const double IconSize = DockWave.Slot * 0.9 * (1 + DockWave.Growth), Floor = 106, Gap = 18;

    private class Tile
    {
        public required AppItem App;
        public required Canvas View;
        public required Image Icon;
        public required Ellipse Dot;
        public readonly TranslateTransform Place = new(), Hop = new();
        public readonly ScaleTransform Size = new(), Press = new();
        /// Where it stands without the pointer, on the way to its new spot when the icons change.
        public double Center = double.NaN;
        public bool IsRunning;
    }

    private readonly TextBlock _name = new() { FontSize = 13, FontWeight = FontWeights.SemiBold, IsHitTestVisible = false, Opacity = 0 };
    private readonly TranslateTransform _namePlace = new(), _glowPlace = new();
    private readonly Ellipse _glow = new() { Width = 150, Height = 90, IsHitTestVisible = false, Opacity = 0 };
    private readonly Rectangle _line = new() { Width = 1, Height = 38, RadiusX = 0.5, RadiusY = 0.5, Fill = new SolidColorBrush(Color.FromArgb(70, 255, 255, 255)) };
    private readonly TranslateTransform _linePlace = new();
    private List<Tile> _tiles = [];
    private int _firstOther = -1;
    private Tile? _pointedAt, _pressed;
    private double _pointer, _at, _strength, _slot = DockWave.Slot;
    private bool _isInside, _isRunning;
    private TimeSpan _last;

    public DockBar()
    {
        Background = new SolidColorBrush(Color.FromArgb(1, 255, 255, 255));
        _glow.Fill = new RadialGradientBrush(Color.FromArgb(120, 0xFF, 0x4F, 0x9A), Color.FromArgb(0, 0xFF, 0x8A, 0x3D));
        _glow.RenderTransform = _glowPlace;
        _name.RenderTransform = _namePlace;
        _line.RenderTransform = _linePlace;
        SetLeft(_glow, -75);
        SetTop(_glow, Floor - 76);
        SetTop(_line, Floor - 44);
        SetZIndex(_name, 1);
        Children.Add(_glow);
        Children.Add(_line);
        Children.Add(_name);
        Unloaded += (_, _) => Stop();
    }

    public event Action<AppItem>? Picked;
    public event Action<AppItem>? MenuAsked;
    /// Where the icons gather. The middle, unless a folder opens under the pointer.
    public double? Anchor { get; set; }
    /// Room for the icons. The bar itself is as wide as the window.
    public double Room { get; set; } = 720;
    public Point PointerAt => new(_pointer, 0);

    /// Others stand behind a line, after the apps.
    public void Show(List<AppItem> apps, List<AppItem> others, Func<AppItem, bool> runs)
    {
        var isShown = _tiles.Count > 0;
        var before = _tiles.ToDictionary(t => t.App.Path, StringComparer.OrdinalIgnoreCase);
        _tiles = [.. apps.Concat(others).Select(app =>
        {
            if (before.Remove(app.Path, out var tile)) { tile.App = app; tile.Icon.Source = app.Icon; return tile; }
            return Add(app);
        })];
        foreach (var gone in before.Values) Children.Remove(gone.View);
        if (isShown && !Motion.IsOff) foreach (var tile in _tiles.Where(t => double.IsNaN(t.Center))) Rise(tile, 0);
        _firstOther = others.Count > 0 ? apps.Count : -1;
        _line.Visibility = _firstOther > 0 ? Visibility.Visible : Visibility.Hidden;
        foreach (var tile in _tiles)
        {
            var isRunning = runs(tile.App);
            if (isRunning != tile.IsRunning) Motion.Fade(tile.Dot, isRunning ? 1 : 0, 260);
            tile.IsRunning = isRunning;
        }
        Start();
    }

    /// The icons rise one after another, from the middle or the pointer outwards.
    public void Arrive()
    {
        _isInside = false;
        _strength = 0;
        _pointedAt = null;
        Motion.Fade(_name, 0, 0);
        Motion.Fade(_glow, 0, 0);
        (_slot, var start) = Spread();
        var middle = Anchor ?? ActualWidth / 2;
        for (var i = 0; i < _tiles.Count; i++)
        {
            var tile = _tiles[i];
            tile.Center = CenterOf(i, _slot, start);
            if (!Motion.IsOff) Rise(tile, Math.Min(0.3, Math.Abs(tile.Center - middle) / _slot * 0.022));
        }
        if (IsMouseOver) Follow(Mouse.GetPosition(this).X);
        Move(1);
        Start();
    }

    private static void Rise(Tile tile, double delay)
    {
        tile.View.BeginAnimation(OpacityProperty, null);
        tile.View.Opacity = 0;
        tile.Hop.BeginAnimation(TranslateTransform.YProperty, null);
        tile.Hop.Y = 34;
        Motion.To(tile.Hop, TranslateTransform.YProperty, 0, Motion.Glide, delay);
        Motion.Fade(tile.View, 1, 200, delay);
    }

    /// Jumps like an app that starts in the Mac's Dock.
    public void Bounce(AppItem app, int times)
    {
        if (Motion.IsOff || _tiles.Find(t => t.App.Path == app.Path) is not { } tile) return;
        var jump = new DoubleAnimation(0, -16, TimeSpan.FromMilliseconds(260))
        {
            AutoReverse = true, RepeatBehavior = new RepeatBehavior(times), EasingFunction = new QuadraticEase { EasingMode = EasingMode.EaseOut },
        };
        tile.Hop.BeginAnimation(TranslateTransform.YProperty, jump);
    }

    private Tile Add(AppItem app)
    {
        var tile = new Tile
        {
            App = app, View = new Canvas(),
            Icon = new Image { Source = app.Icon, Width = IconSize, Height = IconSize, RenderTransformOrigin = new Point(0.5, 1) },
            Dot = new Ellipse { Width = 4, Height = 4, Fill = Brushes.White, Opacity = 0 },
        };
        System.Windows.Automation.AutomationProperties.SetName(tile.Icon, app.Name);
        // The icon is drawn small already. The finer mode would draw it anew for every size on the way
        RenderOptions.SetBitmapScalingMode(tile.Icon, BitmapScalingMode.LowQuality);
        tile.Icon.RenderTransform = new TransformGroup { Children = { tile.Size, tile.Press, tile.Hop } };
        tile.View.RenderTransform = tile.Place;
        SetLeft(tile.Icon, -IconSize / 2);
        SetTop(tile.Icon, Floor - IconSize);
        SetLeft(tile.Dot, -2);
        SetTop(tile.Dot, Floor + 6);
        tile.View.Children.Add(tile.Icon);
        tile.View.Children.Add(tile.Dot);
        Children.Insert(Children.IndexOf(_name), tile.View);
        return tile;
    }

    // ---- Pointer

    private Tile? At(double x)
    {
        var (slot, start) = Spread();
        for (var i = 0; i < _tiles.Count; i++)
            if (Math.Abs(x - CenterOf(i, slot, start)) <= slot / 2) return _tiles[i];
        return null;
    }

    private void Follow(double x)
    {
        // Grows where the pointer came in, not on the way from where it last left
        if (!_isInside && _strength < 0.05) _at = x;
        _isInside = true;
        _pointer = x;
        var tile = At(x);
        Cursor = tile == null ? Cursors.Arrow : Cursors.Hand;
        if (tile != null) _name.Text = tile.App.Name;
        if (tile == null != (_pointedAt == null))
        {
            Motion.Fade(_name, tile == null ? 0 : 1, 140);
            Motion.Fade(_glow, tile == null ? 0 : 1, 260);
        }
        _pointedAt = tile;
        Start();
    }

    protected override void OnMouseMove(MouseEventArgs e) { base.OnMouseMove(e); Follow(e.GetPosition(this).X); }

    protected override void OnMouseLeave(MouseEventArgs e)
    {
        base.OnMouseLeave(e);
        _isInside = false;
        _pointedAt = null;
        Release();
        Motion.Fade(_name, 0, 140);
        Motion.Fade(_glow, 0, 260);
        Start();
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        Release();
        _pressed = At(e.GetPosition(this).X);
        Squeeze(_pressed, 0.86);
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        var tile = At(e.GetPosition(this).X);
        var isClick = tile != null && tile == _pressed;
        Release();
        if (isClick) Picked?.Invoke(tile!.App);
    }

    protected override void OnMouseRightButtonUp(MouseButtonEventArgs e)
    {
        if (At(e.GetPosition(this).X) is not { } tile || MenuAsked == null) return;
        e.Handled = true; // Not the notch's own menu
        MenuAsked(tile.App);
    }

    private void Release() { Squeeze(_pressed, 1); _pressed = null; }

    private static void Squeeze(Tile? tile, double size)
    {
        if (tile == null) return;
        Motion.To(tile.Press, ScaleTransform.ScaleXProperty, size, Motion.Pop);
        Motion.To(tile.Press, ScaleTransform.ScaleYProperty, size, Motion.Pop);
    }

    // ---- Movement

    /// Leaves a gap for the line before the others.
    private double CenterOf(int index, double slot, double start) =>
        start + (index + 0.5) * slot + (_firstOther > 0 && index >= _firstOther ? Gap : 0);

    private (double Slot, double Start) Spread()
    {
        var gap = _firstOther > 0 ? Gap : 0;
        var slot = DockWave.SlotFor(_tiles.Count, Room - gap);
        var (half, side) = ((slot * _tiles.Count + gap) / 2, Room / 2 - DockWave.Push);
        var middle = ActualWidth / 2;
        var center = Math.Clamp(Anchor ?? middle, Math.Min(middle, middle - side + half), Math.Max(middle, middle + side - half));
        return (slot, center - half);
    }

    private void Start()
    {
        if (_isRunning) return;
        _isRunning = true;
        _last = TimeSpan.Zero;
        CompositionTarget.Rendering += OnFrame;
    }

    private void Stop()
    {
        CompositionTarget.Rendering -= OnFrame;
        _isRunning = false;
    }

    private void OnFrame(object? sender, EventArgs e)
    {
        var now = ((RenderingEventArgs)e).RenderingTime;
        if (now == _last) return;
        var time = _last == TimeSpan.Zero ? 1 / 60.0 : Math.Min(0.05, (now - _last).TotalSeconds);
        _last = now;
        // The same pace at any number of frames
        if (Move(1 - Math.Exp(-20 * time))) Stop();
    }

    /// Goes a part of the way to where everything belongs. Says whether it is there.
    private bool Move(double part)
    {
        var isThere = true;
        double Near(double from, double to, double close)
        {
            if (double.IsNaN(from) || Math.Abs(to - from) < close) return to;
            isThere = false;
            return from + (to - from) * part;
        }
        var (slot, start) = Spread();
        _slot = Near(_slot, slot, 0.02);
        _at = Near(_at, _pointer, 0.05);
        _strength = Near(_strength, _isInside && !Motion.IsOff ? 1 : 0, 0.002);
        for (var i = 0; i < _tiles.Count; i++)
        {
            var tile = _tiles[i];
            tile.Center = Near(tile.Center, CenterOf(i, slot, start), 0.05);
            var distance = tile.Center - _at;
            var x = tile.Center + DockWave.Shift(distance) * _strength;
            var scale = 1 + (DockWave.Scale(distance) - 1) * _strength;
            tile.Place.X = x;
            tile.Size.ScaleX = tile.Size.ScaleY = _slot * 0.9 * scale / IconSize;
            if (i == _firstOther) _linePlace.X = x - _slot * scale / 2 - Gap / 2;
            if (tile != _pointedAt) continue;
            _name.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            // Whole pixels keep the letters sharp
            _namePlace.X = Math.Round(x - _name.DesiredSize.Width / 2);
            _namePlace.Y = Math.Round(Floor - _slot * 0.9 * scale - 23);
            _glowPlace.X = x;
        }
        return isThere;
    }
}
