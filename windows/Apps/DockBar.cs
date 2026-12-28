using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace NotchMusic;

/// How the icons move, after the Mac's. The spot under the pointer itself never moves,
/// so the icon being pointed at does not slide away.
public static class DockWave
{
    public const double Growth = 0.38, Reach = 110, Push = Growth * Reach / 2;
    private const double RowReach = 78;

    /// How much of the growth the distance to the pointer leaves, along the row and from row to row.
    public static double Scale(double x, double y) =>
        Math.Abs(x) < Reach ? 1 + Growth / 2 * (1 + Math.Cos(Math.PI * x / Reach)) * Row(y) : 1;

    /// The growth added up between the pointer and the icon.
    public static double Shift(double x, double y) => Row(y) * (Math.Abs(x) < Reach
        ? Growth / 2 * (x + Reach / Math.PI * Math.Sin(Math.PI * x / Reach))
        : x < 0 ? -Push : Push);

    private static double Row(double y) => Math.Abs(y) < RowReach ? (1 + Math.Cos(Math.PI * y / RowReach)) / 2 : 0;
}

/// Icons in as few rows as there is room for, which is one unless there are very many. Each row is centred.
public readonly record struct DockGrid(int Count, int Columns, int Rows, double Slot)
{
    private const double Largest = 60, Smallest = 38, Between = 8;

    public static DockGrid For(int count, double room)
    {
        var rows = Math.Max(1, (int)Math.Ceiling(count / Math.Floor(room / Smallest)));
        var columns = Math.Max(1, (count + rows - 1) / rows);
        return new DockGrid(count, columns, rows, Math.Min(Largest, room / columns));
    }

    public double Width => Columns * Slot;
    public double RowHeight => Slot + Between;
    public double Height => Rows * RowHeight;

    /// The middle of an icon, from the middle of the first row's top.
    public Point At(int index)
    {
        var (row, column) = (index / Columns, index % Columns);
        var inRow = Math.Min(Columns, Count - row * Columns);
        return new Point((column + 0.5 - inRow / 2.0) * Slot, (row + 0.5) * RowHeight);
    }
}

/// Icons that grow near the pointer. Moves them by transforms in one loop, so nothing is laid out again.
public class DockBar : Canvas
{
    private const double IconSize = 64, CloseSize = 18;

    private class Tile
    {
        public required AppItem App;
        public required Canvas View;
        public required Image Icon;
        public required Ellipse Dot;
        public readonly TranslateTransform Place = new(), Hop = new(), DotPlace = new();
        public readonly ScaleTransform Size = new(), Press = new();
        /// Where it stands without the pointer, on the way to its new spot when the icons change.
        public double X = double.NaN, Y;
        public bool IsRunning;
    }

    private readonly TextBlock _nameText = new() { FontWeight = FontWeights.SemiBold };
    private readonly Border _name;
    private readonly TranslateTransform _namePlace = new(), _glowPlace = new();
    private readonly Ellipse _glow = new() { Width = 120, Height = 90, IsHitTestVisible = false, Opacity = 0 };
    private List<Tile> _tiles = [];
    /// The icon the name and the light are on. Held stays so while the pointer is elsewhere.
    private Tile? _pointedAt, _held, _pressed;
    /// Whether the icon pointed at was told, and is not only held.
    private bool _wasTold;
    /// The icon under way, and where it was taken hold of.
    private Tile? _dragged;
    /// The icon that takes it in if it is let go now.
    private Tile? _taker;
    private bool _isOut;
    private Point _pressedAt;
    private Vector _grip;
    private Point _pointer, _at;
    private double _strength, _slot = 50;
    private bool _isInside, _isRunning;
    /// The button that closes the app pointed at, on the corner of its icon.
    private readonly Border _close;
    private readonly TranslateTransform _closePlace = new();
    private bool _canClose, _isOnClose, _pressedClose;
    private static readonly Brush CloseBack = new SolidColorBrush(Color.FromRgb(0x3A, 0x3A, 0x3F)), CloseLit = new SolidColorBrush(Color.FromRgb(0xE8, 0x3B, 0x4E));
    private TimeSpan _last;

