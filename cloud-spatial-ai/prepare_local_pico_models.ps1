param(
    [string]$WorkDir = "D:\pico-models",
    [ValidateSet("all", "depth", "yolo")]
    [string]$Model = "all",
    [int]$DepthSize = 518,
    [string]$YoloWeights = "yolo11n.pt",
    [switch]$SkipExport,
    [switch]$SkipCompile,
    [switch]$PushToPico,
    [string]$AdbPath = "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe",
    [string]$PackageName = "com.spatialworkspace.pico"
)

$ErrorActionPreference = "Stop"

New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null
$ResolvedWorkDir = (Resolve-Path $WorkDir).Path

# Disk space sanity checks before heavy ONNX/Docker steps
$TargetDriveRoot = [System.IO.Path]::GetPathRoot($ResolvedWorkDir).TrimEnd('\')
$TargetDriveInfo = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$TargetDriveRoot'" -ErrorAction SilentlyContinue
if ($TargetDriveInfo) {
    $FreeTargetGb = [math]::Round($TargetDriveInfo.FreeSpace / 1GB, 2)
    Write-Host "Target WorkDir: $ResolvedWorkDir ($FreeTargetGb GB free on $TargetDriveRoot)"
    if ($FreeTargetGb -lt 8) {
        Write-Warning "Menos de 8 GB libres en $TargetDriveRoot; exportar/compilar modelos puede fallar por espacio."
    }
}

$CDriveInfo = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction SilentlyContinue
if ($CDriveInfo) {
    $FreeCGb = [math]::Round($CDriveInfo.FreeSpace / 1GB, 2)
    if ($FreeCGb -lt 10 -and -not $SkipCompile) {
        Write-Warning "Disco C: tiene solo $FreeCGb GB libres. Si Docker Desktop guarda su disco virtual en C:, hacer pull de securemr_tool (~6-8 GB) puede llenarlo. Mové la data-root de Docker a D: o compilá en Colab."
    }
}

$ScriptDir = $PSScriptRoot
$ExporterPy = Join-Path $ScriptDir "export_onnx_for_pico.py"

if (-not $SkipExport) {
    $PythonCmd = Get-Command python -ErrorAction SilentlyContinue
    if (-not $PythonCmd) {
        throw "No se encontró 'python' en PATH."
    }
    Write-Host "==> 1/3 Exportando ONNX estáticos NHWC..."
    & $PythonCmd.Source -B $ExporterPy `
        --model $Model `
        --out-dir $ResolvedWorkDir `
        --depth-size $DepthSize `
        --yolo-weights $YoloWeights
    if ($LASTEXITCODE -ne 0) {
        throw "Fallo export_onnx_for_pico.py (exit=$LASTEXITCODE)."
    }
}

if (-not $SkipCompile) {
    $DockerCmd = Get-Command docker -ErrorAction SilentlyContinue
    if (-not $DockerCmd) {
        throw "No se encontró 'docker' en PATH. Instalá Docker Desktop o ejecutá con -SkipCompile."
    }
    $Stems = @()
    if ($Model -in @("all", "depth")) { $Stems += "depth_anything_v2_small" }
    if ($Model -in @("all", "yolo")) { $Stems += "yolov11_det" }

    Write-Host "==> 2/3 Compilando modelos QNN .serialized.bin con ghcr.io/pico-developer/securemr_tool:v0..."
    foreach ($Stem in $Stems) {
        $OnnxFile = Join-Path $ResolvedWorkDir "$Stem.onnx"
        if (-not (Test-Path $OnnxFile)) {
            throw "No existe $OnnxFile para compilar."
        }
        $CustomIoArg = ""
        if (Test-Path (Join-Path $ResolvedWorkDir "${Stem}_custom_io.yaml")) {
            $CustomIoArg = "-i /app/${Stem}_custom_io.yaml"
        }
        $ContainerCmd = "source /opt/qnn/2.29.0.241129/bin/envsetup.sh && source /opt/qnn/2.29.0.241129/qnn229_env/bin/activate && /opt/scripts/compile.sh -m /app/${Stem}.onnx $CustomIoArg"
        & $DockerCmd.Source run --rm --platform=linux/amd64 `
            -v "${ResolvedWorkDir}:/app" `
            ghcr.io/pico-developer/securemr_tool:v0 `
            bash -c $ContainerCmd
        if ($LASTEXITCODE -ne 0) {
            throw "Fallo la compilación QNN de $Stem (exit=$LASTEXITCODE)."
        }
    }
}

if ($PushToPico) {
    if (-not (Test-Path $AdbPath)) {
        throw "No se encontró adb.exe en $AdbPath. Pasá -AdbPath con la ruta correcta."
    }
    Write-Host "==> 3/3 Copiando .serialized.bin y .json al PICO 4 Ultra vía ADB..."
    $State = & $AdbPath get-state 2>&1
    if ($LASTEXITCODE -ne 0 -or ($State -notmatch "device")) {
        throw "No hay PICO conectado o autorizado por ADB ($State). Conectalo por USB y aceptá USB Debugging en el visor."
    }

    $RemoteDir = "/sdcard/Android/data/$PackageName/files/models"
    & $AdbPath shell "mkdir -p $RemoteDir"
    if ($LASTEXITCODE -ne 0) {
        throw "No se pudo crear $RemoteDir en el visor."
    }

    $Artifacts = Get-ChildItem -Path $ResolvedWorkDir -File | Where-Object {
        $_.Name -like "*.serialized.bin" -or ($_.Extension -eq ".json" -and $_.Name -in @("depth_anything_v2_small.json", "yolov11_det.json"))
    }
    if ($Artifacts.Count -eq 0) {
        throw "No se encontraron archivos .serialized.bin en $ResolvedWorkDir para enviar."
    }

    foreach ($Item in $Artifacts) {
        Write-Host "  Pushing $($Item.Name) -> $RemoteDir/"
        & $AdbPath push $Item.FullName "$RemoteDir/$($Item.Name)"
        if ($LASTEXITCODE -ne 0) {
            throw "Fallo adb push para $($Item.Name)."
        }
    }
    Write-Host "Listo! Modelos instalados en $RemoteDir"
}
