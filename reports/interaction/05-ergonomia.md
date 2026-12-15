# T5 — Ergonomía, tamaños, distancias y confort

**Alcance.** Constantes T5: zonas, VAC, tamaño angular, límites cervicales/brazos y escala. Hardware: PICO 4 Ultra, 20,6 PPD promedio / 22,5 central, 105°, 90 Hz [S14].

**Línea base.** Panel `0.94 × 0.58 m` con SubViewport `940 × 580 px` ⇒ **1000 px/m** (1 px = 1 mm). Botones 56 px = 5,6 cm. Tipografía: 12/13/15/19/28 px [repo: `spatial_panel_3d.tscn`, `vaporwave_sunset.tres`]; `visionos_theme.gd` no define tamaños. `ERGONOMIC_DIST = 1.25`, `WALL_MAX_DIST = 3.2`, `TABLE_FALLBACK_Y = 0.85` [repo].

> **Supuesto.** La focal de PICO 4 Ultra no está publicada [S14]. Uso **1,75 m** (rango 1,5–2,0 m) y comparo con 1,5/2,0 m. Verificar en el headset.

---

## 1. Zonas near / mid / far

| Zona | Distancia | Uso | Evidencia |
|---|---:|---|---|
| Near / toque | **0,30–0,55 m** | Poke, micro-interacción; no lectura | Microsoft: clip 0,30 / fade 0,40 / directo 0,45 m; botón 3,2 cm [S16][S17]; Meta 0,45 m [S4] |
| Transición | **0,55–0,75 m** | Manos + controladores, panel chico | Meta 0,70 m [S4]; Android XR mínimo 0,75 m [S11] |
| Mid / trabajo | **0,75–1,75 m** | Panel principal, lectura, rayo | Meta 1 m indirecto [S4]; Apple ≥1 m [S2]; Android XR lanza a 1,75 m [S10]; Microsoft 1,25–5 m [S16] |
| Far / pared | **1,75–3,20 m** | Estado, títulos, anclajes | Android XR máx. 5 m [S11]; `WALL_MAX_DIST 3.2` [repo] |
| Rayo lejano | **3,20–10,0 m** | Selección; sin lectura | Meta hit-ray 10 m [S8]; PICO no confirmado |

El panel de 0,94 m a 1,25 m subtende **41,2°** y **26,1°**: coincide con el “41° central” de Android XR [S10] y entra en el FOV cómodo de PICO (±33,5°/±20°) [S12]. A 0,45 m subtende **92,5°**: hay que reducirlo a **0,34 m**. A 3,2 m subtende **16,7°** y el body cae a 0,27°: solo estado.

## 2. VAC: distancia mínima de lectura

A 1,25 m la vergencia es 0,80 D; con foco 1,75 m el conflicto es 0,23 D. A 0,45 m la vergencia es 2,22 D y el conflicto **1,55–1,72 D**. Shibata usó **0,8/1,2 D** con síntomas; Microsoft pide ≤25 % del tiempo con contenido <1 m y foco 1,25–2,5 m [S16][S19].

| Distancia | Vergencia | vs. foco 1,5 m | vs. foco 2,0 m | Lectura | Fuente |
|---:|---:|---:|---:|---|---|
| 0,45 m | 2,22 D | 1,55 D | 1,72 D | **No sostenida** (>1,2 D) | [S19] |
| 0,60 m | 1,67 D | 1,00 D | 1,17 D | Limitar | [S19] |
| 0,75 m | 1,33 D | 0,67 D | 0,83 D | Breve / transición | [S19] |
| 1,00 m | 1,00 D | 0,33 D | 0,50 D | **Sí** | [S19] |
| 1,25 m | 0,80 D | 0,13 D | 0,30 D | **Sí** (óptimo del workspace) | [S19] |
| 3,20 m | 0,31 D | −0,35 D | −0,19 D | Títulos; body falla | [S19] |

**Regla:** lectura ≥**1,0 m**; 0,75–1,0 m solo transición; 0,45–0,55 m solo micro-interacción. Evitar mover contenido en profundidad mientras se lee: el cambio de foco es peor que un objeto estático cercano [S16].

## 3. Tamaño angular: texto, íconos y targets

