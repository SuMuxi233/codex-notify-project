using System.IO;
using System.Numerics;
using System.Runtime.InteropServices;
using System.Runtime.CompilerServices;
using System.Windows;
using System.Windows.Interop;
using Microsoft.UI;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.Windows.ApplicationModel.DynamicDependency;
using Windows.UI;
using Windows.UI.Composition;
using Windows.UI.Composition.Desktop;

namespace CodexNotify.Settings.Services;

/// <summary>
/// Optional Win32 bridge for the Windows App SDK Desktop Acrylic controller.
/// The WPF/DWM path remains the fallback when the runtime or policy does not
/// allow the Composition backdrop.
/// </summary>
internal static class CompositionAcrylicAdapter
{
    private const int DwmwaUseHostBackdropBrush = 17;
    private const uint WindowsAppSdkMajorMinor = 0x00010008;
    private const string WindowsAppSdkVersionTag = "";
    private const ulong WindowsAppSdkMinimumRuntimeVersion = 0x1F40039906030000;
    private static readonly Guid CompositorDesktopInteropGuid = new("29E691FA-4567-4DCA-B319-D0F207EB6807");
    private static readonly Guid CompositionTargetGuid = new("A1BEA8BA-D726-4663-8129-6B5E7927FFA6");
    private static readonly Guid SystemBackdropControllerGuid = new("5632D76C-0B74-5B52-AA33-80262068AEB2");
    private static readonly SystemBackdropTheme LightTheme = SystemBackdropTheme.Light;
    private static readonly DesktopAcrylicKind AcrylicKind = DesktopAcrylicKind.Default;

    private static readonly ConditionalWeakTable<Window, Session> Sessions = new();
    private static Windows.System.DispatcherQueueController? _dispatcherQueueController;
    private static bool _ownsDispatcherQueueController;
    private static bool _windowsAppSdkInitialized;
    private static int _sessionCount;

    public static bool TryApply(Window window, uint gradientColor)
    {
        if (!IsSupportedByPolicy())
        {
            return false;
        }

        var hwnd = new WindowInteropHelper(window).Handle;
        if (hwnd == IntPtr.Zero || Environment.OSVersion.Version.Build < 22000)
        {
            return false;
        }

        Dispose(window);
        var sessionAdded = false;
        Compositor? compositor = null;
        CompositionTarget? target = null;
        ContainerVisual? compositionRoot = null;
        DesktopAcrylicController? controller = null;

        try
        {
            if (!EnsureWindowsAppSdk())
            {
                return false;
            }

            if (!TrySetHostBackdropBrush(hwnd, enabled: true))
            {
                return false;
            }

            if (!EnsureDispatcherQueue())
            {
                return false;
            }
            if (!DesktopAcrylicController.IsSupported())
            {
                return false;
            }

            compositor = new Compositor();
            target = CreateDesktopWindowTarget(compositor, hwnd);
            if (target is null)
            {
                return false;
            }

            compositionRoot = compositor.CreateContainerVisual();
            compositionRoot.RelativeSizeAdjustment = new Vector2(1, 1);
            target.Root = compositionRoot;

            controller = new DesktopAcrylicController
            {
                Kind = AcrylicKind,
                TintColor = ToColor(gradientColor),
                TintOpacity = Session.ActiveTintOpacity,
                LuminosityOpacity = Session.ActiveLuminosityOpacity,
                FallbackColor = ToOpaqueColor(gradientColor)
            };
            var configuration = new SystemBackdropConfiguration
            {
                IsHighContrast = SystemParameters.HighContrast,
                IsInputActive = window.IsActive,
                Theme = LightTheme,
                HighContrastBackgroundColor = ToOpaqueColor(gradientColor)
            };

            controller.SetSystemBackdropConfiguration(configuration);
            var windowId = new Microsoft.UI.WindowId(unchecked((ulong)hwnd.ToInt64()));
            var targetApplied = TrySetTarget(controller, windowId, target);
            if (!targetApplied)
            {
                return false;
            }

            Sessions.Add(window, new Session(compositor, target, compositionRoot, controller, configuration));
            Interlocked.Increment(ref _sessionCount);
            sessionAdded = true;
            return true;
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
            Dispose(window);
            return false;
        }
        finally
        {
            if (!sessionAdded)
            {
                DisposeUnownedResources(controller, compositionRoot, target, compositor);
                TrySetHostBackdropBrush(hwnd, enabled: false);
                ShutdownDispatcherQueueIfUnused();
                ShutdownWindowsAppSdkIfUnused();
            }
        }
    }