    public DockBar()
    {
        Background = new SolidColorBrush(Color.FromArgb(1, 255, 255, 255));
        _glow.Fill = new RadialGradientBrush(Color.FromArgb(130, 0xFF, 0x4F, 0x9A), Color.FromArgb(0, 0xFF, 0x8A, 0x3D));
        _glow.RenderTransform = _glowPlace;
        SetLeft(_glow, -60);
        SetTop(_glow, -45);
        // On a plate of its own, as it lies over the row above
        _name = new Border
        {
            Child = _nameText, Background = new SolidColorBrush(Color.FromRgb(0x2A, 0x2A, 0x2E)), CornerRadius = new CornerRadius(9), Padding = new Thickness(9, 2, 9, 3),
            IsHitTestVisible = false, Opacity = 0, RenderTransform = _namePlace,
        };
        SetZIndex(_name, 2);
        _close = new Border
        {
            Width = CloseSize, Height = CloseSize, CornerRadius = new CornerRadius(CloseSize / 2), Background = CloseBack,
            BorderBrush = new SolidColorBrush(Color.FromArgb(0x66, 255, 255, 255)), BorderThickness = new Thickness(1), IsHitTestVisible = false, Opacity = 0, RenderTransform = _closePlace,
            Child = new Path
            {
                Data = Geometry.Parse("M0,0 L6,6 M6,0 L0,6"), Stroke = Brushes.White, StrokeThickness = 1.4, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            },
        };
        SetLeft(_close, -CloseSize / 2);
        SetTop(_close, -CloseSize / 2);
        SetZIndex(_close, 3);
        Children.Add(_glow);
        Children.Add(_name);
        Children.Add(_close);
        Unloaded += (_, _) => Stop();
    }

    public event Action<AppItem>? Picked;
    public event Action<AppItem>? MenuAsked;
    /// Whether the app can be closed from its icon, which then has a button for it.
    public Func<AppItem, bool>? CanClose { get; set; }
    public event Action<AppItem>? CloseAsked;
    /// Told the icon the pointer came to, or null when it left them.
    public event Action<AppItem?>? PointedAt;
    /// The most the icons may take of the width.
    public double Room { get; set; } = 1420;
    public event Action? DragStarted;
    /// Told the app that was dragged and all of them in their new order.
    public event Action<AppItem, List<AppItem>>? Moved;
    /// Whether an icon may be let go on another one, which then takes it in. Without it icons are only put in order.
    public Func<AppItem, AppItem, bool>? Takes { get; set; }
    public event Action<AppItem, AppItem>? DroppedOn;
    /// An icon carried out over the top, and where it is on the screen. Let go there, it is told once more.
    public event Action<AppItem, Point, bool>? CarriedOut;
    /// Where the icons gather. The middle, unless they belong to a folder that is elsewhere.
    public double? Anchor { get; set; }

    /// Keeps the name of an open folder and its light while the pointer is elsewhere.
    public void Hold(AppItem? app)
    {
        _held = app == null ? null : _tiles.Find(t => t.App.Path == app.Path);
        if (!_isInside) Point(_held);
    }

    /// The middle of an icon, before the pointer moves it.
    public double WhereIs(AppItem app) => CenterOf(Math.Max(0, _tiles.FindIndex(t => t.App.Path == app.Path))).X;

    /// The icon as it stands now, in the screen's own pixels.
    public Rect? OnScreen(AppItem app) =>
        IsVisible && _tiles.Find(t => t.App.Path == app.Path) is { } tile
            ? new Rect(tile.Icon.PointToScreen(new Point(0, 0)), tile.Icon.PointToScreen(new Point(IconSize, IconSize))) : null;

    /// From where to where the icons reach, with what they need to grow.
    public (double Left, double Right) Extent => (Middle - Grid.Width / 2 - 34, Middle + Grid.Width / 2 + 34);

    public void Show(List<AppItem> apps, Func<AppItem, bool> runs)
    {
        if (_dragged != null) return; // Shown again once it is put down
        var isShown = _tiles.Count > 0;
        var before = _tiles.ToDictionary(t => t.App.Path, StringComparer.OrdinalIgnoreCase);
        _tiles = [.. apps.Select(app =>
        {
            if (before.Remove(app.Path, out var tile)) { tile.App = app; tile.Icon.Source = app.Icon; return tile; }
            return Add(app);
        })];
        foreach (var gone in before.Values) Children.Remove(gone.View);
        if (isShown && !Motion.IsOff) foreach (var tile in _tiles.Where(t => double.IsNaN(t.X))) Rise(tile, 0, 24);
        foreach (var tile in _tiles)
        {
            var isRunning = runs(tile.App);
            if (isRunning != tile.IsRunning) Motion.Fade(tile.Dot, isRunning ? 1 : 0, 260);
            tile.IsRunning = isRunning;
        }
        OfferClose(_isInside ? _pointedAt : null);
        Start();
    }

