# 12 — Guías de diseño oficiales para interacción espacial y MR (Godot 4.7.2 + PICO 4 Ultra)

**Informe de investigación · 14 de diciembre de 2026**
**Alcance:** reglas numéricas y verificables de Apple (visionOS HIG, ARKit/RoomPlan), Meta (Presence Platform / Horizon OS), PICO (PICO OS 6 Design, PXRC, Sense Pack), OpenXR/Khronos y literatura académica/industrial, traducidas a decisiones para una app de realidad mixta en Godot 4.7.2 + OpenXR sobre PICO 4 Ultra.

> **Cuatro hallazgos que condicionan todo el informe**
>
> 1. **PICO 4 Ultra no corre PICO OS 6.** La FAQ oficial de PICO dice que PICO OS 6 solo funciona en PICO Space Pro y el nuevo PICO Emulator, y que los dispositivos PICO anteriores solo corren PICO OS 5. Por tanto, las cifras de *PICO OS 6 Design* (ventanas que escalan solas, hotspot de 56 dp, hover del sistema, etc.) se usan aquí como **heurísticas de diseño transferibles**, no como comportamiento garantizado en PICO 4 Ultra. En Godot hay que implementar layout, escalado, hover y ventanas.
> 2. **PICO 4 Ultra no tiene eye tracking vía OpenXR.** La documentación de eye tracking de PICO (OpenXR) lista como dispositivos compatibles PICO Neo3 Pro Eye, PICO 4 Pro y PICO 4 Enterprise. En PICO 4 Ultra, el targeting lejano debe ser **rayo de mano o de mando + pinch/trigger**, y el cercano **poke/pinch directo**. Las reglas de gaze + pinch de Apple, Meta (en dispositivos con eye tracking) y PICO OS 6 no son requisito de targeting en este hardware.
> 3. **Las apps OpenXR “no unificadas” (caso esperable de Godot) usan VR safety mode por defecto.** La documentación de seguridad de PICO dice que las apps OpenXR con arquitectura no unificada usan **VR safety mode por defecto** y que MR safety es una opción del desarrollador. Hay que verificar en dispositivo y elegir el modo explícitamente; no asumir MR sin boundary.
> 4. **Lo no confirmado se marca `no verificado`.** Las conversiones `pt → grados` de Apple, `56 dp → grados` de PICO, las unidades de RoomPlan y los umbrales de MR Safeguard no están publicados en las fuentes leídas.

---

## 1. Resumen ejecutivo

1. **El tamaño de target se especifica en ángulo, no en centímetros.** Meta fija **≥ 3.0°** para gaze y **2.5°–3°** para toque/ray, con **12 mm** entre interactivos y **1°** entre partes dominantes para gaze; 48 dp ≈ 22 mm. Apple usa **60×60 pt** de hit region, centros a **≥ 60 pt** y **16 pt** de margen; PICO OS 6 usa **56×56 dp** de hotspot. En PICO 4 Ultra (sin eye tracking) usar **3.0° como especificación conservadora** para todo target interactivo y **nunca menos de 2.5°**.
2. **La distancia depende de la modalidad.** Toque directo: **42–46 cm** (Meta). Indirecto mano/rayo: **0.8–3 m**, cómodo **1–2 m**. La franja **0.5–0.8 m** es “tierra de nadie”: llevar el panel a **< 0.46 m** o a **≥ 1 m**, con indicador visual de modo. Lectura sostenida: **≥ 1 m** (Apple; Meta: mínimo 0.5 m, 1 m cómodo). Panel principal: **1.25–1.75 m**.
3. **Campo de visión útil (PICO):** contenido núcleo en **±33.5° horizontal / ±20° vertical**; techo absoluto **±42° / ±22.5°**. Mantener los controles interactivos a **la misma profundidad** siempre que se pueda (Apple), no anclar HUD a la cabeza (Apple/Meta) y no poner profundidad al texto.
4. **Cabeza y ojos:** el ángulo cómodo ojo-en-cabeza es **15°–25°** (NeckErgonomics, SUI 2026); la rotación máxima cómoda de cabeza sentado es **≈ 62° por lado** (rango 43°–76°, Wang et al. 2022); HeadTurner (CHI 2025) cita **122°** de rango aceptable y **≤ 90°** para confort moderado. No exigir **> ±45°** sostenidos. Recentrado automático de paneles: **1–9 °/s** (rango usado por NeckErgonomics).
5. **Fatiga de brazo (gorilla arm):** el modelo de Consumed Endurance (CHI 2014) es asintótico en **15 % de la fuerza máxima**; la celda **centro + codo flexionado** tuvo el menor CE (**15.55 %**), frente a **27.23 %** en el plano central y **23.44 %** con brazo flexionado en promedio. La interacción directa debe ser en **ráfagas cortas, cerca y por debajo de la línea de ojos**; toda acción frecuente necesita alternativa indirecta.
6. **Manos:** poke **solo con índice**, **touch limiting** (la mano no atraviesa el panel) y **7 mm** de recorrido de pulsación; pinch/palm grab para objetos; long press **0.5 s** con cooldown **0.25 s** y release temprano = tap. Sin háptica en manos: **audio + visual obligatorio** en cada poke, pinch, grab y error. No cambiar el layout en hover.
7. **Tiempos de feedback:** hover de color **300 ms on / 400 ms off**; hover de movimiento **150 ms de retardo + 475 ms on / 625 ms off**; press **80 ms**, release **100 ms**, deselect **300 ms** (Meta). UI grande: **300–800 ms** con easing suave (PICO). Hover sin sonido salvo necesidad (PICO; en Apple el botón suena al interactuar). Agente de voz: confirmación visual **< 400 ms**, respuesta percibida inmediata ideal **< 100 ms**, flujo **< 1 s**; **> 1 s** mostrar “trabajando”; **> 10 s** progreso con porcentaje e interrupción.
8. **Escala, texto y material:** UI con **escala dinámica/angular** y límites mín./máx.; objetos 3D y volúmenes que representan cosas reales a **1:1 fijo**. Texto mínimo **12 sp** (PICO OS 6), **14 px** mínimo y **18 px** cómodo (Meta); interlineado **125 %** en 1–2 líneas y **150–175 %** en 3+; líneas **≤ 50 caracteres chinos**. Superficie tipo **glass** translúcida y adaptativa; poco contraste es ilegible y demasiada opacidad aísla del entorno.
9. **Entorno y escaneo:** reutilizar la captura del sistema (PICO Room Capture; Meta Space Setup) y pedir escaneo guiado solo si falta o está desactualizado. Mostrar **overlays en tiempo real + modelo en miniatura + confirmación**. Apple RoomPlan: **≤ 30×30 ft (≈ 9×9 m)** por habitación, **≥ 50 lux**, evitar espejos/cristales y **no repetir escaneos ni superar 5 min** por sesión. El scene mesh sirve para **colisiones rápidas y evitación**, no para geometría de alta precisión; el drift de **unos pocos cm** exige hitboxes tolerantes; los objetos dinámicos no están en el mesh.
10. **Seguridad y tienda PICO:** la PXRC exige **passthrough siempre activo**, sin pantalla VR core, sin acciones intensas, y recomienda escena translúcida si el usuario se desplaza **> 1 m**. El modo espacial de PICO revela el entorno a **0.5 / 1.0 / 1.5 m**. La PXRC exige **72 FPS** para apps interactivas y **90 Hz** es el objetivo de diseño de PICO; carga visible **≤ 5 s** y acceso **≤ 10 s**.

---

## 2. Aplicabilidad al hardware objetivo y límites de las fuentes

### 2.1 Hechos de plataforma que cambian la aplicación de las guías

