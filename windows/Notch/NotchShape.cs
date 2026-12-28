using System.Windows;
using System.Windows.Media;

namespace NotchMusic;

/// The outline of the notch. Open, its sides curve outwards into the edge of the screen, as on the Mac.
/// A wide page hangs below a short strip, and an open folder hangs below that page, all joined by curves.
public static class NotchShape
{
    /// How wide the notch may be at the top, and how low that part reaches.
    public const double Strip = 720, StripHeight = 36;
    private const double Flare = 20;

    /// The part below a wide page: from where it starts, and between which sides.
    public readonly record struct Drop(double Top, double Left, double Right);

    /// Attached goes from 0, a capsule that floats, to 1, a notch that hangs from the screen's edge.
    public static Geometry Draw(double width, double height, double attached, Drop? drop, double x = 0)
    {
        var side = Math.Max(0, (width - Strip) / 2);
        var strip = Math.Min(StripHeight, height);
        var body = drop is { } d ? Math.Min(d.Top, height) : height;
        // Corners give way when there is no room for them, so every one of them grows from nothing
        var shoulder = Math.Min(24, Math.Min(side, body - strip) / 2);
        var round = Math.Min(28, side > 0 ? Math.Min(body / 2, side / 2 + (body - strip) / 2) : body / 2);
        var flare = Flare - 8 * Math.Min(1, side / 40);
        var top = round + (-flare - round) * attached;

        var shape = new StreamGeometry();
        using (var pen = shape.Open())
        {
            // Left, from the top down, then the right side as its mirror image upwards
            var left = Side(side, top, strip, shoulder, body, round, height, drop is { } l ? Math.Max(0, l.Left) : null);
            var right = Side(side, top, strip, shoulder, body, round, height, drop is { } r ? Math.Max(0, width - r.Right) : null);
            // Hanging from the edge, it has no line along the top
            pen.BeginFigure(new Point(x + left[0].From.X, 0), true, top > 0);
            foreach (var (from, to, radius, isOutward) in left)
            {
                pen.LineTo(new Point(x + from.X, from.Y), true, false);
                pen.ArcTo(new Point(x + to.X, to.Y), new Size(radius, radius), 0, false, isOutward ? SweepDirection.Clockwise : SweepDirection.Counterclockwise, true, false);
            }
            foreach (var (from, to, radius, isOutward) in Enumerable.Reverse(right))
            {
                pen.LineTo(new Point(x + width - to.X, to.Y), true, false);
                pen.ArcTo(new Point(x + width - from.X, from.Y), new Size(radius, radius), 0, false, isOutward ? SweepDirection.Clockwise : SweepDirection.Counterclockwise, true, false);
            }
        }
        shape.Freeze();
        return shape;
    }

    /// The corners down one side. Outward ones curve away from the notch.
    private static List<(Point From, Point To, double Radius, bool IsOutward)> Side(
        double side, double top, double strip, double shoulder, double body, double round, double height, double? drop)
    {
        var corners = new List<(Point, Point, double, bool)> { (new(side + top, 0), new(side, Math.Abs(top)), Math.Abs(top), top < 0) };
        if (shoulder > 0)
        {
            corners.Add((new(side, strip - Math.Min(shoulder, strip + Math.Min(0, top))), new(side - shoulder, strip), shoulder, true));
            corners.Add((new(shoulder, strip), new(0, strip + shoulder), shoulder, false));
            round = Math.Min(round, (body - strip) / 2);
        }
        if (drop is { } at && height > body)
        {
            var end = Math.Min(round, at / 2);
            var turn = Math.Min(22, Math.Min(at, height - body) / 2);
            corners.Add((new(0, body - end), new(end, body), end, false));
            corners.Add((new(at - turn, body), new(at, body + turn), turn, true));
            var last = Math.Min(26, (height - body) / 2);
            corners.Add((new(at, height - last), new(at + last, height), last, false));
        }
        else corners.Add((new(0, body - round), new(round, body), round, false));
        return corners;
    }
}
