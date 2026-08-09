using System.ComponentModel;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Animation;
using CodexNotify.Settings.Services;

namespace CodexNotify.Settings;

public enum PromptResult
{
    Cancel,
    Primary,
    Secondary
}

public partial class PromptWindow : Window
{
    private const int ModalDurationMilliseconds = 220;
    private readonly bool _reducedMotion = !SystemParameters.ClientAreaAnimation;
    private TaskCompletionSource? _surfaceAnimationCompletion;
    private bool _isClosing;
    private bool _allowClose;

    public PromptWindow(string title, string message, string primaryText, string secondaryText, string cancelText, bool showSecondary = true)
    {
        InitializeComponent();
        TitleText.Text = title;
        MessageText.Text = message;
        PrimaryButton.Content = primaryText;
        SecondaryButton.Content = secondaryText;
        CancelButton.Content = cancelText;
        SecondaryButton.Visibility = showSecondary ? Visibility.Visible : Visibility.Collapsed;
        SetButtonsEnabled(false);
    }

    public PromptResult Result { get; private set; } = PromptResult.Cancel;

    private void Window_SourceInitialized(object? sender, EventArgs e)
    {
        WindowMaterialService.ApplyWindowCorners(this);
    }

    private void Window_Activated(object? sender, EventArgs e)
    {
        WindowMaterialService.UpdateActivationState(this, true, InactiveMaterialOverlay, _reducedMotion);
    }

    private void Window_Deactivated(object? sender, EventArgs e)
    {
        WindowMaterialService.UpdateActivationState(this, false, InactiveMaterialOverlay, _reducedMotion);
    }

    private void Window_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        WindowMaterialService.ApplyWindowCorners(this);
    }

    private async void Window_Loaded(object sender, RoutedEventArgs e)
    {
        Activate();
        WindowMaterialService.TryApply(this, 0xB8FFFFFF);
        WindowMaterialService.UpdateActivationState(this, true, InactiveMaterialOverlay, _reducedMotion);
        if (_reducedMotion)
        {
            SetStaticSurface();
            SetButtonsEnabled(true);
            return;
        }

        await AnimateSurfaceAsync(1, 1, ModalDurationMilliseconds);
        if (!_isClosing) SetButtonsEnabled(true);
    }

    private async void PrimaryButton_Click(object sender, RoutedEventArgs e) => await CloseWithResultAsync(PromptResult.Primary, true);
    private async void SecondaryButton_Click(object sender, RoutedEventArgs e) => await CloseWithResultAsync(PromptResult.Secondary, false);
    private async void CancelButton_Click(object sender, RoutedEventArgs e) => await CloseWithResultAsync(PromptResult.Cancel, false);

    private async Task CloseWithResultAsync(PromptResult result, bool dialogResult)
    {
        if (_isClosing) return;

        _isClosing = true;
        Result = result;
        SetButtonsEnabled(false);
        if (!_reducedMotion) await AnimateSurfaceAsync(0, 0.98, ModalDurationMilliseconds);

        _allowClose = true;
        DialogResult = dialogResult;
    }

    private async void Window_Closing(object? sender, CancelEventArgs e)
    {
        if (_allowClose)
        {
            WindowMaterialService.Dispose(this);
            return;
        }
        e.Cancel = true;
        if (_isClosing) return;

        _isClosing = true;
        Result = PromptResult.Cancel;
        SetButtonsEnabled(false);
        if (!_reducedMotion) await AnimateSurfaceAsync(0, 0.98, ModalDurationMilliseconds);

        _allowClose = true;
        Close();
    }

    private void SetButtonsEnabled(bool enabled)
    {
        PrimaryButton.IsEnabled = enabled;
        SecondaryButton.IsEnabled = enabled;
        CancelButton.IsEnabled = enabled;
    }

    private void SetStaticSurface()
    {
        StopSurfaceAnimation();
        PromptSurface.Opacity = 1;
        var scale = (ScaleTransform)PromptSurface.RenderTransform;
        scale.ScaleX = 1;
        scale.ScaleY = 1;
    }

    private async Task AnimateSurfaceAsync(double opacityTo, double scaleTo, int durationMilliseconds)
    {
        var currentOpacity = PromptSurface.Opacity;
        var scale = (ScaleTransform)PromptSurface.RenderTransform;
        var currentScaleX = scale.ScaleX;
        var currentScaleY = scale.ScaleY;
        StopSurfaceAnimation();

        var completion = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        _surfaceAnimationCompletion = completion;
        var duration = new Duration(TimeSpan.FromMilliseconds(durationMilliseconds));
        var opacity = new DoubleAnimation(currentOpacity, opacityTo, duration)
        {
            EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }
        };
        var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
        var scaleX = new DoubleAnimation(currentScaleX, scaleTo, duration) { EasingFunction = ease };
        var scaleY = new DoubleAnimation(currentScaleY, scaleTo, duration) { EasingFunction = ease };
        opacity.Completed += (_, _) => completion.TrySetResult();

        PromptSurface.BeginAnimation(UIElement.OpacityProperty, opacity);
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, scaleX);
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, scaleY);

        await completion.Task;
        if (!ReferenceEquals(_surfaceAnimationCompletion, completion)) return;

        PromptSurface.BeginAnimation(UIElement.OpacityProperty, null);
        PromptSurface.Opacity = opacityTo;
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, null);
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, null);
        scale.ScaleX = scaleTo;
        scale.ScaleY = scaleTo;
        _surfaceAnimationCompletion = null;
    }

    private void StopSurfaceAnimation()
    {
        _surfaceAnimationCompletion?.TrySetResult();
        _surfaceAnimationCompletion = null;
        PromptSurface.BeginAnimation(UIElement.OpacityProperty, null);
        var scale = (ScaleTransform)PromptSurface.RenderTransform;
        scale.BeginAnimation(ScaleTransform.ScaleXProperty, null);
        scale.BeginAnimation(ScaleTransform.ScaleYProperty, null);
    }
}
