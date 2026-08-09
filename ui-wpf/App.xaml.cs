using System.IO;
using System.Windows;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;

namespace CodexNotify.Settings;

public partial class App : Application
{
    private void ToggleSwitch_Loaded(object sender, RoutedEventArgs e)
    {
        if (sender is ToggleButton toggle) SetToggleThumbPosition(toggle, false);
    }

    private void ToggleSwitch_StateChanged(object sender, RoutedEventArgs e)
    {
        if (sender is not ToggleButton toggle) return;
        if (!toggle.IsLoaded)
        {
            toggle.Dispatcher.BeginInvoke(DispatcherPriority.Loaded, new Action(() => SetToggleThumbPosition(toggle, true)));
            return;
        }
        SetToggleThumbPosition(toggle, true);
    }

    private static void SetToggleThumbPosition(ToggleButton toggle, bool animate)
    {
        if (toggle.Template.FindName("ThumbTransform", toggle) is not TranslateTransform transform) return;

        var target = toggle.IsChecked == true ? 24d : 0d;
        var current = transform.X;
        transform.BeginAnimation(TranslateTransform.XProperty, null);
        if (!animate || !SystemParameters.ClientAreaAnimation || Math.Abs(current - target) < 0.01)
        {
            transform.X = target;
            return;
        }

        transform.X = current;
        transform.BeginAnimation(
            TranslateTransform.XProperty,
            new DoubleAnimation
            {
                From = current,
                To = target,
                Duration = new Duration(TimeSpan.FromMilliseconds(300)),
                EasingFunction = new ElasticEase { EasingMode = EasingMode.EaseOut, Oscillations = 1, Springiness = 5 },
                FillBehavior = FillBehavior.HoldEnd
            },
            HandoffBehavior.SnapshotAndReplace);
    }

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var renderIndex = Array.FindIndex(e.Args, argument => string.Equals(argument, "--render", StringComparison.OrdinalIgnoreCase));
        var window = new MainWindow();
        if (renderIndex >= 0 && renderIndex + 1 < e.Args.Length)
        {
            window.RenderPath = Path.GetFullPath(e.Args[renderIndex + 1]);
        }
        window.StartAdvanced = e.Args.Any(argument => string.Equals(argument, "--advanced", StringComparison.OrdinalIgnoreCase));
        MainWindow = window;
        window.Show();
    }
}
