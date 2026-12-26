# Chrome de ventanas minimalista para SO espacial

**Proyecto:** `godot-spatial-workspace` (Godot 4.7.2, OpenXR, PICO 4 Ultra standalone)
**Fecha:** 2026-12-20
**Alcance:** investigación de diseño (visionOS, macOS, iPadOS, GNOME, mosaico Linux, Windows 11, Android XR, Meta Horizon OS) + inventario del código actual + especificación propuesta. Documento de solo lectura sobre el código: no se modificó ningún archivo del proyecto.

> **Cómo leer las fuentes:** todo lo afirmado en las tablas de reglas está respaldado por una página leída (URL al lado). Lo que no pude confirmar en una fuente primaria está marcado como **[no verificado]**.
> **Límite importante del proyecto:** este proyecto NO usa seguimiento ocular para “mirar y revelar” (el código maneja manos/controladores/rayo, no gaze). Por eso, cuando la especificación dice “contextual (hover/mirada)”, en este proyecto debe implementarse con **hover de rayo/puntero, proximidad de mano o foco de ventana**, no con mirada real. Que PICO 4 Ultra exponga eye tracking utilizable en Godot 4.7.2 para este propósito: **[no verificado]**.

---

## 1. Resumen ejecutivo: principios

1. **En reposo, una ventana es contenido + como máximo 2 controles de sistema.** En visionOS una ventana estándar es una lámina de vidrio con barra de ventana, botón de cerrar y controles de redimensionar gestionados por el sistema; la barra de herramientas (si existe) vive en un *ornament* paralelo al borde inferior, por encima de los controles de gestión de ventana, y los ítems muestran su etiqueta recién cuando la persona los mira (Apple HIG Toolbars/Ornaments/Windows). Meta Horizon OS pone barra de control centrada debajo de la ventana y manijas de borde/redimensionar que **aparecen al hacer hover** (Meta “Windows”).
2. **Los controles de gestión de ventana son del sistema, no se duplican.** Cerrar, mover y redimensionar deben existir una sola vez. Hoy el proyecto tiene hasta **tres** formas de cerrar la misma ventana (CloseOrb, botón `×` de la barra web/mapa y semáforo superior derecho) y un botón de “minimizar” que en paneles con GrabBar es un no-op (ver §3). La HIG de Windows de Apple lo dice explícitamente: *“Avoid creating custom window UI”*.
3. **Una acción primaria + un menú de overflow “…” siempre visible.** La barra de herramientas debe elegirse con deliberación para no saturarse; lo secundario va al menú *More* o al overflow (Apple HIG Toolbars; Windows 11 CommandBar: comandos primarios + botón `…` con `SecondaryCommands`; GNOME Header Bars: “solo unos pocos controles”, idealmente solo iconos). Lo oculto por completo pierde descubrimiento (Apple HIG Context menus: “está oculto por defecto, la gente puede no saber que está”; Windows: “ocultar todas las acciones puede confundir”).
4. **Lo contextual revela etiquetas/estado, no reorganiza el layout bajo el dedo.** visionOS aplica *hover effect* al mirar (el ítem se resalta y, si es símbolo, se revela su etiqueta; el botón también muestra tooltip tras un breve dwell). Pero Meta advierte explícitamente **no** hacer *progressive disclosure* que cambie la disposición de botones en hover: “las opciones se mueven debajo del dedo y el toque cae en otro control”. La síntesis correcta: los destinos son estables; lo que aparece es opacidad/etiqueta/realce o un ornamento en un espacio ya reservado.
5. **Lo gestual reemplaza botones; lo que no tiene gesto claro va a un menú o a voz, no a un botón permanente.** Arrastrar = pinchar el GrabBar; redimensionar = pinza a dos manos o esquinas (ya existe); desplazarse = swipe/scroll sobre el contenido (Meta: no usar scrollbars clásicas ni depender de botones ↑/↓); opciones del ítem = pinch-and-hold (context menu de visionOS); entrada de texto = dictado/voz. Cada acción eliminada debe tener un reemplazo descubrible (gesto + menú + voz), y toda interacción necesita feedback visual y sonoro (Meta: sin hápticas en manos, el audio es la confirmación principal).

**Respuesta corta a “¿cuántos controles en reposo?”**
- **Chrome de sistema (compartido):** 2 elementos: **GrabBar** (píldora de arrastre) + **CloseOrb** (cerrar), ambos bajo la ventana. Nada más en reposo (sin semáforos, sin TiltOrb salvo modo mesa, sin esquinas visibles hasta hover).
- **Contenido de la ventana:** **0–1 control persistente** además de título/estado no interactivo; el resto en un único botón de overflow `…` (siempre visible) o revelado en hover/foco en una zona reservada (ornamento inferior), sin mover objetivos.
- **Como excepción justificada:** un campo de búsqueda/entrada (Spotlight, Archivos, Terminal, mapa) puede ser el único control persistente, con sus acciones embebidas como iconos (limpiar, dictar, enviar) y no como botones sueltos.

---

## 2. Tabla de reglas por fuente