    public static bool IsPolicyAllowed()
    {
        return IsSupportedByPolicy();
    }

    public static bool TrySetActive(Window window, bool isActive)
    {
        if (!Sessions.TryGetValue(window, out var session)) return false;

        try
        {
            session.SetActive(isActive);
            return true;
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
            Dispose(window);
            return false;
        }
    }

    public static void Dispose(Window window)
    {
        if (Sessions.TryGetValue(window, out var session))
        {
            Sessions.Remove(window);
            session.Dispose();
            Interlocked.Decrement(ref _sessionCount);
        }

        var hwnd = new WindowInteropHelper(window).Handle;
        if (hwnd != IntPtr.Zero)
        {
            TrySetHostBackdropBrush(hwnd, enabled: false);
        }
        ShutdownDispatcherQueueIfUnused();
        ShutdownWindowsAppSdkIfUnused();
    }

    private static bool IsSupportedByPolicy()
    {
        if (SystemParameters.HighContrast || !SystemParameters.IsGlassEnabled) return false;
        if (TransparencyEffectsDisabled()) return false;

        try
        {
            return Windows.System.Power.PowerManager.EnergySaverStatus != Windows.System.Power.EnergySaverStatus.On;
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
            // A missing power API should not make the settings window fail.
            return true;
        }
    }

    private static bool EnsureDispatcherQueue()
    {
        if (Windows.System.DispatcherQueue.GetForCurrentThread() is not null) return true;
        if (_dispatcherQueueController is not null) return true;

        var options = new DispatcherQueueOptions
        {
            Size = Marshal.SizeOf<DispatcherQueueOptions>(),
            ThreadType = DispatcherQueueThreadType.Current,
            ApartmentType = DispatcherQueueApartmentType.Sta
        };
        var hr = CreateDispatcherQueueController(options, out var controllerPointer);
        if (hr < 0 || controllerPointer == IntPtr.Zero) return false;

        _dispatcherQueueController = Windows.System.DispatcherQueueController.FromAbi(controllerPointer);
        _ownsDispatcherQueueController = true;
        return _dispatcherQueueController.DispatcherQueue is not null;
    }

    private static bool EnsureWindowsAppSdk()
    {
        if (_windowsAppSdkInitialized) return true;

        try
        {
            var minimumVersion = new PackageVersion(WindowsAppSdkMinimumRuntimeVersion);
            if (!Bootstrap.TryInitialize(
                    WindowsAppSdkMajorMinor,
                    WindowsAppSdkVersionTag,
                    minimumVersion,
                    Bootstrap.InitializeOptions.None,
                    out _))
            {
                return false;
            }

            _windowsAppSdkInitialized = true;
            return true;
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
            return false;
        }
    }

    private static bool TransparencyEffectsDisabled()
    {
        try
        {
            using var personalize = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(
                @"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize");
            return personalize?.GetValue("EnableTransparency") is int value && value == 0;
        }
        catch (System.Security.SecurityException)
        {
            return false;
        }
        catch (UnauthorizedAccessException)
        {
            return false;
        }
    }

