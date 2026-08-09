using System.IO;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Media.Animation;
using System.Windows.Interop;

namespace CodexNotify.Settings.Services;

internal static class WindowMaterialService
{
    private const int WcaAccentPolicy = 19;
    private const int AccentEnableAcrylicBlurBehind = 4;
    private const int AccentFlagsDrawAllBorders = 2;
    private const int DwmwaWindowCornerPreference = 33;
    private const int DwmWindowCornerDoNotRound = 1;
    private const int DwmWindowCornerRound = 2;
    private const double InactiveOverlayOpacity = 0.48;
    private const int MaterialTransitionMilliseconds = 180;

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int valueSize);

    [DllImport("user32.dll", EntryPoint = "SetWindowCompositionAttribute")]
    private static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref WindowCompositionAttributeData data);

    [StructLayout(LayoutKind.Sequential)]
    private struct AccentPolicy
    {
        public int AccentState;
        public int AccentFlags;
        public uint GradientColor;
        public int AnimationId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WindowCompositionAttributeData
    {
        public int Attribute;
        public IntPtr Data;
        public int SizeOfData;
    }

    public static bool TryApply(Window window, uint gradientColor = 0x99FBF7F5)
    {
        var hwnd = new WindowInteropHelper(window).Handle;
        if (hwnd == IntPtr.Zero) return false;

        try
        {
            // Keep the root WPF HWND on its own painted client surface. Both
            // Desktop Acrylic and full-window DWM frame extension can become
            // a covering backdrop on affected Windows/WPF combinations.
            // Native corner preference is safe; the visual material is
            // provided by the opaque WPF surface and its gradients.
            ApplyWindowCorners(window);
            return false;
        }
        catch (Exception exception) when (IsOptionalMaterialFailure(exception))
        {
            return false;
        }
    }

    public static void UpdateActivationState(
        Window window,
        bool isActive,
        UIElement? inactiveOverlay = null,
        bool reducedMotion = false)
    {
        try
        {
            CompositionAcrylicAdapter.TrySetActive(window, isActive);
        }
        catch (Exception exception) when (IsOptionalMaterialFailure(exception))
        {
        }

        if (inactiveOverlay is null) return;

        var currentOpacity = inactiveOverlay.Opacity;
        var targetOpacity = isActive ? 0 : InactiveOverlayOpacity;
        inactiveOverlay.BeginAnimation(UIElement.OpacityProperty, null);
        if (reducedMotion)
        {
            inactiveOverlay.Opacity = targetOpacity;
            return;
        }

        inactiveOverlay.BeginAnimation(
            UIElement.OpacityProperty,
            new DoubleAnimation
            {
                From = currentOpacity,
                To = targetOpacity,
                Duration = new Duration(TimeSpan.FromMilliseconds(MaterialTransitionMilliseconds)),
                EasingFunction = new CubicEase { EasingMode = EasingMode.EaseOut }
            });
    }

    public static void Dispose(Window window)
    {
        try
        {
            CompositionAcrylicAdapter.Dispose(window);
        }
        catch (Exception exception) when (IsOptionalMaterialFailure(exception))
        {
        }
    }

    public static void ApplyWindowCorners(Window window)
    {
        var hwnd = new WindowInteropHelper(window).Handle;
        if (hwnd == IntPtr.Zero) return;

        try
        {
            if (Environment.OSVersion.Version.Build < 22000) return;
            var preference = window.WindowState == WindowState.Maximized
                ? DwmWindowCornerDoNotRound
                : DwmWindowCornerRound;
            SetAttribute(hwnd, DwmwaWindowCornerPreference, preference);
        }
        catch (DllNotFoundException)
        {
        }
        catch (EntryPointNotFoundException)
        {
        }
    }

    private static bool TryApplyAcrylic(IntPtr hwnd, uint gradientColor)
    {
        var policy = new AccentPolicy
        {
            AccentState = AccentEnableAcrylicBlurBehind,
            AccentFlags = AccentFlagsDrawAllBorders,
            GradientColor = gradientColor,
            AnimationId = 0
        };
        var policySize = Marshal.SizeOf<AccentPolicy>();
        var policyPointer = Marshal.AllocHGlobal(policySize);
        try
        {
            Marshal.StructureToPtr(policy, policyPointer, false);
            var data = new WindowCompositionAttributeData
            {
                Attribute = WcaAccentPolicy,
                Data = policyPointer,
                SizeOfData = policySize
            };
            return SetWindowCompositionAttribute(hwnd, ref data) != 0;
        }
        catch (DllNotFoundException)
        {
            return false;
        }
        catch (EntryPointNotFoundException)
        {
            return false;
        }
        finally
        {
            Marshal.FreeHGlobal(policyPointer);
        }
    }

    private static bool SetAttribute(IntPtr hwnd, int attribute, int value)
    {
        var result = DwmSetWindowAttribute(hwnd, attribute, ref value, sizeof(int));
        return result == 0;
    }

    private static bool IsOptionalMaterialFailure(Exception exception)
    {
        return exception is DllNotFoundException
            or EntryPointNotFoundException
            or FileNotFoundException
            or FileLoadException
            or BadImageFormatException
            or TypeLoadException
            or TypeInitializationException
            or MissingMethodException
            or NotSupportedException
            or InvalidCastException
            or ArgumentException
            or InvalidOperationException
            or ObjectDisposedException
            or UnauthorizedAccessException
            or COMException;
    }
}
