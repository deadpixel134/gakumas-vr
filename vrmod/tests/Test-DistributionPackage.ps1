[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$PackageRoot,
    [ValidateSet('public', 'local-contact')]
    [string]$ExpectedEdition
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$expectedDobbyHash = '8015DE7D867245A1095D13947A63763878E4CF5FD3D3089B63CC39200B055DED'
$package = [System.IO.Path]::GetFullPath($PackageRoot)
$manifestPath = Join-Path $package 'package-manifest.json'
$payload = Join-Path $package 'payload'
$installScript = Join-Path $package 'Install-GakumasVR.ps1'
$uninstallScript = Join-Path $package 'Uninstall-GakumasVR.ps1'

function Assert-True {
    param([bool]$Value, [string]$Message)
    if (-not $Value) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw "$Message Expected=[$Expected] Actual=[$Actual]"
    }
}

function New-FakeGameRoot {
    param([string]$Parent, [string]$Name)
    $root = Join-Path $Parent $Name
    [System.IO.Directory]::CreateDirectory($root) | Out-Null
    foreach ($required in @('gakumas.exe', 'GameAssembly.dll', 'UnityPlayer.dll')) {
        [System.IO.File]::WriteAllText((Join-Path $root $required), "fixture-$required")
    }
    return $root
}

function Assert-NativeExport {
    param([string]$Path, [string]$Export)
    $handle = [System.Runtime.InteropServices.NativeLibrary]::Load($Path)
    try {
        $address = [IntPtr]::Zero
        $found = [System.Runtime.InteropServices.NativeLibrary]::TryGetExport(
            $handle,
            $Export,
            [ref]$address)
        Assert-True ($found -and $address -ne [IntPtr]::Zero) "Native export missing: $Export in $Path"
    }
    finally {
        [System.Runtime.InteropServices.NativeLibrary]::Free($handle)
    }
}

Assert-True (Test-Path -LiteralPath $manifestPath -PathType Leaf) 'package-manifest.json is missing.'
Assert-True (Test-Path -LiteralPath $payload -PathType Container) 'payload directory is missing.'
Assert-True (Test-Path -LiteralPath $installScript -PathType Leaf) 'PowerShell installer is missing.'
Assert-True (Test-Path -LiteralPath $uninstallScript -PathType Leaf) 'PowerShell uninstaller is missing.'
foreach ($document in @('docs/CONTROLLER-GUIDE.md', 'docs/ko/CONTROLS.md', 'docs/en/CONTROLS.md', 'docs/ja/CONTROLS.md',
    'docs/controls/ko.md', 'docs/controls/en.md', 'docs/controls/ja.md',
    'docs/images/vr-default-ko.png', 'docs/images/vr-default-en.png', 'docs/images/vr-default-ja.png',
    'docs/images/vr-controls-ko.png', 'docs/images/vr-controls-en.png', 'docs/images/vr-controls-ja.png',
    'docs/images/meta-quest-touch-plus/Quest_03.png', 'docs/images/meta-quest-touch-plus/SOURCE.md',
    'docs/images/meta-quest-touch-plus/Oculus lineart attribution.txt')) {
    Assert-True (Test-Path -LiteralPath (Join-Path $package $document) -PathType Leaf) "Offline controller guide is missing: $document"
}
Assert-Equal 'D7286A92ABB9726223F20AD6F5BA8EAE1E1A17681FBD77C01F857BFACCCD3B33' `
    (Get-FileHash -LiteralPath (Join-Path $package 'docs/images/meta-quest-touch-plus/Quest_03.png') -Algorithm SHA256).Hash `
    'Official Meta controller artwork differs from the recorded source.'

$manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
Assert-Equal 'winhttp-doorstop' ([string]$manifest.loader) 'Unexpected package loader.'
$verified = 0
foreach ($file in $manifest.files) {
    $relative = ([string]$file.path).Replace('/', '\')
    $path = Join-Path $payload $relative
    Assert-True (Test-Path -LiteralPath $path -PathType Leaf) "Manifest file missing: $($file.path)"
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToUpperInvariant()
    Assert-Equal ([string]$file.sha256).ToUpperInvariant() $hash "Manifest hash mismatch: $($file.path)"
    $verified++
}
Assert-Equal ([int]$manifest.files.Count) $verified 'Manifest verification count mismatch.'

if ($ExpectedEdition) {
    Assert-Equal $ExpectedEdition ([string]$manifest.edition) 'Unexpected package edition.'
    $contactExcluded = $false # Both editions include contact gated by explicit user consent.
    $defaults = Get-Content -Raw -LiteralPath (Join-Path $payload 'vrmod\config\settings.json') | ConvertFrom-Json -AsHashtable
    Assert-Equal 'left' $defaults.tracking.locomotionHand 'New installs must use the left stick for movement.'
    $contactKeys = @($defaults.tracking.Keys | Where-Object { $_ -match '^contact|^showContact(Locations|Ranges)$' })
    Assert-Equal $contactExcluded ($contactKeys.Count -eq 0) 'Contact settings do not match the package edition.'
    Assert-True ($defaults.tracking.Contains('showContactHands')) 'Hand display setting is missing.'

    $assemblyContext = [System.Runtime.Loader.AssemblyLoadContext]::new('GakumasVR-package-edition', $true)
    try {
        $core = $assemblyContext.LoadFromAssemblyPath((Join-Path $payload 'vrmod\runtime\GakumasVR.Core.dll'))
        $runtime = $assemblyContext.LoadFromAssemblyPath((Join-Path $payload 'vrmod\runtime\GakumasVR.RuntimeBootstrap.dll'))
        $sampler = $runtime.GetType('Doorstop.MainThreadSampler', $true)
        $methods = [System.Reflection.BindingFlags]'Instance,Static,Public,NonPublic'
        foreach ($method in @('PrepareContactCollisionPair', 'ApplyContactTrialPosition', 'BindWeightedLowerBodyPatches', 'ContactRangeVertices')) {
            Assert-Equal $contactExcluded ($null -eq $sampler.GetMethod($method, $methods)) "Unexpected availability of $method."
        }
        Assert-Equal $contactExcluded ($null -eq $runtime.GetType('Doorstop.OpenXrContactHaptics')) 'Unexpected contact haptics availability.'
        Assert-Equal $contactExcluded ($null -eq $core.GetType('GakumasVR.Core.ContactResponse')) 'Unexpected contact solver availability.'
        Assert-Equal $contactExcluded ($null -eq $core.GetType('GakumasVR.Core.ContactConsent')) 'Unexpected contact consent availability.'
        Assert-True (-not (@($manifest.files | Where-Object path -Match 'character-contact-consent').Count)) 'Packages must not include a consent record.'
        Assert-True ($null -ne $sampler.GetMethod('PrepareContactHands', $methods)) 'Hand display renderer is missing.'

        $type = $core.GetType('GakumasVR.Core.VrSettings', $true)
        $jsonOptions = [System.Text.Json.JsonSerializerOptions]::new()
        $jsonOptions.PropertyNameCaseInsensitive = $true
        $jsonOptions.Converters.Add([System.Text.Json.Serialization.JsonStringEnumConverter]::new())
        $legacyJson = '{"tracking":{"locomotionHand":"right","showContactHands":true,"contactCollisionEnabled":true,"contactBoneTrialEnabled":true,"contactHapticsEnabled":true,"contactJiggleEnabled":true,"contactThighElasticEnabled":true,"showContactLocations":true,"contactShowRanges":true,"contactConsentAccepted":true}}'
        $legacy = [System.Text.Json.JsonSerializer]::Deserialize($legacyJson, $type, $jsonOptions)
        Assert-Equal 'Right' ([string]$legacy.Tracking.LocomotionHand) 'Legacy movement hand changed.'
        Assert-True ($legacy.Tracking.ShowContactHands) 'Legacy hand display preference was not loaded.'
        Assert-Equal $contactExcluded ($null -eq $legacy.Tracking.GetType().GetProperty('ContactCollisionEnabled')) 'Unexpected legacy collision setting availability.'
        $editor = [Activator]::CreateInstance($core.GetType('GakumasVR.Core.VrSettingsEditor', $true), [object[]]@($legacy))
        $editorPaths = @($editor.Entries | ForEach-Object Path)
        Assert-True ($editorPaths -contains 'Tracking.ShowContactHands') 'Hand display is missing from the VR settings menu.'
        $reactionPaths = @($editorPaths | Where-Object { $_ -match '^Tracking\.(Contact|ShowContact(Locations|Ranges)$)' })
        Assert-Equal $contactExcluded ($reactionPaths.Count -eq 0) 'VR contact menu does not match the package edition.'
        if (-not $contactExcluded) {
            $consent = $core.GetType('GakumasVR.Core.ContactConsent', $true)
            $consent.GetMethod('Enforce').Invoke($null, [object[]]@($legacy.Tracking, $false)) | Out-Null
            foreach ($setting in @('ContactBoneTrialEnabled','ContactCollisionEnabled','ContactHapticsEnabled','ContactJiggleEnabled','ContactThighElasticEnabled','ShowContactLocations','ContactShowRanges')) {
                Assert-True (-not $legacy.Tracking.$setting) "Contact enabled before explicit consent: $setting"
            }
            Assert-True $legacy.Tracking.ShowContactHands 'Consent gate should preserve hand display.'
            Assert-True ($null -ne $consent.GetMethod('TryAccept')) 'Explicit consent persistence is missing.'
        }
    }
    finally {
        $assemblyContext.Unload()
    }
    Write-Host "CHECK: $ExpectedEdition runtime, defaults, and legacy settings compatibility passed."
}

$dobbyPath = Join-Path $payload 'BepInEx\core\dobby.dll'
$openXrPath = Join-Path $payload 'vrmod\runtime\openxr_loader.dll'
Assert-Equal $expectedDobbyHash (Get-FileHash -LiteralPath $dobbyPath -Algorithm SHA256).Hash.ToUpperInvariant() 'Unexpected Dobby binary.'
Assert-NativeExport $dobbyPath 'DobbyHook'
Assert-NativeExport $openXrPath 'xrGetInstanceProcAddr'

$doorstopConfig = Get-Content -Raw -LiteralPath (Join-Path $payload 'doorstop_config.ini')
Assert-True ($doorstopConfig -match '(?m)^target_assembly\s*=\s*vrmod\\runtime\\GakumasVR\.RuntimeBootstrap\.dll\s*$') 'Doorstop target assembly is invalid.'
Assert-True ($doorstopConfig -match '(?m)^coreclr_path\s*=\s*dotnet\\coreclr\.dll\s*$') 'Doorstop CoreCLR path is invalid.'
Assert-True ($doorstopConfig -match '(?m)^corlib_dir\s*=\s*dotnet\s*$') 'Doorstop corlib path is invalid.'
Assert-Equal '6.0.7' (Get-Content -LiteralPath (Join-Path $payload 'dotnet\.version') | Select-Object -Last 1).Trim() 'Unexpected packaged .NET runtime version.'

$temporaryBase = [System.IO.Path]::GetFullPath(
    (Join-Path ([System.IO.Path]::GetTempPath()) 'GakumasVR.Distribution.Tests'))
$runRoot = Join-Path $temporaryBase ([Guid]::NewGuid().ToString('N'))
[System.IO.Directory]::CreateDirectory($runRoot) | Out-Null
try {
    $cleanGame = New-FakeGameRoot $runRoot 'clean-game'
    & $installScript -GameRoot $cleanGame -PackageRoot $package
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $cleanGame 'version.dll'))) 'Clean install created version.dll.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $cleanGame 'gakumas-local'))) 'Clean install created gakumas-local.'
    Assert-Equal $expectedDobbyHash (Get-FileHash -LiteralPath (Join-Path $cleanGame 'BepInEx\core\dobby.dll') -Algorithm SHA256).Hash.ToUpperInvariant() 'Clean install Dobby mismatch.'
    Assert-Equal (Get-FileHash -LiteralPath (Join-Path $payload 'vrmod\config\settings.json') -Algorithm SHA256).Hash (Get-FileHash -LiteralPath (Join-Path $cleanGame 'vrmod\config\settings.json') -Algorithm SHA256).Hash 'Clean install settings mismatch.'
    & $uninstallScript -GameRoot $cleanGame
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $cleanGame 'BepInEx\core\dobby.dll'))) 'Clean uninstall left the packaged Dobby file.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $cleanGame 'winhttp.dll'))) 'Clean uninstall left winhttp.dll.'
    Assert-True (Test-Path -LiteralPath (Join-Path $cleanGame 'vrmod\config\settings.json') -PathType Leaf) 'Clean uninstall removed user settings.'

    $localifyGame = New-FakeGameRoot $runRoot 'localify-game'
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'version.dll'), 'localify-proxy')
    [System.IO.Directory]::CreateDirectory((Join-Path $localifyGame 'gakumas-local')) | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'gakumas-local\config.json'), '{}')
    [System.IO.Directory]::CreateDirectory((Join-Path $localifyGame 'BepInEx\core')) | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'BepInEx\core\dobby.dll'), 'existing-dobby-sentinel')
    [System.IO.Directory]::CreateDirectory((Join-Path $localifyGame 'vrmod\config')) | Out-Null
    $existingSettings = if ($ExpectedEdition -eq 'public') { $legacyJson } else { 'existing-settings-sentinel' }
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'vrmod\config\settings.json'), $existingSettings)
    [System.IO.Directory]::CreateDirectory((Join-Path $localifyGame 'vrmod\logs')) | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'vrmod\logs\runtime-bootstrap.jsonl'), 'old-log')
    & $installScript -GameRoot $localifyGame -PackageRoot $package
    Assert-Equal 'old-log' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'vrmod\logs\runtime-bootstrap.jsonl')) 'Installer must wait for first launch.'
    [IO.File]::WriteAllText((Join-Path $localifyGame 'vrmod\logs\v0.178.0-test.bmp'), 'keep')
    $migration = Start-Process -FilePath (Join-Path $package 'GakumasVR.Installer.exe') -ArgumentList @('--initialize-logging', ('"' + $localifyGame + '"')) -WindowStyle Hidden -Wait -PassThru
    Assert-Equal 0 $migration.ExitCode 'First-run logging initialization failed.'
    Assert-True (Test-Path -LiteralPath (Join-Path $localifyGame 'vrmod\logs\v0.178.0-test.bmp')) 'First launch deleted a capture.'
    Assert-Equal 'off' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'vrmod\config\logging-enabled.txt')) 'Logging was not disabled on first upgrade.'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $localifyGame 'vrmod\logs\runtime-bootstrap.jsonl'))) 'Old runtime log survived migration.'
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'vrmod\config\logging-enabled.txt'), 'on')
    [System.IO.File]::WriteAllText((Join-Path $localifyGame 'vrmod\logs\runtime-bootstrap.jsonl'), 'new-log')
    $migration = Start-Process -FilePath (Join-Path $package 'GakumasVR.Installer.exe') -ArgumentList @('--initialize-logging', ('"' + $localifyGame + '"')) -WindowStyle Hidden -Wait -PassThru
    Assert-Equal 0 $migration.ExitCode 'Repeated logging initialization failed.'
    Assert-Equal 'on' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'vrmod\config\logging-enabled.txt')) 'Repeated initialization reset user logging preference.'
    Assert-True (Test-Path -LiteralPath (Join-Path $localifyGame 'vrmod\logs\runtime-bootstrap.jsonl')) 'Repeated initialization deleted new logs.'
    Assert-Equal 'localify-proxy' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'version.dll')) 'Localify proxy was changed.'
    Assert-Equal 'existing-dobby-sentinel' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'BepInEx\core\dobby.dll')) 'Existing Dobby was changed.'
    Assert-Equal $existingSettings (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'vrmod\config\settings.json')) 'Existing settings were changed.'
    & $uninstallScript -GameRoot $localifyGame
    Assert-Equal 'localify-proxy' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'version.dll')) 'Localify proxy was removed.'
    Assert-Equal 'existing-dobby-sentinel' (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'BepInEx\core\dobby.dll')) 'Existing Dobby was removed.'
    Assert-Equal $existingSettings (Get-Content -Raw -LiteralPath (Join-Path $localifyGame 'vrmod\config\settings.json')) 'Existing settings were removed.'
}
finally {
    $resolvedRunRoot = [System.IO.Path]::GetFullPath($runRoot)
    $allowedPrefix = $temporaryBase.TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if ($resolvedRunRoot.StartsWith($allowedPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and
        (Test-Path -LiteralPath $resolvedRunRoot)) {
        Remove-Item -LiteralPath $resolvedRunRoot -Recurse -Force
    }
}

Write-Host "CHECK: distribution package $($manifest.version) passed $verified manifest hashes, native dependency loading, clean install, Localify coexistence and uninstall."