| # | Regla | Valor o condición | Fuente y URL |
|---|-------|-------------------|--------------|
| 1 | Ventana estándar visionOS | Lámina vertical con material glass; incluye botón cerrar, barra de ventana y controles de redimensionar; opcionalmente Share, tab bar, toolbar y ornaments | Apple HIG · Windows (sección visionOS) — https://developer.apple.com/design/human-interface-guidelines/windows |
| 2 | No crear chrome de ventana propio | “Avoid creating custom window frames or controls”; usar componentes del sistema | Apple HIG · Windows — https://developer.apple.com/design/human-interface-guidelines/windows |
| 3 | Toolbar en visionOS | Aparece en el borde **inferior** de la ventana, por encima de los controles de gestión, en un plano paralelo ligeramente al frente | Apple HIG · Toolbars (sección visionOS) — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 4 | Contenido de toolbar visionOS | Ítem puede ser símbolo o etiqueta; al mirar un ítem con símbolo, visionOS revela su etiqueta de texto | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 5 | Evitar toolbar vertical | En visionOS las tab bars son verticales; una toolbar vertical confunde | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 6 | Toolbar en estado modal | Se pueden ofrecer controles contextualmente relevantes para el modo; al salir se reinstauran los controles estándar | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 7 | Evitar menús pull-down en toolbar visionOS | Difíciles de descubrir y pueden tapar los controles de ventana que están debajo del borde inferior | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 8 | Ornament: qué es | Presenta controles/información relacionados con la ventana sin saturarla; flota en plano paralelo, se mueve con la ventana, no se desplaza con el contenido | Apple HIG · Ornaments — https://developer.apple.com/design/human-interface-guidelines/ornaments |
| 9 | Ornament: visibilidad | “En general, mantener visible un ornament”; puede ocultarse al sumergirse en el contenido (video, foto) | Apple HIG · Ornaments — https://developer.apple.com/design/human-interface-guidelines/ornaments |
| 10 | Ornament: cantidad y ancho | Limitar la cantidad de ornaments; ancho igual o menor al de la ventana asociada; no poner ornamento en el mismo borde que toolbar/tab bar | Apple HIG · Ornaments y Windows — URLs anteriores |
| 11 | Botones en ornament | Considerar botones sin borde; al mirarlos el sistema aplica el hover effect automáticamente | Apple HIG · Ornaments — https://developer.apple.com/design/human-interface-guidelines/ornaments |
| 12 | Controles de ventana: aparecen al mirar | La barra de ventana se pincha/arrastra para mover; el botón cerrar está a la izquierda de la barra (“Look to the left of the window bar, then tap Close”); el control de resize está en las esquinas inferior derecha/izquierda (“Look at the bottom-right or bottom-left corner… then pinch and drag”) | Apple Support · Mover, redimensionar y cerrar ventanas — https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos |
| 13 | Barra de ventana al anclar | Al anclar a una superficie, la barra de ventana se reemplaza por un icono de candado; para desanclar, tocar el botón Lock al pie de la ventana | Apple Support (misma página) |
| 14 | Cerrar por voz | “Look at an app and say ‘Siri, close this’” | Apple Support (misma página) |
| 15 | Pinch-and-hold = menú contextual | En visionOS el gesto de pinchar y sostener revela el menú contextual; ítems deben ser relevantes y pocos; advertir acciones destructivas (al final, en rojo) | Apple HIG · Context menus — https://developer.apple.com/design/human-interface-guidelines/context-menus |
| 16 | Context menu no reemplaza la UI principal | Los ítems del menú contextual deben estar disponibles también en la interfaz principal; los menús contextuales están ocultos por defecto | Apple HIG · Context menus — https://developer.apple.com/design/human-interface-guidelines/context-menus |
| 17 | Context menu en vez de panel/ inspector | En visionOS considerar context menu en lugar de panel/ inspector para funcionalidad frecuente; alto ≤ alto de la ventana; ocultar ítems no disponibles, no atenuarlos | Apple HIG · Context menus — https://developer.apple.com/design/human-interface-guidelines/context-menus |
| 18 | Overflow de toolbar | Elegir ítems con deliberación; definir cuáles van al overflow al angostarse; el sistema agrega el overflow en macOS/iPadOS, no hacerlo a mano; priorizar lo menos importante en “More”; máximo ~3 grupos | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 19 | Hover effect visionOS | Al mirar un elemento interactivo, visionOS lo resalta; también puede expandir vista (p. ej. la tab bar se agranda para mostrar etiquetas) o revelar tooltip; los componentes estándar ya lo traen | Apple HIG · Eyes — https://developer.apple.com/design/human-interface-guidelines/eyes |
| 20 | Espacio entre objetivos (ojos) | Margen ≥ 16 pt alrededor de cada ítem, o centros ≥ 60 pt de distancia; formas redondeadas; evitar ruido visual y movimiento periférico | Apple HIG · Eyes — https://developer.apple.com/design/human-interface-guidelines/eyes |
| 21 | Tamaño de objetivo visionOS | Hit region mínima **44×44 pt**; **en visionOS 60×60 pt**; incluir estado pressed; ícono = círculo, solo texto = rounded rect/cápsula; pocos botones prominentes (1–2 por vista) | Apple HIG · Buttons — https://developer.apple.com/design/human-interface-guidelines/buttons |
| 22 | Tamaños de botón visionOS | Mini 28, Small 32, Regular 44, Large 52, Extra large 64 pt; evitar botones pequeños/mini en filas o pilas; centros ≥ 60 pt; si miden ≥ 60 pt sumar 4 pt de padding | Apple HIG · Buttons — https://developer.apple.com/design/human-interface-guidelines/buttons |
| 23 | Tooltip en botones | En macOS/visionOS aparece tooltip tras hover breve; botones con texto no necesitan tooltip | Apple HIG · Buttons — https://developer.apple.com/design/human-interface-guidelines/buttons |
| 24 | Profundidad y texto | Evitar dar profundidad al texto; la profundidad sirve para separar barras/toolbars grandes, no objetos pequeños | Apple HIG · Spatial layout — https://developer.apple.com/design/human-interface-guidelines/spatial-layout |
| 25 | Distancia de lectura | Contenido de uso prolongado al menos a ~1 m; no acercar demasiado salvo interacción breve | Apple HIG · Eyes — https://developer.apple.com/design/human-interface-guidelines/eyes |
| 26 | No anclar contenido a la cabeza | Anclar en el espacio; demasiadas ventanas abruman y obstruyen el entorno | Apple HIG · Spatial layout — https://developer.apple.com/design/human-interface-guidelines/spatial-layout |
| 27 | Gestos indirectos preferidos | Pinza/toque indirecto sin mover la mano al campo visual; gesto directo sólo para objetos cercanos y periodos cortos | Apple HIG · Spatial layout — https://developer.apple.com/design/human-interface-guidelines/spatial-layout |
| 28 | Toolbar en macOS | Vive en el frame superior, integrada o debajo de la title bar; ítems sin bisel; todo ítem de toolbar debe existir también como comando en la menu bar | Apple HIG · Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars |
| 29 | Ventana macOS: estados | Main / Key / Inactive; la ventana key usa color en las opciones de cerrar/minimizar/zoom, la inactiva gris; apariencias definidas por el sistema | Apple HIG · Windows — https://developer.apple.com/design/human-interface-guidelines/windows |
| 30 | Barra inferior macOS | Evitar información/acciones críticas en barra inferior (el usuario puede taparla al mover la ventana); si existe, solo información breve (ej. status bar de Finder) | Apple HIG · Windows — https://developer.apple.com/design/human-interface-guidelines/windows |
| 31 | iPadOS ventana | En modo ventana los controles están al borde leading de la toolbar; no solapar ítems de toolbar con ellos (moverlos hacia adentro cuando aparecen) | Apple HIG · Windows — https://developer.apple.com/design/human-interface-guidelines/windows |
| 32 | GNOME Header Bar | Solo pocos controles; se actualizan según vista/modo; dejar espacio en blanco para arrastrar; tooltips en controles primarios; iconos sin fondo visible, evitar botones solo-texto | GNOME HIG · Header Bars — https://developer.gnome.org/hig/patterns/containers/header-bars.html |
| 33 | GNOME Popovers | Contenedor superpuesto anclado a un botón; contenido pequeño y poco complejo (≤ 1/3 de la ventana); sin botones Close/Done; Esc cierra | GNOME HIG · Popovers — https://developer.gnome.org/hig/patterns/containers/popovers.html |
| 34 | i3: sin barra de título | `border pixel 1` = borde de 1 px **sin título**; `border none` = sin borde; `default_border` global | i3 User’s Guide §6.17 — https://i3wm.org/docs/userguide.html |
| 35 | i3: barra de estado | i3bar/i3status opcional; `bar mode dock\|hide\|invisible`, `hidden_state show\|hide` | i3 User’s Guide §6.23, §8.1 — https://i3wm.org/docs/userguide.html |
| 36 | i3: movimiento | Foco y movimiento por teclado; marcas vim-like para saltar a ventanas; scratchpad | i3 User’s Guide §2, §3, §6 — https://i3wm.org/docs/userguide.html |
| 37 | Sway | Compositor de mosaico Wayland, reemplazo directo de i3; grilla por defecto, manipulación por teclado | Sway — https://swaywm.org/ |
| 38 | Sway: borde por defecto | `pixel` es borde sin barra de título; el valor por defecto de `border`/`default_border` es `normal` (con barra) — se puede configurar a `pixel` | Man page sway(5) (fuente indexada en búsqueda; no descargada completa) — **[parcialmente no verificado]** |
| 39 | Hyprland | Sin documentación primaria descargada en esta sesión (wiki no accesible); popularmente sin titlebars nativas, con plugin `hyprbars` para añadirlas | **[no verificado]** — https://wiki.hypr.land/ |
| 40 | Windows 11 CommandBar | Barra de iconos + botón “ver más” `…`; comandos primarios a la izquierda de la jerarquía (en orden de importancia) y `SecondaryCommands` en overflow; overflow dinámico al cambiar ancho; `ClosedDisplayMode`: Compact (iconos), Minimal (barra fina = botón), Hidden | Microsoft Learn · Command bar — https://learn.microsoft.com/en-us/windows/apps/design/controls/command-bar |
| 41 | Windows 11 CommandBar: modos contextuales | Ejemplo oficial: barra de formato con `ClosedDisplayMode="Hidden"` hasta que el campo recibe foco, y `Compact` mientras se edita; “ocultar todas las acciones puede confundir” | Microsoft Learn · Command bar (misma URL) |
| 42 | Windows 11 Title bar | 32 px de alto; título/ícono/caption controls (min/max/close) en el borde; todo espacio vacío arrastra; click derecho en zona no interactiva = menú de sistema; doble click maximiza/restaura | Microsoft Learn · Title bar — https://learn.microsoft.com/en-us/windows/apps/design/basics/titlebar-design |
| 43 | Windows 11 Mica | Material opaco que muestra el fondo en la title bar para jerarquía; vuelve a color neutro cuando la app está inactiva; no aplicarlo dos veces | Microsoft Learn · Mica — https://learn.microsoft.com/en-us/windows/apps/design/style/mica |
| 44 | Android XR: paneles espaciales | Contenedores de UI; escalado dinámico; profundidad 0.75–5 m; centro a 1.75 m y 5° bajo la línea de ojos; contenido en el 41° central del FOV; esquinas redondeadas 32 dp | Android XR · Spatial UI — https://developer.android.com/design/ui/xr/guides/spatial-ui |
| 45 | Android XR: orbiters | UI flotante para controlar el panel; usar **con moderación** (“muchos elementos espaciales fatigan y abruman”); distancia visual 20 dp, elevación Z 15–16 dp; no superponer > 50%; pocos orbiters | Android XR · Spatial UI (misma URL) |
| 46 | Android XR: targets | Objetivo recomendado **56×56 dp o mayor**; affordance visual/ícono 48×48 dp; offset 4 dp; targets no solapados; hover states obligatorios (los dibuja el sistema con eye tracking por privacidad) | Android XR · Visual design — https://developer.android.com/design/ui/xr/guides/visual-design |
| 47 | Android XR: separación y texto | Separación mínima **8 dp** entre targets (toolbar puede ser más compacta que diálogo); texto ≥ 14 dp; evitar saturar | Android XR · Visual design (misma URL) |
| 48 | Meta: modelo de interacción | Toque directo: alcance de brazo, pocos botones, distancia óptima 42–46 cm. Ray/gaze: 0.8–3 m, paneles densos. Híbrido: toque cerca, ray lejos; evitar rango 0.5–0.8 m | Meta Horizon OS · Hands UI best practices — https://developers.meta.com/vr/design/hands-ui-best-practices/ |
| 49 | Meta: tamaño y densidad | Hit target mínimo **48 dp a escala de panel** (~22 mm físico en toque); colisionador angular mínimo **2.5°–3°**; separación mínima **12 mm** entre interactivos; el collider puede ser mayor que el visual (4–6 dp padding) | Meta Horizon OS · Hands UI best practices (misma URL) |
| 50 | Meta: evitar hover complejo | **No** hacer divulgación progresiva de acciones adicionales en hover: el layout cambia bajo el dedo y causa pulsaciones accidentales; la densidad y el temblor producen efecto Midas Touch | Meta Horizon OS · Hands UI best practices (misma URL) |
| 51 | Meta: ergonomía de layout | Elementos frecuentes en la **mitad inferior** del panel; sostener el brazo elevado fatiga; paneles nivelados y orientados a pitch/yaw del usuario, sin roll | Meta Horizon OS · Hands UI best practices (misma URL) |
| 52 | Meta: feedback | Manos sin hápticas: hace falta hover claro, estado pressed visual y **sonido** en cada selección; no es opcional | Meta Horizon OS · Hands UI best practices (misma URL) |
| 53 | Meta: scroll | Swipe con índice sobre el contenido para scroll directo; no barras de scroll apuntables; para ray, microgesto de pulgar o pinch-drag; contenido cortado en el borde como affordance | Meta Horizon OS · Hands UI best practices (misma URL) |
| 54 | Meta: botones | Profundidad de recorrido 7 mm; solo índice para toque directo; (evitar otros dedos) | Meta Horizon OS · Hands UI best practices (misma URL) |
| 55 | Meta: ventanas del sistema | Control bar centrada debajo de la ventana (seguir, cine, anclar, cerrar); edge handles y resize handles **aparecen al hacer hover** sobre bordes/esquinas | Meta Horizon OS · Windows — https://developers.meta.com/vr/design/windows/ |
| 56 | Meta: gesto de opciones | Pinza con índice y palma hacia arriba de la mano no dominante equivale al botón hamburguesa del control izquierdo (menú de opciones) | Meta Horizon OS · Hands UI best practices (misma URL) |
| 57 | visionOS Files / PDF | Si no hay app instalada, se abre una vista previa Quick Look. Opciones de archivo (Renombrar, Etiquetas, Favorito) vía pinch-and-hold → menú; PDF en Files: tocar página en sidebar, botón More para rotar/insertar/eliminar; botón Select para selección múltiple | Apple Support · Files en Apple Vision Pro — https://support.apple.com/guide/apple-vision-pro/view-modify-and-organize-files-and-folders-tanad7873ff3/visionos |
| 58 | Captura exacta del visor PDF de visionOS | Número exacto de controles/cómo se ve Preview/Quick Look con un PDF en visionOS | **[no verificado]** (no hay página primaria con inventario de controles del visor) |
| 59 | Referencia open-source: Meta Spatial SDK Samples | Repo MIT con 13 samples + 5 showcases (UISetSample, HybridSample, etc.) usando Meta Spatial SDK | https://github.com/meta-quest/Meta-Spatial-SDK-Samples |
| 60 | Referencia open-source: Android XR Samples | Repo Apache-2.0 con `immersive-experiences/hello-android-xr` (spatial panels, orbiters, environments, 3D) | https://github.com/android/xr-samples |

