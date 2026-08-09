using System.Windows;

namespace CodexNotify.Settings.Services;

public static class MotionProperties
{
    public static readonly DependencyProperty IsAnimationEnabledProperty =
        DependencyProperty.RegisterAttached(
            "IsAnimationEnabled",
            typeof(bool),
            typeof(MotionProperties),
            new FrameworkPropertyMetadata(SystemParameters.ClientAreaAnimation));

    public static bool GetIsAnimationEnabled(DependencyObject element) =>
        (bool)element.GetValue(IsAnimationEnabledProperty);

    public static void SetIsAnimationEnabled(DependencyObject element, bool value) =>
        element.SetValue(IsAnimationEnabledProperty, value);
}