**Fórmulas (panel a 1000 px/m):** `θ° = 2·atan(s/(2D)) ≈ 57,3·s/D`; `dmm = 1000·s/D`; **1 dmm = 0,0573°**, **1° = 17,45 dmm** [S10]; `px_SV = 17,4533·θ·D`; `px_display = θ·20,6`; **1 px de display = 2,91 arcmin** (central 22,5 PPD = 2,67 arcmin) [S14]. Ejemplo: 15 px a 1,25 m = 12 dmm = **0,687°** = 14,2 px de display.

| Referencia / elemento | Mínimo | Cómodo | θ @1,25 m | Fuente |
|---|---:|---:|---:|---|
| Apple visionOS | 12 pt | 17 pt | — (pt angular) | [S3] |
| Meta Horizon OS | 14 px | 18 px | — | [S9] |
| Android XR | 14 dp | — | 0,70° | [S10] |
| Microsoft MR | **0,35–0,40°** | **0,60–0,75°** | — | [S15] |
| Caption 12 px | 9,6 dmm | 0,55° | 0,55° | repo |
| **Body 15 px** | 12,0 dmm | **0,69°** | **0,69°** | repo |
| Section 19 px | 15,2 dmm | 0,87° | 0,87° | repo |
| Title 28 px | 22,4 dmm | 1,28° | 1,28° | repo |
| Ícono 24 px | 19,2 dmm | 1,10° | 1,10° | repo |

**Reglas:** body ≥**0,60°** (10,5 dmm), mínimo **0,40°** (7 dmm), caption solo secundario. Con panel físico fijo: `D_max_body = px/10,47`, `D_max_mínimo = px/6,11`. Con 15 px: **1,43 m** cómodo y **2,45 m** mínimo. A 2,5 m el body da 0,34° (necesita **26 px**); a 3,2 m, 0,27° (**34 px**). Si el panel escala angularmente, los px no cambian; si mantiene metros, crecen con D.

| Target | Regla | Equivalente | Fuente |
|---|---|---|---|
| Toque directo mínimo | 2° a 45 cm | **1,6 × 1,6 cm** | [S17] |
| Botón de toque | 3,2 × 3,2 cm a 45 cm (≈4,1°) | 3,2 cm | [S17] |
| Rayo / gaze mínimo | 1° a 2 m | **3,5 × 3,5 cm** | [S17] |
| Eye tracking | **3,0°** | 5,2 cm a 1 m; 6,55 cm a 1,25 m | [S7] |
| Separación gaze | **1,0°** | 1,7 cm a 1 m; 2,18 cm a 1,25 m | [S7] |
| Meta Android | 48 dp mín. / 60 dp primario / 16 dp gap | — | [S6] |
| Android XR | 56 dp target / 48 dp ícono / 8 dp gap | 48,6 dmm ≈ 2,78° a 1,75 m | [S10] |
| Apple visionOS | 16 pt margen / 60 pt entre centros | angular | [S1][S2] |

**Workspace:** 56 px a 1,25 m = 44,8 dmm = **2,57°**: cumple 1° de rayo y 2° de toque, pero **no** el 3° de eye tracking (necesita **66 px**). A 3,2 m, 56 px = **1,00°**, justo el mínimo de rayo. La separación actual de 8–12 px es menor que los **22 px** de 1° a 1,25 m: con gaze habrá selecciones cruzadas. Fitts 3D: 2,5 cm a 0,5 m = 2,86° y 5 cm a 0,2 m = 14,2°; manda el ángulo [S21].

## 4. Postura cervical, brazos y descanso

| Parámetro | Recomendado | Límite / evidencia | Fuente |
|---|---|---|---|
| Yaw de contenido | **±30°** | PICO ±33,5° cómodo / ±42° máx.; cuello ≤45° | [S12][S16] |
| Yaw de cuello | **≤45°** | >45° durante >25 % del tiempo = riesgo | [S18] |
| Pitch abajo | **0 a −20°** (óptimo −10 a −20°) | Hasta −35° secundario; PICO ±20° | [S16][S12] |
| Pitch arriba | **≤+10°** | >10° sobre el horizonte: evitar | [S16] |
| Flexión cervical | **0–20°** | 20° durante >40 % del tiempo eleva riesgo | [S18] |
| Brazo | **<20°** de elevación | Manos sobre el hombro = riesgo | [S18] |
| Plano de trabajo | **7,5 cm bajo el codo** | Codos ≤10 cm sobre el nivel de codo | [S18] |
| Manos en reposo | **0,60–0,70 m** (sentado) | Derivado: mesa 0,72–0,75 m + codo −7,5 cm; `TABLE_FALLBACK_Y 0.85` es de pie | [S18] + repo |