    /// The icons rise one after another from the middle outwards, or all drop out of the anchor.
    public void Arrive(bool drops = false)
    {
        _isInside = false;
        _strength = 0;
        Point(null);
        _slot = Grid.Slot;
        var middle = Anchor ?? ActualWidth / 2;
        for (var i = 0; i < _tiles.Count; i++)
        {
            var tile = _tiles[i];
            var center = CenterOf(i);
            (tile.X, tile.Y) = (center.X, center.Y);
            if (Motion.IsOff) continue;
            Rise(tile, Math.Min(0.24, (Math.Abs(center.X - middle) + center.Y) / _slot * 0.022), drops ? -60 : 28);
            if (drops) (tile.X, tile.Y) = (middle, 0);
        }
        if (IsMouseOver) Follow(Mouse.GetPosition(this));
        Move(0);
        Start();
    }

    private static void Rise(Tile tile, double delay, double from)
    {
        tile.View.BeginAnimation(OpacityProperty, null);
        tile.View.Opacity = 0;
        tile.Hop.BeginAnimation(TranslateTransform.YProperty, null);
        tile.Hop.Y = from;
        Motion.To(tile.Hop, TranslateTransform.YProperty, 0, Motion.Glide, delay);
        Motion.Fade(tile.View, 1, 200, delay);
    }