---

## 3. Inventario actual: qué muestra hoy cada ventana

> Notación: “px” = píxeles del SubViewport. En `SpatialPanel3D` la escala declarada es **940 px ↔ 0.94 m ⇒ ≈ 1 px ≈ 1 mm** (comentario en `spatial_panel_3d.gd:75-77`).

### 3.1 Chrome compartido (aplica a casi todas las ventanas)

| Elemento | Detalle | Ubicación |
|---|---|---|
| **GrabBar** (píldora) | Cápsula unshaded; ancho `clamp(0.34*ancho_panel, 0.18, 0.34)` m, radio 0.007–0.0075 m; alpha en reposo 0.42 → 0.88 hover → 1.0 drag. Collider `(col_w, 0.076, 0.055)`; acepta toque directo o rayo. Comentario en código: *“Always-visible”* | `spatial_surface_chrome.gd:10-14, 53-84, 199-240, 311-328`; `spatial_panel_3d.gd:173, 1823-1840` |
| **CloseOrb** (cerrar) | Esfera achatada radio 0.015 m (30 mm), a la izquierda de la barra (`-half_width - 0.042`); alpha idle 0.72, hover rojo 0.92; **solo rayo** (`hit_close_orb`, “no accidental finger-proximity clicks”); colisión 55×55×40 mm | `spatial_surface_chrome.gd:13-14, 90-134, 243-257` |
| **TiltOrb** (inclinar a mesa) | Esfera radio 0.013 m a la derecha de la barra; visible solo si `allow_horizontal_tilt and _grab_bar_enabled`; colisión 56×56×36 mm; toggle con trigger sobre el orbe | `spatial_panel_3d.gd:1843-1877, 1889-1928` |
| **Semáforos (3 botones)** | `VisionOSWindowControls`: cerrar `×`, minimizar `-`, redimensionar `+`; por defecto 44×44 px, en `SpatialPanel3D` forzados a **56×56 px**, anclados arriba a la derecha (margen 12 px, `z_index=100`), siempre visibles | `window_controls.gd:1-42, 83-91`; `spatial_panel_3d.gd:74-79, 1510-1538` |
| → Minimizar | `minimize_pressed → _on_window_minimize_pressed → set_bottom_bar_visible(!visible)`; si existe `_grab_bar_root`, `set_bottom_bar_visible` fuerza `_bottom_bar.visible=false` y retorna: **no produce cambio visible** en paneles con GrabBar | `spatial_panel_3d.gd:1245-1252, 1547-1548` |
| → Redimensionar (semáforo) | Alterna escala ×1.12 / ×1.0 con spring | `spatial_panel_3d.gd:1552-1559` |
| **Esquinas de resize** | 2 esferas radio 0.012 m (24 mm) en esquinas inferiores; visibles **solo con hover del panel** o mientras se redimensiona; colisión 55×55×25 mm; arrastre con pinza/mano | `spatial_panel_3d.gd:1776-1820, 1961-2046` |
| **Resize bimanual** | Segunda mano pinza/agarra: distancia = escala, ángulo = yaw; deadzones 1 cm/3% y 3° | `spatial_panel_3d.gd:50-54, 1157-1193` |
| **Elevación hover** | Panel sube 8 mm cuando se hoverea/enfoca un botón (excepto pegado a superficie o near-field) | `spatial_panel_3d.gd:70, 1409-1490` |

