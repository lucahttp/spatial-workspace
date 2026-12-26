# Checklist UI/UX PICO para Spatial Workspace (PICO 4 Ultra)

**Fecha:** 22 dic 2026  
**Uso:** checklist accionable derivada de la documentación oficial PICO Design (`developer.picoxr.com/document/spatial-design/`, corpus 6.3, consultado 22 dic 2026) y de la síntesis [00-sintesis-aplicabilidad-uiux.md](00-sintesis-aplicabilidad-uiux.md).  
**Nota:** PICO OS 6 no corre en PICO 4 Ultra al día de hoy; estos valores se usan como **especificación de diseño transferible** y deben validarse en visor.

## A. Layout, FOV y ventanas

- [ ] Contenido primario dentro de **±33.5° H / ±20° V**; techo absoluto **±42° H / ±22.5° V**.
- [ ] Contenido secundario en periferia; sin información persistente contradiciendo su profundidad.
- [ ] Ventana Planar por defecto **1280×720×640 dp**; mínimo **320×180 dp**; máximo **2700×1800 dp**; profundidad fija 640 dp.
- [ ] Ventana Planar inicial a **1.75 m** (o distancia validada en visor) con **escalado dinámico** al mover/alejar.
- [ ] Contenido 3D dentro de Planar: extensión ≤640 dp, misma profundidad que el plano, escala proporcional, margen.
- [ ] Volumétrica: default **960³ dp**, mín. 320³, máx. 2700³; frente al usuario; margen de seguridad; sin interactivos detrás de otros interactivos; panel base opcional.
- [ ] Layout horizontal; esquinas redondeadas; evitar bloques saturados sobre fondo oscuro.
- [ ] Posturas sentado/de pie/semirreclinado contempladas.

## B. Tipografía y legibilidad

- [ ] Tamaño mínimo **12 sp**; texto <12 sp solo auxiliar/no interactivo y validado.
- [ ] Escala oficial: Display 40/32/28; Headline 24/20/16; Title 20/16/14; Label 14/12; Body 16/14/12 sp.
- [ ] Interlineado **125 %** para 1–2 líneas; **150–175 %** para 3+ líneas.
- [ ] Ancho de línea controlado (~≤50 caracteres CJK); responsive al resize.
- [ ] Sans-serif con contadores abiertos; PICO Sans como referencia; evitar texto 3D decorativo.
- [ ] Contraste verificado en passthrough claro/oscuro y fondos variables (overlay/blur si hace falta).
- [ ] Sin excepciones de 8–11 px en texto relevante.

## C. Chrome y componentes

- [ ] Máximo **1–2 botones destacados** por vista; roles Primary/Auxiliary/Danger/Disabled claros.
- [ ] Un solo sistema de cierre/mover/redimensionar; sin controles duplicados.
- [ ] **Tool Bar** al centro-abajo, elevada **16 dp**; ancho ≤ ventana −64 dp; grupos con divisores; icon-only con Tooltip.
- [ ] **Augment** a ≤32 dp del borde; +16 dp en Z si va delante; ancho ≤ ventana; navegación izq./arriba, acciones principales abajo, auxiliares der.
- [ ] **Title Bar** ancho = ventana; ≤2 iconos leading; acciones secundarias/negativas en menú "More"; fija al hacer scroll.
- [ ] **Menu** ≤320 dp fuera de ventana; alto máx. 480 dp con scroll; submenús ≤3 niveles; deshabilitados visibles.
- [ ] **Snack** a 32 dp del borde inferior y +32 dp en Z; ancho máx. 480 dp; auto-cierre 4 s sin acción; uno a la vez.
- [ ] **Sheet** +32 dp Z con fondo dim; **Dialog Alert** +64 dp Z; alto máx. ventana −64 dp; ventana mínima = alto + 64 dp.
- [ ] **Tooltip** solo en iconos sin texto; ancho máx. 240 dp.
- [ ] **Coach Mark** no bloqueante, uno por vez, máximo 2 acciones.
- [ ] **List** con divisores 1 dp; subtexto ≤3 líneas; scroll con indicador e indicio de contenido cortado.
- [ ] **Side Navigation** 272 dp o 316 dp (316 para ventana 1280 dp); Tab Bar con labels ≤48 caracteres.
- [ ] **Hotspot** de 56×56 dp en controles primarios (excepciones: Switch 40×36 dp).
- [ ] Estados Hover / Pressed / Disabled / Activated consistentes en todos los controles.

## D. Entrada y manos