| Hecho verificado | Fuente y URL | Consecuencia para Godot + PICO 4 Ultra |
|---|---|---|
| PICO OS 6 solo corre en PICO Space Pro y el nuevo PICO Emulator; dispositivos anteriores solo PICO OS 5 | [PICO FAQ OS 6](https://developer.picoxr.com/document/discover/faqs-for-project-swan-and-pico-os-6/) | Las guías *PICO OS 6 Design* no son especificación nativa de PICO 4 Ultra. Implementar en la app: ventanas, escala angular, hotspots, hover, animaciones. |
| Eye tracking OpenXR de PICO: PICO Neo3 Pro Eye, PICO 4 Pro y PICO 4 Enterprise | [PICO Eye Tracking (OpenXR)](https://developer.picoxr.com/document/unity-openxr/eye-tracking/) | **PICO 4 Ultra no ofrece gaze-pinch por OpenXR.** El targeting lejano es hand ray o controller ray + pinch/trigger. |
| PICO 4 Ultra lista 4 cámaras de seguimiento de entorno, 2 cámaras de color de 32 MP y cámara iToF; pantalla hasta 90 Hz; mandos con háptica | [PICO 4 Ultra](https://www.picoxr.com/global/products/pico4-ultra) | No figura eye tracking en la lista oficial de sensores. El feedback háptico solo existe con mandos; con manos es audio + visual. |
| Hand Interaction Profile solo en PICO 4 Ultra series; tracking de manos a 60 Hz opcional y **no se puede desactivar en runtime** una vez activado; bug conocido en OS 5.13.0: el rayo por pinch no interactúa con objetos | [PICO Hand Tracking (OpenXR)](https://developer.picoxr.com/document/unity-openxr/hand-tracking/) | Usar el perfil de hand interaction en OpenXR, pero probar el flujo de pinch/rayo en la versión de OS real; no activar 60 Hz sin medir coste. |
| Apps OpenXR con arquitectura no unificada usan VR safety mode por defecto; el desarrollador puede elegir MR safety | [PICO Security Protection](https://developer.picoxr.com/document/spatial-design/security-protection/) | Verificar el modo de seguridad real de la build; si se usa MR safety, documentar que no hay boundary y cómo se atenúa el entorno. |
| PICO OS 6 propone “Eyes & Hands: look to target, pinch to select”, Controller & Motion, Keyboard/Mouse; y “Window”/“Stage” | [PICO Design](https://developer.picoxr.com/design/) | En PICO 4 Ultra aplican Controller & Motion, manos (hand ray + pinch/poke) y teclado/mouse; no hay gaze. La interacción tipo visionOS debe adaptarse a ray/pinch. |

### 2.2 Límites de unidades y de medición

- **Apple `pt`:** visionOS define el punto como un ángulo, no como píxeles; el sistema no expone el FOV del usuario. No hay equivalencia pública `pt → grados` → **`no verificado`**. No convertir 60 pt a centímetros.
- **PICO `dmm`:** unidad angular (milímetro independiente de la distancia); los paneles planos usan dmm y el sistema convierte dp → dmm. El mapeo exacto `56 dp → grados` no está publicado → **`no verificado`**.
- **PICO 4 Ultra frente a PICO OS 6:** las cifras de ventana (1280×720×640 dp, 1.75 m, radio 32 dp, separación 56 dp) son de PICO OS 6; en PICO 4 Ultra + Godot son valores de referencia de diseño, no propiedades del compositor.
- **RoomPlan:** entrega `dimensions` y `transform` numéricos; las páginas leídas no declaran la unidad → **`no verificado`** (no asumir metros sin comprobarlo).
- **Metodología:** cada fila de §3 proviene de una página, transcripción o PDF leído; si una cifra es una decisión de ingeniería derivada, se marca **“derivada”** o **“decisión del proyecto”** y no se atribuye al fabricante.

---

## 3. Tablas de reglas por fuente

### 3.1 Apple — visionOS HIG

#### 3.1.1 Layout espacial, profundidad, escala y ojos

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Centrar lo importante en el FOV; periferia para lo secundario | Sin cifra; el sistema no expone el FOV | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Anclar el panel principal al eje de mirada inicial y mantener lo crítico en el cono central; no usar la periferia para acciones. |
| No anclar contenido a la cabeza | Condición: evitar HUD estático; anclar en el espacio | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Paneles hijos de `XROrigin3D`/mundo, no de `XRCamera3D`; si algo debe seguir al usuario, usar seguimiento suave y limitado. |
| Profundidad con propósito; no dar profundidad al texto | Condición; el refoco frecuente cansa | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [WWDC23 10073](https://developer.apple.com/videos/play/wwdc2023/10073/) | Mantener texto e iconos de botón en el plano del panel; usar profundidad solo para jerarquía entre grandes bloques. |
| Escala dinámica por defecto en UI; fija para objetos reales | La ventana crece al alejarse y se reduce al acercarse; la fija mantiene tamaño físico | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Implementar `escala = 2·d·tan(θ/2) / ancho_base` con histéresis; reservar escala fija para volúmenes 1:1 no interactivos. |
| Todos los interactivos a la misma profundidad si es posible | Condición; un modal se presenta en la Z original y la ventana retrocede | [WWDC23 10073](https://developer.apple.com/videos/play/wwdc2023/10073/) | No mover el panel en Z al abrir un modal; atenuar/retroceder el padre, no acercar el hijo. |
| Formas redondeadas y sin bordes gruesos para facilitar el target | Condición; esquinas afiladas reducen precisión | [WWDC23 10073](https://developer.apple.com/videos/play/wwdc2023/10073/), [HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes) | Botones tipo cápsula/rectángulo redondeado, sin contornos que atraigan la mirada al borde. |
| Espacio alrededor de controles | Centros a **≥ 60 pt**; **≥ 16 pt** de margen; hit region **60×60 pt** en visionOS (44×44 pt general) | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [HIG Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) | Separar colliders de botones al menos 16 pt equivalentes y ampliar el hitbox sin agrandar el arte; comprobar solapes de AABB. |
| Listas y menús: padding para que el hover no se pise | **4 pt** recomendados entre ítems | [WWDC23 10076](https://developer.apple.com/videos/play/wwdc2023/10076/) | Dejar 4 pt lógicos entre filas de una lista, además del margen de 16 pt. |
| No superponer interactivos | Condición dura | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Chequeo automático de colliders y de regiones de hover; nunca dos `Area3D` activas en el mismo punto. |
| Menos ventanas; movimiento físico mínimo | Sin cifra; demasiadas ventanas abruman y obstruyen | [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Máximo 2–3 paneles visibles en el flujo normal; acciones frecuentes sin obligar a caminar. |
| Lectura sostenida lejos | **≥ 1 m** para leer o interactuar durante tiempo; cerca solo para vistazos breves | [HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes) | Paneles de transcripción/agente a **1.2–1.8 m**; no acercar texto a < 1 m salvo vistazo. |
| Hover del sistema y privacidad | El sistema resalta al mirar; la app **no** recibe dónde mira antes del tap; hover fuera de proceso | [HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes) | No diseñar hover dependiente de la mirada en PICO 4 Ultra; el hover debe venir del rayo/puntero o de la proximidad de la mano. |
| Hover personalizado | Dejar al menos una vista primaria inmóvil; usar con moderación; retardo según tipo (sin retardo, corto, largo) | [HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes) | Animar solo icono/fondo, nunca el contenedor; no abusar de efectos custom. |
| Patrones que llenan todo el FOV | Evitarlos; pueden falsear la percepción de profundidad | [HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes) | No usar texturas repetitivas de fondo a pantalla completa en el panel. |

#### 3.1.2 Ventanas, volúmenes, ornaments y materiales

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Ventana inicial | **1280×720 pt**; se abre a **≈ 2 m**; ancho aparente **≈ 3 m**; definir mín./máx. | [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows) | `SubViewport` 1280×720; si se busca el look visionOS, abrir el panel principal a 1.75–2.0 m y ancho angular ≈ 3 m a 2 m (≈ 74°); en PICO priorizar 1.25–1.75 m. |
| Fondo de vidrio | Material `glass` no modificable; conservar translucidez; opaco aísla y pesa | [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials) | Shader translúcido con blur/roughness; evitar fondos opacos; no usar colores sólidos en la ventana. |
| Jerarquía de materiales | `thin` para énfasis/interactivos; `regular` para secciones; `thick` para contraste; vibrancy en texto/iconos | [HIG Materials](https://developer.apple.com/design/human-interface-guidelines/materials) | Tres niveles de opacidad del panel; no apilar materiales claros sobre claros; texto blanco o de sistema y color en acentos/fondos. |
| Contenido 3D dentro de ventana plana | Minimizar profundidad; el sistema recorta si sobresale demasiado; usar volumen para 3D rico | [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [HIG Layout](https://developer.apple.com/design/human-interface-guidelines/layout) | Modelos 3D embebidos con poco relieve (≤ 5–10 cm, decisión del proyecto) e inset; si el agente debe mostrar un objeto grande, usar volumen. |
| Volumen | Más adecuado para 3D rico; attachment para 2D; escala dinámica en general, fija si representa objeto real; baseplate visible en visionOS 2+ | [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows) | `spatial_volume_3d` para el objeto del agente; añadir un disco/base tenue si el contenido no llena el volumen; escala fija 1:1 si representa un objeto físico. |
| Alineación del volumen | Baseplate paralela al piso para contenido poco interactivo; inclinada hacia la mirada para uso reclinado | [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows) | Ofrecer “nivelar al piso” y “mirar al usuario” como dos modos; no dejar el volumen “flotando” sin referencia. |
| Ornaments | Plano paralelo y ligeramente por delante de la ventana; ancho **≤ ventana**; mantener visibles; en volumen, **un solo ornament adicional**, en borde distinto a toolbar/tab bar | [HIG Ornaments](https://developer.apple.com/design/human-interface-guidelines/ornaments), [HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows) | Barra de acciones hija del panel, desplazada en Z positiva; ancho clamp al del panel; no duplicar toolbar. |
| Ornament en borde inferior | Solaparlo **20 pt** con el borde inferior de la ventana | [WWDC23 10076](https://developer.apple.com/videos/play/wwdc2023/10076/) | Offset vertical negativo equivalente al 20 % de la altura lógica de la barra, si se busca la proporción de visionOS. |
| Botones | 1–2 prominentes por vista; estado `pressed` obligatorio; en visionOS el botón suena al interactuar; tooltip tras un hover breve | [HIG Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) | Un CTA principal por panel; sonido corto en click; tooltip opcional con retardo; no más de dos botones destacados. |

#### 3.1.3 Inmersión, passthrough, manos y háptica

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Lanzar en Shared Space o inmersión `mixed` | Condición; reservar la inmersión para momentos con sentido | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Arrancar en MR con passthrough; ofrecer “expandir entorno” explícito, no arrancar en VR. |
| `mixed`: sin boundary; atenuación automática cerca de objetos | Al acercarse a un objeto físico, el contenido cercano se vuelve semiopaco | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Implementar atenuación por distancia del usuario a paredes/objetos (0.5/1.0/1.5 m como referencia PICO); no confiar en que el sistema lo haga. |
| `progressive`/`full`: frontera del sistema | **≈ 1.5 m** desde la posición inicial de la cabeza; al acercarse, la experiencia se desvanece y aumenta el passthrough; fuera, se reemplaza por el icono de la app | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Si se ofrece una escena VR, definir transición de salida y reanudación al volver al origen; nunca bloquear el passthrough de forma permanente en PICO. |
| No oscurecer demasiado el passthrough en `mixed` | Condición; si el contenido tapa mucho, usar inmersión `full`/`progressive` | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Limitar cobertura angular de paneles; no poner un plano gigante a < 0.4 m de la cara; en PICO la PXRC exige passthrough. |
| Transiciones y salida | Suaves, predecibles y elegidas por el usuario; botón de salida que aclare si vuelve o cierra | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Fade de 300–800 ms (decisión del proyecto basada en PICO); botón “Volver a MR” visible; no salir de la app al salir de la inmersión. |
| Manos virtuales | Igualar posición/gestos; no hacerlas mucho más grandes; si se pierde el tracking, desvanecerlas y mostrar las reales; al volver, reaparecer | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | Escala 1:1; timeout de pérdida definido por el proyecto (p. ej., 150–250 ms, no publicado por Apple) y fade out; no congelar la mano virtual. |
| Zona reservada a overlays del sistema | No anclar contenido a la mano/muñeca; el gesto de palma está reservado al sistema | [HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures) | Menú de palma: puede nacer de la palma, pero queda estático en world space; no anclar botones a la muñeca. |
| Entorno personalizado (si reemplaza passthrough) | Incluir plano de suelo; animación sutil y lejos de bordes del FOV; evitar imagen 360 plana | [HIG Immersive experiences](https://developer.apple.com/design/human-interface-guidelines/immersive-experiences) | En MR puro no aplica; si se añade una escena, incluir malla espacial/plano de piso y no mover la cámara. |
| Háptica | En visionOS la háptica la aportan game controllers; los botones suenan; háptica causal, coherente y complementaria, sin abusar | [HIG Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics), [HIG Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) | Con mandos PICO: vibración corta y causal solo en eventos con mandos; con manos: nunca depender de vibración. |

#### 3.1.4 Gestos y selección

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Indirecto primero para UI | Mirar + gesto indirecto; cómodo a cualquier distancia; poco movimiento | [HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures) | En PICO 4 Ultra, el equivalente práctico es **rayo de mano/mando + pinch/trigger**; el pinch de mano selecciona lo apuntado. |
| Directo para cerca y poco tiempo | Tocar con el dedo; mejor dentro del alcance; cansador con brazos altos; uso poco frecuente | [HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures), [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Poke/pinch directo solo para objetos cercanos y ratos cortos; a ≤ 0.46 m; ofrecer siempre ray/summon. |
| Gestos estándar y alternativas | Soportar tap/pinch, doble, hold, drag, zoom/rotate; no depender de un gesto custom | [HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures) | Pinch = seleccionar; pinch+drag = mover/scroll; dos manos = escalar/rotar; botón visible como fallback. |
| Gestos personalizados | Solo si son necesarios, descubribles, simples, distintos y no la única vía; evitar exigir una mano concreta; considerar que no todos tienen dos manos | [HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures) | No inventar gestos nuevos para acciones estándar; si se usa palma arriba, dar botón alternativo y no chocar con el gesto de sistema PICO. |

### 3.2 Apple — ARKit y RoomPlan (transferible)

| Regla | Valor / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Sensado por *providers* asíncronos | Cada capacidad se adopta por separado y entrega actualizaciones asíncronas | [ARKit in visionOS](https://developer.apple.com/documentation/arkit/arkit-in-visionos) | Un servicio por capacidad (planos, mesh, anchors, manos) con señales; nunca bloquear el frame esperando datos. |
| Reconstrucción de escena viva | `SceneReconstructionProvider` entrega una secuencia asíncrona de actualizaciones de mallas; `MeshAnchor` tiene geometría, origen y clasificación por cara | [SceneReconstructionProvider](https://developer.apple.com/documentation/arkit/scenereconstructionprovider), [MeshAnchor](https://developer.apple.com/documentation/arkit/meshanchor) | Consumir mesh por bloques; si el runtime PICO expone `XR_BD_spatial_mesh` o `XR_EXT_spatial_mesh_tracking` (verificar), procesar fuera del hilo principal. |
| Anclas de plano y de sala | `PlaneAnchor` para superficies horizontales/verticales; `RoomAnchor` para experiencias por habitación | [ARKit in visionOS](https://developer.apple.com/documentation/arkit/arkit-in-visionos) | Colocar paneles/volúmenes con pose de ancla; guardar layout por sala (equivalente PICO Room Capture). |
| Escaneo guiado de RoomPlan | Overlays gráficos en tiempo real sobre estructuras; instrucciones de movimiento; al terminar, modelo en miniatura para aprobar | [RoomPlan](https://developer.apple.com/documentation/roomplan) | Flujo de escaneo: overlay de malla/planos, mini-mapa 3D, mensajes de “mover más despacio / iluminar / acercarse”, confirmación final. |
| Condiciones de escaneo | Mejor una habitación residencial de **≤ 30×30 ft (≈ 9×9 m)**; **≥ 50 lux**; espejos/cristales de altura completa, techos altos y superficies oscuras son difíciles | [WWDC22 10127](https://developer.apple.com/videos/play/wwdc2022/10127/) | Si la habitación supera el rango o hay espejos/vidrio, avisar y ofrecer captura parcial; no prometer malla completa. |
| Duración y repetición | Evitar escaneos repetidos o uno solo de **> 5 min** (fatiga, batería, temperatura) | [WWDC22 10127](https://developer.apple.com/videos/play/wwdc2022/10127/) | Cortar el escaneo a los 5 min, mostrar progreso y permitir terminar con cobertura parcial. |
| Multiroom | Mejor casas de un piso, 1–4 dormitorios; área total **≈ 2000 ft² (186 m²)**; 50 lux; usar ARSession continua o relocalización para compartir coordenadas | [WWDC23 10192](https://developer.apple.com/videos/play/wwdc2023/10192/) | Persistir salas por separado; al cambiar de sala, pedir captura nueva si el usuario está fuera de la escena. |
| Datos paramétricos | `CapturedRoom` separa superficies (paredes, puertas, ventanas, aberturas) y objetos (cuboides); dimensiones, confianza, transform e ID | [CapturedRoom](https://developer.apple.com/documentation/roomplan/capturedroom), [WWDC22 10127](https://developer.apple.com/videos/play/wwdc2022/10127/) | Guardar layout como datos estructurados (no solo malla) con ID, categoría, dimensiones y confianza; usar la confianza para decidir si pedir confirmación. |
| Unidades de RoomPlan | No declaradas en las páginas leídas | [CapturedRoom](https://developer.apple.com/documentation/roomplan/capturedroom) | **`no verificado`**: no convertir a metros sin comprobar en dispositivo; aislar la unidad en una capa de importación. |

### 3.3 Meta — Presence Platform / Horizon OS

> Meta se incluye como fuente de diseño cross-platform; el runtime objetivo es PICO. Las cifras de eye tracking de Meta **no** aplican a PICO 4 Ultra (sin eye tracking), pero sí las de mano/rayo, distancias, timing, escena y seguridad.

#### 3.3.1 Manos, UI espacial y transición directo/indirecto

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Elegir modelo de interacción | Directo: dentro del alcance y pocos botones; indirecto: lejos o muchos ítems; híbrido: paneles que el usuario reposiciona | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | UI del agente: indirecto (mano/mando). Objetos 3D: directo cerca, rayo/“traer a mí” lejos. Híbrido con histéresis. |
| Target mínimo | **48 dp** de hitbox (no del arte), con **4–6 dp** de padding; ≈ **22 mm** físicos a distancia de toque; **2.5°–3°** angulares para toque y rayo | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Collider independiente del visual; a 1 m, 3° = 5.2 cm y 2.5° = 4.4 cm; validar el ángulo real en PICO. |
| Separación mínima | **12 mm** entre interactivos adyacentes; para gaze, **1°** entre partes dominantes | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | A 1 m, 12 mm ≈ 0.7°; usar el mayor de 12 mm y 1° (1.7 cm a 1 m). |
| Densidad y Midas Touch | Evitar muchos interactivos juntos; el temblor y la oclusión de una mano por la otra provocan activaciones accidentales | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Máximo 5–7 targets por panel visible (decisión del proyecto); listas antes que grillas densas. |
| Distancia de toque | **42–46 cm**; elementos frecuentes en la mitad inferior del panel; paneles nivelados con el espacio | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Panel de toque a **0.42–0.46 m** del usuario; acciones frecuentes abajo; si el usuario lo aleja, cambiar a ray. |
| Botón físico virtual | Recorrido de **7 mm**; touch limiting; solo índice | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Animar el botón 7 mm hacia el panel; limitar la pose visual de la mano al plano; ignorar otros dedos. |
| No revelar acciones en hover | Evitar divulgación progresiva que cambia el layout bajo el dedo | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Menús/acciones extra solo tras pinch/commit; hover = color/brillo/escala interna. |
| Scroll | Directo: swipe con índice sobre el contenido. Indirecto: microgesture de pulgar o pinch-drag; no barras de scroll tradicionales; contenido cortado visible en el borde | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [Touch](https://developers.meta.com/vr/design/touch_usage/) | Implementar arrastre con índice y pinch-drag; mostrar un ítem parcialmente cortado como pista de scroll; sin scrollbar obligatoria. |
| Rango indirecto | **0.8–3 m**; no poner UI indirecta a **< 0.8 m**; mantener tamaño angular al mover en Z | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Ray habilitado a partir de 0.8–1.0 m; si el panel se aleja, escalar para conservar ángulo. |
| Franja media | Evitar **0.5–0.8 m**; llevar el panel a **< 0.46 m** o a **≥ 1 m**; mostrar cambio de modo (cursor ↔ reticle) | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [Hands 3D best practices](https://developers.meta.com/vr/design/hands-3d-best-practices/) | Snap con histéresis: < 0.46 m directo; > 1.0 m ray; entre medio, reposicionar. Cambiar el reticle y mostrar hint la primera vez. |
| Gaze y rayo no simultáneos | El rayo es fallback si no hay eye tracking; no combinar ambos como targeting | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | En PICO 4 Ultra no hay gaze; usar un único sistema de rayo (mano o mando) y no mezclar dos reticles. |
| Menú de muñeca | No anclar menús complejos a la muñeca; sí puede nacer de la palma si queda estático en world space | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Menú de palma solo si se congela al aparecer; nunca seguir la muñeca. |
| Feedback obligatorio sin háptica | Hover claro, cambio visual en press, sonido corto y distinto en cada selección; “no es opcional” | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Cada poke/pinch/grab tiene sonido + animación; sonidos distintos para seleccionar, agarrar, soltar y error. |
| Coherencia UI vs objetos 3D | Affordances distintas para objetos agarrables y UI clickeable; agrupar por tipo; no mezclar en el mismo espacio visual | [Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/), [Hands 3D best practices](https://developers.meta.com/vr/design/hands-3d-best-practices/) | El objeto del agente tiene halo de “agarrable”; los botones tienen hover de UI; no poner botones flotando sobre el objeto. |
| Rotación de paneles | Pitch/yaw hacia el usuario; roll constante; rotación libre solo opt-in (gesto/modificador) | [Hands 3D best practices](https://developers.meta.com/vr/design/hands-3d-best-practices/) | Al soltar un panel: mirar al usuario en yaw/pitch y roll = 0; rotación libre solo con modificador explícito. |
| Long press | Retardo **0.5 s**; cooldown **0.25 s**; release temprano = tap; no usarlo como acción primaria | [Hands interaction types](https://developers.meta.com/vr/design/hands-interaction-types/) | Temporizador con cancelación por movimiento; solo para acciones secundarias; botón visible como alternativa. |

#### 3.3.2 Gaze, timing y feedback (aplicable a hover de rayo/UI, no a gaze en PICO 4 Ultra)

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Tamaño y separación para gaze | **3.0°** de target; **1.0°** entre partes dominantes; `2·d·tan(1.5°)` = **5.2 cm a 1 m**; `2·d·tan(0.5°)` = **1.7 cm a 1 m** | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Usar 3° también como target conservador de rayo en PICO 4 Ultra; la precisión de gaze no se traslada a fallbacks. |
| Colocación y agrupación | Centro de la superficie es lo más fiable; una fila o columna, no rejillas 2D densas | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Menús del agente en lista vertical; acciones principales centradas. |
| Hover de color | On **300 ms**; off **400 ms** | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Tween de color asimétrico, salida más lenta. |
| Hover de movimiento | On: retardo **150 ms** + **475 ms**; off: **625 ms** | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Aplicar solo a iconos/interior; nunca al contenedor que reflowea. |
| Press / release / deselect | **80 ms / 100 ms / 300 ms** | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Feedback de press en ≤ 2 frames a 90 Hz; release y deselect según tabla. |
| Hover sutil y contraste | Cambios de opacidad/escala/Z sin alterar el tamaño del contenedor; evitar contornos; fondos grises, no blanco/negro puro | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | No usar outline como hover; evitar escalar todo el panel o mover vecinos. |
| Divulgación y cierre | Revelar opciones solo tras commit (pinch); botón de cierre visible; no depender de “click afuera” | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | Cada panel tiene “cerrar” visible; acciones extra tras selección. |
| Interacción inmediata | No registrar cada movimiento de mirada como interacción | [Eyes best practices](https://developers.meta.com/vr/design/eyes-best-practices/) | No convertir el hover en selección automática; la selección requiere commit explícito (pinch/trigger), salvo dwell como opción de accesibilidad. |

#### 3.3.3 Jerarquía de entrada y gestos

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Tiers de entrada | Tier 1: Controllers, Hands, Eye gaze. Tier 2: gamepad, keyboard, mouse, stylus. Tier 3: **voz** (especializada) | [Input hierarchy](https://developers.meta.com/vr/design/interactions-input-hierarchy/) | La voz del agente es canal alternativo/ manos libres, no el único control de acciones críticas; mantener botones/gestos. |
| Fallbacks de targeting | Controller/Hand Ray > Head ray; con eye tracking y sin mandos: Gaze > Hand Ray > Head ray | [Input hierarchy](https://developers.meta.com/vr/design/interactions-input-hierarchy/) | Si se pierde el tracking de mano, caer a rayo de mando o head ray con indicador; nunca dejar al usuario sin puntero. |
| Fallback de selección | Pinch (manos) o Trigger (mando); si no, botones de volumen como click universal | [Input hierarchy](https://developers.meta.com/vr/design/interactions-input-hierarchy/) | En PICO, mapear pinch/trigger; el fallback por botones de volumen es específico de Meta y no está verificado en PICO 4 Ultra. |
| Transición por proximidad | El rayo se desactiva cuando la mano se acerca y se prioriza interacción directa | [Input hierarchy](https://developers.meta.com/vr/design/interactions-input-hierarchy/) | Implementar la misma lógica en la app (PICO 4 Ultra no garantiza el cambio automático de OS 6). |
| Jerarquía de gestos | Pinch y palm-up pinch (alta fiabilidad, requeridos); microgesture/palm grab (secundarios); poses estáticas/expresivas (custom, fiabilidad variable) | [Input hierarchy](https://developers.meta.com/vr/design/interactions-input-hierarchy/) | Vocabulario mínimo: pinch, pinch-drag, palm grab, poke; no sumar poses estáticas como camino crítico. |

#### 3.3.4 MR, escena, passthrough, boundary y espacio

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Colocación general | Objetos a **≈ 1 m**, ligeramente **por debajo** de la línea de mirada; evitar apariciones súbitas cerca/grandes | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Panel principal 1.25–1.75 m algo por debajo de la horizontal; fade-in de objetos grandes; no aparecer a < 0.5 m. |
| Orientación | Billboarding para texto/UI, con constraints de eje; alinear objetos a superficies; no poner objetos detrás de paredes | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/), [Scene understanding](https://developers.meta.com/vr/design/mr-design-scene/) | Paneles y etiquetas miran al usuario en yaw/pitch; el volumen del agente se apoya en la mesa/piso, nunca atraviesa la pared. |
| Escalado angular | Para info crítica, tamaño angular constante; animar el cambio de escala; límites mín./máx. | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Aplicar a dialogs, labels y wayfinding; no a objetos 3D que deben verse 1:1. |
| HUD y head-lock | Evitar HUD pegado a la cabeza en passthrough; anclar al mundo o seguir con smoothing | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/), [Comfort](https://developers.meta.com/vr/design/comfort/) | La transcripción y controles del agente viven en paneles anclados; nada de subtítulos fijos al FOV. |
| Profundidad y modal | Dim/ocultar el contenido de fondo al mostrar un diálogo; no crear contradicciones de profundidad | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Modal en la misma Z que el padre, con dim del panel de fondo; no superponer texto a dos profundidades. |
| Teleport en MR | **No** usar teleport para mover al usuario u otro contenido en passthrough | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Sin locomoción artificial en MR; mover el contenido o pedir al usuario que camine. |
| Confort y postura | Aproximadamente **mitad sentados, mitad de pie**; asegurar ambas; no forzar movimiento; dar práctica sin tiempo | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Layout y alturas adaptables; botón de “recentrar/traer a mí”; tutorial sin reloj. |
| Entorno mínimamente viable | Definir espacio/superficies mínimas y alternativas si no hay mesa/pared | [Key considerations](https://developers.meta.com/vr/design/mr-design-guideline/) | Si no hay mesa, ofrecer colocación flotante o en piso; nunca bloquear la app por falta de un mueble. |
| Escena: alineación, sombras, oclusión | Alinear a superficie; halo/sombra de contacto; ocluir partes que van detrás del mundo real | [Scene understanding](https://developers.meta.com/vr/design/mr-design-scene/) | Añadir base/sombra de contacto al volumen; usar oclusión por mesh/depth; sin oclusión los virtuales “flotan”. |
| Escena: etiquetas semánticas | `floor`, `ceiling`, `wall`, `desk`, `couch`, etc.; colocación específica por tipo de superficie | [Scene understanding](https://developers.meta.com/vr/design/mr-design-scene/) | Permitir colocar el volumen del agente solo en `TABLE`/`FLOOR`/`DESK` según diseño; el resto, solo visual. |
| Space Setup (sistema) | Flujo del sistema que escanea, extrae piso/techo/paredes/objetos y luego el usuario corrige errores y añade objetos; invocable por la app; hasta **15 salas** | [Using the Scene Model](https://developers.meta.com/vr/documentation/unity/unity-scene-build-mixed-reality/), [Unity Scene Overview](https://developers.meta.com/vr/documentation/unity/unity-scene-overview/) | Reutilizar la captura del sistema; en PICO, el equivalente es Room Capture + datos de `XR_BD_spatial_scene`. No reescanear sin necesidad. |
| Carga y cambio de sala | Diferir la carga del modelo hasta que haga falta; si el usuario está fuera de la escena, ofrecer capturar una nueva | [Scene best practices](https://developers.meta.com/vr/documentation/unity/scene-best-practices/) | Comprobar si la pose de la cabeza está dentro de la sala persistida; si no, ofrecer “capturar esta habitación”. |
| Drift y tolerancia de hitbox | Las superficies pueden derivar **unos pocos cm** entre sesiones; el hitbox de botones sobre mesa/pared debe ser lo bastante alto para seguir siendo clickeable | [Scene best practices](https://developers.meta.com/vr/documentation/unity/scene-best-practices/) | No pegar el collider al plano exacto: añadir margen vertical/horizontal de varios cm; calibrar en PICO 4 Ultra. |
| Scene Mesh: uso y límites | Malla de baja fidelidad para **colisiones rápidas y evitación**; no para alta precisión, efectos visuales, apoyo prolongado ni normales finas; objetos dinámicos quedan “horneados” y no se actualizan | [Scene best practices](https://developers.meta.com/vr/documentation/unity/scene-best-practices/) | Usar para rebotes/colisiones de objetos lanzados y para evitar obstáculos; para UI y objetos apoyados usar planos/volúmenes semánticos, no la malla cruda. |
| Passthrough y boundary | Scene y passthrough **no sustituyen** la seguridad del boundary; con boundary, avisa al acercarse; sin boundary, no hay aviso al salir de la sala; educar sobre despejar el piso y evitar superficies irregulares | [Passthrough health](https://developers.meta.com/vr/design/mr-health-passthrough/) | No confiar solo en la malla como seguridad; mostrar consejos de despeje y de objetos frágiles; mantener avisos de proximidad. |
| Boundaryless | Encender boundary antes de pasar a inmersivo; reducir opacidad al moverse rápido, en reversa o cerca de paredes; no poner contenido grande en el piso que oculte peligros; contenido head-locked a un lado | [Boundaryless best practices](https://developers.meta.com/vr/design/boundaryless-best-practices/) | En MR, atenuar el contenido al acercarse a paredes/objetos; nunca tapar el piso con un panel grande; si se cambia a VR, activar boundary. |
| Pausa por fatiga/estrés visual | Exposición prolongada a passthrough puede causar disconfort, mareo o desorientación; alentar pausas | [Passthrough health](https://developers.meta.com/vr/design/mr-health-passthrough/) | Aviso de pausa cada cierto tiempo en sesiones largas (p. ej., 20–30 min, decisión del proyecto); no obligar a continuar. |
| Passthrough y transiciones | Transiciones suaves; no mezclar realidades incongruentes; toggle accesible; splash con passthrough si la app arranca en MR | [Passthrough](https://developers.meta.com/vr/design/mr-design-passthrough/) | Fade de 300–800 ms; no superponer un entorno virtual desalineado sobre el real; fondo de carga transparente. |

#### 3.3.5 Display, tipografía y confort

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Distancia de fijación | Objetos de fijación prolongada **≥ 0.5 m**; **1 m** cómodo para menús/GUI; demanda acomodativa vs. vergencia | [Display](https://developers.meta.com/vr/design/display/) | No poner texto/lectura a < 0.5 m; paneles de lectura a 1–2 m. |
| Reticle y HUD | El reticle debe dibujarse a la profundidad del objeto apuntado; HUD a profundidad fija produce doble imagen/contradicción | [Display](https://developers.meta.com/vr/design/display/) | Reticle como hijo del hit point o ajustado por frame a la distancia del impacto; no HUD de profundidad fija. |
| Tipografía | Sans-serif con x-height alto; **14 px** mínimo, **18 px** o más cómodo; sin itálicas; pesos pesados más legibles; probar en hardware y en entorno claro/oscuro | [Typography](https://developers.meta.com/vr/design/styles_typography/) | Body ≥ 16–18 px lógicos; sin itálicas en cuerpo; contraste verificado sobre passthrough claro y oscuro. |
| Confort general | Contenido en FOV; no anclar estático a la cámara; periferia con passthrough; ajustar IPD; evitar demasiados objetos a la vez | [Comfort](https://developers.meta.com/vr/design/comfort/) | Fondo de passthrough visible en periferia; no llenar el FOV de paneles; ofrecer ajuste de altura/escala. |
| Locomoción (VR) | En VR, favorecer teleport y giro por saltos, con opciones de confort; evitar aceleraciones y giros repentinos | [Comfort](https://developers.meta.com/vr/design/comfort/) | No aplica a MR pura; si se añade modo VR, ofrecer teleport/snap turn y no movimiento continuo por defecto. |
| Seguridad de manos | FOV pequeño puede inducir más inclinación de cuello o brazos levantados; considerar repetición, duración y velocidad en sesiones multi-día | [Hands safety](https://developers.meta.com/vr/design/hands-safety-best-practices/) | No diseñar gestos que obliguen a levantar codos por encima del hombro ni a mirar constantemente hacia abajo. |

### 3.4 PICO — PICO OS 6 Design, PICO 4 Ultra, Sense Pack y PXRC

#### 3.4.1 PICO OS 6 Design (heurísticas transferibles; no es el OS de PICO 4 Ultra)

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Campo de visión claro | Núcleo: **±33.5° H / ±20° V**; máximo: **±42° H / ±22.5° V**; periferia para secundario; ventana inicial más lejos | [PICO design guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/) | Todo lo esencial dentro de ±33.5°/±20° desde el origen de sesión; nada interactivo fuera de ±42°/±22.5°; validar con panel a 1.25–1.75 m. |
| Unidades y hotspots | Panel: `dmm`; volumétrico y 3D: metros; `dp` se convierte a dmm; hotspot **56×56 dp**; panel plano escala dinámico; volumétrico/3D no cambia | [PICO Unit](https://developer.picoxr.com/document/spatial-design/unit/) | La UI usa escala angular con histéresis; objetos 3D a 1:1; hitbox mínima de 56 dp como referencia de arte (equivalencia angular no publicada: `no verificado`). |
| Ventana plana | Por defecto **1280×720×640 dp**; mín. **320×180×640**; máx. **2700×1800×640**; profundidad fija 640 dp; radio **32 dp**; apertura a **1.75 m** | [PICO Window](https://developer.picoxr.com/document/spatial-design/window/) | `SubViewport` 1280×720; clamp de tamaño; radio visual 32 dp; apertura 1.25–1.75 m; contenido 3D dentro de 640 dp de profundidad. |
| Contenido 3D en ventana plana | Debe quedar a la misma profundidad o cerca; si sobresale demasiado, el sistema lo trunca; escalar proporcionalmente al redimensionar | [PICO Window](https://developer.picoxr.com/document/spatial-design/window/) | Evitar 3D profundo en paneles; si se usa, poca profundidad y escala con el panel. |
| Ventana volumétrica | Default **960³ dp**; mín. **320³**; máx. **2700³**; panel base semi-transparente ayuda a percibir bordes; contenido principal mira al usuario; no poner interactivos detrás de otro interactivo | [PICO Window](https://developer.picoxr.com/document/spatial-design/window/) | Volumen del agente con base tenue; mantener el frente hacia el usuario; evitar solapes de colliders en profundidad. |
| Múltiples ventanas | Separación por defecto **56 dp**; demasiado cerca → conflicto vergencia-acomodación; demasiado lejos → pérdida de contexto | [PICO Window](https://developer.picoxr.com/document/spatial-design/window/) | Offset entre paneles del agente ≥ 56 dp; máximo 2–3 paneles. |
| Tipografía | Mínimo **12 sp**; 12 sp solo si es auxiliar/no interactivo; interlineado **125 %** para 1–2 líneas, **150–175 %** para 3+; línea **≤ 50 caracteres chinos**; Body Large 16/20, Body Medium 14/18 | [PICO Typesetting](https://developer.picoxr.com/document/spatial-design/layout/) | Body del agente 14–16 sp; interlineado 150 % en transcripciones largas; ancho de texto limitado; no usar < 12 sp. |
| Animación | Elementos grandes: **300–800 ms** con easing suave; evitar Z frecuente; cambios en el borde del FOV sutiles; no mover la cámara ni rotar el mundo virtual (o usar fundido rápido) | [PICO Motion](https://developer.picoxr.com/document/spatial-design/motion-effect/) | Apertura de panel/transición 300–800 ms; feedback pequeño con timings de Meta; no animar la cámara; rotaciones del mundo solo con fade. |
| Botones y estados | 4 estados: normal, hover, pressed, disabled; 1–2 botones destacados; acciones peligrosas con confirmación secundaria | [PICO Button](https://developer.picoxr.com/document/spatial-design/button/) | Botón deshabilitado claramente gris; confirmación para borrar/mover objetos del agente; un CTA principal por panel. |
| Arte y rendimiento | Volumétricos a **1:1**; PBR; texturas **≥ 512×512** en close-up (≤ 1 m); VFX expresivos **≤ 30 cm** de diámetro; **≥ 90 Hz**; **≤ 3** luces dinámicas; ajuste de color ~15 % | [PICO Art guidelines](https://developer.picoxr.com/document/spatial-design/art-guidelines/) | Assets 1:1, texturas 512+, partículas del agente acotadas a 30 cm; 90 Hz como objetivo; iluminación simplificada. |
| Hover, foco y sonido | El feedback debe ser claro pero no llamativo; en hover **normalmente sin audio**; el sonido solo si hace falta enfatizar; profundidad con propósito; esquinas redondeadas; layout horizontal | [PICO design guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/) | Silencio en hover; sonido en commit/error; formas redondeadas; evitar sonidos que compitan con el agente de voz. |
| Conductas prohibidas | Oclusión panorámica súbita; desplazamientos masivos sin aviso; bloques muy saturados en entornos oscuros; uso en movimiento inseguro | [PICO design guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/) | Prohibir transiciones que tapen todo el FOV; avisar antes de mover/ocultar mucho contenido; controlar saturación en passthrough oscuro. |
| Eventos generales | Hover: targets de tamaño/posición razonables, no demasiado rápidos; Tap: feedback claro y umbrales que no choquen con long press/drag; Drag: evitar frecuencia y distancias largas; Scale/Rotate: limitar rango y usar centro natural | [PICO General events](https://developer.picoxr.com/document/spatial-design/general-events-design-recommendations/) | Definir umbrales de tap vs long press vs drag y registrar su calibración (sin cifras oficiales publicadas: `no verificado`). |
| Gesto de sistema | Mirar la palma + pinch invoca funciones del sistema; la app debe **pausar o quedar estática** mientras el gesto de sistema está activo; evitar gestos custom parecidos | [PICO System hand poses](https://developer.picoxr.com/document/spatial-design/hand-poses-as-system-commands/) | Pausar animaciones/gestos propios mientras el gesto de sistema esté activo; no usar “mirar palma + pinch” para acciones de la app. |
| Posturas | Diseñar para sentado, de pie y semi-reclinado; el seguimiento de manos y el alcance cambian; no usar en movimiento inseguro | [PICO design guidelines](https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/) | Ofrecer “recentrar/ajustar altura”; probar sentado y de pie; no exigir caminar. |

#### 3.4.2 PICO 4 Ultra, Sense Pack, manos y Room Capture

| Regla | Valor / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Eye tracking | Solo PICO Neo3 Pro Eye, PICO 4 Pro, PICO 4 Enterprise | [PICO Eye Tracking (OpenXR)](https://developer.picoxr.com/document/unity-openxr/eye-tracking/) | **No** diseñar gaze-pinch para PICO 4 Ultra; usar rayo de mano/mando y proximidad. |
| Hand tracking | 60 Hz opcional (mayor coste, no desactivable en runtime); `Controller And Hands` o `Hands Only`; Hand Interaction Profile solo en 4 Ultra series; bug OS 5.13.0 en rayo por pinch | [PICO Hand Tracking (OpenXR)](https://developer.picoxr.com/document/unity-openxr/hand-tracking/) | Probar en la versión de OS objetivo; no activar 60 Hz por defecto; incluir fallback a mando si el tracking falla. |
| Sensado MR | PICO 4 Ultra: 4 cámaras de entorno, 2 de color 32 MP, iToF; hasta 90 Hz; mandos con háptica | [PICO 4 Ultra](https://www.picoxr.com/global/products/pico4-ultra) | 90 Hz objetivo; háptica solo con mando; el sensor iToF/cámaras habilitan profundidad/oclusión, pero la disponibilidad exacta desde Godot debe verificarse. |
| Sense Pack | Video Seethrough, Spatial Anchor, Shared Spatial Anchor, Spatial Mesh, Scene Capture (Room Capture calibra paredes, puertas, ventanas, mesas, sofás; el SDK lee los datos), MR Safeguard (semi-transparente “within a certain range”), Keyboard Passthrough | [Sense Pack overview](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/) | Elegir por capacidad; no prometer Shared Anchors si no se usan; umbral numérico de MR Safeguard: `no verificado`. |
| Room Capture | App del sistema para calibrar la habitación; la app recupera espacios y datos de calibración | [Sense Pack overview](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/) | Reutilizar la captura del sistema; si no existe o está desactualizada, guiar un escaneo; permitir recuperar la última captura. |
| Modos de seguridad | Espacial: revela el entorno a **0.5 m** (empieza), **1 m** (50 %), **1.5 m** (100 %); VR: boundary + aviso, fuera se ve todo; MR: sin boundary, detección de obstáculos y velocidad | [PICO Security Protection](https://developer.picoxr.com/document/spatial-design/security-protection/) | Implementar atenuación por distancia 0.5/1.0/1.5 m como señal de seguridad; no asumir boundary en MR. |
| OpenXR no unificado | VR safety mode es el default; MR safety es opcional para el desarrollador; no hay detección de obstáculos en VR safety | [PICO Security Protection](https://developer.picoxr.com/document/spatial-design/security-protection/) | Verificar en dispositivo qué modo aplica a la build Godot y cómo seleccionar MR safety (`no verificado` el API exacto); documentarlo en el checklist de QA. |
| Límites de velocidad/obstáculos | Espacial y MR detectan velocidad y obstáculos; si el contenido virtual obstruye y el usuario se acerca a un obstáculo, se revela la zona | [PICO Security Protection](https://developer.picoxr.com/document/spatial-design/security-protection/) | No tapar el piso ni el frente con paneles grandes; mantener el passthrough visible y atenuar al acercarse. |

#### 3.4.3 PICO Store (PXRC) y rendimiento

| Regla | Valor / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Rendimiento mínimo | Apps de juegos/interactivas: **72 FPS**; media: 60+ FPS; Early Access: 60+ FPS; 45 min continuos sin caída/overheat en PICO 4 series | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Presupuesto duro: 72 FPS como mínimo de tienda; objetivo de diseño 90 Hz (PICO Art). Medir frame time y temperatura en sesión de 45 min. |
| Arranque | Pantalla de carga/VR visible **≤ 5 s**; acceso a la app **≤ 10 s** | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Carga de escena corta; splash con passthrough y estado de captura/permisos; no bloquear por escaneo inicial. |
| Volumen y sonido | Volumen inicial **50 %**; control con teclas del headset y ajuste in-app | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Volumen inicial moderado; el agente de voz no debe arrancar al 100 %. |
| Play zone / UI | En modo in-site, UI a **≈ 1 m** y no demasiado lejos; indicación clara al salir de la zona; la app sigue funcionando al volver o al definir nueva zona | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Panel principal 1.25–1.75 m; manejar eventos de boundary sin reiniciar; mensaje visible al salir/volver. |
| Menú y controles | Botón APP/menú debe invocar el menú de la app; el mando debe permitir Aim, Choose y Control (mover/rotar/escalar) | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Mapear menú al botón de sistema; ofrecer acciones de seleccionar/mover/rotar/escalar con mando además de manos. |
| Hand tracking | Cambio fluido mando↔manos con mensajes; manos estables sin latencia perceptible; funciona en la play zone mínima; sobrevive a pausa/reanudación | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Toast/icono de modalidad; no perder el estado al volver del menú de sistema; probar en zona mínima. |
| Anclas | Usar Spatial Anchors solo si hace falta recordar posición; crearlas, guardarlas y recuperarlas bien; guiar al usuario a observarlas para confirmar posición | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Anclar solo paneles/objetos que deban persistir; mostrar confirmación visual de ancla y permitir reubicar si se pierde. |
| Mesh Scanning | Usarlo solo si se necesita oclusión/colisión detallada; si se requiere malla completa, guiar a escanear todo el espacio | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | No escanear por defecto si alcanza con Room Capture/planos; si se usa mesh, guiar cobertura y mostrar progreso. |
| Scene Capture | La app debe llamar a Room Capture, volver sin problemas y usar correctamente los datos; guiar a recuperar la última captura | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Flujo “capturar habitación” → volver → cargar datos; conservar la última captura y ofrecer “usar la última”. |
| Pausa/reanudación MR | Al volver de pausa, las funciones MR siguen funcionando | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Re-suscribir tracking de manos, anclas y mesh al recuperar foco; no reiniciar la escena. |
| MR: passthrough y alcance | Passthrough siempre activo; sin pantalla virtual grande/larga que obstruya; escena core MR; interacción principal no intensa (sin correr/moverse rápido) | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Nunca cubrir el 100 % del FOV; sin locomoción rápida; no usar escenas VR a pantalla completa como core. |
| Desplazamiento > 1 m | Recomendado: escena translúcida si el usuario se mueve más de **1 m**; restaurar al detenerse; seguridad para acciones como golpes/patadas solo estacionarias | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Fade a alpha reducido al detectar desplazamiento > 1 m; restaurar al quedar quieto; sin acciones físicas intensas. |
| VR a pantalla completa | Evitar desactivar MR en escenas VR full-screen; si aparecen brevemente (menú, pausa, transición), con medidas de seguridad | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | La app es MR; cualquier “modo inmersivo” es atenuación, no oclusión total; salida visible y aviso. |
| Persistencia y ayuda | Progreso y ajustes se restauran tras Home/menú de acceso/stand-by; datos guardados sobreviven reinicio; funciones complejas con guía | [PXRC](https://developer.picoxr.com/document/distribute/app-review-overview/) | Guardar layout/estado del agente; tutorial breve para gestos y voz; reanudar conversación sin reiniciar. |

### 3.5 OpenXR / Khronos — semántica de datos y principios

Fuentes: [OpenXR 1.1 Specification](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html), [OpenXR Style Guide §2](https://registry.khronos.org/OpenXR/specs/1.1/styleguide.html), [OpenXR-Guide: Goals and Design Philosophy](https://github.com/KhronosGroup/OpenXR-Guide/blob/main/chapters/goals_design_philosophy.md), [Khronos: Spatial Entities Extensions](https://www.khronos.org/blog/openxr-spatial-entities-extensions-released-for-developer-feedback).

| Regla | Valor / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Cuatro poses de mano | `aim`, `grip`, `pinch_ext`, `poke_ext`; el runtime **debe** soportarlas en todo perfil válido de `/user/hand/left` y `/user/hand/right` | [OpenXR §12.39.2](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction) | Usar estos subpaths en el action map (`openxr_action_map.tres`) en lugar de gestos propietarios; verificar el mapeo exacto en Godot 4.7. |
| `aim` | Apuntar fuera del alcance; orientación estabilizada para el rayo; puede no seguir rígidamente la rotación de la mano | [OpenXR §12.39.2](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction) | Ray para UI/objetos lejanos; para rotar un objeto remoto en el sitio, usar `grip`, no `aim`. |
| `grip` | Centroide de la palma al cerrar el puño; orientación para sostener objetos grandes | [OpenXR §12.39.2](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction) | Agarre de objetos grandes/volúmenes; el objeto cuelga de `grip`; palma grab. |
| `pinch_ext` | Punto donde se tocan índice y pulgar; la orientación **debe** rotar junto con la mano | [OpenXR §12.39.2](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction) | Objetos pequeños y selección; el offset del objeto cuelga del pinch; el runtime puede usar otro dedo por accesibilidad. |
| `poke_ext` | Superficie del índice extendido; puede modelarse como esfera de radio = dedo con centro a un radio en +Z, de modo que la pose cae en la superficie | [OpenXR §12.39.2](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction) | Poke de índice con esfera de contacto de radio ~0.8–1.2 cm (decisión del proyecto); el punto de la pose ya está en la superficie. |
| Entidades espaciales = ECS | Entidad + componentes; como máximo un componente de cada tipo por entidad; las *capabilities* definen qué componentes están garantizados y la app habilita los que necesita al crear el contexto | [OpenXR §12.52](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_entity) | Descubrir capabilities al iniciar; no asumir componentes opcionales (p. ej., etiquetas semánticas) si el runtime no los enumera; `no verificado` qué enumera PICO 4 Ultra. |
| Estados de tracking | `TRACKING`, `PAUSED`, `STOPPED`; `PAUSED` puede reanudar; `STOPPED` nunca reanuda; solo leer datos con estado `TRACKING` | [OpenXR §12.52](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_entity) | Degradar UI a “buscando superficie/ancla” cuando el estado no sea `TRACKING`; no congelar un objeto con pose inválida. |
| Anclas | Cada ancla ajusta su pose de forma independiente; para objetos que no se mueven entre sí, reutilizar la **misma** ancla; destruir las anclas que ya no se usan | [OpenXR §12.49.8](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_anchor) | Un ancla raíz por mesa/zona y offsets locales para los objetos del agente; liberar anclas al cerrar el espacio. |
| Mesh tracking | El mesh de triángulos está pensado para **determinar colisiones** del contenido virtual con el entorno; puede ser watertight o no; la capability es `XR_SPATIAL_CAPABILITY_MESH_TRACKING_EXT` | [OpenXR §12.56](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_mesh_tracking) | Malla para colisión/evitación, no para UI ni colocación fina; consultar si el runtime soporta watertight antes de asumirlo. |
| Persistencia | `XR_EXT_spatial_persistence` permite correlacionar entidades entre sesiones mediante un `XrUuid`; es una extensión aparte con contexto y permisos propios | [OpenXR §12.58](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_persistence) | No prometer persistencia si el runtime no enumera la extensión; guardar el UUID y re-descubrir la entidad al iniciar. |
| Etiquetas semánticas de plano | `UNCATEGORIZED`, `FLOOR`, `WALL`, `CEILING`, `TABLE`, `DOOR`, `WINDOW` (label2); `DOOR`/`WINDOW` mapean a `UNCATEGORIZED` en label1 | [OpenXR §12.60](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_spatial_plane_semantic_label2) | Colocar el volumen del agente solo en `TABLE`/`FLOOR` si el diseño lo exige; aceptar `UNCATEGORIZED` como fallback. |
| Diseño de API/UX de Khronos | Negociación app/runtime vía suggested bindings e interaction profiles; evitar detección de hardware y switches frágiles; accesibilidad y remapeo; privacidad (preferir datos de alto nivel); control individual del usuario | [Style Guide §2](https://registry.khronos.org/OpenXR/specs/1.1/styleguide.html), [OpenXR-Guide](https://github.com/KhronosGroup/OpenXR-Guide/blob/main/chapters/goals_design_philosophy.md) | Usar action map y perfiles, no `if vendor == PICO`; exponer remapeo/alternativas; no depender de `XR_BD_*` para el camino feliz si se quiere portabilidad. |
| Latencia y variedad de runtime | La latencia de movimiento de cabeza se disimula con técnicas conocidas; la latencia de abrir un menú con un botón es más difícil de ocultar; los runtimes varían en forma de factor y latencia | [Style Guide §2.2.8](https://registry.khronos.org/OpenXR/specs/1.1/styleguide.html) | Priorizar respuesta local de menús/feedback; no asumir que el compositor o el runtime harán magia; medir en dispositivo. |
| UX numérica de Khronos | Khronos no publica umbrales numéricos de UX (tamaños, distancias, tiempos) en las fuentes leídas | [OpenXR spec](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html) | Tomar las cifras de fabricantes y literatura; usar OpenXR para semántica, portabilidad y ciclo de vida de datos. |

### 3.6 Academia e industria — números medidos

| Regla | Valor numérico / condición | Fuente y URL | Cómo aplicarla en Godot/PICO |
|---|---|---|---|
| Fitts en 3D XR (revisión de 119 publicaciones/122 estudios) | En HMD: mediana **TP = 3.25 bits/s**, **MT = 1.25 s**, **ER = 11.45 %** (la conclusión del paper cita 11.95 % para ER); la mayoría de los estudios usan ID entre **2 y 4.5 bits** | [CHI 2025](https://dl.acm.org/doi/10.1145/3706598.3713623) · [PDF](https://mrezaamini.github.io/papers/chi25-fitts.pdf) | Presupuestar ~1–1.5 s por selección y tolerar ~1 error cada 9–10; si el ID de una acción supera ~4.5, agrandar target o acercar; medir TP/ER propios en vez de extrapolar. |
| Fórmula de Fitts | `ID = log2(D/W + 1)` (Shannon); `TP = ID/MT` (bits/s) | [CHI 2025](https://dl.acm.org/doi/10.1145/3706598.3713623) | Calcular ID de cada acción del agente; objetivo de diseño: reducir D o aumentar W hasta que el tiempo esperado quede dentro del presupuesto. |
| Directo vs. indirecto en 3D | A 90/120/150 cm: directo **2.36 bps** (SD 0.12) vs. cursor indirecto **1.96 bps** (SD 0.14); el throughput baja significativamente a **150 cm** | [JETS 2022](https://doi.org/10.5614/j.eng.technol.sci.2022.54.1.6) | Preferir directo solo en el rango de toque 0.42–0.46 m; si se permite apuntado directo a ~0.9 m, usarlo en ráfagas y con alternativa indirecta; a 1.5 m el rayo pierde rendimiento y necesita targets más grandes o asistencia (snap/magnetismo). |
| Consumed Endurance (gorilla arm) | Modelo asintótico en **15 % de fuerza máxima**; CE más bajo en **centro + codo flexionado (15.55 %)**; plano central **27.23 %**; brazo flexionado **23.44 %**; extender el brazo y elevar el plano aumentan el CE | [CHI 2014](https://doi.org/10.1145/2556288.2557130) · [PDF](https://hci.cs.umanitoba.ca/assets/publication_files/Consumed_Endurance_-_CHI_2014.pdf) | Controles frecuentes bajos y con codo flexionado; evitar plano de interacción por encima del hombro; botón físico o pinza con click para seleccionar; pausas/descansos. |
| Rotación cómoda de cabeza (sentado) | Estudio piloto n=10: **62.5° ± 9.6** a la izquierda y **61.6° ± 10.8** a la derecha; rango **43°–76°** | [Wang et al. 2022](https://arxiv.org/html/2203.02750v1) | No colocar acciones que exijan **> ±45°** sostenidos; si el usuario debe girar más, recentrar el panel o traerlo al frente. |
| Rango de giro sentado (citado por HeadTurner) | **122°** de rango aceptable; **≤ 90°** para confort moderado; al estar acostado, el rango horizontal baja de 261° a 130° y el vertical de 172° a 94.9° | [HeadTurner CHI 2025](https://dl.acm.org/doi/10.1145/3706598.3714214) · [PDF](https://cheweihsu.me/papersPDF/HeadTurner.pdf) | Diseñar para el peor caso (sentado/reclinado); no asumir 180° de giro cómodo; ofrecer recentrado. |
| Ojo-en-cabeza y velocidad de lectura | Ángulo cómodo ojo-en-cabeza **15°–25°** (se usa como límite de amplificación: 15° hacia arriba, 25° resto); velocidad de smooth-pursuit en lectura óptima **< 7 °/s**, techo práctico **~14 °/s**; recentrado clampado a **1–9 °/s** | [NeckErgonomics SUI 2026](https://doi.org/10.1145/3822518.3830042) · [PDF](https://zenodo.org/records/22697406) | Mantener targets dentro de 25° del eje de mirada; recentrar paneles lejanos a 1–9 °/s (no saltos); no hacer que el usuario persiga texto en movimiento. |
| Límites de tiempo de respuesta | **0.1 s** = manipulación directa; **1 s** = flujo sin interrupción; **10 s** = atención; > 10 s requiere indicador de porcentaje; 2–10 s feedback menos llamativo | [NN/g](https://www.nngroup.com/articles/response-times-3-important-limits/) | Feedback de selección < 100 ms; ack del agente < 400 ms; operaciones > 1 s con spinner/estado; > 10 s con porcentaje y cancelar. |
| Umbral de Doherty | **< 400 ms** para sensación de conversación | [Laws of UX](https://lawsofux.com/doherty-threshold/) | Confirmación visual/gestual del agente y del sistema en < 400 ms; si el LLM tarda más, mostrar “escuchando/pensando” de inmediato. |

---

## 4. Reglas consolidadas para el proyecto

### 4.1 Conversión angular → tamaño físico

`w = 2 · d · tan(θ/2)`.

| θ | 0.45 m | 1.0 m | 1.75 m | 2.0 m | 3.0 m |
|---|---:|---:|---:|---:|---:|
| 1° | 0.8 cm | 1.7 cm | 3.1 cm | 3.5 cm | 5.2 cm |
| 2.5° | 2.0 cm | 4.4 cm | 7.6 cm | 8.7 cm | 13.1 cm |
| 3° | 2.4 cm | 5.2 cm | 9.2 cm | 10.5 cm | 15.7 cm |
| 5° | 3.9 cm | 8.7 cm | 15.3 cm | 17.5 cm | 26.2 cm |
| 10° | 7.9 cm | 17.5 cm | 30.6 cm | 35.0 cm | 52.5 cm |

### 4.2 Tabla maestra

**Tipo:** `O` = oficial del fabricante (con URL en §3); `D` = decisión de ingeniería derivada de varias fuentes; `P` = parámetro del proyecto sin cifra oficial publicada (`no verificado`).

| # | Regla operativa | Valor final | Tipo | Base |
|---:|---|---|---|---|
| R1 | Hitbox mínima de todo target | **3.0°** (nunca < 2.5°) | D | Meta 2.5°–3°; 3° gaze; Apple 60 pt; PICO 56 dp |
| R2 | Separación mínima entre targets | **≥ 1.0°** y **≥ 12 mm** | O/D | Meta (12 mm; 1° para gaze); Apple 16 pt/60 pt |
| R3 | Toque directo | Panel a **0.42–0.46 m** | O | Meta |
| R4 | Franja muerta | **0.46–1.0 m**: reposicionar; no UI interactiva en **0.5–0.8 m** | D | Meta evita 0.5–0.8; `< 0.46` o `≥ 1 m` |
| R5 | Indirecto / lectura | **1.0–2.0 m** (ray hasta 3 m; lectura ≥ 1 m) | O/D | Apple, Meta, PICO |
| R6 | Panel principal | **1.25–1.75 m** | D | PICO 1.75 m; Meta 1 m; PXRC ~1 m; `ERGONOMIC_DIST` actual 1.25 m |
| R7 | Núcleo en FOV | **±33.5° H / ±20° V** | O | PICO (OS 6) |
| R8 | Techo de colocación | **±42° H / ±22.5° V** | O | PICO (OS 6) |
| R9 | Texto mínimo / cómodo | **12 sp** mínimo (PICO), **14 px** mínimo y **18 px** cómodo (Meta) | O | PICO, Meta |
| R10 | Interlineado / ancho | **125 %** (1–2 líneas), **150–175 %** (3+); **≤ 50 caracteres chinos** | O | PICO (OS 6) |
| R11 | Press / release / deselect | **80 / 100 / 300 ms** | O | Meta |
| R12 | Hover | Color **300/400 ms**; movimiento **150+475 / 625 ms**; **sin audio** salvo necesidad | O | PICO (hover sin audio); Meta (timings; audio en commit) |
| R13 | Animación grande | **300–800 ms**, easing suave | O | PICO (OS 6) |
| R14 | Long press | **0.5 s**, cooldown **0.25 s**, release temprano = tap | O | Meta |
| R15 | Recorrido de botón | **7 mm** + touch limiting | O | Meta |
| R16 | Poke | Solo índice; contacto ~1 cm | O/D | Meta, OpenXR |
| R17 | Frecuencia | **72 FPS** mínimo PXRC; **90 Hz** objetivo | O | PICO PXRC/Art |
| R18 | Atenuación de seguridad | **0.5 / 1.0 / 1.5 m** | O | PICO |
| R19 | Desplazamiento > 1 m | Escena translúcida / alpha reducido | O (recomendado) | PXRC |
| R20 | Rotación de cabeza exigida | **≤ ±45°** sostenido; rango cómodo ~62°/lado | D | Wang 2022; HeadTurner |
| R21 | Recentrado de paneles | **1–9 °/s**; disparar fuera de **±25–30°** de la dirección frontal de la cabeza | D | NeckErgonomics (1–9 °/s); 15°–25° ojo-en-cabeza |
| R22 | Respuesta del agente | Ack **< 400 ms**; operación > 1 s con estado; > 10 s con % y cancelar | D | NN/g, Doherty |
| R23 | Escaneo | **≤ 5 min** por sesión; **≥ 50 lux**; **≤ 9×9 m** por habitación (rango recomendado) | O | Apple RoomPlan |
| R24 | Aforo de UI | **2–3 paneles** simultáneos; **5–7 targets** por panel visible | D | Apple/Meta “demasiadas ventanas/interactivos” |

### 4.3 Constantes sugeridas (las oficiales y las derivadas van separadas)

```gdscript
# PICO 4 Ultra + Godot 4.7.2 — valores del informe.
# O = oficial; D = decisión de ingeniería; P = parámetro del proyecto (no verificado).

const TOUCH_MIN_M := 0.42            # O (Meta)
const TOUCH_MAX_M := 0.46            # O (Meta)
const DEAD_ZONE_MIN_M := 0.46        # D (Meta evita 0.5–0.8)
const DEAD_ZONE_MAX_M := 1.00        # D (Meta: empujar a >= 1 m)
const INDIRECT_MIN_M := 1.00         # D (Meta: cómodo 0.8–3; UI a >= 1 m)
const INDIRECT_MAX_M := 3.00         # O (Meta)
const PANEL_DEFAULT_M := 1.50        # D (rango 1.25–1.75)
const PANEL_MIN_M := 1.25            # D
const PANEL_MAX_M := 1.75            # D (PICO OS 6)
const TARGET_MIN_DEG := 3.0          # D (Meta 2.5–3; 3 gaze; conservador)
const TARGET_ABS_MIN_DEG := 2.5      # O (Meta)
const SPACING_MIN_DEG := 1.0         # O (Meta gaze)
const SPACING_MIN_M := 0.012         # O (Meta)
const FOV_CORE_H_DEG := 33.5         # O (PICO OS 6)
const FOV_CORE_V_DEG := 20.0         # O (PICO OS 6)
const FOV_MAX_H_DEG := 42.0          # O (PICO OS 6)
const FOV_MAX_V_DEG := 22.5          # O (PICO OS 6)
const HOVER_COLOR_ON_MS := 300.0     # O (Meta)
const HOVER_COLOR_OFF_MS := 400.0    # O (Meta)
const HOVER_MOTION_DELAY_MS := 150.0 # O (Meta)
const HOVER_MOTION_ON_MS := 475.0    # O (Meta)
const HOVER_MOTION_OFF_MS := 625.0   # O (Meta)
const PRESS_MS := 80.0               # O (Meta)
const RELEASE_MS := 100.0            # O (Meta)
const DESELECT_MS := 300.0           # O (Meta)
const LONG_PRESS_S := 0.5            # O (Meta)
const LONG_PRESS_COOLDOWN_S := 0.25  # O (Meta)
const BUTTON_TRAVEL_M := 0.007       # O (Meta)
const SNAP_HYSTERESIS_M := 0.05      # D (evita micro-escala/temblor)
const PANEL_RECENTER_DEG_PER_S := 3.0 # D (rango 1–9; NeckErgonomics)
```

---

## 5. Contradicciones entre fabricantes y cómo resolverlas

### C1. “Gaze first” (Apple/PICO OS 6/Meta con eye tracking) vs. PICO 4 Ultra sin eye tracking
- **Apple:** los ojos seleccionan y el gesto indirecto confirma; es cómodo a cualquier distancia.
- **PICO OS 6:** eye-hand (mirar + pinch) es el método más sencillo y sin esfuerzo para seleccionar lejos; el sistema cambia automáticamente a interacción directa al acercar la mano.
- **Meta:** con eye tracking, gaze > hand ray > head ray; sin eye tracking, hand ray.
- **Realidad del target:** PICO 4 Ultra no está en la lista de dispositivos con eye tracking OpenXR de PICO; no corre PICO OS 6.
- **Resolución:** diseñar el camino principal con **mano/mando + rayo + pinch/trigger** y **directo por proximidad**; el hover se calcula con el rayo, no con la mirada; mantener **3° / 1° / 12 mm** como especificación conservadora de targeting. Si en el futuro se porta a PICO Space Pro, añadir gaze como capa opcional con fallback a mano/mando.

### C2. Tamaño mínimo de target: `pt`, `dp`, `mm` y grados
- **Apple:** 60×60 pt de hit region en visionOS, centros a ≥ 60 pt y 16 pt de margen; `pt` es angular pero no convertible públicamente a grados.
- **Meta:** 48 dp ≈ 22 mm ≈ 2.5°–3°; 12 mm de separación; 3° para gaze y 1° entre partes dominantes.
- **PICO OS 6:** 56×56 dp de hotspot; `dp → dmm` lo hace el sistema; equivalencia angular no publicada.
- **Resolución:** usar el **ángulo** como invariante de ingeniería (3° objetivo, 2.5° piso) y el **tamaño físico** como restricción de toque directo (≥ 22 mm). El arte puede ser más chico que el hitbox; el hitbox se valida en dispositivo a la distancia real. No comparar `pt` con `dp` sin conversión.

### C3. Distancia “correcta”: 0.45 m, 1 m, 1.75 m o 2 m
- **Apple:** lectura ≥ 1 m; ventana inicial ≈ 2 m, ancho aparente ≈ 3 m.
- **Meta:** toque 42–46 cm; ray 0.8–3 m; evitar 0.5–0.8 m; ventana 45 cm para toque, ≈ 1 m para indirecto, ≈ 70 cm si es híbrida; colocar objetos a ≈ 1 m algo por debajo de la mirada.
- **PICO:** PXRC pide UI a ≈ 1 m en modo in-site; PICO OS 6 abre ventanas a 1.75 m; líneas base de diseño más lejos para reducir fatiga.
- **Resolución:** la distancia se deriva de la **modalidad**, no del fabricante: toque **0.42–0.46 m**; lectura/ray **1.0–2.0 m**; panel principal **1.25–1.75 m**; prohibida la franja **0.5–0.8 m**. Si el usuario acerca un panel a la franja muerta, hacer snap con histéresis a 0.46 m o 1.0 m.

### C4. Boundary: sin frontera, frontera de 1.5 m o tres modos
- **Apple:** `mixed` no define boundary y atenúa el contenido cerca de objetos; `progressive`/`full` definen una frontera de ≈ 1.5 m con fade.
- **Meta:** boundary y scene no son intercambiables; recomienda boundary en inmersivo, permite desactivarlo en passthrough con scene+depth; el scene mesh no es una función de seguridad.
- **PICO:** tres modos (espacial, VR, MR); MR sin boundary con detección de obstáculos; OpenXR no unificado usa VR safety por defecto y MR safety es opcional.
- **Resolución:** para esta app MR: **passthrough siempre activo** (PXRC), sin VR full-screen; implementar atenuación por proximidad **0.5/1.0/1.5 m** como señal de seguridad; verificar si la build Godot usa VR safety o MR safety y **elegir MR safety explícitamente** si está disponible; si no, asumir boundary/VR safety y no prometer “sin fronteras”. No usar la malla como único mecanismo de seguridad.

### C5. Escala: dinámica/angular vs. tamaño físico fijo
- **Apple:** escala dinámica por defecto en ventanas y volúmenes; fija para objetos que deben verse como reales y no interactivos.
- **PICO OS 6:** panel plano escala dinámico (dmm); volumétrico y modelos 3D no cambian de tamaño.
- **Meta:** escalado angular para información que debe leerse a distancia; aplicar mín./máx. y animar el cambio; el resto puede mantenerse físico.
- **Resolución:** UI y texto, **escala angular** con límites (p. ej., 0.6×–2.0×, decisión del proyecto); **objetos 3D y volúmenes que representan cosas reales, 1:1 fijo**; no mezclar: un volumen 1:1 no debe agrandarse para “leerse mejor”, sino acercarse o acompañarse de una etiqueta UI; si el volumen es interactivo, ofrecer controles/etiqueta UI en vez de escalar el objeto.

### C6. Hover: con audio vs. sin audio; inmediato vs. con retardo
- **Apple:** el sistema resalta al mirar; los botones de visionOS suenan al interactuar; el hover custom puede tener retardo y no debe mover todo el control.
- **PICO OS 6:** el hover **normalmente no lleva audio**; el feedback debe ser claro pero no llamativo; el sonido se reserva para commit/énfasis.
- **Meta:** da timings detallados (color 300/400; movimiento 150+475/625; press/release 80/100) y exige audio+visual en cada selección con manos.
- **Resolución:** **silencio en hover**; sonido corto y distinto en **commit, grab, drop y error**; usar los timings de Meta para microinteracciones; hover solo visual, sin reflow, sin cambiar layout.

### C7. Inmersión total vs. passthrough obligatorio
- **Apple:** `full` es válido y a veces deseable para contenido inmersivo.
- **PICO Store:** la PXRC exige passthrough activo, escena core MR y evitar VR a pantalla completa; una escena VR breve no core debe tener medidas de seguridad.
- **Resolución:** la tienda manda para PICO 4 Ultra: la app es MR; la “inmersión” se logra **atenuando el entorno**, no ocultándolo; cualquier transición tipo VR dura segundos, con aviso y salida visible.

### C8. Locomoción: teleport vs. no teleport
- **Meta (VR):** favorece teleport y snap turning para confort.
- **Meta (MR):** en passthrough **no** usar teleport para mover al usuario o contenido.
- **PICO:** la PXRC desaconseja acciones intensas y exige passthrough; el usuario puede caminar físicamente.
- **Resolución:** en MR, **cero locomoción artificial**; mover contenido o pedir caminar; si se ofrece un modo VR opcional, usar teleport/snap y boundary, nunca en el flujo MR.

### C9. Escaneo: lo hace la app vs. lo hace el sistema
- **Apple RoomPlan:** la app integra el flujo de escaneo y guía al usuario.
- **Meta:** Space Setup es un flujo del sistema, compartido por todas las apps, con corrección manual y hasta 15 salas; la app puede invocarlo y debe pedir captura nueva si el usuario está fuera.
- **PICO:** Room Capture es una app del sistema; la PXRC pide invocarla correctamente, volver sin problemas y guiar a recuperar la última captura; el mesh solo se usa si se necesita detalle.
- **Resolución:** **reutilizar la captura del sistema** (PICO Room Capture / datos de escena); si falta, está desactualizada o el usuario está fuera de la sala, ofrecer un **escaneo guiado corto** con overlays, mini-mapa y aprobación; no reescanear si ya hay datos suficientes.

### C10. Unidades de tipografía: `sp`, `px`, `pt`
- **PICO OS 6:** `sp` (mín. 12 sp; los tokens listados van de 12 a 40 sp).
- **Meta:** `px` (14 px mínimo, 18 px cómodo).
- **Apple:** `pt` angular (tamaños semánticos; no convertible).
- **Resolución:** no igualar números entre plataformas; definir tokens lógicos en el `SubViewport` (p. ej., body 16–18 px, label 12–14 px) y validar **tamaño angular** en el dispositivo. Con escala angular, el tamaño en píxeles del panel se mantiene constante al cambiar de distancia.

### C11. Rendimiento: 72 FPS vs. 90 Hz
- **PICO PXRC:** 72 FPS mínimo para juegos/apps interactivas; 60 FPS para media/Early Access.
- **PICO Art guidelines:** mantener 90 Hz o más estable para evitar mareo.
- **Resolución:** **72 FPS = piso duro de tienda; 90 Hz = objetivo de diseño** en PICO 4 Ultra. Si no se llega a 90 Hz estables, no bajar de 72 y simplificar sombras/malla/partículas.

---

## 6. Checklist de validación UX (medible)

Marcar cada ítem con evidencia: captura, log, medición o resultado de prueba. Sin evidencia = no validado.

### 6.1 Targets, distancias y colocación
- [ ] Todo target interactivo subtiende **≥ 3.0°** desde el ojo en su distancia real de uso; ninguno baja de **2.5°** en el peor caso (medir con `2·atan(w/(2d))`).
- [ ] Los targets de toque directo miden **≥ 22 mm** de ancho/alto físico y el panel de toque está a **0.42–0.46 m**.
- [ ] No hay UI interactiva en **0.5–0.8 m**; el snap lleva a **≤ 0.46 m** o **≥ 1.0 m**.
- [ ] Panel principal entre **1.25 y 1.75 m**; panel de lectura a **1.0–2.0 m**; nada de lectura sostenida a < 1.0 m.
- [ ] Contenido núcleo dentro de **±33.5° H / ±20° V**; ningún interactivo fuera de **±42° / ±22.5°**.
- [ ] Separación entre partes dominantes **≥ 1.0°** y **≥ 12 mm**; sin solape de colliders ni de regiones de hover.
- [ ] UI y texto conservan tamaño angular al mover el panel en Z (con histéresis > 5 cm, decisión del proyecto).
- [ ] Volúmenes que representan objetos reales mantienen escala **1:1** y no se agrandan para “leer mejor”.
- [ ] El panel se reorienta al usuario en pitch/yaw al soltarlo, con **roll = 0**; rotación libre solo opt-in.
- [ ] Máximo **2–3 paneles** visibles; máximo **5–7 targets** por panel (revisar densidad y Midas Touch).

### 6.2 Texto, materiales y legibilidad
- [ ] Cuerpo de texto **≥ 14 px** (Meta) y idealmente **≥ 16–18 px**; ningún texto esencial < **12 sp** equivalentes (PICO).
- [ ] Interlineado **125 %** en 1–2 líneas y **150–175 %** en 3+; ancho de línea **≤ 50 caracteres chinos**.
- [ ] Sin itálicas en cuerpo; pesos medios/negrita para mejor legibilidad; fuente sans-serif con contadores abiertos.
- [ ] Contraste verificado sobre passthrough claro, oscuro y de color; sin bloques muy saturados en entorno oscuro.
- [ ] Paneles con fondo translúcido tipo glass, sin colores sólidos opacos; jerarquía de materiales (thin/regular/thick) consistente.
- [ ] Texto e iconos sin profundidad ni parallax excesivo; mismos Z para elementos relacionados.
- [ ] Hover no usa outlines ni reflow; no se apilan materiales claros sobre claros.
- [ ] Todos los paneles tienen cierre/volver visible; acciones destructivas piden confirmación.

### 6.3 Manos, mandos y feedback
- [ ] Poke solo con índice; touch limiting impide que la mano atraviese el panel; los demás dedos no activan UI.
- [ ] Botón con recorrido visual de **7 mm** y estado pressed claro.
- [ ] Long press **0.5 s**, cooldown **0.25 s**, release temprano = tap; no se usa como acción primaria.
- [ ] Pinch selecciona; pinch+drag mueve/scroll; palm grab agarra objetos grandes; dos manos escalan/rotan; hay alternativa con mando para todo.
- [ ] Hay indicador visible de modalidad (**rayo vs. directo**, **manos vs. mando**) y se prueba la transición con histéresis.
- [ ] Hover: color **300/400 ms**; movimiento **150 ms + 475 ms / 625 ms**; press **80 ms**, release **100 ms**, deselect **300 ms**.
- [ ] Hover **sin audio**; cada selección/grab/drop/error tiene sonido corto y distinto + cambio visual.
- [ ] Scroll con swipe de índice y pinch-drag; contenido cortado visible en el borde; sin barra de scroll obligatoria.
- [ ] Probar en PICO 4 Ultra con OS real: Hand Interaction Profile, pinch/rayo (bug conocido 5.13.0), pérdida de tracking y cambio mando↔manos con mensaje.
- [ ] Manos virtuales 1:1 (no agrandadas); al perder tracking se desvanecen y no quedan congeladas; al volver reaparecen.

### 6.4 Confort y ergonomía
- [ ] Ninguna tarea exige mantener el brazo por encima del hombro ni el brazo extendido más que unos segundos; controles frecuentes en la mitad inferior del panel.
- [ ] Toda acción frecuente tiene alternativa indirecta (rayo de mano/mando) sin levantar el brazo.
- [ ] Ninguna tarea exige rotación de cabeza sostenida **> ±45°**; el contenido se recentra a **1–9 °/s** cuando la dirección de la cabeza se aparta ±25–30° del frente.
- [ ] Objetos de lectura/agente a **1.0–2.0 m**; no se fuerza refoco frecuente entre profundidades.
- [ ] Modo sentado y de pie funcionan; el usuario puede recentrar/traer contenido sin moverse.
- [ ] Tutorial sin tiempo; pausa/descanso sugerido en sesiones largas (> 20–30 min, decisión del proyecto).
- [ ] Prueba de fatiga con al menos 10 min de uso continuo; registrar molestia de cuello/hombro/ojos y ajustar umbrales.
- [ ] Sin HUD pegado a la cabeza; sin movimiento de cámara innecesario; sin rotación del mundo virtual (o solo con fade).

### 6.5 Entorno, escaneo y anclaje
- [ ] Al iniciar, se comprueba si existe captura del sistema (Room Capture/escena) y se reutiliza si es válida; no se reescanea sin necesidad.
- [ ] Si se guía un escaneo: overlays de progreso, mini-mapa 3D, instrucciones de movimiento/luz, confirmación del resultado; duración **≤ 5 min**.
- [ ] El escaneo avisa limitaciones: habitación > **9×9 m**, poca luz (< 50 lux), espejos/cristales, techos altos, superficies oscuras.
- [ ] Si el usuario está fuera de la sala persistida o cambió de habitación, se ofrece capturar o usar la última; no se colocan objetos en una sala lejana.
- [ ] Objetos apoyados alineados a superficie, con sombra/halo de contacto y oclusión; ningún virtual “delante” de una pared real.
- [ ] Colocación del volumen del agente restringida a superficies válidas (`TABLE`/`FLOOR`) y con alternativa si no hay mesa.
- [ ] Hitboxes de botones sobre mesa/pared toleran drift de **varios cm**; probar tras reinicio y re-localización.
- [ ] Scene mesh solo para colisiones rápidas/evitación; no se usa para UI, sombras finas ni apoyo estable; objetos dinámicos no se asumen parte del mesh.
- [ ] Anclas: una raíz por zona/mesa con offsets locales; estado `TRACKING/PAUSED/STOPPED` reflejado en UI; no se congela un objeto con tracking perdido.

### 6.6 Seguridad MR y tienda PICO
- [ ] Passthrough siempre activo; nunca pantalla VR core; sin paneles gigantes que tapen el FOV; salida de cualquier modo inmersivo visible.
- [ ] Atenuación por proximidad **0.5 / 1.0 / 1.5 m** implementada y probada (o justificación de por qué no aplica).
- [ ] Escena translúcida al desplazamiento **> 1 m**; se restaura al detenerse.
- [ ] Modo de seguridad real de la build (VR safety vs. MR safety) verificado en dispositivo; si es VR safety, boundary/avisos probados y documentados.
- [ ] La app sigue funcionando al salir/volver de la play zone y al definir una nueva zona; sin reiniciar escena.
- [ ] Cambio mando↔manos con toast/icono; gesto de sistema (palma + pinch) pausa la app o la deja estática; no hay gestos custom que lo imiten.
- [ ] Sin oclusión panorámica súbita, sin desplazamientos masivos sin aviso; transiciones con fade de 300–800 ms.
- [ ] Probar pausa/reanudación: al volver del menú de sistema o stand-by, tracking de manos, anclas, mesh y datos MR siguen funcionando.
- [ ] Botón de menú de la app mapeado al botón APP/menú del mando/HMD.

### 6.7 Agente de voz y tiempos
- [ ] Al recibir una orden, hay acuse visual/gestual en **< 400 ms**; si la operación tarda > 1 s, hay estado “trabajando”; si tarda > 10 s, porcentaje y cancelar.
- [ ] El agente no es el único camino para acciones críticas: siempre hay botón/gesto/mando alternativo.
- [ ] Las acciones del agente sobre objetos muestran preview/confirmación y permiten deshacer; no mueven contenido fuera del FOV sin aviso.
- [ ] Audio del agente localizado en el espacio cuando corresponde; mensajes importantes distinguibles en entorno ruidoso y en silencio.
- [ ] El estado de la conversación/layout sobrevive a Home, pausa y reinicio (persistencia PXRC).

### 6.8 Rendimiento y métricas de selección
- [ ] **72 FPS** sostenidos como mínimo en PICO 4 Ultra (objetivo 90 Hz); sin caídas de frames perceptibles en la tarea principal (umbral de caídas: criterio del proyecto).
- [ ] Carga visible **≤ 5 s**; acceso a la app **≤ 10 s**; 45 min de sesión sin crash, sobrecalentamiento ni caída de batería crítica.
- [ ] Medir tiempo de selección, error y throughput en la tarea principal; comparar contra referencia HMD **TP 3.25 bits/s, MT 1.25 s, ER ~11 %**.
- [ ] Si el error supera ~12 % o el tiempo medio supera ~1.5 s, agrandar targets, acercar el panel o reducir el ID de Fitts.
- [ ] Calcular `ID = log2(D/W + 1)` de las acciones más frecuentes; si `ID > 4.5`, revisar diseño (la evidencia se concentra en 2–4.5 bits).

---

## 7. Anexo — fórmulas y notas de implementación

### 7.1 Tamaño angular y escala dinámica
- Tamaño angular: `θ = 2·atan(w/(2·d))`.
- Ancho físico para un ángulo: `w = 2·d·tan(θ/2)`.
- Escala para conservar ángulo: `escala = (2·d·tan(θ_diseño/2)) / ancho_malla_base`.
- Aplicar con histéresis de distancia (> 5 cm, decisión del proyecto) para evitar micro-escala por temblor.
- `1 dmm = 1 mm a 1 m`; `1° ≈ 17.45 dmm` (equivalencia geométrica, no una afirmación de PICO).

### 7.2 Fitts de bolsillo
- `ID = log2(D/W + 1)` (bits).
- `TP = ID/MT` (bits/s); la revisión CHI 2025 reporta medianas HMD de **3.25 bits/s**, **1.25 s**, **11.45 %** de error.
- Para una acción con `ID = 3` y un objetivo de `MT = 1.0 s`, se necesita `TP = 3 bits/s`, en línea con la mediana; si el diseño da `MT = 2 s`, el `TP` efectivo cae a 1.5 bits/s y hay que rediseñar.

### 7.3 Mapa de acciones OpenXR → app
| Pose / acción OpenXR | Uso en la app | Cuidado |
|---|---|---|
| `aim` | Rayo de UI, selección de objetos lejanos | No usar para rotar un objeto remoto en el sitio; la orientación puede estar estabilizada y no seguir la mano. |
| `grip` | Agarre de objetos grandes/volúmenes; mover/rotar el objeto sostenido | El objeto cuelga de `grip`; liberar con histéresis. |
| `pinch_ext` | Selección, objetos pequeños, asa de UI | La orientación debe seguir la mano; el objeto cuelga del punto de pinch. |
| `poke_ext` | Pulsar botones/teclas, scroll con índice | Solo índice; esfera de contacto ~1 cm; touch limiting; no usar otros dedos para UI. |

### 7.4 Privacidad y disponibilidad
- **Apple:** el sistema no entrega la mirada antes del tap; el hover ocurre fuera del proceso de la app.
- **PICO 4 Ultra:** no hay eye tracking OpenXR; el hover debe depender del rayo o de la proximidad de la mano.
- **PICO OS 6:** la documentación leída describe el hover del sistema por componentes, pero no detalla qué datos de mirada expone a la app → **`no verificado`**.
- **Consecuencia:** ningún flujo de la app puede depender de “saber dónde mira” en PICO 4 Ultra; si se añade PICO Space Pro, el gaze debe ser opcional y con fallback.

### 7.5 Protocolo mínimo de medición en dispositivo
1. **Targets:** medir `w` y `d` reales de cada botón en la pose de uso; calcular `θ`; marcar los que queden < 3°.
2. **Handoff:** acercar/alejar un panel a través de 0.46–1.0 m; contar transiciones fallidas, activaciones accidentales y tiempo hasta el primer acierto.
3. **Poke/pinch:** registrar falsos positivos por dedo, doble activación y pérdidas de tracking; repetir con mano izquierda y derecha.
4. **Selección:** 20–30 ensayos por condición (toque, rayo de mano, rayo de mando); calcular MT, ER y TP; comparar con la referencia.
5. **Escaneo:** medir tiempo hasta cobertura útil, duración total, abandonos y errores de colocación; comprobar que nunca supera 5 min.
6. **Confort:** NASA-TLX o Borg CR10 tras 10–15 min; preguntar por cuello, hombros, ojos y mareo; repetir sentado y de pie.
7. **Seguridad:** probar salida/entrada de play zone, cambio de habitación, pausa/reanudación, tracking perdido y gesto de sistema.

---

## 8. Estado de verificación

| Afirmación | Estado |
|---|---|
| Cifras de Apple HIG, ARKit, RoomPlan y WWDC 22/23 | Verificadas en las páginas/transcripciones citadas |
| Cifras de Meta (hands, eyes, display, comfort, scene, boundary, MR) | Verificadas en las páginas citadas; las de gaze son solo para dispositivos con eye tracking |
| Cifras de PICO OS 6 Design (ventanas, unidades, tipografía, motion, art, seguridad) | Verificadas en las páginas citadas; **no son comportamiento nativo de PICO 4 Ultra** |
| PICO OS 6 no corre en PICO 4 Ultra | Verificado en la FAQ de PICO (OS 6 solo Space Pro y Emulator) |
| PICO 4 Ultra sin eye tracking OpenXR | Verificado en la lista de dispositivos compatibles de PICO Eye Tracking (OpenXR), que no incluye PICO 4 Ultra |
| PXRC, Sense Pack, hand tracking OpenXR, modos de seguridad PICO | Verificados en las páginas citadas |
| Semántica de OpenXR hand interaction, spatial entity, mesh, persistence, labels | Verificada en la especificación OpenXR 1.1 citada; números de sección pueden variar entre revisiones |
| Fitts, CE, rotación de cabeza, HeadTurner, NeckErgonomics, JETS, NN/g, Doherty | Verificados en los PDF/páginas citados |
| Equivalencia `pt` de visionOS → grados | **`no verificado`** (Apple no la publica) |
| Equivalencia `56 dp` de PICO → grados/dmm | **`no verificado`** |
| Unidad de `dimensions`/`transform` de RoomPlan | **`no verificado`** en las páginas leídas |
| Umbral numérico de MR Safeguard de PICO | **`no verificado`** (“within a certain range”) |
| FOV/rango métrico del hand tracking de PICO 4 Ultra | **`no verificado`** |
| Cómo seleccionar MR safety mode en una app Godot OpenXR sobre PICO 4 Ultra | **`no verificado`** (la doc de PICO dice que es opcional, sin API concreta leída) |
| Disponibilidad de `XR_EXT_spatial_entity`/`XR_EXT_spatial_mesh_tracking`/persistencia en PICO 4 Ultra vía Godot 4.7.2 | **`no verificado`** (PICO tiene extensiones `XR_BD_spatial_*`; comprobar qué enumera el runtime) |
| Nombres exactos de clases/métodos de Godot 4.7 para leer `pinch_ext`/`poke_ext` | **`no verificado`** (`verificar API` antes de codificar) |
| Posible actualización de PICO 4 Ultra a PICO OS 6 | **`no verificado`**; a la fecha, la FAQ dice que los dispositivos anteriores solo corren OS 5 |
| Comportamiento exacto del composite VST de PICO con post-procesado de Godot | **`no verificado`** (la doc de PICO describe Unity) |

---

## 9. Fuentes

**Apple**
- Designing for visionOS — <https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos>
- Spatial layout — <https://developer.apple.com/design/human-interface-guidelines/spatial-layout>
- Windows (ventanas y volúmenes) — <https://developer.apple.com/design/human-interface-guidelines/windows>
- Ornaments — <https://developer.apple.com/design/human-interface-guidelines/ornaments>
- Materials — <https://developer.apple.com/design/human-interface-guidelines/materials>
- Immersive experiences — <https://developer.apple.com/design/human-interface-guidelines/immersive-experiences>
- Eyes — <https://developer.apple.com/design/human-interface-guidelines/eyes>
- Gestures — <https://developer.apple.com/design/human-interface-guidelines/gestures>
- Buttons — <https://developer.apple.com/design/human-interface-guidelines/buttons>
- Playing haptics — <https://developer.apple.com/design/human-interface-guidelines/playing-haptics>
- Layout — <https://developer.apple.com/design/human-interface-guidelines/layout>
- WWDC23 10076, *Design for spatial user interfaces* — <https://developer.apple.com/videos/play/wwdc2023/10076/>
- WWDC23 10073, *Design for spatial input* — <https://developer.apple.com/videos/play/wwdc2023/10073/>
- ARKit in visionOS — <https://developer.apple.com/documentation/arkit/arkit-in-visionos>
- SceneReconstructionProvider — <https://developer.apple.com/documentation/arkit/scenereconstructionprovider>
- MeshAnchor — <https://developer.apple.com/documentation/arkit/meshanchor>
- RoomPlan — <https://developer.apple.com/documentation/roomplan>
- CapturedRoom — <https://developer.apple.com/documentation/roomplan/capturedroom>
- WWDC22 10127, *Create parametric 3D room scans with RoomPlan* — <https://developer.apple.com/videos/play/wwdc2022/10127/>
- WWDC23 10192, *Explore enhancements to RoomPlan* — <https://developer.apple.com/videos/play/wwdc2023/10192/>

**Meta**
- Key considerations (MR design guideline) — <https://developers.meta.com/vr/design/mr-design-guideline/>
- Hands UI best practices — <https://developers.meta.com/vr/design/hands-ui-best-practices/>
- Eyes best practices — <https://developers.meta.com/vr/design/eyes-best-practices/>
- Hands interaction types — <https://developers.meta.com/vr/design/hands-interaction-types/>
- Hands 3D best practices — <https://developers.meta.com/vr/design/hands-3d-best-practices/>
- Input hierarchy — <https://developers.meta.com/vr/design/interactions-input-hierarchy/>
- Touch — <https://developers.meta.com/vr/design/touch_usage/>
- Hands safety best practices — <https://developers.meta.com/vr/design/hands-safety-best-practices/>
- Comfort — <https://developers.meta.com/vr/design/comfort/>
- Display — <https://developers.meta.com/vr/design/display/>
- Typography — <https://developers.meta.com/vr/design/styles_typography/>
- Scene understanding — <https://developers.meta.com/vr/design/mr-design-scene/>
- Passthrough (diseño) — <https://developers.meta.com/vr/design/mr-design-passthrough/>
- Passthrough (salud y seguridad) — <https://developers.meta.com/vr/design/mr-health-passthrough/>
- Boundaryless best practices — <https://developers.meta.com/vr/design/boundaryless-best-practices/>
- Health and safety guidelines — <https://developers.meta.com/vr/design/mr-health-safety-guideline/>
- Unity Scene Overview — <https://developers.meta.com/vr/documentation/unity/unity-scene-overview/>
- Using the Scene Model (Space Setup) — <https://developers.meta.com/vr/documentation/unity/unity-scene-build-mixed-reality/>
- Scene best practices — <https://developers.meta.com/vr/documentation/unity/scene-best-practices/>

**PICO**
- Design (landing, PICO OS 6) — <https://developer.picoxr.com/design/>
- PICO design guidelines — <https://developer.picoxr.com/document/spatial-design/pico-design-guidelines/>
- Unit — <https://developer.picoxr.com/document/spatial-design/unit/>
- Window — <https://developer.picoxr.com/document/spatial-design/window/>
- Typesetting — <https://developer.picoxr.com/document/spatial-design/layout/>
- Motion effects — <https://developer.picoxr.com/document/spatial-design/motion-effect/>
- Button — <https://developer.picoxr.com/document/spatial-design/button/>
- Art guidelines — <https://developer.picoxr.com/document/spatial-design/art-guidelines/>
- Security protection — <https://developer.picoxr.com/document/spatial-design/security-protection/>
- Switch interaction mode — <https://developer.picoxr.com/document/spatial-design/switch-interaction-mode/>
- General events — <https://developer.picoxr.com/document/spatial-design/general-events-design-recommendations/>
- System hand poses — <https://developer.picoxr.com/document/spatial-design/hand-poses-as-system-commands/>
- PXRC (app review overview) — <https://developer.picoxr.com/document/distribute/app-review-overview/>
- Sense Pack overview — <https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/>
- Hand Tracking (OpenXR) — <https://developer.picoxr.com/document/unity-openxr/hand-tracking/>
- Eye Tracking (OpenXR) — <https://developer.picoxr.com/document/unity-openxr/eye-tracking/>
- FAQ PICO Space Pro / PICO OS 6 — <https://developer.picoxr.com/document/discover/faqs-for-project-swan-and-pico-os-6/>
- PICO 4 Ultra (especificaciones de producto) — <https://www.picoxr.com/global/products/pico4-ultra>

**Khronos / OpenXR**
- OpenXR 1.1 Specification — <https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html>
- OpenXR Style Guide (API design principles) — <https://registry.khronos.org/OpenXR/specs/1.1/styleguide.html>
- OpenXR-Guide, Goals and Design Philosophy — <https://github.com/KhronosGroup/OpenXR-Guide/blob/main/chapters/goals_design_philosophy.md>
- OpenXR Spatial Entities Extensions Released for Developer Feedback — <https://www.khronos.org/blog/openxr-spatial-entities-extensions-released-for-developer-feedback>

**Academia / industria**
- A Systematic Review of Fitts' Law in 3D Extended Reality (CHI 2025) — <https://dl.acm.org/doi/10.1145/3706598.3713623> · PDF: <https://mrezaamini.github.io/papers/chi25-fitts.pdf>
- Consumed Endurance (CHI 2014) — <https://doi.org/10.1145/2556288.2557130> · PDF: <https://hci.cs.umanitoba.ca/assets/publication_files/Consumed_Endurance_-_CHI_2014.pdf>
- On Rotation Gains Within and Beyond Perceptual Limitations for Seated VR (2022) — <https://arxiv.org/html/2203.02750v1>
- HeadTurner (CHI 2025) — <https://dl.acm.org/doi/10.1145/3706598.3714214> · PDF: <https://cheweihsu.me/papersPDF/HeadTurner.pdf>
- NeckErgonomics (SUI 2026) — <https://doi.org/10.1145/3822518.3830042> · PDF: <https://zenodo.org/records/22697406>
- Evaluating Direct Pointing and Indirect Cursor Interactions with Fitts' Law in Stereoscopic Environments (JETS 2022) — <https://doi.org/10.5614/j.eng.technol.sci.2022.54.1.6>
- Response Times: The 3 Important Limits (NN/g) — <https://www.nngroup.com/articles/response-times-3-important-limits/>
- Doherty Threshold (Laws of UX) — <https://lawsofux.com/doherty-threshold/>