> **Duplicación estructural detectada:** en `SpatialPanel3D` (y subclases: Quick Look, Web, Mapa, Sensor Lab) conviven **CloseOrb + semáforo cerrar + (en Web/Mapa) botón `×` de la barra de contenido** = 3 controles de cierre; **semáforo minimizar** no-op; **redimensionar** por semáforo + esquinas + bimanual; el semáforo cierra además por `request_close()` (`spatial_panel_3d.gd:1541-1542`).

### 3.2 PDF — `SpatialWebPanel3D` (el PDF delega aquí)

Ruta: `SpatialQuickLook.preview_file()` clasifica PDF y lo deriva a `_preview_in_web_panel()` → `SpatialWebPanel3D.open_pdf()` (`spatial_quick_look.gd:816-817, 843-883`).

| Control / elemento | Detalle | Ubicación |
|---|---|---|
| Chrome compartido | GrabBar + CloseOrb + TiltOrb (si aplica) + **3 semáforos** arriba derecha + esquinas al hover | `spatial_web_panel_3d.gd:111-125` (`super._ready()` → `_setup_visionos_ui`) |
| Barra de herramientas web (se muestra **entera** también en PDF) | HBox con: `←` Atrás, `→` Adelante, `↻` Recargar, `Ini` Inicio, `↑` Subir página, `↓` Bajar página | `spatial_web_panel_3d.gd:212-234` (`_build_fallback_ui`) |
| Badge de modo | `WEB` / `PDF` / `HTML` / `VIDEO` / `ERROR`; oculto si compacto | `spatial_web_panel_3d.gd:236-242, 640-644, 656-658` |
| `_header_title_lbl` | Título oculto (`visible=false`) pero agregado a la barra | `spatial_web_panel_3d.gd:244-247` |
| Campo URL | `LineEdit` `https://...`, mínimo 110/220 × 40/48 px | `spatial_web_panel_3d.gd:249-256` |
| `Ir` | Botón 62×48 (compacto 34×40) | `spatial_web_panel_3d.gd:258-260` |
| `Fijar` / `☆` | Botón de marcador | `spatial_web_panel_3d.gd:262-264` |
| `×` Cerrar | Botón extra de cierre | `spatial_web_panel_3d.gd:266-268` |
| Fila PDF | `‹` Página anterior, label `Página 1 / 1`, `›` Página siguiente; visible si modo PDF; agregada debajo del toolbar | `spatial_web_panel_3d.gd:270-290, 663-664` |
| Fila Video | `▶`, `⏸`, `■` (oculta salvo modo VIDEO) | `spatial_web_panel_3d.gd:292-307` |
| Tamaño por defecto | `panel_size = 1.04 × 0.68 m`; `native_surface_size = 1280×800`; botones 56/48 px (compacto 38/40) | `spatial_web_panel_3d.gd:113-114, 219-220, 33` |
| Al cambiar de modo | `_update_toolbar_ui()` solo togglea visibilidad de filas PDF/VIDEO; **no oculta** nav/URL/Ir/Fijar/× en modo PDF | `spatial_web_panel_3d.gd:656-675` |

**Recuento PDF en reposo (no compacto):** 6 nav + `Ir` + `Fijar` + `×` + `‹` + `›` = **11 botones de barra** + campo URL + badge + label de página + **3 semáforos** + GrabBar + CloseOrb (+ TiltOrb si está habilitado). Total ≈ **16–17 controles** en una ventana que solo muestra un PDF.

### 3.3 Web — `SpatialWebPanel3D`

Mismos controles que §3.2 (modo URL/HTML): 6 nav + badge + URL + `Ir` + `Fijar` + `×` + fila PDF/Video ocultas + 3 semáforos + GrabBar + CloseOrb (+TiltOrb). Tamaño 1.04×0.68 m (`spatial_web_panel_3d.gd:113`). Existen `can_go_back()` / `can_go_forward()` (`:913-918`) pero no se usan para deshabilitar/ocultar `←`/`→`.

### 3.4 Mapa — `SpatialMapLibreWindow extends SpatialWebPanel3D`

`_ready()` (1.16×0.74 m, 1408×864) llama a `super._ready()` y luego `_customize_map_toolbar()` que **vacía** el toolbar web y arma otro (`spatial_maplibre_window.gd:45-156`):

| Control | Detalle | Ubicación |
|---|---|---|
| Badge `MAPA 3D` | Label | `:64-68` |
| Campo búsqueda | `LineEdit` 200×48, submit busca | `:70-77` |
| `Ir` | 54×48 | `:79-88` |
| `🌍` | Siguiente ciudad | `:90-97` |
| `3D Vector` | Cicla estilo (liberty/satellite/dark/topo) 118×48 | `:99-105` |
| `＋` / `－` | Zoom in / out 50×48 | `:107-121` |
| `3D` | Toggle pitch 3D/2D 58×48 | `:123-129` |
| `↻` | Rotar rumbo 45° 50×48 | `:131-137` |
| `Relieve` | Abre diorama 3D 92×48 | `:139-147` |
| `✕` | Cerrar 52×48 | `:149-155` |
| `NavigationControl` de MapLibre | Botón propio de zoom/brújula **dentro del HTML** (top-right) | `:328` |
| HUD | Coordenadas/zoom/pitch abajo izquierda (no interactivo, `pointer-events:none`) | `:258-268, 330-335` |
| Chrome heredado | GrabBar + CloseOrb + 3 semáforos + TiltOrb si aplica | `super._ready()` |

**Recuento mapa:** 9 botones + campo + badge + control MapLibre + 3 semáforos + GrabBar + CloseOrb ≈ **15–16 controles**, dos juegos de zoom (botones propios + MapLibre).

### 3.5 Archivos — `SpatialFilesWindow extends SpatialWindow3D`

Tamaño 0.88×0.56 m (`spatial_files_window.gd:15`). Chrome: **GrabBar + CloseOrb** (`_setup_chrome :190-197`), sin semáforos.

| Control | Detalle | Ubicación |
|---|---|---|
| Título `Archivos` | Label 20 px | `:273-274` |
| `↑ Subir` | Botón 46 px alto, se deshabilita en raíz | `:276-283, 472-473` |
| Breadcrumbs | Label informativo | `:285-290` |
| `↻` Actualizar | Botón 48×46 con tooltip | `:292-299` |
| Búsqueda | `LineEdit` 48 px + label de conteo (info) | `:306-321` |
| Filas | Cada archivo/carpeta es un `Button` de 48 px (el contenido es el botón) | `:515-545` |

**Recuento (sin contar filas):** GrabBar, CloseOrb, Subir, ↻, campo de búsqueda = 5 controles.

### 3.6 Terminal — `SpatialTerminalWindow extends SpatialWindow3D`

Tamaño 0.84×0.52 m (`:16`). Chrome GrabBar + CloseOrb (`_setup_chrome :189-195`).