    private static CompositionTarget? CreateDesktopWindowTarget(Compositor compositor, IntPtr hwnd)
    {
        // Query the custom IUnknown interface through CsWinRT, then invoke
        // the documented vtable slot directly. CLR COM RCWs can use an
        // incompatible vtable for this WinRT object on modern .NET.
        var nativeObject = ((WinRT.IWinRTObject)compositor).NativeObject;
        var queryResult = nativeObject.TryAs(CompositorDesktopInteropGuid, out var interopPointer);
        if (queryResult < 0 || interopPointer == IntPtr.Zero) return null;

        IntPtr targetPointer;
        try
        {
            var vtable = Marshal.ReadIntPtr(interopPointer);
            var createTargetPointer = Marshal.ReadIntPtr(vtable, IntPtr.Size * 3);
            var createTarget = Marshal.GetDelegateForFunctionPointer<CreateDesktopWindowTargetDelegate>(createTargetPointer);
            // The backdrop target must sit behind the WPF visual tree. A
            // topmost target paints the Acrylic surface over every control,
            // leaving a blank-looking settings window on the desktop.
            var hr = createTarget(interopPointer, hwnd, isTopmost: 0, out targetPointer);
            if (hr < 0) return null;
        }
        finally
        {
            Marshal.Release(interopPointer);
        }

        if (targetPointer == IntPtr.Zero) return null;

        // CsWinRT wraps the returned WinRT interface reference; the Session
        // owns the projected target for the lifetime of the backdrop.
        var compositionTarget = WinRT.ComWrappersSupport.CreateRcwForComObject<DesktopWindowTarget>(targetPointer);
        return compositionTarget;
    }

    private static bool TrySetHostBackdropBrush(IntPtr hwnd, bool enabled)
    {
        try
        {
            var value = enabled ? 1 : 0;
            return DwmSetWindowAttribute(hwnd, DwmwaUseHostBackdropBrush, ref value, sizeof(int)) == 0;
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
            return false;
        }
    }

    private static void DisposeUnownedResources(
        DesktopAcrylicController? controller,
        ContainerVisual? compositionRoot,
        CompositionTarget? target,
        Compositor? compositor)
    {
        try
        {
            controller?.RemoveAllSystemBackdropTargets();
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
        }

        TryDispose(controller);
        TryDispose(compositionRoot);
        TryDispose(target);
        TryDispose(compositor);
    }

    private static void TryDispose(IDisposable? resource)
    {
        try
        {
            resource?.Dispose();
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
        }
    }

    private static void ShutdownDispatcherQueueIfUnused()
    {
        if (_sessionCount != 0 || !_ownsDispatcherQueueController || _dispatcherQueueController is null) return;
        try
        {
            _ = _dispatcherQueueController.ShutdownQueueAsync();
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
        }
        _dispatcherQueueController = null;
        _ownsDispatcherQueueController = false;
    }

    private static void ShutdownWindowsAppSdkIfUnused()
    {
        if (_sessionCount != 0 || !_windowsAppSdkInitialized) return;

        try
        {
            Bootstrap.Shutdown();
        }
        catch (Exception exception) when (IsOptionalFailure(exception))
        {
        }
        _windowsAppSdkInitialized = false;
    }

    private static bool TrySetTarget(
        DesktopAcrylicController controller,
        Microsoft.UI.WindowId windowId,
        CompositionTarget target)
    {
        var controllerReference = ((WinRT.IWinRTObject)controller).NativeObject;
        var queryResult = controllerReference.TryAs(SystemBackdropControllerGuid, out var controllerPointer);
        if (queryResult < 0 || controllerPointer == IntPtr.Zero) return false;

        try
        {
            var targetReference = ((WinRT.IWinRTObject)target).NativeObject;
            var targetQueryResult = targetReference.TryAs(CompositionTargetGuid, out var targetPointer);
            if (targetQueryResult < 0 || targetPointer == IntPtr.Zero) return false;

            try
            {
                var vtable = Marshal.ReadIntPtr(controllerPointer);
                var setTargetPointer = Marshal.ReadIntPtr(vtable, IntPtr.Size * 6);
                var setTarget = Marshal.GetDelegateForFunctionPointer<SetTargetWithWindowIdDelegate>(setTargetPointer);
                var hr = setTarget(controllerPointer, windowId, targetPointer, out var succeeded);
                return hr >= 0 && succeeded != 0;
            }
            finally
            {
                Marshal.Release(targetPointer);
            }
        }
        finally
        {
            Marshal.Release(controllerPointer);
        }
    }

