using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

namespace NotchMusic;

/// The strip where the cat and the dog play. Every drawn pixel covers a whole number of the screen's, so it stays sharp.
public class PetView : FrameworkElement
{
    /// Few frames: it is how such figures move, and each one costs the processor.
    private readonly DispatcherTimer _frame = new(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(80) };
    private PetScene? _scene;
    private WriteableBitmap? _image;
    private DateTime _day;
    private int _game;

    public PetView()
    {
        IsHitTestVisible = false;
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.NearestNeighbor);
        _frame.Tick += (_, _) => DrawFrame();
        Unloaded += (_, _) => _frame.Stop();
    }

    /// Only while they can be seen. A still picture when Windows' animations are off.
    public bool Moves
    {
        set
        {
            if (value) DrawFrame();
            _frame.IsEnabled = value && !Motion.IsOff;
        }
    }

    private double PixelSize
    {
        get
        {
            var scale = VisualTreeHelper.GetDpi(this).DpiScaleY;
            return Math.Max(1, Math.Floor(ActualHeight * scale / PetScene.Height)) / scale;
        }
    }

    private void DrawFrame()
    {
        var width = (int)(ActualWidth / PixelSize);
        if (width < 100) return; // Not laid out yet
        if (_image?.PixelWidth != width)
        {
            _scene = new PetScene(width);
            _image = new WriteableBitmap(width, PetScene.Height, 96, 96, PixelFormats.Pbgra32, null);
            InvalidateVisual();
        }
        var now = DateTime.Now;
        if (now.Date != _day) (_day, _game) = (now.Date, PetScene.GameOn(now));
        _scene!.Draw(Motion.IsOff ? 5.2 : now.TimeOfDay.TotalSeconds, now.Month, _game);
        _image.WritePixels(new Int32Rect(0, 0, width, PetScene.Height), _scene.Pixels, width * 4, 0);
    }

    protected override void OnRenderSizeChanged(SizeChangedInfo info)
    {
        base.OnRenderSizeChanged(info);
        DrawFrame();
    }

    protected override void OnRender(DrawingContext drawing)
    {
        if (_image == null) return;
        var (width, height) = (_image.PixelWidth * PixelSize, PetScene.Height * PixelSize);
        drawing.DrawImage(_image, new Rect((ActualWidth - width) / 2, ActualHeight - height, width, height));
    }
}
