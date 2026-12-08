param(
    [string]$HostIp = "",
    [switch]$LiveMode,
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
                token = ($env:OPENCODE_API_TOKEN | ForEach-Object { $_ })
            }
            t3code = [ordered]@{
                base_url = ("http://{0}:{1}" -f $HostIp, $T3CodePort)
                token = ($env:T3CODE_API_TOKEN | ForEach-Object { $_ })
            }
            orca = [ordered]@{
                base_url = ("http://{0}:{1}" -f $HostIp, $OrcaPort)
                token = ($env:ORCA_API_TOKEN | ForEach-Object { $_ })
            }
        }
    }

    $apiConfigPath = Join-Path $tempDir "orchestrator_api_config.json"
    ($apiConfig | ConvertTo-Json -Depth 5) | Set-Content -Path $apiConfigPath -Encoding UTF8

    $secretsPath = $null
    if (-not [string]::IsNullOrWhiteSpace($env:OPENAI_API_KEY)) {
        $secretsObj = [ordered]@{
            openai_api_key = $env:OPENAI_API_KEY.Trim()
            openai_realtime_model = $OpenAiModel
            openai_realtime_voice = $OpenAiVoice
        }
        $secretsPath = Join-Path $tempDir "spatial_workspace_secrets.json"
        ($secretsObj | ConvertTo-Json -Depth 3) | Set-Content -Path $secretsPath -Encoding UTF8
    }

    Write-Host "Host IP: $HostIp | LiveMode: $([bool]$LiveMode) | Model: $OpenAiModel ($OpenAiVoice)"
    Write-Host "OpenAI key from env present: $([bool]$secretsPath)"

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
        Write-Host "OPENAI_API_KEY env var not set; skipped spatial_workspace_secrets.json."
    }

    Write-Host "Done. Config pushed to $remoteDir"
}
finally {
    if (Test-Path $tempDir) {
        Remove-Item -Recurse -Force $tempDir -ErrorAction SilentlyContinue
    }
}
