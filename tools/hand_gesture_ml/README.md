# Pipeline ML de microgestos de mano

Entrena un clasificador liviano (MLP en numpy) sobre el vector de 8 features que produce
`XRHandMicrogestureEngine.extract_features()` y exporta los pesos en el JSON exacto que
consume `XRHandMicrogestureEngine.load_classifier_weights()`.

## 1. Flujo

1. Capturar datos en Godot con `scripts/xr/hand_gesture_dataset_logger.gd`
   (escribe `user://hand_gesture_data.csv`).
2. Copiar el CSV a `tools/hand_gesture_ml/data/`.
3. `train_mlp.py` entrena y escribe `weights.json` + `report.json`.
4. `verify_weights.py` valida el JSON contra el contrato del loader y mide accuracy.
5. Copiar `weights.json` al proyecto Godot y cargarlo con `load_classifier_weights()`.

## 2. Formato CSV

Cabecera exacta de 9 columnas, en este orden:

```
label,f0,f1,f2,f3,f4,f5,f6,f7
```

- `label`: una de `thumb_tap`, `thumb_double_tap`, `thumb_swipe_left`,
  `thumb_swipe_right`, `thumb_swipe_up`, `thumb_swipe_down`.
- `f0..f7`: features normalizadas por `palm_span`:
  0 distancia pulgar-tip -> index proximal, 1 -> index intermediate, 2 -> index distal,
  3 coordenada lateral sobre el eje index proximal->distal, 4 gap ortogonal al eje,
  5 curl del pulgar (0..1), 6 curl del indice (0..1), 7 velocidad proyectada sobre el eje.
- El trainer valida la cabecera y descarta el archivo si no coincide exactamente.
- Las etiquetas se codifican en orden alfabetico estable; ese orden es el que queda en
  `labels` del JSON, por lo que **no hay que reordenar las etiquetas a mano**.

## 3. Comandos

```bash
# dataset sintetico de prueba (6 etiquetas)
python tools/hand_gesture_ml/make_synthetic_dataset.py \
  --out tools/hand_gesture_ml/data/synthetic_features.csv --per-label 400 --seed 7

# entrenamiento
python tools/hand_gesture_ml/train_mlp.py \
  --data tools/hand_gesture_ml/data/synthetic_features.csv \
  --out tools/hand_gesture_ml/out/weights.json \
  --epochs 200 --hidden 32,16 --lr 0.01 --seed 42 \
  --val-split 0.2 --report tools/hand_gesture_ml/out/report.json

# verificacion del contrato + accuracy
python tools/hand_gesture_ml/verify_weights.py \
  --weights tools/hand_gesture_ml/out/weights.json \
  --data tools/hand_gesture_ml/data/synthetic_features.csv

# tests
python -m unittest discover -s tools/hand_gesture_ml/tests -v
```

Arquitectura: `8 -> hidden(ReLU) -> n_clases(softmax)`, optimizador Adam, backprop en numpy,
normalizacion por columna con `mean`/`std` (si `std < 1e-4` se usa 1.0), perdida
cross-entropy. `--hidden` acepta una lista separada por comas (`32,16`).

## 4. Formato JSON (contrato del loader)

```json
{
  "labels": ["thumb_double_tap", "..."], 
  "mean": [8 floats],
  "std": [8 floats],
  "layers": [
    {"weights": [[out x in floats]], "bias": [out floats], "activation": "relu"},
    {"weights": [[...]], "bias": [...], "activation": "softmax"}
  ]
}
```

- Cada fila de `weights` es **una neurona de salida** (matriz `out_dim x in_dim`).
- La primera capa debe tener `in_dim == 8`; las siguientes encadenan con la `out_dim` previa.
- `activation` validas: `linear`, `relu`, `tanh`, `sigmoid`, `softmax` (`none` se trata como `linear`).
- La ultima capa se exporta como `softmax`; `labels` debe tener al menos `out_dim` entradas.
- `mean` y `std` son vectores de 8 floats.

## 5. Cargar los pesos en Godot

```gdscript
var engine := XRHandMicrogestureEngine.new()
var file := FileAccess.open("res://ml/weights.json", FileAccess.READ)
var parsed: Variant = JSON.parse_string(file.get_as_text())
if parsed is Dictionary:
    var ok: bool = engine.load_classifier_weights(parsed)
    print("ML cargado: ", ok, " -> ", engine.has_ml_weights())

# luego, por frame:
var result: Dictionary = engine.classify_features(features)
# result.label, result.confidence, result.scores
```

`load_classifier_weights()` devuelve `false` y limpia el estado si el JSON no cumple el
contrato, asi que `verify_weights.py` es el paso previo recomendado.

## 6. Limitaciones

- El dataset sintetico sirve para validar el pipeline y el formato, **no** para produccion:
  las distribuciones son gaussianas por etiqueta y no reflejan la variabilidad real de una mano.
- La feature 7 (velocidad) depende de `dt` y del suavizado del engine; un dataset capturado
  con otra cadencia de frame puede degradar la accuracy.
- El modelo no ve secuencia temporal: `thumb_tap` vs `thumb_double_tap` solo se distinguen por
  la velocidad/forma del frame capturado. Para datos reales conviene capturar la ventana de
  features promediada que usa el engine (`_average_features`) en vez de un frame suelto.
- El logger captura un frame por accion; las etiquetas deben colocarse manualmente
  (`pending_label`) antes de cada captura.
- Sin regularizacion ni early stopping: con datasets chicos puede sobreajustar.
- El pipeline no depende de Godot ni de `godot --import`; solo Python 3.10+ y numpy.
