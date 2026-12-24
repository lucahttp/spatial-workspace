# Webcam Hand Bridge (Desktop → 26 joints OpenXR)

Puente para ensayar el apuntado con índice, pinch/grip, microgestos y manipulación 3D en **Godot Desktop** usando una webcam común, sin ponerse el PICO 4 Ultra. Se inspira en el pipeline público del emulador de PICO (MediaPipe Hand Landmarker + EPnP + retargeting 21→26 joints), pero corre como sidecar Python y solo se activa en escritorio; el visor sigue usando su hand tracking OpenXR nativo.

## Requisitos

```powershell
pip install mediapipe opencv-python numpy
```

Coloca el modelo `hand_landmarker.task` de MediaPipe Tasks en esta carpeta (o pasa `--model <ruta>`). Si no usás Tasks, el script intenta el fallback legacy `mediapipe.solutions.hands`.

## Uso

1. En Godot Desktop, el `XRManager` crea automáticamente `XRWebcamHandBridge` (UDP `127.0.0.1:42424`). Para desactivarlo: variable de entorno `SPATIAL_WEBCAM_HAND=0`.
2. Lanzá el emisor:

```powershell
python tools/hand_webcam_bridge/webcam_sender.py --camera 0 --fps 30 --mirror --preview
```

3. Mové la mano frente a la cámara: el puente calcula los 26 joints en espacio de cámara, los transforma al mundo, los pasa por `XRHandPoseEngine` y alimenta los overrides de escritorio de `XRManager` (pinch, grip, aim_origin/direction del índice, grab_point, index_tip y pointing).

## Tests

```powershell
cd tools/hand_webcam_bridge
python -m unittest discover -v
```

Cubren retargeting 21→26, curl cuerda/cadena, EPnP con proyección sintética, fusión de profundidad, filtro One-Euro y conversión de ejes cámara→Godot.

## Archivos

- `hand26_math.py`: matemática pura (retargeting, EPnP, filtro, curls).
- `webcam_sender.py`: captura webcam + MediaPipe + envío UDP JSON (un paquete por mano).
- `test_hand26_math.py`: tests unitarios.

## Limitaciones

- La precisión depende de la webcam y de la iluminación; es una herramienta de iteración UX, no reemplaza el tracking del visor.
- El eje Z de `world_landmarks` de MediaPipe puede requerir ajuste fino según la versión; la pose EPnP es la fuente principal de profundidad cuando `hand_landmarker.task` está disponible.
