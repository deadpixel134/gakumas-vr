using System.Runtime.InteropServices;

namespace Doorstop;

internal sealed partial class MainThreadSampler
{
    private bool _limitClassroomBackground;
    private DesktopBinding? _desktopBinding;
    private bool _desktopBindingFailed;
    private long _nextDesktopAttempt;

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate void FreeDesktopHandle(IntPtr handle);

    // Each binding owns the small texture and roots the borrowed objects until restoration.
    private sealed class DesktopBinding
    {
        public string Scene = "";
        public int Width, Height;
        public IntPtr Camera, Surface, Original, Small;
        public IntPtr CameraGet, CameraSet, ImageGet, ImageSet, Alive, Destroy;
        public readonly List<IntPtr> Handles = new(4);
        public FreeDesktopHandle Free = null!;
    }

    private void ReportDesktopBinding(string reason)
    {
        RuntimeProbe.Append(_logPath, new ProbeEvent
        {
            TimestampUtc = DateTimeOffset.UtcNow,
            Event = "classroom-desktop-background",
            ProcessId = Environment.ProcessId,
            Reason = reason
        });
    }

    private bool DesktopAlive(DesktopBinding binding, IntPtr value)
    {
        if (value == IntPtr.Zero) return false;
        IntPtr boxed = InvokeWithObjectArgument(binding.Alive, IntPtr.Zero, value);
        IntPtr data = boxed == IntPtr.Zero ? IntPtr.Zero : _api.ObjectUnbox(boxed);
        return data != IntPtr.Zero && Marshal.ReadByte(data) != 0;
    }

    private void RestoreDesktopBackground()
    {
        DesktopBinding? b = _desktopBinding;
        if (b == null) return;
        if (_pausedDesktop == b)
        {
            // Last retry while the source camera is still rooted. Never use a retired pointer.
            ResumeDesktopCamera();
            _pausedDesktop = null;
        }
        _desktopBinding = null;
        _nextDesktopAttempt = Environment.TickCount64 + 1_800;
        try
        {
            if (!DesktopAlive(b, b.Small)) return;
            // Never overwrite a camera or Canvas target that the game has already replaced.
            bool camera = DesktopAlive(b, b.Camera) && Invoke(b.CameraGet, b.Camera) == b.Small;
            bool image = DesktopAlive(b, b.Surface) && Invoke(b.ImageGet, b.Surface) == b.Small;
            if ((camera || image) && !DesktopAlive(b, b.Original))
            {
                _desktopBindingFailed = true;
                ReportDesktopBinding("Original retired. Left the active texture with Unity.");
                return;
            }
            if (camera) InvokeWithObjectArgument(b.CameraSet, b.Camera, b.Original);
            if (image) InvokeWithObjectArgument(b.ImageSet, b.Surface, b.Original);
            if ((camera && Invoke(b.CameraGet, b.Camera) == b.Small) ||
                (image && Invoke(b.ImageGet, b.Surface) == b.Small))
                throw new InvalidOperationException("Desktop binding still in use.");
            InvokeWithObjectArgument(b.Destroy, IntPtr.Zero, b.Small);
            ReportDesktopBinding($"restored camera={camera} image={image}");
        }
        catch (Exception error)
        {
            _desktopBindingFailed = true;
            ReportDesktopBinding("Restore stopped: " + error.GetType().Name);
        }
        finally
        {
            foreach (IntPtr handle in b.Handles) b.Free(handle);
        }
    }

    internal static bool CanLimitClassroomBackground(
        string scene, string path, int width, int height, int sourceWidth, int sourceHeight)
    {
        if (!scene.StartsWith("env_3d_home_classroom", StringComparison.Ordinal) ||
            !path.EndsWith("/3dTargetImage", StringComparison.Ordinal) ||
            width < 320 || height < 320 || sourceWidth < width * 1.3 || sourceHeight < height * 1.3)
            return false;
        // A mismatched aspect can indicate a scene transition or a pending portrait rotation.
        return Math.Abs((double)sourceWidth * height / ((double)sourceHeight * width) - 1.0) < 0.01;
    }

