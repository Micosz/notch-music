using System.Windows;

namespace NotchMusic;

/// The frame of a cover follows its shape, from an upright video's to a wide one's. Anything beyond is cut.
public static class CoverFrame
{
    public static Size For(double shape, double side, double wide)
    {
        if (!double.IsFinite(shape) || Math.Abs(shape - 1) < 0.06) return new Size(side, side);
        shape = Math.Clamp(shape, 9 / 16.0, 16 / 9.0);
        if (shape < 1) return new Size(Math.Round(side * shape), side);
        var width = Math.Min(wide, side * shape);
        return new Size(Math.Round(width), Math.Round(width / shape));
    }
}