- [ ] No depender de eye tracking/gaze-pinch en PICO 4 Ultra.
- [ ] Soportar hand tracking (pinza directa, poke, hand ray), controladores (ray/directo/hápticos) y teclado/ratón.
- [ ] Ley de intención tipo `InteractionKind` (DirectPinch, Poke, GazePinch opcional, RayBasedPinch, Pointer, TwoHand) centralizada.
- [ ] Hand ray: pinza índice-pulgar selecciona/arrastra; dos manos rotan/escalan.
- [ ] Poke: solo índice; no para arrastrar en el aire; conflicto poke-click vs poke-rotate resuelto por umbrales (desplazamiento/tiempo).
- [ ] Targets estables: sin movimiento rápido; sin reordenar layout en hover; sin targets demasiado cerca/lejos.
- [ ] No replicar gestos de sistema: **mirar la palma + pinza = Home**; probar conflicto con `HandPalmMenu3D`/`HandGaugeMenu3D`.
- [ ] La app se pausa o queda estática mientras se ejecuta un gesto de sistema.
- [ ] Botón APP/menú abre menú de app; controlador virtual coincide con el real; gestos recomendados presentados.
- [ ] Umbrales definidos para Tap/Click, LongPress, Drag, Scale, Rotate.

## E. Movimiento y confort

- [ ] Feedback/recordatorio pequeño: **<300 ms**, easing rápido.
- [ ] Transiciones grandes/marco: **300–800 ms**, easing suave.
- [ ] Animaciones en Z mínimas y sutiles.
- [ ] Periferia: animaciones sutiles; sin movimiento rápido de objetos grandes.
- [ ] No mover la cámara sin necesidad; no rotar el mundo virtual (si hace falta, cambio instantáneo con fade).
- [ ] Cambios grandes con fade/transparencia/blur/reducción de contraste, no desplazamientos lineales largos.
- [ ] Transición Shared↔Full (cuando aplique) con expectativa clara y salida prominente.
- [ ] Modo "reducir movimiento" disponible y probado.
- [ ] Prueba SSQ (mareo) y confort antes/después.

## F. Audio

- [ ] Volumen por defecto **50 %**; control in-app y por botones del visor; sin cambios al conectar Bluetooth.
- [ ] Hover sin sonido salvo énfasis.
- [ ] Sonidos de operaciones generales 0.5–1.5 s; notificaciones/tonos 2–3.5 s; sin cortes.
- [ ] Audio espacial sincronizado con la fuente visual (orbe, snap, errores, drop zones).
- [ ] Sin saturación sonora en escenas inmersivas; referencia 48 kHz/24 bit.

## G. MR, seguridad y tienda (PXRC)

- [ ] Passthrough siempre visible; sin oclusión panorámica súbita; sin desplazamientos grandes sin aviso.
- [ ] Escena translúcida si el usuario se mueve **>1 m** (y se restaura al detenerse) o justificación documentada.
- [ ] Sin bloques de color altamente saturados en entornos oscuros.
- [ ] Verificar modo de seguridad real de la build OpenXR (VR safety vs MR safety).
- [ ] App icon layered (2–3 capas) con hover flotante.
- [ ] Carga visible ≤5 s y acceso ≤10 s (PXRC, según `reports/interaction/12-design-guidelines.md`).
- [ ] Sin uso en movimiento en situaciones inseguras.
- [ ] Probar límites de movimiento/obstáculos y recuperación de seguridad.

## H. Rendimiento y validación

- [ ] Objetivo de confort 90 Hz / mínimo PXRC 72 FPS; comparar 72 vs 90 Hz en visor y registrar decisión.
- [ ] Presupuesto de frame: 13.9 ms (72 Hz) / 11.1 ms (90 Hz).
- [ ] Performance Tuner/telemetría en visor: FPS, draw calls, frame time, GPU/CPU, memoria.
- [ ] Referencia SDK Spatial: UI/Shared ≤15 draw calls, ≤30 entidades; Full/Stage ≤30 draw calls, ≤60 entidades.
- [ ] Render on-demand de SubViewports; ocultar viewports no visibles; MSAA 2D off; evitar vidrio/blur en exceso.
- [ ] Medir tiempo a primera acción, activaciones accidentales, legibilidad, fatiga y preferencia.

## Fuentes clave

- PICO Design Guidelines: `spatial-design_pico-design-guidelines.md`
- Unit / Typesetting / Window / Animation / Sound: `spatial-design_foundation_*.md`
- Input & interaction: `spatial-design_input-and-interaction_*.md`
- Componentes: `spatial-design_foundation_component_*.md`
- Seguridad: `spatial-design_security-protection.md`, `dev-picoxr-app-review-overview.md`
- Todo en el paquete `context-without-pretext` **`pico-ux-research@local`** (carpeta `reports/pico-ux-research-2026-12/`).
