namespace Doorstop;

internal sealed partial class MainThreadSampler
{
    private bool _halfRateClassroomBackground;
    private bool _desktopCadenceFailed;
    private DesktopBinding? _pausedDesktop;
    private bool _reportedCadence;

    internal static bool ShouldPauseDesktop(bool enabled, bool failed, bool newFrame,
        bool wasPaused, bool stereoReady) =>
        enabled && !failed && newFrame && !wasPaused && stereoReady;

    // Keep both eye cameras and the UI running. Only the bound PC RenderTexture
    // holds its previous image until the next Unity frame.
    private void PauseDesktopForFrame(bool newFrame, bool wasPaused)
    {
        if (!ShouldPauseDesktop(_halfRateClassroomBackground, _desktopCadenceFailed,
                newFrame, wasPaused, _stereoPumpEligible && _stereoOutputValidated &&
                _stereoNaturalRenderArmed && !_stereoContinuousFailed && _m6NonLiveWorldSurfaceEligible) ||
            _desktopBinding is not { } b || b.Scene != _navigationScene || b.Camera != _lastLiveCamera ||
            b.Small != _lastLiveTargetTexture || _m6WorldSurfaceRawImage != b.Surface)
            return;
        try
        {
            if (!DesktopAlive(b, b.Camera) || Invoke(b.CameraGet, b.Camera) != b.Small ||
                !DesktopAlive(b, b.Surface) || Invoke(b.ImageGet, b.Surface) != b.Small ||
                !InvokeInstanceBool(_stereoPumpCoreImage, "UnityEngine", "Behaviour", "get_enabled", b.Camera))
                return;
            _pausedDesktop = b;
            InvokeInstanceBooleanSetter(_stereoPumpCoreImage, "UnityEngine", "Behaviour", "set_enabled", b.Camera, false);
        }
        catch (Exception error)
        {
            _desktopCadenceFailed = true;
            ResumeDesktopCamera();
            ReportDesktopBinding("PC background cadence disabled: " + error.GetType().Name);
        }
    }

    private void ResumeDesktopCamera()
    {
        if (_pausedDesktop is not { } b) return;
        try
        {
            if (DesktopAlive(b, b.Camera))
                InvokeInstanceBooleanSetter(_stereoPumpCoreImage, "UnityEngine", "Behaviour", "set_enabled", b.Camera, true);
            _pausedDesktop = null;
            if (!_reportedCadence && !_desktopCadenceFailed)
            {
                _reportedCadence = true;
                ReportDesktopBinding("PC background resumed after first skipped frame.");
            }
        }
        catch (Exception error)
        {
            if (!_desktopCadenceFailed) ReportDesktopBinding("PC background resume failed: " + error.GetType().Name);
            _desktopCadenceFailed = true;
        }
    }
}