    /// Jumps like an app that starts in the Mac's Dock.
    public void Bounce(AppItem app, int times)
    {
        if (Motion.IsOff || _tiles.Find(t => t.App.Path == app.Path) is not { } tile) return;
        var jump = new DoubleAnimation(0, -14, TimeSpan.FromMilliseconds(260))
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
            Icon = new Image { Source = app.Icon, Width = IconSize, Height = IconSize, RenderTransformOrigin = new Point(0.5, 0.5) },
            Dot = new Ellipse { Width = 4, Height = 4, Fill = Brushes.White, Opacity = 0 },
        };
        System.Windows.Automation.AutomationProperties.SetName(tile.Icon, app.Name);
        // The icon is drawn small already. The finer mode would draw it anew for every size on the way
        RenderOptions.SetBitmapScalingMode(tile.Icon, BitmapScalingMode.LowQuality);
        tile.Icon.RenderTransform = new TransformGroup { Children = { tile.Size, tile.Press, tile.Hop } };
        tile.Dot.RenderTransform = tile.DotPlace;
        tile.View.RenderTransform = tile.Place;
        SetLeft(tile.Icon, -IconSize / 2);
        SetTop(tile.Icon, -IconSize / 2);
        SetLeft(tile.Dot, -2);
        tile.View.Children.Add(tile.Icon);
        tile.View.Children.Add(tile.Dot);
        Children.Insert(Children.IndexOf(_name), tile.View);
        return tile;
    }

    // ---- Pointer

    private Tile? TileAt(Point point)
    {
        for (var i = 0; i < _tiles.Count; i++)
        {
            var center = CenterOf(i);
            if (Math.Abs(point.X - center.X) <= Grid.Slot / 2 && Math.Abs(point.Y - center.Y) <= Grid.RowHeight / 2) return _tiles[i];
        }
        return null;
    }

    private void Follow(Point point)
    {
        // Grows where the pointer came in, not on the way from where it last left
        if (!_isInside && _strength < 0.05) _at = point;
        _isInside = true;
        _pointer = point;
        var tile = TileAt(point);
        Cursor = tile == null ? Cursors.Arrow : Cursors.Hand;
        var isOther = tile != _pointedAt || !_wasTold;
        Point(tile);
        _wasTold = true;
        if (isOther)
        {
            OfferClose(tile);
            PointedAt?.Invoke(tile?.App);
        }
        LightClose(IsOnClose(point));
        Start();
    }

    private void OfferClose(Tile? tile)
    {
        var canClose = tile is { IsRunning: true } && CanClose?.Invoke(tile.App) == true;
        if (canClose != _canClose) Motion.Fade(_close, canClose ? 1 : 0, 120);
        _canClose = canClose;
        if (!canClose) LightClose(false);
    }

    /// A little more than the button itself, which is small.
    private bool IsOnClose(Point point) => _canClose && (point - new Point(_closePlace.X, _closePlace.Y)).Length <= CloseSize / 2 + 3;

    private void LightClose(bool isLit)
    {
        if (isLit == _isOnClose) return;
        _isOnClose = isLit;
        _close.Background = isLit ? CloseLit : CloseBack;
    }

    private void Point(Tile? tile)
    {
        if (tile != null) _nameText.Text = tile.App.Name;
        if (tile == null != (_pointedAt == null))
        {
            Motion.Fade(_name, tile == null ? 0 : 1, 140);
            Motion.Fade(_glow, tile == null ? 0 : 1, 260);
        }
        if (_pointedAt != null) SetZIndex(_pointedAt.View, 0);
        if (tile != null) SetZIndex(tile.View, 1);
        _pointedAt = tile;
        _wasTold = false;
        Start();
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        base.OnMouseMove(e);
        var at = e.GetPosition(this);
        if (_dragged == null && _pressed != null && (at - _pressedAt).Length > 6) Take(_pressed, at);
        if (_dragged != null) Drag(at); else Follow(at);
    }

    private void Take(Tile tile, Point at)
    {
        Release();
        OfferClose(null);
        _dragged = tile;
        _grip = new Point(tile.Place.X, tile.Y) - at;
        Point(tile);
        SetZIndex(tile.View, 1);
        DragStarted?.Invoke();
    }

    /// The others make room as the icon passes them.
    private void Drag(Point at)
    {
        _pointer = at;
        _isOut = CarriedOut != null && at.Y < -4;
        if (CarriedOut != null) CarriedOut(_dragged!.App, PointToScreen(at), false);
        var (over, side) = Over(at);
        _taker = null;
        if (!_isOut && _tiles[over] != _dragged)
        {
            if (side == 0 && Takes?.Invoke(_dragged!.App, _tiles[over].App) == true) _taker = _tiles[over];
            else
            {
                var from = _tiles.IndexOf(_dragged!);
                // Only once past its middle. Before, the icon may be meant to go into it
                var to = Takes == null ? over : side == 0 ? from : over + (side < 0 ? (from < over ? -1 : 0) : (from < over ? 0 : 1));
                if (to != from)
                {
                    _tiles.Remove(_dragged!);
                    _tiles.Insert(to, _dragged!);
                }
            }
        }
        // Above, the names are those of the icons it is carried over
        Point(_isOut ? null : _taker ?? _dragged);
        Start();
    }

    /// The icon nearest to a point, and whether the point is on it (0) or to its left or right.
    private (int Index, int Side) Over(Point at)
    {
        var nearest = Enumerable.Range(0, _tiles.Count).MinBy(i => (CenterOf(i) - at).LengthSquared);
        var x = at.X - CenterOf(nearest).X;
        return (nearest, Math.Abs(x) < Grid.Slot * 0.27 ? 0 : Math.Sign(x));
    }

    /// Lights up the icon that would take in one carried here from a folder. Says which it is, and before which icon it would stand otherwise.
    public (AppItem? Taker, int Before) Aim(AppItem? carried, Point onScreen)
    {
        var before = _taker;
        _taker = null;
        var index = 0;
        if (carried != null && _tiles.Count > 0)
        {
            var (over, side) = Over(PointFromScreen(onScreen));
            if (side == 0 && Takes?.Invoke(carried, _tiles[over].App) == true) _taker = _tiles[over];
            index = side > 0 ? over + 1 : over;
        }
        if (_taker != before) Point(_taker ?? _held);
        return (_taker?.App, index);
    }

    private void PutDown()
    {
        if (_dragged is not { } tile) return;
        var (taker, isOut) = (_taker, _isOut);
        (_dragged, _taker, _isOut) = (null, null, false);
        _isInside = IsMouseOver;
        if (!_isInside) Point(_held);
        Start();
        if (taker != null) { DroppedOn?.Invoke(tile.App, taker.App); return; }
        if (isOut) { CarriedOut?.Invoke(tile.App, PointToScreen(_pointer), true); return; }
        Moved?.Invoke(tile.App, [.. _tiles.Select(t => t.App)]);
    }

    protected override void OnLostMouseCapture(MouseEventArgs e)
    {
        base.OnLostMouseCapture(e);
        Release();
        PutDown();
    }

    protected override void OnMouseLeave(MouseEventArgs e)
    {
        base.OnMouseLeave(e);
        _isInside = false;
        OfferClose(null);
        Release();
        Point(_held);
        PointedAt?.Invoke(null);
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        Release();
        _pressedAt = e.GetPosition(this);
        _pressedClose = IsOnClose(_pressedAt);
        if (_pressedClose) return;
        _pressed = TileAt(_pressedAt);
        // The icon stays in hand when the pointer runs ahead of the notch
        if (_pressed != null) CaptureMouse();
        Squeeze(_pressed, 0.86);
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (_pressedClose)
        {
            _pressedClose = false;
            if (IsOnClose(e.GetPosition(this)) && _pointedAt is { } closing) CloseAsked?.Invoke(closing.App);
            return;
        }
        var tile = TileAt(e.GetPosition(this));
        var isClick = tile != null && tile == _pressed;
        ReleaseMouseCapture();
        if (isClick) Picked?.Invoke(tile!.App);
    }

    protected override void OnMouseRightButtonUp(MouseButtonEventArgs e)
    {
        if (TileAt(e.GetPosition(this)) is not { } tile || MenuAsked == null) return;
        e.Handled = true; // Not the notch's own menu
        MenuAsked(tile.App);
    }

    private void Release() { Squeeze(_pressed, 1); _pressed = null; }

    private static void Squeeze(Tile? tile, double size) { if (tile != null) Motion.Size(tile.Press, size, Motion.Pop); }

    // ---- Movement

    private DockGrid Grid => DockGrid.For(_tiles.Count, Room);

    private double Middle
    {
        get
        {
            var middle = ActualWidth / 2;
            var free = Math.Max(0, (Room - Grid.Width) / 2);
            return Math.Clamp(Anchor ?? middle, middle - free, middle + free);
        }
    }

    private Point CenterOf(int index)
    {
        var place = Grid.At(index);
        // A little below the middle: the name needs its room above
        return new Point(Middle + place.X, (Height - Grid.Height) / 2 + 6 + place.Y);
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
        if (Move(1 - Math.Exp(-18 * time))) Stop();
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
        _slot = Near(_slot, Grid.Slot, 0.02);
        _at = new Point(Near(_at.X, _pointer.X, 0.05), Near(_at.Y, _pointer.Y, 0.05));
        _strength = Near(_strength, _isInside && _dragged == null && !Motion.IsOff ? 1 : 0, 0.002);
        for (var i = 0; i < _tiles.Count; i++)
        {
            var tile = _tiles[i];
            var center = CenterOf(i);
            tile.Y = double.IsNaN(tile.X) ? center.Y : Near(tile.Y, center.Y, 0.05);
            tile.X = Near(tile.X, center.X, 0.05);
            if (tile == _dragged) (tile.X, tile.Y) = (_pointer.X + _grip.X, _pointer.Y + _grip.Y);
            var (x, y) = (tile.X - _at.X, tile.Y - _at.Y);
            var size = _slot * 0.88 * (1 + (DockWave.Scale(x, y) - 1) * _strength);
            if (tile == _dragged) size = _slot * (_taker != null || _isOut ? 0.75 : 1.1);
            if (tile == _taker) size = _slot * 1.25;
            tile.Place.X = tile.X + DockWave.Shift(x, y) * _strength;
            tile.Place.Y = tile.Y;
            tile.Size.ScaleX = tile.Size.ScaleY = size / IconSize;
            tile.DotPlace.Y = size / 2 + 1;
            if (tile != _pointedAt) continue;
            _name.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity));
            var (width, height) = (_name.DesiredSize.Width, _name.DesiredSize.Height);
            // Whole pixels keep the letters sharp
            _namePlace.X = Math.Round(Math.Clamp(tile.Place.X - width / 2, 8, Math.Max(8, ActualWidth - width - 8)));
            _namePlace.Y = Math.Round(tile.Y - size / 2 - height - 3);
            (_glowPlace.X, _glowPlace.Y) = (tile.Place.X, tile.Y);
            (_closePlace.X, _closePlace.Y) = (tile.Place.X + size / 2 - 6, tile.Y - size / 2 + 6);
        }
        return isThere;
    }
}