| Control | Detalle | Ubicación |
|---|---|---|
| Título `Terminal` | Label 20 px | `:272-273` |
| 4 chips rápidos | `git status`, `git diff --stat`, `ls`, `clear`; cada uno botón 44 px alto en el header | `:18, 275-285` |
| `🎙️ Dictar` | Botón toggle 150×52 | `:332-340` |
| `Run` | Botón 96×52 | `:342-349` |
| Input | `LineEdit` 52 px, Enter también envía (`text_submitted`) | `:318-330` |

**Recuento:** GrabBar, CloseOrb, 4 chips, Dictar, Run, input = **9 controles** (+ input). El header acumula 4 botones solo para comandos de ejemplo.

### 3.7 Diff — `SpatialDiffWindow extends SpatialWindow3D`

Tamaño 0.92×0.60 m (`:14`). Chrome GrabBar + CloseOrb (`:191-197`).

| Control | Detalle | Ubicación |
|---|---|---|
| Título `Diff` + `_title_label` | Labels | `:274-282` |
| Badge `0 archivos` | Informativo (no botón) | `:284-289` |
| `↻ Actualizar` | Botón 46 px alto | `:291-298` |

**Recuento:** GrabBar, CloseOrb, Actualizar = **3 controles**. Es la ventana más cercana al ideal salvo el botón de refresco permanente.

### 3.8 Agent Studio — `SpatialAgentStudioWindow extends SpatialWindow3D`

Chrome GrabBar + CloseOrb (`agent_studio_window.gd:302-309`). Tres columnas (`_build_ui :406-420`):

| Zona | Controles | Ubicación |
|---|---|---|
| Sidebar “Hilos” | Título, botón `+ Nuevo` (48 px), lista de sesiones (botones), pills `OpenCode :4096` y `MCP :4130` (estado) | `:423-475` |
| Header central | Botón `?` (sidebar toggle, 48×48), título de hilo, pill `Drive` (modo seguridad, estado), botón `Superficies` (toggle, 48 px) | `:491-526` |
| Composer | `OptionButton` modelo (340×46, siempre visible), `DictateButton` (236×58), `PromptInput`, `SendButton` (104×58), `StopButton` (84×58, siempre visible) | `:547-626` |
| Columna “Abrir superficie” | Título + un botón (48 px) por cada entrada de `SURFACES` | `:629-670` |

**Recuento:** chrome 2 + sidebar 1 + header 2 + composer 5 (selector, dictar, enviar, detener, input) + N botones de superficies. Tanto `Send` como `Stop` están siempre presentes, aunque son excluyentes según estado.

### 3.9 Nota — `SpatialNote extends SpatialWindow3D`

Tarjeta 0.24×0.18 m (`spatial_notes.gd:15-16`) con `Label3D` (`:591-616`). Chrome: **GrabBar + CloseOrb** únicamente (`_setup_grab_bar :178-189`). **Ya es minimalista** (2 controles de sistema); el resto es texto.

### 3.10 Spotlight — `SpatialSpotlightWindow3D extends SpatialWindow3D`

Tamaño 0.64×0.44 m / 960×660 px (`spotlight_window_3d.gd:27-28`). Chrome GrabBar + CloseOrb (`_build_chrome :588-603`).

| Control | Detalle | Ubicación |
|---|---|---|
| Campo de búsqueda | `LineEdit` 22 px dentro de “SearchField” + icono | `:673-738` |
| `x` Limpiar | Botón 42×42; **visible solo si hay texto** (ya es contextual) | `:740-752` |
| `Dictar` | Botón 190×64 | `:754-765` |
| Banner de dictado | Panel con estado, oculto por defecto | `:767-804` |
| 6 chips de filtro | `Todo`, `Apps`, `Superficies`, `Ventanas`, `Archivos`, `Acciones`; 46 px alto, **siempre visibles** | `:43-56, 806-832` |
| Resultados | Lista scroll con filas/botones | `:834-850` |
| Footer | 2 labels de estado/ayuda (no interactivos) | `:852-876` |

**Recuento (reposo):** GrabBar, CloseOrb, Dictar, 6 chips, campo = **10 controles**.

### 3.11 Quick Look genérico (imagen, texto, markdown, JSON, CSV, carpeta, audio, URL genérica)

Usa `spatial_panel_3d.tscn` → `SpatialPanel3D` ⇒ arrastra **3 semáforos + esquinas hover** (`spatial_quick_look.gd:1036-1049, 1095-1115`). `_sanitize_preview_panel` oculta `Affordance` y demo (`:1054-1077`). `_build_shell` agrega título 26 px (recortado a 64 chars) y subtítulo 14 px si existe (`:1130-1165`).

| Variante | Controles extra |
|---|---|
| Imagen / texto / markdown / JSON / CSV | Solo título/subtítulo + chrome (3 semáforos + GrabBar + CloseOrb) |
| Audio | `Reproducir` (120×36) + `Detener` (100×36) separados (`:317-328, 424-435`) |
| URL genérica | `Abrir en navegador` (220×40) (`:267-273`) |
| Carpeta | Botón `Abrir` (90×30) **por cada fila** (`:1321-1325`) |
| Búsqueda Wikimedia | Un botón por resultado (260×44) (`:1367-1375`) |
| PDF / Video | Deriva a `SpatialWebPanel3D` (§3.2) |

---

## 4. Especificación propuesta

### 4.1 Reglas transversales de chrome (todas las ventanas)

**A. Chrome del sistema = solo GrabBar + CloseOrb (2 controles).**

| Acción | Qué hacer | Archivo y función |
|---|---|---|
| Semáforos arriba a la derecha (`×`, `-`, `+`) | **Eliminar** de todas las ventanas: cerrar ya está en CloseOrb; minimizar es no-op; redimensionar ya está en esquinas + gesto bimanual. Dejar de montar `VisionOSWindowControls` (quitar llamada `_mount_window_controls()` en `_setup_visionos_ui`, o dejarlo tras flag `false` por defecto). `window_controls.gd` puede quedar sin uso. | `spatial_panel_3d.gd:1321-1330` (`_setup_visionos_ui`), `:1510-1538` (`_mount_window_controls`), `:1541-1559` |
| Minimizar | **Eliminar** (no tiene efecto con GrabBar). | `spatial_panel_3d.gd:1547-1548` (`_on_window_minimize_pressed`) |
| Redimensionar | Conservar **solo** esquinas al hover/foco + pinza a dos manos. Si las esquinas quedan muy chicas, agrandar el collider (ya es 55×55 mm) sin agrandar el punto visual. | `spatial_panel_3d.gd:1776-1820` (`_setup_corner_resizers`, `_update_corner_visibility`), `:1157-1193` (`_update_bimanual`) |
| TiltOrb | Conservar **solo** cuando `allow_horizontal_tilt=true` (modo mesa); no mostrarlo en ventanas verticales comunes. Opcional: revelarlo con hover del GrabBar en vez de permanente. | `spatial_panel_3d.gd:1843-1877, 1889-1928` (`_setup_tilt_orb`, `_update_grab_bar_and_close`) |
| GrabBar | Conservar siempre (es el único asa de movimiento y no es un “botón de acción”). Mantener idle tenue (alpha 0.42) y realce hover/drag. | `spatial_surface_chrome.gd:10-14, 53-84, 311-328` (`attach`, `apply_visuals`) |
| CloseOrb | Conservar como único cierre directo. **Riesgo a cubrir:** hoy solo responde a rayo (`hit_close_orb`), así que un usuario de toque directo no puede cerrar; agregar cierre en el menú contextual (pinch-and-hold) o permitir toque directo con ventana de confirmación/gesto de dos dedos. | `spatial_surface_chrome.gd:243-257` (`hit_close_orb`), `:263-308` (`update_interaction`) |
| Menú contextual de ventana | Nuevo (a implementar): pinch-and-hold sobre la ventana (o `…` del contenido) abre menú con `Cerrar`, `Fijar en el espacio / Anclar`, `Redimensionar`, `Modo` (según ventana). Ítems destructivos al final. | Nuevo helper soportado por `spatial_surface_chrome.gd` / `spatial_window_3d.gd`; patrón de referencia: `update_chrome_and_window_drag` (`spatial_window_3d.gd:59-134`) |
| Tamaños | Cualquier control interactivo nuevo debe cumplir piso de target: ≥ 60 px en paneles 1 px≈1 mm (Apple 60 pt / proyecto ya define `GAZE_TARGET_MIN_PX=66`), con separación ≥ 22 px (`TARGET_SPACING_MIN_PX`); para iconos sueltos no bajar de 56 px (semáforos actuales) y evitar filas de botones mini. | `visionos_theme.gd:34-42, 60-69` (`enforce_button_ergonomics`) |