**EMG:** actividad baja entre **−30° y +20° de yaw**; en pitch cambia en **−10° y +15°**, y mirar arriba exige **>2×** la de mirar abajo [S20]. Menús primarios nunca sobre el horizonte; lo frecuente al centro y algo abajo.

**Gorilla arm.** Purdue midió fatiga acumulada en bloques de 1 min con descansos de 5–20 s [S22]. Usar interacción indirecta con manos bajas para sesiones >2 min [S4][S16]; toque directo solo a **≤0,55 m** y en ráfagas cortas, nunca sobre la línea de ojos [S2]; pausas de **10–12 min / 5 min** (protocolo de estudio) [S20]; mezclar gesto + voz [S16].

## 5. Escala angular vs. tamaño físico

| Distancia | FOV del panel 0,94 m | Ancho para 41° | θ del body 15 px | Fuente |
|---:|---:|---:|---:|---|
| 0,45 m | 92,5° | **0,34 m** | 1,91° | cálculo |
| **1,25 m** | **41,2°** | **0,94 m** | **0,69°** | cálculo |
| 1,75 m | 30,1° | 1,31 m | 0,49° | cálculo |
| 2,50 m | 21,3° | 1,87 m | 0,34° | cálculo |
| 3,20 m | 16,7° | 2,39 m | 0,27° | cálculo |

Fórmula: `ancho_41° = 2·D·tan(20,5°) = 0,7477·D`. El panel de 0,94 m es exactamente 41° a 1,25 m: `ERGONOMIC_DIST` está bien calibrado. A 0,45 m hay que reducirlo a 0,34 m; a 3,2 m habría que agrandarlo a 2,39 m, que puede no caber en la pared.

**Regla:** UI/texto/controles con escala angular [S1][S4]; objetos/volúmenes 3D con tamaño físico fijo [S1]. Apple usa *dynamic scale*; Android XR mantiene tamaño entre 0,75 y 1,75 m y luego crece 0,5 m/m [S11]; Meta exige mín/máx [S4]. Pared: 2,5 m máximo de lectura y 3,2 m modo título/estado; si se escala, limitar a ~2,0 y no mostrar body. Animación: evitar oscilaciones cerca de **0,2 Hz**, semitransparencia al mover objetos grandes, horizonte estable y nada anclado a la cabeza [S24]; hover 300/400 ms y press 80 ms [S7].

## 6. Prontuario de constantes

```gdscript
# PICO 4 Ultra, 20.6 PPD, panel 940x580 px = 0.94x0.58 m (1000 px/m)
const PPD_AVG := 20.6
const PANEL_PX_PER_M := 1000.0

const ZONE_TOUCH_MAX_M := 0.55   # near: poke/micro, no lectura
const ZONE_READ_MIN_M := 1.00    # VAC: lectura sostenida
const ZONE_MID_MAX_M := 1.75
const ZONE_FAR_MAX_M := 3.20
const RAY_MAX_M := 10.0          # Meta; PICO no confirmado

const PANEL_MAX_ANGLE_DEG := 41.0
const PANEL_WIDTH_PER_M := 0.7477  # 2*tan(20.5°)
const ERGONOMIC_DIST := 1.25       # 41.2° para 0.94 m: correcto
const PANEL_SCALE_MAX := 2.00      # 41° a 3.2 m sería 2.55

const FONT_CAPTION_PX := 12.0    # 0.55° @1.25: solo secundario
const FONT_BODY_PX := 15.0       # 0.69° @1.25: mantener
const FONT_SECTION_PX := 19.0
const FONT_TITLE_PX := 28.0
const FONT_WALL_2_5M_PX := 26.0  # body 0.60° a 2.5 m
const FONT_WALL_3_2M_PX := 34.0  # body 0.60° a 3.2 m
const FONT_MIN_DEG := 0.40
const FONT_BODY_DEG := 0.60

const ICON_MIN_PX := 24.0        # 1.10° @1.25
const ICON_WALL_PX := 34.0       # 0.60° @3.2
const TARGET_GAZE_DEG := 3.0
const TARGET_RAY_DEG := 1.0
const TARGET_DIRECT_DEG := 2.0
const TARGET_BUTTON_M := 0.032
const TARGET_SPACING_DEG := 1.0
const TARGET_SPACING_PX_125 := 22.0
const GAZE_TARGET_PX_125 := 66.0 # 3° a 1.25 m (hoy 56 px = 2.57°)

const YAW_COMFORT_DEG := 30.0
const YAW_MAX_DEG := 45.0
const PITCH_DOWN_COMFORT_DEG := 20.0
const PITCH_DOWN_MAX_DEG := 35.0
const PITCH_UP_MAX_DEG := 10.0
const HAND_REST_Y := 0.65         # derivado; sentado
const HAND_MAX_Y := 1.35          # hombro aprox.; derivado
```

