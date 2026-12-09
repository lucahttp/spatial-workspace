param(
    [ValidateSet("auto", "steamvr", "pico")]
    [string]$OpenXRRuntime = "auto",
    [switch]$VRMode,
    [switch]$ForceChroma,
    [ValidateSet("green", "black", "blue")]
    [string]$ChromaColor = "green",
    [switch]$StartPicoConnect,
    [switch]$SyncLocalConfig,
    [switch]$SyncOnly,
    [string]$FoundryEndpoint = "",
    [string]$KeyFile = "",
    [string]$OpenAiModel = "gpt-live-1",
    [string]$OpenAiVoice = "marin",
    [int]$OpenCodePort = 4096,
    [int]$T3CodePort = 3773,
    [int]$OrcaPort = 4100,
    [string]$GodotExe = "D:\tools\godot\Godot_v4.7.2-stable_win64.exe",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$projectDir = $PSScriptRoot
$resolvedGodot = $GodotExe
if (-not (Test-Path $resolvedGodot)) {
    $godotCmd = Get-Command "Godot*" -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Source
    if ($godotCmd) {
        $resolvedGodot = $godotCmd
    }
}
if (-not $SyncOnly -and -not (Test-Path $resolvedGodot)) {
    throw "Godot executable not found at '$GodotExe' and not on PATH."
}

$steamXrJson = "C:\Program Files (x86)\Steam\steamapps\common\SteamVR\steamxr_win64.json"
$picoXrJson = "C:\Program Files\PICO Connect\openvr_driver\resources\ps_xrt\picostreaming-openxr.json"
$picoConnectExe = "C:\Program Files\PICO Connect\PICO Connect.exe"

$activeRegistryRuntime = ""
try {
    $regItem = Get-ItemProperty "HKLM:\SOFTWARE\Khronos\OpenXR\1" -ErrorAction SilentlyContinue
    if ($regItem -and $regItem.ActiveRuntime) {
        $activeRegistryRuntime = [string]$regItem.ActiveRuntime
    }
} catch {
}

$xrRuntimeOverride = ""
switch ($OpenXRRuntime) {
    "steamvr" {
        if (-not (Test-Path $steamXrJson)) { throw "SteamVR OpenXR manifest not found: $steamXrJson" }
        $xrRuntimeOverride = $steamXrJson
    }
    "pico" {
        if (-not (Test-Path $picoXrJson)) { throw "PICO Streaming OpenXR manifest not found: $picoXrJson" }
        $xrRuntimeOverride = $picoXrJson
    }
    default {
        $xrRuntimeOverride = ""
    }
}

$effectiveRuntime = if ($xrRuntimeOverride) { $xrRuntimeOverride } elseif ($activeRegistryRuntime) { $activeRegistryRuntime } else { "(none detected)" }

$runningPico = @(Get-Process -Name "PICO Connect" -ErrorAction SilentlyContinue).Count -gt 0
$runningVrServer = @(Get-Process -Name "vrserver" -ErrorAction SilentlyContinue).Count -gt 0
$runningVrMonitor = @(Get-Process -Name "vrmonitor" -ErrorAction SilentlyContinue).Count -gt 0

Write-Host "=== Spatial Workspace XR · PCVR Wireless MR Preflight ==="
Write-Host "Project       : $projectDir"
Write-Host "Godot         : $resolvedGodot"
Write-Host "OpenXR mode   : $OpenXRRuntime -> $effectiveRuntime"
Write-Host "PICO Connect  : $(if ($runningPico) { 'running' } else { 'stopped' }) | SteamVR (vrserver): $(if ($runningVrServer -or $runningVrMonitor) { 'running' } else { 'stopped' })"

if ($SyncLocalConfig -or $SyncOnly) {
    $userDataDir = Join-Path $env:APPDATA "Godot\app_userdata\Spatial Workspace XR"
    $resolvedEndpoint = $FoundryEndpoint.Trim()
    if ([string]::IsNullOrWhiteSpace($resolvedEndpoint) -and -not [string]::IsNullOrWhiteSpace($env:AZURE_FOUNDRY_ENDPOINT)) {
        $resolvedEndpoint = $env:AZURE_FOUNDRY_ENDPOINT.Trim()
    }
    if ([string]::IsNullOrWhiteSpace($resolvedEndpoint) -and -not [string]::IsNullOrWhiteSpace($env:OPENAI_REALTIME_URL)) {
        $resolvedEndpoint = $env:OPENAI_REALTIME_URL.Trim()
    }

    $resolvedKey = ""
    if (-not [string]::IsNullOrWhiteSpace($KeyFile)) {
        if (-not (Test-Path $KeyFile)) {
            throw "KeyFile not found: $KeyFile"
        }
        $resolvedKey = (Get-Content -Raw -Path $KeyFile -Encoding UTF8).Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($env:AZURE_FOUNDRY_API_KEY)) {
        $resolvedKey = $env:AZURE_FOUNDRY_API_KEY.Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($env:OPENAI_API_KEY)) {
        $resolvedKey = $env:OPENAI_API_KEY.Trim()
    }

    $apiConfig = [ordered]@{
        live_mode = $true
        host_ip = "127.0.0.1"
        backends = [ordered]@{
            opencode = [ordered]@{
                base_url = ("http://127.0.0.1:{0}" -f $OpenCodePort)
                token = if ($env:OPENCODE_API_TOKEN) { $env:OPENCODE_API_TOKEN.Trim() } else { "" }
            }
            t3code = [ordered]@{
                base_url = ("http://127.0.0.1:{0}" -f $T3CodePort)
                token = if ($env:T3CODE_API_TOKEN) { $env:T3CODE_API_TOKEN.Trim() } else { "" }
            }
            orca = [ordered]@{
                base_url = ("http://127.0.0.1:{0}" -f $OrcaPort)
                token = if ($env:ORCA_API_TOKEN) { $env:ORCA_API_TOKEN.Trim() } else { "" }
            }
        }
    }

    $apiConfigPath = Join-Path $userDataDir "orchestrator_api_config.json"
    $secretsPath = Join-Path $userDataDir "spatial_workspace_secrets.json"

    Write-Host "UserData Dir  : $userDataDir"
    Write-Host "API Config    : localhost (T3:$T3CodePort OpenCode:$OpenCodePort Orca:$OrcaPort) | live_mode=true"
    Write-Host "Foundry Model : $OpenAiModel ($OpenAiVoice) | Endpoint set=$(-not [string]::IsNullOrWhiteSpace($resolvedEndpoint)) | Key set=$(-not [string]::IsNullOrWhiteSpace($resolvedKey))"

    if (-not $DryRun) {
        if (-not (Test-Path $userDataDir)) {
            New-Item -ItemType Directory -Path $userDataDir -Force | Out-Null
        }
        $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
        [System.IO.File]::WriteAllText($apiConfigPath, ($apiConfig | ConvertTo-Json -Depth 5), $utf8NoBom)

        if (-not [string]::IsNullOrWhiteSpace($resolvedKey)) {
            $secretsObj = [ordered]@{
                openai_api_key = $resolvedKey
                openai_realtime_model = $OpenAiModel
                openai_realtime_voice = $OpenAiVoice
            }
            if (-not [string]::IsNullOrWhiteSpace($resolvedEndpoint)) {
                $secretsObj["openai_realtime_url"] = $resolvedEndpoint
            }
            [System.IO.File]::WriteAllText($secretsPath, ($secretsObj | ConvertTo-Json -Depth 3), $utf8NoBom)
        }
        Write-Host "Config synced to $userDataDir"
    } else {
        Write-Host "[DryRun] Skipped writing local config files."
    }

    if ($SyncOnly) {
        exit 0
    }
}

$startMrVal = if ($VRMode) { "0" } else { "1" }
$forceChromaVal = if ($ForceChroma) { "1" } else { "0" }

Write-Host "Launch Env    : SPATIAL_START_MR=$startMrVal | SPATIAL_PCVR_CHROMA=$forceChromaVal | SPATIAL_MR_CHROMA_COLOR=$ChromaColor"
if ($xrRuntimeOverride) {
    Write-Host "XR_RUNTIME_JSON: $xrRuntimeOverride"
}

if (-not $runningPico -and -not $StartPicoConnect) {
    Write-Host "Tip: Abre 'PICO Connect' en Windows y conecta tu PICO 4 Ultra por Wi-Fi antes de entrar a VR/MR."
}

if ($DryRun) {
    Write-Host "[DryRun] Would execute: `"$resolvedGodot`" --path `"$projectDir`""
    exit 0
}

if ($StartPicoConnect -and -not $runningPico -and (Test-Path $picoConnectExe)) {
    Write-Host "Starting PICO Connect..."
    Start-Process -FilePath $picoConnectExe
}

$env:SPATIAL_START_MR = $startMrVal
$env:SPATIAL_PCVR_CHROMA = $forceChromaVal
$env:SPATIAL_MR_CHROMA_COLOR = $ChromaColor
if ($xrRuntimeOverride) {
    $env:XR_RUNTIME_JSON = $xrRuntimeOverride
}

& $resolvedGodot --path $projectDir
exit $LASTEXITCODE