**B. Contenido de cada ventana: máximo 1 acción primaria visible + 1 botón de overflow `…`.** Los controles secundarios van a un contenedor “ornamento” de posición fija que se revela con hover/foco (opacidad, no re-layout) o al popover del `…`.

**C. No duplicar cierres ni modos.** Un solo cierre por ventana (CloseOrb). Los badges de modo (`WEB`, `HTML`, `PDF`, `MAPA 3D`) se eliminan: el contenido ya comunica el modo.

**D. Nada de nuevos botones permanentes para gestos que ya existen:** mover (GrabBar), escalar/rotar (dos manos), scroll (swipe/rueda sobre contenido), opciones de ítem (pinch-and-hold), texto (dictado). Mantener un fallback accesible en el menú `…` o por voz para quienes no puedan hacer el gesto (Apple HIG Eyes: “siempre dar múltiples formas de interactuar”).

### 4.2 PDF (visor dentro de `SpatialWebPanel3D`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar (reposo)** | Título del documento (nombre de archivo, 1 línea recortada) · indicador de página `3 / 12` como texto no interactivo · GrabBar · CloseOrb | `spatial_web_panel_3d.gd:194-333` (`_build_fallback_ui`), `:656-675` (`_update_toolbar_ui`), `:813-873` (`open_pdf`, `_render_pdf_page_native`) |
| **Pasar a contextual** | `‹` anterior y `›` siguiente: revelar en un ornamento inferior de posición fija al hover/foco de la ventana (o dejar solo `‹ ›` + label en el ornamento y ocultar el resto). Mantener siempre alcanzables al mirar/hover, no mover el contenido. | Crear fila PDF propia fuera del `vbox` del toolbar web (hoy `_pdf_controls_row` en `:270-290`) y togglearla en `_update_toolbar_ui` (`:663-664`) según `_panel_hovered`/foco. |
| **Pasar al menú `…`** | “Buscar en el documento” (cuando exista), “Ir a página”, “Abrir en app externa / Compartir”, “Ajustar a ancho/página” (si se implementa). | `_update_toolbar_ui` + botón `…` único en `_build_fallback_ui`. |
| **Eliminar en modo PDF** | `←`, `→`, `↻`, `Ini`, `↑`, `↓`; campo URL; `Ir`; `Fijar`/`☆`; `×` de barra; badge `WEB/PDF`; `_header_title_lbl` muerto; semáforos (por §4.1). | `spatial_web_panel_3d.gd:222-268` (`_build_fallback_ui`): separar toolbar web y toolbar PDF en contenedores distintos y, en modo PDF, ocultar el contenedor web completo en `_update_toolbar_ui` (`:656-675`), no solo las filas PDF/VIDEO. Quitar `WindowControls` vía `spatial_panel_3d.gd:_mount_window_controls`. |

**Resultado PDF en reposo:** título + `3 / 12` + GrabBar + CloseOrb (2 controles). En hover/foco: + `‹` `›` (2) y `…` (1). Pasa de ~16–17 controles a 2 en reposo.

### 4.3 Web (navegador)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título de página (recortado) · URL como texto/píldora de solo lectura (tocar = editar) · GrabBar · CloseOrb | `spatial_web_panel_3d.gd:194-333` (`_build_fallback_ui`), `:656-675` (`_update_toolbar_ui`) |
| **Pasar a contextual (ornamento inferior en hover/foco)** | `←` y `→` (líderes; **ocultar/deshabilitar** según `can_go_back()`/`can_go_forward()`, que hoy existen sin usarse) · `↻` · `Ini` · `…` | `:222-234, 258-268`; `can_go_back`/`can_go_forward` en `:913-918` |
| **Pasar al menú `…`** | `Fijar`/`☆` (marcador), recargar, inicio, “Abrir en navegador externo” si aplica. | `:262-264` (`_pin_btn`) mover al overflow; `set_pinned` (`:1079-1091`) se mantiene. |
| **Eliminar** | `↑` y `↓` como botones permanentes (scroll por swipe/rueda sobre la página; dejar en `…` como accesibilidad si el WebView nativo no responde bien al swipe — comentario en código `:948-950` dice que pinch-drag es poco confiable en Meta/PICO, así que **conservar** `scroll_web_up/down` en el menú `…`, no borrar la función) · badge `WEB`/`HTML` · `_header_title_lbl` · `×` de barra · semáforos. | `:227-228, 236-247, 266-268, 948-962` |

**Resultado Web en reposo:** título + píldora URL + GrabBar + CloseOrb. Toolbar contextual: `← → ↻ Ini …`.

### 4.4 Mapa (`SpatialMapLibreWindow`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Campo “Buscar lugar…” (con `Ir` reemplazado por Enter/ícono embebido) · HUD de coordenadas (info) · GrabBar · CloseOrb | `spatial_maplibre_window.gd:55-156` (`_customize_map_toolbar`), HTML en `:248-372` |
| **Pasar a contextual (ornamento / hover)** | `＋` y `－` zoom (solo si no se confía en el gesto del WebView; alternativa: pinch-zoom nativo del mapa) · `3D` (pitch) · `↻` rotar · selector de estilo (`3D Vector`/`Satélite`/`Oscuro`/`Topo`) · `Relieve` · `…` | `_customize_map_toolbar`: `:99-147` |
| **Pasar al menú `…`** | Siguiente ciudad (`🌍`), estilos, relieve, “copiar coordenadas”. | `:90-97, 99-105, 139-147` |
| **Eliminar** | Badge `MAPA 3D` · `✕` de cierre (duplicado) · `NavigationControl` de MapLibre dentro del HTML (duplica zoom/rotación; quitar `map.addControl(new maplibregl.NavigationControl...)`) · `Ir` como botón separado · semáforos. | `:64-68, 149-155, 79-88`; `:328` (`build_maplibre_html`) |

**Resultado Mapa en reposo:** campo de búsqueda + HUD discrecional + GrabBar + CloseOrb (1 control de contenido + 2 de sistema). El resto en `…` o en un ornamento de 5–6 ítems revelado al hover/foco.

### 4.5 Archivos (`SpatialFilesWindow`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título `Archivos` · breadcrumbs (info) · campo “Buscar en…” · conteo (info) · GrabBar · CloseOrb | `spatial_files_window.gd:256-339` (`_build_ui`) |
| **Pasar a contextual** | `↑ Subir`: icono sin texto en el borde leading del header (patrón GNOME header bar), no botón de texto permanente. `↻`: mover al menú `…` o reemplazar por refresco al enfocar la ventana. | `:276-299` (`_up_button`, `_refresh_button`) — `_refresh_header :464-475` para estado disabled. |
| **Menú `…` / pinch-and-hold** | En cada fila: “Abrir”, “Abrir en Quick Look”, “Copiar ruta” (los ítems de fila hoy no existen salvo tap = abrir). En carpeta: “Actualizar”, “Nueva carpeta” (si aplica). | `_make_row_button :515-545`, `_on_row_pressed :548-556` |
| **Eliminar** | Botón `↻` permanente del header; texto del botón `↑ Subir` (queda icono `↑`). | `:292-299, 276-283` |

