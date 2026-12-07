param(
    [switch]$HeadlessSmokeTest
)

$ErrorActionPreference = "Stop"

$Candidates = @(
    "D:\tools\godot\Godot_v4.7.2-stable_win64.exe",
    "D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
)

$GodotGui = $Candidates[0]
$GodotConsole = $Candidates[1]

if (-not (Test-Path $GodotGui)) {
    $Cmd = Get-Command godot4, godot -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($Cmd) {
        $GodotGui = $Cmd.Source
        $GodotConsole = $Cmd.Source
    } else {
        throw "No se encontró Godot 4.7.2 en D:\tools\godot\ ni en PATH."
    }
}

if ($HeadlessSmokeTest) {
    $Exe = if (Test-Path $GodotConsole) { $GodotConsole } else { $GodotGui }
    & $Exe --headless --path $PSScriptRoot --script res://scenes/dev/demo_smoke_test.gd
    exit $LASTEXITCODE
}

Write-Host "Iniciando Godot 4.7.2 Spatial Orchestrator Demo..."
Write-Host "Atajos: F10 = Showcase Completo | F9 = Room Tour | N = Nota 3D | Click derecho + WASD = Cámara libre"
& $GodotGui --path $PSScriptRoot