    private static Color ToColor(uint argb)
    {
        return Color.FromArgb(
            255,
            (byte)((argb >> 16) & 0xFF),
            (byte)((argb >> 8) & 0xFF),
            (byte)(argb & 0xFF));
    }

    private static Color ToOpaqueColor(uint argb) => ToColor(argb);

    private static bool IsOptionalFailure(Exception exception)
    {
        return exception is DllNotFoundException
            or EntryPointNotFoundException
            or FileNotFoundException
            or FileLoadException
            or BadImageFormatException
            or TypeLoadException
            or MissingMethodException
            or NotSupportedException
            or InvalidCastException
            or ArgumentException
            or InvalidOperationException
            or ObjectDisposedException
            or UnauthorizedAccessException
            or COMException
            or TypeInitializationException;
    }

    [DllImport("dwmapi.dll")]
    private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attribute, ref int value, int valueSize);

    [DllImport("coremessaging.dll", EntryPoint = "CreateDispatcherQueueController")]
    private static extern int CreateDispatcherQueueController(
        DispatcherQueueOptions options,
        out IntPtr dispatcherQueueController);

    private enum DispatcherQueueThreadType
    {
        Dedicated = 1,
        Current = 2
    }

    private enum DispatcherQueueApartmentType
    {
        None = 0,
        Asta = 1,
        Sta = 2
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct DispatcherQueueOptions
    {
        public int Size;
        public DispatcherQueueThreadType ThreadType;
        public DispatcherQueueApartmentType ApartmentType;
    }

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int CreateDesktopWindowTargetDelegate(
        IntPtr self,
        IntPtr hwndTarget,
        int isTopmost,
        out IntPtr target);

    [UnmanagedFunctionPointer(CallingConvention.StdCall)]
    private delegate int SetTargetWithWindowIdDelegate(
        IntPtr self,
        Microsoft.UI.WindowId windowId,
        IntPtr target,
        out byte succeeded);

    private sealed class Session : IDisposable
    {
        internal const float ActiveTintOpacity = 0.68f;
        internal const float InactiveTintOpacity = 0.74f;
        internal const float ActiveLuminosityOpacity = 0.72f;
        internal const float InactiveLuminosityOpacity = 0.68f;

        private readonly Compositor _compositor;
        private readonly CompositionTarget _target;
        private readonly ContainerVisual _root;
        private readonly DesktopAcrylicController _controller;
        private readonly SystemBackdropConfiguration _configuration;
        private bool _disposed;

        internal Session(
            Compositor compositor,
            CompositionTarget target,
            ContainerVisual root,
            DesktopAcrylicController controller,
            SystemBackdropConfiguration configuration)
        {
            _compositor = compositor;
            _target = target;
            _root = root;
            _controller = controller;
            _configuration = configuration;
        }

        internal void SetActive(bool isActive)
        {
            _configuration.IsInputActive = isActive;
            _controller.TintOpacity = isActive ? ActiveTintOpacity : InactiveTintOpacity;
            _controller.LuminosityOpacity = isActive ? ActiveLuminosityOpacity : InactiveLuminosityOpacity;
            _controller.SetSystemBackdropConfiguration(_configuration);
        }

        public void Dispose()
        {
            if (_disposed) return;
            _disposed = true;
            _controller.RemoveAllSystemBackdropTargets();
            _controller.Dispose();
            _root.Dispose();
            _target.Dispose();
            _compositor.Dispose();
        }
    }
}
