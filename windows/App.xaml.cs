using System.Windows;

namespace NotchMusic;

public partial class App : Application
{
    private Mutex? _onlyOne;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        _onlyOne = new Mutex(true, "NotchMusic", out var isFirst);
        if (!isFirst) { Shutdown(); return; }
        new NotchWindow().Show();
    }
}
