param(
    [string]$HostIp = "",
    [switch]$LiveMode,
    [string]$FoundryEndpoint = "",
    [string]$KeyFile = "",
    [string]$OpenAiModel = "gpt-4o-realtime-preview",
    [string]$OpenAiVoice = "alloy",
    [int]$OpenCodePort = 4096,
    [int]$T3CodePort = 3773,
    [int]$OrcaPort = 4100,
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$adb = Get-Command adb -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source
if (-not $adb) {
    $fallbackAdb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
    if (Test-Path $fallbackAdb) { $adb = $fallbackAdb }
}
if (-not $adb) {
    throw "adb.exe not found. Ensure Android SDK platform-tools is installed."
}

if ([string]::IsNullOrWhiteSpace($HostIp)) {
    $candidates = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } |
        Sort-Object {
            if ($_.InterfaceAlias -match "Wi-?Fi") { 0 }
            elseif ($_.InterfaceAlias -match "Ethernet") { 1 }
            elseif ($_.InterfaceAlias -match "Tailscale") { 2 }
            else { 3 }
        }
    $first = $candidates | Select-Object -First 1
    if ($first) { $HostIp = $first.IPAddress } else { $HostIp = "127.0.0.1" }
}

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

if (-not [string]::IsNullOrWhiteSpace($resolvedEndpoint) -and $OpenAiModel -eq "gpt-4o-realtime-preview") {
    $OpenAiModel = "gpt-live-1"
}
if ($OpenAiModel -like "gpt-live*" -and $OpenAiVoice -eq "alloy") {
    $OpenAiVoice = "marin"
}

$remoteDir = "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files"
$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ("pico_cfg_" + [System.Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tempDir | Out-Null

try {
    $apiConfig = [ordered]@{
        live_mode = [bool]$LiveMode
        host_ip = $HostIp
        backends = [ordered]@{
            opencode = [ordered]@{
                base_url = ("http://{0}:{1}" -f $HostIp, $OpenCodePort)
                token = if ($env:OPENCODE_API_TOKEN) { $env:OPENCODE_API_TOKEN.Trim() } else { "" }
            }
            t3code = [ordered]@{
                base_url = ("http://{0}:{1}" -f $HostIp, $T3CodePort)
                token = if ($env:T3CODE_API_TOKEN) { $env:T3CODE_API_TOKEN.Trim() } else { "" }
            }
            orca = [ordered]@{
                base_url = ("http://{0}:{1}" -f $HostIp, $OrcaPort)
                token = if ($env:ORCA_API_TOKEN) { $env:ORCA_API_TOKEN.Trim() } else { "" }
            }
        }
    }

    $apiConfigPath = Join-Path $tempDir "orchestrator_api_config.json"
    ($apiConfig | ConvertTo-Json -Depth 5) | Set-Content -Path $apiConfigPath -Encoding UTF8

    $secretsPath = $null
    if (-not [string]::IsNullOrWhiteSpace($resolvedKey)) {
        $secretsObj = [ordered]@{
            openai_api_key = $resolvedKey
            openai_realtime_model = $OpenAiModel
            openai_realtime_voice = $OpenAiVoice
        }
        if (-not [string]::IsNullOrWhiteSpace($resolvedEndpoint)) {
            $secretsObj["openai_realtime_url"] = $resolvedEndpoint
        }
        $secretsPath = Join-Path $tempDir "spatial_workspace_secrets.json"
        ($secretsObj | ConvertTo-Json -Depth 3) | Set-Content -Path $secretsPath -Encoding UTF8
    }

    Write-Host "Host IP: $HostIp | LiveMode: $([bool]$LiveMode) | Model: $OpenAiModel ($OpenAiVoice)"
    Write-Host "Endpoint configured: $(-not [string]::IsNullOrWhiteSpace($resolvedEndpoint)) | API key present: $([bool]$secretsPath)"

    if ($DryRun) {
        Write-Host "[DryRun] Generated config in $tempDir without pushing to ADB."
        exit 0
    }

    & $adb shell mkdir -p $remoteDir | Out-Null
    & $adb push $apiConfigPath "$remoteDir/orchestrator_api_config.json"
    if ($LASTEXITCODE -ne 0) { throw "Failed to push orchestrator_api_config.json" }

    if ($secretsPath) {
        & $adb push $secretsPath "$remoteDir/spatial_workspace_secrets.json"
        if ($LASTEXITCODE -ne 0) { throw "Failed to push spatial_workspace_secrets.json" }
    } else {
        Write-Host "No API key provided via -KeyFile or env; skipped spatial_workspace_secrets.json."
    }

    Write-Host "Done. Config pushed to $remoteDir"
}
finally {
    if (Test-Path $tempDir) {
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
    }
}