    // Runs only during the existing UI topology sample. The XR eye targets and UI camera
    // stay at their original resolutions. Only the PC background camera and its RawImage move.
    private void UpdateDesktopBackground(IntPtr core, IntPtr ui, string scene, int width, int height)
    {
        try
        {
            bool active = _limitClassroomBackground && !_desktopBindingFailed &&
                _m6NonLiveWorldSurfaceEligible && _m6WorldSurfaceRawImage != IntPtr.Zero &&
                _lastLiveCamera != IntPtr.Zero && _lastLiveTargetTexture != IntPtr.Zero;
            if (_desktopBinding is { } current)
            {
                if (!active || current.Camera != _lastLiveCamera ||
                    current.Surface != _m6WorldSurfaceRawImage || current.Small != _lastLiveTargetTexture)
                    RestoreDesktopBackground();
                return;
            }
            if (!active || !_stereoPumpEligible || !_stereoRenderSubmitted || _stereoContinuousFailed ||
                Environment.TickCount64 < _nextDesktopAttempt ||
                !CanLimitClassroomBackground(scene, _m6WorldSurfacePath, width, height,
                    _lastLiveTargetWidth, _lastLiveTargetHeight))
                return;

            _nextDesktopAttempt = Environment.TickCount64 + 2_500;
            IntPtr camera = FindClass(core, "UnityEngine", "Camera");
            IntPtr image = FindClass(ui, "UnityEngine.UI", "RawImage");
            IntPtr obj = FindClass(core, "UnityEngine", "Object");
            var b = new DesktopBinding
            {
                Scene = scene, Width = width, Height = height,
                Camera = _lastLiveCamera, Surface = _m6WorldSurfaceRawImage, Original = _lastLiveTargetTexture,
                CameraGet = FindMethod(camera, "get_targetTexture"),
                CameraSet = FindMethodBySignature(camera, "set_targetTexture", "UnityEngine.RenderTexture"),
                ImageGet = FindMethod(image, "get_texture"),
                ImageSet = FindMethodBySignature(image, "set_texture", "UnityEngine.Texture"),
                Alive = FindMethodBySignature(obj, "op_Implicit", "UnityEngine.Object"),
                Destroy = FindMethodBySignature(obj, "Destroy", "UnityEngine.Object"),
                Free = Marshal.GetDelegateForFunctionPointer<FreeDesktopHandle>(
                    NativeLibrary.GetExport(NativeMethods.GetModuleHandle("GameAssembly.dll"), "il2cpp_gchandle_free"))
            };
            if (Invoke(b.CameraGet, b.Camera) != b.Original || Invoke(b.ImageGet, b.Surface) != b.Original)
                return;
            _desktopBinding = b;
            foreach (IntPtr item in new[] { b.Camera, b.Surface, b.Original })
                b.Handles.Add(RootObject(item, "Classroom desktop source"));
            b.Small = CreateStereoRenderTexture(core, width, height);
            b.Handles.Add(RootObject(b.Small, "Classroom desktop texture"));
            if (!DesktopAlive(b, b.Small)) throw new InvalidOperationException("Desktop texture allocation failed.");
            InvokeWithObjectArgument(b.CameraSet, b.Camera, b.Small);
            InvokeWithObjectArgument(b.ImageSet, b.Surface, b.Small);
            if (Invoke(b.CameraGet, b.Camera) != b.Small || Invoke(b.ImageGet, b.Surface) != b.Small)
                throw new InvalidOperationException("Desktop texture assignment failed.");
            ReportDesktopBinding($"bound {_lastLiveTargetWidth}x{_lastLiveTargetHeight} -> {width}x{height}");
        }
        catch (Exception error)
        {
            _desktopBindingFailed = true;
            RestoreDesktopBackground();
            ReportDesktopBinding("Disabled: " + error.GetType().Name);
        }
    }
}