**Resultado Archivos en reposo:** título + breadcrumbs + búsqueda + `↑` icono + `…` + GrabBar + CloseOrb.

### 4.6 Terminal (`SpatialTerminalWindow`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título `Terminal` · output scroll · campo `CommandInput` · GrabBar · CloseOrb | `spatial_terminal_window.gd:255-349` (`_build_ui`) |
| **Pasar a contextual** | `Run`: aparece en el ornamento inferior solo mientras el campo tiene texto (Enter ya envía por `text_submitted` `:329`). `Dictar`: ícono de micrófono embebido en el campo (el dictado ya puede llegar por voz/agente). Chips rápidos (`git status`, `git diff --stat`, `ls`, `clear`): mostrar como fila de sugerencias solo cuando el campo está vacío y enfocado, o dentro del menú `…`. | `:275-285` (chips), `:332-340` (`_dictate_button`), `:342-349` (`_run_button`), `:329` |
| **Menú `…`** | Limpiar salida (`clear_output :386-389`), “Dictar”, “Detener dictado”. | `:255-349` |
| **Eliminar** | 4 chips permanentes en el header; `Run` y `Dictar` permanentes. | `:275-285, 332-349` |

**Resultado Terminal en reposo:** título + output + input + `…` + GrabBar + CloseOrb. `Run` contextual y `Dictar` como icono en el campo.

### 4.7 Diff (`SpatialDiffWindow`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título + `_title_label` · badge de conteo (info) · vista diff · GrabBar · CloseOrb | `spatial_diff_window.gd:257-324` (`_build_ui`) |
| **Pasar a contextual** | `↻ Actualizar`: al menú `…` del header y/o auto-refresh al enfocar la ventana; opcionalmente conservar en ornamento inferior al hover. | `:291-298` (`_refresh_button`), `refresh :348-357` |
| **Eliminar** | Botón `↻ Actualizar` permanente del header. | `:291-298` |

**Resultado Diff en reposo:** título + badge + contenido + `…` + GrabBar + CloseOrb.

### 4.8 Agent Studio (`SpatialAgentStudioWindow`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título del hilo · pill de estado `Drive` (info) · pills de conexión OpenCode/MCP (info) · stream de chat · `PromptInput` · un único botón primario que alterna `Enviar`↔`Detener` según estado de streaming · GrabBar · CloseOrb | `agent_studio_window.gd:406-670` (`_build_ui`, `_build_sidebar`, `_build_center`, `_build_surface_column`) |
| **Pasar a contextual** | Sidebar “Hilos” y columna “Abrir superficie”: paneles/popovers que se abren desde **un** botón leading (unificar `SidebarToggleButton` y `SurfaceBarToggleButton` en un control; la otra acción pasa al menú del popover). Modelo (`OptionButton`): mover a popover “Ajustes del hilo” / ícono en el composer. `+ Nuevo` queda como acción primaria dentro de la sidebar (no en la barra principal). | `:423-475`, `:497-526`, `:557-579` |
| **Menú `…`** | Cambiar modelo, abrir superficie, nueva sesión, detener, ver conexiones. | `:478-670` |
| **Eliminar** | `StopButton` y `SendButton` simultáneos (fusionar en uno); fila de modelo siempre visible; segundo botón toggle de columnas; `DictateButton` grande como botón aparte (pasa a icono de micrófono dentro de `PromptInput`, conservando `dictation_requested`). | `:586-626` (`_dictate_button`, `_send_button`, `_stop_button`), `:557-579` (`_model_selector`) |

**Resultado Agent Studio en reposo:** barra mínima: `[☰] Título … [Drive] [⋯]` + chat + composer con input y un botón primario contextual + GrabBar/CloseOrb. Sidebar y superficies bajo demanda.

### 4.9 Nota (`SpatialNote`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Tarjeta + texto + GrabBar + CloseOrb. No agregar controles. | `spatial_notes.gd:178-189` (`_setup_grab_bar`), `:556-616` (`_setup_card`, `_setup_label`) |
| **Opcional contextual** | CloseOrb puede quedar tenue y realzarse al hover (ya tiene hover rojo). Editar/eliminar/color por pinch-and-hold (menú contextual) o voz. | `spatial_surface_chrome.gd` (`update_interaction`, `apply_visuals`) |

### 4.10 Spotlight (`SpatialSpotlightWindow3D`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Campo de búsqueda (con ícono) · botón `x` limpiar ya contextual (solo con texto) · GrabBar · CloseOrb | `spotlight_window_3d.gd:649-876` (`_build_ui`), `:740-752` |
| **Pasar a contextual** | `Dictar`: mover al interior del campo como ícono de micrófono o al ornamento inferior en hover. Filtros: reemplazar los 6 chips por un único selector de alcance (“Todo ▾”) que abre un popover/menú solo al tocarlo; o revelar los chips solo cuando hay texto en la búsqueda. | `:754-765` (`_dict_btn`), `:806-832` (filtros), `FILTER_CHIPS :43-50` |
| **Eliminar** | 6 chips de filtro siempre visibles en reposo; textos de ayuda del footer en reposo (mostrar solo al enfocar el campo o bajo un “?”). | `:806-832, :852-876` |

**Resultado Spotlight en reposo:** campo + micrófono embebido + `…`/alcance + GrabBar + CloseOrb.

### 4.11 Quick Look genérico (`SpatialQuickLook`)

| Categoría | Elementos | Archivo y función |
|---|---|---|
| **Conservar** | Título recortado + subtítulo (si aporta) + chrome compartido (ya sin semáforos tras §4.1) | `spatial_quick_look.gd:1130-1165` (`_concise_header_text`, `_build_shell`), `:1036-1049` (`_spawn_panel`) |
| **Pasar a contextual / simplificar** | Audio: fusionar `Reproducir` y `Detener` en **un** botón toggle `▶/⏸` (y `■` solo en `…`). URL genérica: `Abrir en navegador` al menú `…`. Búsqueda Wikimedia: resultados como filas tocables (no botones 260×44 con texto de URL). | `:303-330, 410-437` (audio), `:259-275` (URL), `:1350-1375` (grid) |
| **Eliminar** | Botón `Abrir` por fila en carpetas (toda la fila es la acción) · botones separados play/stop · semáforos (por §4.1). | `:1297-1325` (`_build_folder_list`), `:317-328, 424-435` |

---

## 5. Riesgos y qué se pierde al sacar botones

