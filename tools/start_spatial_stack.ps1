param(
    [switch]$Lan,
    [string]$Token = $env:SPATIAL_LAN_TOKEN,
    [string]$OpenCodePassword = $env:OPENCODE_PASSWORD,
    [switch]$SkipOpenCode,
    [switch]$SkipStt,
    [switch]$SkipOpenScad,
    [switch]$SkipAdbReverse
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot
$BindHost = if ($Lan) { "0.0.0.0" } else { "127.0.0.1" }

if ($Lan -and [string]::IsNullOrWhiteSpace($Token)) {
    throw "Para usar -Lan define -Token o SPATIAL_LAN_TOKEN (seguridad obligatoria en LAN)."
}

if (-not [string]::IsNullOrWhiteSpace($Token)) {
    $env:SPATIAL_LAN_TOKEN = $Token
    $env:STT_LAN_TOKEN = $Token
}
if (-not [string]::IsNullOrWhiteSpace($OpenCodePassword)) {
    $env:OPENCODE_PASSWORD = $OpenCodePassword
}

$Processes = @()

function Start-StackProcess {
    param(
        [string]$Label,
        [string]$FilePath,
        [string[]]$ArgumentList,
        [string]$WorkingDirectory = $RepoRoot
    )
    Write-Host "Iniciando $Label ($FilePath $($ArgumentList -join ' '))..." -ForegroundColor Cyan
    $proc = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory $WorkingDirectory -PassThru -NoNewWindow
    $script:Processes += [pscustomobject]@{ Label = $Label; Process = $proc }
}

if (-not $SkipAdbReverse) {
    $Adb = Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\adb.exe"
    if (Test-Path $Adb) {
        $Devices = & $Adb devices 2>$null | Select-String "\sdevice$"
        if ($Devices) {
            Write-Host "Configurando adb reverse hacia PICO 4 Ultra..." -ForegroundColor Green
            foreach ($Port in @(4096, 4130, 4120, 8178, 8765)) {
                & $Adb reverse "tcp:$Port" "tcp:$Port" 2>$null | Out-Null
            }
        }
    }
}

# 1. Spatial Workspace MCP Bridge (:4130)
$env:SPATIAL_MCP_HOST = $BindHost
$env:SPATIAL_MCP_PORT = "4130"
Start-StackProcess -Label "Spatial MCP Bridge (:4130)" -FilePath "node" -ArgumentList @("tools/spatial-mcp-bridge/server.mjs")

# 2. OpenSCAD Sidecar (:4120)
if (-not $SkipOpenScad) {
    $env:OPENSCAD_HOST = $BindHost
    $env:OPENSCAD_PORT = "4120"
    Start-StackProcess -Label "OpenSCAD Sidecar (:4120)" -FilePath "node" -ArgumentList @("tools/openscad-sidecar/server.mjs")
}

# 3. Bilingual ES/EN STT Sidecar (:8178)
if (-not $SkipStt) {
    $env:STT_SIDECAR_HOST = $BindHost
    $env:STT_SIDECAR_PORT = "8178"
    Start-StackProcess -Label "STT Sidecar (:8178)" -FilePath "python" -ArgumentList @("tools/stt-sidecar/server.py")
}

# 4. OpenCode v2 Server (:4096)
if (-not $SkipOpenCode) {
    $OpenCodeExe = $null
    $OpenCodeCmd = Get-Command opencode -ErrorAction SilentlyContinue
    if ($OpenCodeCmd) {
        $OpenCodeExe = $OpenCodeCmd.Source
    } else {
        $BunOpenCode = Join-Path $env:USERPROFILE ".bun\bin\opencode.exe"
        if (Test-Path $BunOpenCode) {
            $OpenCodeExe = $BunOpenCode
        }
    }
    if ($OpenCodeExe) {
        Start-StackProcess -Label "OpenCode v2 Server (:4096)" -FilePath $OpenCodeExe -ArgumentList @("serve", "--hostname", $BindHost, "--port", "4096")
    } else {
        Write-Warning "opencode CLI no encontrado en PATH ni en ~/.bun/bin/opencode.exe; omitiendo opencode serve."
    }
}

Write-Host ""
Write-Host "Stack espacial activo ($BindHost):" -ForegroundColor Green
Write-Host "  OpenCode v2 : http://${BindHost}:4096/api/info"
Write-Host "  MCP Bridge  : http://${BindHost}:4130/mcp  (Godot WS: ws://${BindHost}:4130/ws/godot)"
Write-Host "  OpenSCAD    : http://${BindHost}:4120/health"
Write-Host "  STT ES/EN   : http://${BindHost}:8178/health"
Write-Host "Presiona Ctrl+C para detener todos los servicios."

try {
    while ($true) {
        Start-Sleep -Seconds 2
    }
} finally {
    Write-Host "Deteniendo servicios del stack espacial..." -ForegroundColor Yellow
    foreach ($Item in $Processes) {
        if ($Item.Process -and -not $Item.Process.HasExited) {
            Stop-Process -Id $Item.Process.Id -Force -ErrorAction SilentlyContinue
        }
    }
}