## 7. Brechas

- **Focal PICO:** no publicada [S14]; 1,5–2,0 m es supuesto.
- **PICO tipografía/targets:** sólo documenta escalas Display/Headline/Title/Label/Body, sin números [S12][S13]; uso Meta/Android/Microsoft como reemplazo. **Apple pt:** angular, sin equivalencia pública a metros; usar proporciones (17:12), no convertir a cm.
- **`TABLE_FALLBACK_Y 0.85`:** plausible de pie; sentado la referencia es mesa 0,72–0,75 m. Manos 0,60–0,70 m es **derivado**.
- **Rayo 10 m:** de Meta [S8]; máximo PICO no confirmado. **41°:** de Android XR [S10], conservador frente a PICO. **Fitts:** transferencia a tareas aplicadas con 27–35 % de error [S21].
- **Validación:** probar 1,0/1,25/2,5/3,2 m con gaze/mano/controlador.

## 8. Fuentes

[S1] Apple, *Spatial layout* — https://developer.apple.com/design/human-interface-guidelines/spatial-layout  
[S2] Apple, *Eyes* — https://developer.apple.com/design/human-interface-guidelines/eyes  
[S3] Apple, *Typography* — https://developer.apple.com/design/human-interface-guidelines/typography  
[S4] Meta, *Key considerations* — https://developers.meta.com/vr/design/mr-design-guideline/  
[S6] Meta, *Android design requirements* — https://developers.meta.com/vr/documentation/android-apps/design-requirements/  
[S7] Meta, *Eyes best practices* — https://developers.meta.com/vr/design/eyes-best-practices/  
[S8] Meta, *Ray casting specs* — https://developers.meta.com/horizon/design/raycasting_specs/  
[S9] Meta, *Typography* — https://developers.meta.com/vr/design/styles_typography/  
[S10] Android XR, *Scale, sizes, and visual design* — https://developer.android.com/design/ui/xr/guides/visual-design  
[S11] Android XR, *Spatial UI* — https://developer.android.com/design/ui/xr/guides/spatial-ui  
[S12] PICO, *Spatial design* — https://developer.picoxr.com/document/spatial-design/  
[S13] PICO, *Spatial UI / Theme* — https://developer.picoxr.com/document/spatial-ui/  
[S14] PICO 4 Ultra, specs — https://www.picoxr.com/global/products/pico4-ultra/specs  
[S15] Microsoft, *Typography* — https://learn.microsoft.com/en-us/windows/mixed-reality/design/typography  
[S16] Microsoft, *Comfort* — https://learn.microsoft.com/en-us/windows/mixed-reality/design/comfort  
[S17] Microsoft, *Button* — https://learn.microsoft.com/en-us/windows/mixed-reality/design/button  
[S18] EU-OSHA, *Working postures* — https://oshwiki.osha.europa.eu/en/themes/risk-factors-musculoskeletal-disorders-working-postures  
[S19] Shibata et al. (2011) — https://pmc.ncbi.nlm.nih.gov/articles/PMC3150963/  
[S20] Li et al. (2025), neck EMG — https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2025.1682866/full  
[S21] Rodin et al. (2026), Fitts VR — https://www.mdpi.com/2414-4088/10/5/49  
[S22] Purdue, *Gorilla arm* — https://www.purdue.edu/newsroom/archive/releases/2017/Q2/study-researches-gorilla-arm-fatigue-in-mid-air-computer-usage.html  
[S24] WWDC23-10078 notes — https://wwdcnotes.com/documentation/wwdc23-10078-design-considerations-for-vision-and-motion/

*(2026-12-14).*