| Riesgo / pérdida | Por qué ocurre (fuente) | Mitigación obligatoria |
|---|---|---|
| **Acciones ocultas que nadie descubre** | Apple HIG Context menus: el menú contextual está oculto por defecto y la gente puede no saber que existe; los ítems del menú deben estar también en la UI principal. Windows CommandBar: “ocultar todas las acciones puede confundir” (`Hidden`). | Dejar siempre un `…` visible por ventana; tooltips al hover; pinch-and-hold documentado en un primer uso; incluir acciones en Spotlight/voz/agente; no esconder la única forma de cerrar/cerrar sesión. |
| **Gesto que cambia el layout bajo el dedo** | Meta: no usar divulgación progresiva en hover; los botones que se mueven causan toques accidentales; densidad + temblor = efecto Midas Touch. | Los controles contextuales aparecen en un ornamento de **posición fija** (debajo de la ventana, como visionOS) y solo cambian opacidad/etiqueta; nunca empujan contenido ni reordenan una fila. |
| **No hay eye tracking para “mirar y revelar”** | El hover de visionOS depende de la mirada (Apple HIG Eyes); el sistema dibuja el resaltado y oculta la mirada a la app. En este proyecto el input es mano/rayo. | Gatillar el contexto con hover de rayo, proximidad de mano (< umbral) o foco de ventana; aceptar que el patrón no es idéntico al de visionOS y validarlo en PICO. |
| **Cerrar solo por rayo excluye el toque directo** | `hit_close_orb` es ray-only por diseño (`spatial_surface_chrome.gd:243-257`); al quitar semáforos y `×`, un usuario de toque directo queda sin cierre visible. | Agregar “Cerrar” al menú pinch-and-hold y/o permitir toque directo al CloseOrb con un target ampliado (≥ 55 mm actual, mantener) o un gesto dedicado; nunca dejar el cierre únicamente por voz. |
| **Botones icon-only demasiado chicos / fatiga** | Apple Buttons: hit region 60×60 pt en visionOS, centros ≥ 60 pt, evitar botones mini/small en filas; Meta: hit target 48 dp (~22 mm), ángulo 2.5–3°, separación 12 mm, elementos frecuentes abajo, brazos elevados fatigan. El proyecto mapea 1 px≈1 mm y hoy tiene botones de 30–44 px (p. ej. `Abrir` 90×30, `Reproducir` 120×36, chips 44, botones de nav 56×48). | Pasar TODO control conservado por `VisionOSTheme.enforce_button_ergonomics` (piso 66 px del propio proyecto) o al menos ≥ 48–56 px; iconos con tooltip y etiqueta al hover; agrupar acciones en ornamento inferior (zona de menor fatiga), no en el header. |
| **Scroll sin botones ↑/↓ en Web** | El código documenta que pinch-drag de scroll es poco confiable en Meta/PICO (`spatial_web_panel_3d.gd:948-950`); Meta recomienda swipe sobre contenido y microgesto para ray. | Conservar `scroll_web_up/down` accesibles desde el menú `…` o como fallback, y además implementar swipe/scroll directo sobre el área web; no eliminar la función. |
| **Voz poco confiable / privacidad** | Dictado y voz tienen latencia y errores; el micrófono puede estar silenciado; el sistema de dictado actual es un botón explícito. | Mantener el dictado como icono visible en los campos de texto (no solo por atajo), mostrar estado (banner de dictado ya existe en Spotlight/Terminal) y conservar escritura manual siempre. |
| **Pérdida de feedback sin botones** | Al reducir controles y usar gestos, baja la señal visual; Meta: sin hápticas el audio + pressed + hover son obligatorios, no opcionales. | Mantener realce hover/drag del GrabBar y CloseOrb, sonido de agarre/cierre (`SpatialAudioScript` ya usado), microanimación de elevación, y sonido en cada acción de menú/voz. |
| **Dos juegos de controles en Mapa** | Botones propios + `NavigationControl` de MapLibre + semáforos: el usuario no sabe cuál usar y se tapan entre sí. | Quitar el `NavigationControl` del HTML y dejar una sola fuente (ornamento propio); verificar que el mapa siga respondiendo a gestos táctiles/pinch. |
| **“Minimizar” desaparece** | Hoy no hace nada visible; si algún día se necesita ocultar una ventana, no hay acción. | Si se quiere “ocultar” una ventana, ponerlo en el menú contextual (`Ocultar`/`Mostrar escritorio` ya existe como quick action en Spotlight) y/o por voz. |
| **Regresiones en tests/contratos** | Varios scripts (tests de arnés XR, `controller_pointer.gd`, `mcp_spatial_apps_registry.gd`) referencian nodos `GrabBarCollider`, `CloseOrbCollider`, `WindowControls` o `set_bottom_bar_visible`. | No tocar nombres de `GrabBar`/`CloseOrb`; si se deja de montar `WindowControls`, actualizar/revisar referencias y tests que lo busquen. |

---

## 6. Fuentes (URLs reales)

**Apple — Human Interface Guidelines (visionOS / macOS / iPadOS)**
1. Windows — https://developer.apple.com/design/human-interface-guidelines/windows (versión `.md`: https://developer.apple.com/design/human-interface-guidelines/windows.md)
2. Toolbars — https://developer.apple.com/design/human-interface-guidelines/toolbars
3. Ornaments — https://developer.apple.com/design/human-interface-guidelines/ornaments
4. Eyes — https://developer.apple.com/design/human-interface-guidelines/eyes
5. Buttons — https://developer.apple.com/design/human-interface-guidelines/buttons
6. Spatial layout — https://developer.apple.com/design/human-interface-guidelines/spatial-layout
7. Context menus — https://developer.apple.com/design/human-interface-guidelines/context-menus
8. Designing for visionOS — https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos

**Apple Support — Apple Vision Pro User Guide**
9. Move, resize, and close app windows — https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos
10. View, modify, and organize files and folders in Files — https://support.apple.com/guide/apple-vision-pro/view-modify-and-organize-files-and-folders-tanad7873ff3/visionos

**GNOME**
11. Header Bars — https://developer.gnome.org/hig/patterns/containers/header-bars.html
12. Popovers — https://developer.gnome.org/hig/patterns/containers/popovers.html
13. Windows — https://developer.gnome.org/hig/patterns/containers/windows.html

**Gestores de ventanas de mosaico**
14. i3 User’s Guide — https://i3wm.org/docs/userguide.html
15. Sway — https://swaywm.org/ (man page `sway(5)`: https://swaywm.org/sway.5.html — no descargada completa; dato de `default_border` marcado parcialmente no verificado)
16. Hyprland wiki — https://wiki.hypr.land/ (no accesible en esta sesión; sin afirmaciones propias más allá de la referencia)

**Microsoft — Windows 11**
17. Command bar — https://learn.microsoft.com/en-us/windows/apps/design/controls/command-bar
18. Windows app title bar — https://learn.microsoft.com/en-us/windows/apps/design/basics/titlebar-design
19. Mica material — https://learn.microsoft.com/en-us/windows/apps/design/style/mica

**Android XR**
20. Spatial UI — https://developer.android.com/design/ui/xr/guides/spatial-ui
21. Visual design (targets, hover, spacing) — https://developer.android.com/design/ui/xr/guides/visual-design

**Meta Horizon OS**
22. Hands UI best practices — https://developers.meta.com/vr/design/hands-ui-best-practices/
23. Windows (display bar, control bar, edge/resize handles) — https://developers.meta.com/vr/design/windows/

**Proyectos open-source de referencia**
24. Meta Spatial SDK Samples — https://github.com/meta-quest/Meta-Spatial-SDK-Samples (MIT; incluye `UISetSample`, `HybridSample`, showcases)
25. Android XR Samples — https://github.com/android/xr-samples (Apache-2.0; `immersive-experiences/hello-android-xr`)

**Código del proyecto inventariado (solo lectura)**
- `godot-spatial-workspace/scripts/ui/spatial_surface_chrome.gd`
- `godot-spatial-workspace/scripts/ui/window_controls.gd`
- `godot-spatial-workspace/scripts/ui/spatial_window_3d.gd`
- `godot-spatial-workspace/scripts/ui/spatial_panel_3d.gd`
- `godot-spatial-workspace/scripts/ui/spatial_quick_look.gd`
- `godot-spatial-workspace/scripts/ui/spatial_web_panel_3d.gd`
- `godot-spatial-workspace/scripts/ui/spatial_maplibre_window.gd`
- `godot-spatial-workspace/scripts/ui/visionos_theme.gd`
- `godot-spatial-workspace/scripts/ui/spatial_files_window.gd`
- `godot-spatial-workspace/scripts/ui/spatial_terminal_window.gd`
- `godot-spatial-workspace/scripts/ui/spatial_diff_window.gd`
- `godot-spatial-workspace/scripts/ui/agent_studio_window.gd`
- `godot-spatial-workspace/scripts/ui/spotlight_window_3d.gd`
- `godot-spatial-workspace/scripts/workspace/spatial_notes.gd`
