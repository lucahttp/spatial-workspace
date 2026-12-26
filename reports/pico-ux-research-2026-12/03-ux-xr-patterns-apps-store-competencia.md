# Patrones UX/UI en VR/XR y oportunidades para Spatial Workspace

**Fecha del informe:** 2026-12-22
**Alcance:** PICO 4 Ultra / PICO OS 6, con comparación a Meta Horizon OS, Apple visionOS y Android XR. Solo fuentes públicas de internet.
**Método:** búsqueda y lectura de documentación oficial de plataformas, papers y prensa especializada. Cada afirmación relevante lleva URL. Lo no confirmado se marca `[no verificado]` o `[anécdota/parcial]`.

---

## 1. Resumen ejecutivo

- **Las cuatro plataformas convergen en un mismo modelo mental:** espacio compartido tipo escritorio (varias apps a la vez) + espacio completo tipo "pantalla completa" para una sola app. PICO OS 6 lo llama *Shared Space* / *Full Space*; visionOS usa exactamente los mismos términos; Android XR habla de *Home Space* / *Full Space*. ([PICO OS 6 overview](https://developer.picoxr.com/document/discover/pico-os-6-overview/), [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos), [Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui))
- **La ventana sigue siendo la unidad base, no el "panel 3D suelto".** Apple recomienda ventanas estándar para tareas de UI y reservar volúmenes/espacios para lo inmersivo; PICO define una ventana planar por defecto de 1280×720×640 dp que arranca a 1,75 m; Android XR pide el centro del panel a 1,75 m y 5° por debajo de la línea de mirada. ([PICO Window](https://developer.picoxr.com/document/spatial-design/window/), [Android XR Spatial UI](https://developer.android.com/design/ui/xr/guides/spatial-ui), [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos))
- **El campo de visión cómodo es más chico de lo que parece.** PICO recomienda contenido central dentro de ±33,5° horizontal y ±20° vertical (máximos ±42° / ±22,5°); Android XR pide el centro 41° del FOV; Apple insiste en centrar lo importante y no anclar a la cabeza. ([PICO Design Guide](https://developer.picoxr.com/document/spatial-design/), [Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui), [Apple Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout))
- **La legibilidad se mide en ángulo, no en píxeles.** Microsoft documenta mínimo 0,35–0,4° y cómodo 0,6–0,75° a 2 m; Android XR exige tipografía ≥14 dp; los estudios de lectura en VR ubican el texto cómodo en ~1,2–2,3° de altura. A 1,75 m, el equivalente práctico es **texto de al menos 12–20 mm de altura física** ([MS Typography](https://learn.microsoft.com/en-us/windows/mixed-reality/design/typography), [Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui), [Dingler et al. 2018](https://kaikunze.de/papers/pdf/dingler2018vr.pdf))
- **La profundidad es un costo fisiológico.** Cada salto de profundidad obliga a reverger y acomodar; en VR ~80% de las fijaciones producen conflicto vergencia-acomodación significativo. Regla: mantener la UI interactiva en una banda estrecha de Z y usar profundidad solo para jerarquía. ([ARVO JOV 2022](https://jov.arvojournals.org/article.aspx?articleid=2784190), [Zone of comfort](https://pmc.ncbi.nlm.nih.gov/articles/PMC3369815/))
- **El patrón dominante en 2025–2026 es "ventana con barra de control", no dock fijo.** Meta eliminó el dock en Horizon OS 2.9 y pasó a ventanas espaciales con manija de agarre, barra de control y *Window Manager*; PICO Space Pro suma una "dock bar global" según reseñas `[anécdota/parcial]`. ([UploadVR Horizon OS 2.9](https://www.uploadvr.com/quests-latest-ptc-overhauls-window-management-brings-back-classic-home-environments/), [AIPick PICO Space Pro](https://aipick.news/en/story/1e53c113-fc9f-4f35-b5e9-d613555cd7af))
- **Manos: precisión decreciente y fatiga real.** Meta documenta que el pinch (sobre todo índice-pulgar) es lo más preciso, que la densidad + temblor produce *Midas touch*, y que hay que evitar menús anclados a la muñeca en movimiento. ([Meta Hands UI best practices](https://developers.meta.com/vr/design/hands-ui-best-practices/))
- **Agentes IA espaciales: chicos, visibles solo cuando se necesitan, y con estado explícito.** Los estudios de compañeros XR encuentran preferencia por entidades pequeñas, cercanas a la cabeza/hombro, con visibilidad controlable; un agente esférico flotante a ~1,5 m con señales multimodales redujo errores ~30%. ([Immersive AI Companions, DIS 2026](https://dl.acm.org/doi/full/10.1145/3800645.3812948), [Prompting an Embodied AI Agent, CHI 2025](https://doi.org/10.1145/3706598.3713110), [Virtual Agents for AR, CHI 2019](https://doi.org/10.1145/3290605.3300511))
- **Notificaciones: periféricas, agrupadas y respetuosas del nivel de involucramiento.** La investigación muestra que las interrupciones se perciben peor cuanto mayor es la carga de la tarea; un ícono en periferia con contador suele ser mejor que el contenido completo. ([Hsieh et al., CHI 2020](https://dl.acm.org/doi/10.1145/3313831.3376228))
- **PICO Space Pro (2026) confirma el rumbo pero muestra fricciones:** latencia al arrastrar ventanas por anti-shake, pinch-scroll "no del todo fluido" y presión de render con 4–5 ventanas abiertas `[anécdota de reseñas]`. ([OFweek](https://wearable.ofweek.com/2026-12/ART-8330-5011-30714885.html), [anzhuo](https://www.anzhuo.cn/news/p_69008), [AIPick](https://aipick.news/en/story/1e53c113-fc9f-4f35-b5e9-d613555cd7af))
- **Para Spatial Workspace la diferenciación no está en copiar ventanas, sino en:** (a) el carrusel de tarjetas en arco a Z constante, (b) un orbe-agente on-demand con estados y señalización espacial, y (c) flujos de archivos/terminal con tipografía y contraste pensados para lectura prolongada.

---

## 2. Apps y patrones en PICO Store / PICO OS (2025–2026)

### 2.1 Qué se está usando

La tienda china ([store.picoxr.com/cn](https://store.picoxr.com/cn), consultada 2026-12-22) muestra una mezcla de video, sociales y productividad: **互联 (Connect)**, **WPS Office**, **PICO TV**, **爱奇艺XR (iQIYI XR)**, **抖音XR (Douyin XR)**, **Vibe Lab**, **JigSpace**, **ShapesXR**, **Thru3D**, **4XVR**, **Depthray**, **Reality Office**, **Reality NAS Player** y **Paper_Tracker**. El catálogo global de PICO 4 Ultra ([vr180g.com](https://vr180g.com/pico/pico4ultralist.php?l=en), actualizado 2025-12-21) lista **YouTube VR, TikTok, Wolvic, Immersed, Virtual Desktop, DeoVR, 4XVR, ShapesXR, Gravity Sketch, Wave, AnExplorer (file manager), Harbor Reader, BIM VR y Hololight Space**. PICO mismo destaca Immersed y Wave como apps de terceros clave para productividad y social ([PICO blog](https://www.picoxr.com/global/blog/vr-apps-for-pico-headset)).

Patrón de categorías: **video/multimedia domina**, social crece (TikTok, VRChat, Douyin XR), y productividad existe pero en apps de nicho (oficina, streaming de PC, CAD/BIM, visores 3D). Los visores de video y los file managers son los más numerosos.

### 2.2 Fricciones que reporta la comunidad

- **Aviso de carga de render:** con 4–5 ventanas abiertas en un entorno inmersivo, el sistema sugiere cerrar apps. ([OFweek](https://wearable.ofweek.com/2026-12/ART-8330-5011-30714885.html))
- **Pinch-scroll y arrastre de ventanas:** falta de fluidez y algún toque accidental; el arrastre de UI tiene latencia notoria por el algoritmo anti-shake. ([OFweek](https://wearable.ofweek.com/2026-12/ART-8330-5011-30714885.html), [AIPick](https://aipick.news/en/story/1e53c113-fc9f-4f35-b5e9-d613555cd7af))
- **VST con estela al girar rápido la cabeza**, aunque con latencia baja (oficial <10 ms). ([OFweek](https://wearable.ofweek.com/2026-12/ART-8330-5011-30714885.html))
- **Menú de palma que se activa por accidente** en una app de creación; los devs subieron el umbral a "altura de hombro". ([Laan Labs](http://labs.laan.com/blogs/airdraw-airscan-pico-space-pro))
- **El headset sigue manos o mandos, no ambos a la vez** en esa misma app: obliga a elegir un modo de entrada. ([Laan Labs](http://labs.laan.com/blogs/airdraw-airscan-pico-space-pro))

> Estas son observaciones de reseñas puntuales; no deben generalizarse a todo PICO OS 6. Los propios reseñadores dicen que PICO prometió mejoras en una actualización de diciembre. `[no verificado: estado de esa mejora]`

### 2.3 Los premios de la tienda

La comunidad organizó los **2025 PICO Store Annual Awards** con votación hasta el 31/12/2025 ([PICO Community](https://community.picoxr.com/eu/topic/7579584972856492085), consultado 2026-12-22). La página consultada no lista ganadores; `[no verificado]` el nombre de los premiados.

### 2.4 Interacciones que define PICO OS 6

- **Shared Space:** varias apps coexisten; el sistema distribuye eventos y las apps no leen el input crudo de sensores. **Full Space:** una app domina la escena. ([PICO OS 6 overview](https://developer.picoxr.com/document/discover/pico-os-6-overview/))
- **Tres modos de entrada:** ojos+manos, mando+moción, teclado/ratón/periféricos ([PICO Design](https://developer.picoxr.com/design/)).
- **Interacción natural directa e indirecta:** tocar el contenido (poke) o mirar + pinchar (gaze-pinch). El estado de mirada es privado: la app solo recibe el evento al confirmar con pinch. ([PICO Web Interaction](https://developer.picoxr.com/document/web/interaction/), [Motion-based interaction](https://developer.picoxr.com/document/spatial-design/motion-based-interaction/))
- **Contenedores espaciales:** Stage, Planar WindowContainer y Volumetric WindowContainer; la documentación de Spatial SDK explica que en Full Space una app puede tener Stage + varios WindowContainers. ([PICO Spatial containers](https://developer.picoxr.com/document/spatial-sdk/learn-about-spatial-containers-and-space-states/))

---

## 3. Comparación de sistemas espaciales

| Dimensión | PICO OS 6 | Meta Horizon OS | Apple visionOS | Android XR |
|---|---|---|---|---|
| Modelo de espacio | Shared Space + Full Space ([ref](https://developer.picoxr.com/document/discover/pico-os-6-overview/)) | Home / varias ventanas + apps inmersivas | Shared Space + Full Space ([ref](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)) | Home Space + Full Space ([ref](https://developer.android.com/design/ui/xr/guides/spatial-ui)) |
| Unidad base de UI | Ventana planar / volumétrica ([ref](https://developer.picoxr.com/document/spatial-design/window/)) | Ventana 2D + paneles ([ref](https://developers.meta.com/horizon/design/windows)) | Ventana, volumen, Full Space ([ref](https://developer.apple.com/design/human-interface-guidelines/windows)) | Panel espacial + orbiters ([ref](https://developer.android.com/design/ui/xr/guides/spatial-ui)) |
| Ubicación por defecto | 1,75 m, escala dinámica | Espacial alrededor del usuario; snapping a paredes | Relativa a la persona; escala dinámica | Centro a 1,75 m, 5° bajo el nivel de ojos, 41° FOV |
| Controles de ventana | Barra/gestión del sistema; dock global reportado `[anécdota]` | Manija de agarre + control bar; Window Manager ([ref](https://www.uploadvr.com/quests-latest-ptc-overhauls-window-management-brings-back-classic-home-environments/)) | Barra inferior + ornaments ([ref](https://developer.apple.com/design/human-interface-guidelines/ornaments)) | Orbiters anclados a paneles |
| Input primario | Ojos+pinch; mandos; teclado/ratón | Manos, mandos, gaze en gafas | Ojos+gesto (pinch/tap) | Manos, mandos, teclado |
| Manos | Directo (poke) e indirecto (gaze-pinch) | Poke, pinch; ISDK | Look + tap/pinch; foco ocular | Poke, pinch |
| Passthrough | Color VST, foco por mirada en Space Pro | Color MR | Passthrough + Digital Crown | Passthrough en Full Space |
| Voz | Doubao integrado (China) `[ver: prensa]` | Meta AI, Voice SDK | Siri, voz a texto | Asistente Google, voz |
| Accesibilidad | PXRC de hand tracking; sin checklist público equivalente completo `[no verificado]` | Checklist VRC recomendado ([ref](https://developers.meta.com/horizon/design/accessibility-checklist)) | VoiceOver, Switch Control, Dwell, Head Pointer ([ref](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)) | TalkBack, captions, dwell, inversión de color ([ref](https://developer.android.com/design/ui/xr/guides/get-started)) |

**Convergencias:** ventanas flotantes con barra de control, espacio compartido vs. inmersivo, escala dinámica con la distancia, gaze+pinch como input de baja fricción, tipografía y targets grandes, y un nivel de "sistema" que dibuja la UI fuera de las apps.

**Diferencias clave:** Apple pone el foco en la privacidad de la mirada y el *ornament* como capa de controles fuera de la ventana; Meta prioriza barra de control y Window Manager, y en 2.9 eliminó el dock fijo; Android XR formaliza *orbiters* con niveles de elevación Z; PICO ofrece contenedores Stage/Window/Volume y en Space Pro apuesta a un dock global más la integración de Doubao. La crítica de heise señala que PICO OS 6 se inspira visualmente en visionOS ([heise, 2026-03-02](https://www.heise.de/en/news/Following-Apple-s-Pico-announces-spatial-operating-system-and-premium-VR-headset-11195323.html)).

---

## 4. Reglas UX/XR basadas en evidencia

### 4.1 Legibilidad de texto

- **Medir en ángulo.** Mínimo 0,35–0,4°; cómodo 0,6–0,75° a 2 m (Microsoft). A 45 cm, mínimo 0,4–0,5° y cómodo 0,65–0,8° ([MS Typography](https://learn.microsoft.com/en-us/windows/mixed-reality/design/typography)).
- **Referencias académicas.** Dingler et al. hallaron altura de cuerpo preferida de 41 dmm (~2,3°) y mayúsculas de 32 dmm (~1,8°), con distancia ideal ~3 m ([paper](https://kaikunze.de/papers/pdf/dingler2018vr.pdf)). Solum recomienda 21–23 dmm cómodo y 14–16 dmm mínimo; Dingler 1,8°; Kojic 17 dmm; resumen en [Virtual Visus](https://dl.gi.de/server/api/core/bitstreams/52a2f982-9bc4-473b-9211-f7a1e5296ac6/content).
- **No bajar de 30 arcmin (0,5°)** si se espera velocidad de lectura normal: por debajo, la velocidad cae significativamente ([Novotny et al. 2024](https://vis.cs.brown.edu/docs/pdf/Novotny-2024-ETR.pdf)).
- **La resolución del headset cambia el óptimo.** A mayor resolución, menor tamaño de fuente óptimo; las guías deben revalidarse por dispositivo ([Frontiers 2023](https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2023.1243387/full)).
- **Regla práctica para Spatial Workspace:** texto base ≥0,6–0,7° de altura angular; títulos ≥1,2°; a 1,75 m eso es ~18–22 mm de altura de cuerpo para el texto base.

### 4.2 Zona segura de FOV

- PICO: central ±33,5° H / ±20° V; máximo ±42° / ±22,5° ([PICO Design Guide](https://developer.picoxr.com/document/spatial-design/)).
- Android XR: centro 41°, altura 5° bajo los ojos, a 1,75 m ([Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui)).
- Apple: centrar lo importante, no anclar a la cabeza, evitar movimiento o contraste alto en periferia ([Apple Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)).
- **Regla:** lo accionable en el cono central; lo secundario (estado, notificaciones) en periferia; nunca obligar a girar la cabeza para una acción frecuente.

### 4.3 Confort visual y profundidad

- Mantener la UI interactiva en una banda de Z estrecha; los cambios frecuentes de foco cuestan fatiga ([Apple](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)).
- Evitar conflictos de oclusión/estereopsis entre UI y video 3D; cuando haya solape, alinear profundidades o aclarar el fondo ([Depth Conflict Reduction, CHI 2018](https://doi.org/10.1145/3173574.3173638)).
- Los conflictos de vergencia-acomodación son omnipresentes; el contenido detrás de la pantalla y cerca del borde es más incómodo ([Zone of comfort](https://pmc.ncbi.nlm.nih.gov/articles/PMC3369815/), [ARVO JOV 2022](https://jov.arvojournals.org/article.aspx?articleid=2784190)).
- PICO pide que el contenido 3D dentro de una ventana planar quede a la misma profundidad que la ventana para evitar fatiga de foco ([PICO Window](https://developer.picoxr.com/document/spatial-design/window/)).

### 4.4 Ergonomía de input

- **Gorilla arm:** sostener el brazo extendido cansa; los virtual tours con control por posición del móvil fueron criticados por "gorilla arm" y mareo ([NN/g virtual tours](https://www.nngroup.com/articles/virtual-tours/)).
- **Midas touch:** densidad + temblor = selecciones accidentales; separar objetivos y agrandar targets ([Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/)).
- **Dwell:** útil como accesibilidad, pero con tiempo configurable y confirmación ([Apple Dwell Control](https://support.apple.com/guide/apple-vision-pro/perform-actions-with-your-eyes-tan0ba69a1f1/visionos)).
- **Targets:** 60 pt de área mínima para ojos en Apple; 56 dp óptimo en Android XR con affordance de 48 dp ([Apple Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes), [Android XR visual design](https://developer.android.com/design/ui/xr/guides/visual-design)).
- **Preferir pinch de índice+pulgar** para precisión; el resto de dedos baja la exactitud ([Meta Gesture Design](https://developers.meta.com/horizon/design/hands-gesture-design)).
- **Feedback audiovisual en cada gesto:** sin háptica, es la única confirmación ([Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/)).

### 4.5 Notificaciones

- Cuanto más absorbente la tarea, más disruptiva se percibe la notificación; conviene ícono periférico + contador y reservar el contenido completo para pausas ([Hsieh et al., CHI 2020](https://dl.acm.org/doi/10.1145/3313831.3376228)).
- Ubicación: HUD, on-body, flotante o in-situ cambian la percepción según tarea y entorno ([Notification in VR, 2019](https://doi.org/10.1145/3311350.3347190)); la colocación adaptativa por mirada mejora visibilidad sin aumentar intrusión percibida ([Entertainment Computing 2025](https://doi.org/10.1016/j.entcom.2025.100993)).
- Modalidades: combinar audio+visual rinde mejor que canales únicos; evitar reutilizar la misma modalidad que la app (vibración del juego vs. vibración del aviso) ([NotifiVR](https://doi.org/10.1109/tvcg.2018.2793698)).

### 4.6 Agentes IA / avatares espaciales

- **Miniatura mejor que humano tamaño real:** usuarios prefirieron el agente encarnado pequeño por menor uncanny y más relación ([Virtual Agents for AR, CHI 2019](https://doi.org/10.1145/3290605.3300511)).
- **Visibilidad on-demand:** participantes describieron la presencia constante como clutter, cansadora o incómoda; prefieren aparición contextual y opacidad ajustable ([Immersive AI Companions, DIS 2026](https://dl.acm.org/doi/full/10.1145/3800645.3812948)).
- **Señalización multimodal:** giro de cabeza + discos pulsantes bajo objetos referidos permitió evitar errores ~30% y aumentó confianza y satisfacción ([CHI 2025](https://doi.org/10.1145/3706598.3713110)).
- **Estado explícito:** idle / listening / processing / expressing debe verse (ícono de micrófono, spinner, etc.) ([CHI 2025](https://doi.org/10.1145/3706598.3713110)).
- **Entrada plausible al FOV:** la forma de aparecer afecta presencia social y co-presencia; el teletransporte brusco es peor ([IEEE TVCG 2025](https://www.computer.org/csdl/journal/tg/2025/11/11192593/2aw45J1wr7O)).

### 4.7 Audio espacial

- Espacializar la UI, los indicadores visuales y la voz de agentes encarnados; usar atenuación por distancia cuando la distancia comunique algo ([Microsoft spatial sound](https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-sound-design)).
- La localización humana es imperfecta: puede haber confusión frontal-trasera y entre fuentes cercanas; el efecto ventrílocuo permite reubicar el audio para desambiguar ([Auptimize, UIST 2024](https://dl.acm.org/doi/10.1145/3654777.3676424)).
- El head tracking es indispensable para que el audio quede anclado al mundo ([Meta spatial audio](https://developers.meta.com/horizon/design/spatial_audio)).

### 4.8 Passthrough / MR

- Usar anclajes al mundo real (piso, mesa, pared) cuando el contenido deba "vivir" en el entorno; el anclaje solo aplica en passthrough en Android XR ([Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui)).
- Evitar geometría por encima de 0,9 m a menos de 1,5 m de la persona: genera conflictos de profundidad con la UI ([Android XR environments](https://developer.android.com/design/ui/xr/guides/environments)).
- Mantener objetos a ≥1 m y ofrecer rango tonal seguro para no fatigaron la vista.

### 4.9 Accesibilidad

- Soportar sentado, parado y reclinado; acciones con una mano, voz o mirada; no exigir gestos de dos manos ([Material XR accessibility](https://m3.material.io/foundations/xr/design/accessibility)).
- Subtítulos a ~1 m o la mitad de la distancia del contenido lejano, en el 40° de FOV, movibles y sin tapar la tarea ([Meta Accessibility](https://developers.meta.com/horizon/design/accessibility)).
- Requisitos XR de W3C: subtítulos personalizables, reflow de texto, alternativas no visuales ([W3C XAUR](https://www.w3.org/TR/xaur)).

---

## 5. Qué NO copiar

| Patrón | Por qué evitarlo | Fuente |
|---|---|---|
| Menús anclados a la muñeca en movimiento | La mano activa se mueve y la otra falla al tocar | [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/) |
| Scrollbars 2D tradicionales | El pinch-drag es difícil; la gente intenta swipe con índice | [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/) |
| Layouts que cambian en hover | El botón se mueve bajo el dedo → press accidental | [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/) |
| Gaze + raycast simultáneos | Dos modos de puntería compiten y confunden | [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/) |
| Anclar la UI a la cabeza | Sensación de encierro, incomodidad, menos estabilidad | [Apple](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) |
| Texto con profundidad/relieve excesivo | Dificulta la lectura y cansa | [Apple](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) |
| Muchos orbiters / controles flotantes | Fatiga de contenido y sobrecarga | [Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui) |
| Abrir ventanas nuevas por defecto | Clutter y navegación confusa | [Apple](https://developer.apple.com/design/human-interface-guidelines/windows) |
| Agente IA visible permanentemente | Clutter, cansancio, sensación de vigilancia | [DIS 2026](https://dl.acm.org/doi/full/10.1145/3800645.3812948) |
| Notificaciones en el centro del FOV mientras hay tarea | Tapan el contenido y rompen presencia | [Hsieh 2020](https://dl.acm.org/doi/10.1145/3313831.3376228) |
| Reutilizar la vibración del juego para avisos del sistema | Ambigüedad de canal | [NotifiVR](https://doi.org/10.1109/tvcg.2018.2793698) |
| Depender de una sola modalidad (solo audio o solo visual) | Excluye sordera, baja visión o entornos ruidosos | [Meta accesibilidad](https://developers.meta.com/horizon/design/accessibility) |

---

## 6. Backlog de oportunidades para Spatial Workspace

**Leyenda de impacto/esfuerzo:** Alto / Medio / Bajo. **Riesgo de confort:** probabilidad de fatiga visual, vergencia o brazo cansado.

| # | Oportunidad | Superficie | Evidencia | Impacto | Esfuerzo | Riesgo |
|---|---|---|---|---|---|---|
| 1 | Barra de control contextual por ventana (cerrar, minimizar, mover, anclar, seguirme) en el borde inferior, nunca sobre el contenido | Paneles/ventanas, dock | [Meta Windows](https://developers.meta.com/horizon/design/windows), [Apple ornaments](https://developer.apple.com/design/human-interface-guidelines/ornaments) | Alto | Medio | Bajo |
| 2 | Dock como "lanzador + estado", no como contenedor permanente de todas las apps; colapsable y en la mitad inferior | Dock | [Meta 2.9 eliminó el dock](https://www.uploadvr.com/quests-latest-ptc-overhauls-window-management-brings-back-classic-home-environments/) | Alto | Medio | Bajo |
| 3 | Carrusel de tarjetas en arco curvo a profundidad constante, con snap y 5–7 ítems visibles | Carrusel | [Android XR curved rows](https://developer.android.com/design/ui/xr/guides/spatial-ui), [Apple depth](https://developer.apple.com/design/human-interface-guidelines/spatial-layout) | Alto | Medio | Bajo |
| 4 | Modo "mazo" (stack) para agrupar tarjetas/ventanas y ciclar tocando la parte superior | Carrusel, paneles | [Horizon OS 2.9](https://www.uploadvr.com/quests-latest-ptc-overhauls-window-management-brings-back-classic-home-environments/) | Medio | Medio | Bajo |
| 5 | Anclaje a superficies reales + botón de recentrado rápido (long-press) | Paneles | [PICO reseña](https://www.anzhuo.cn/news/p_69008), [Meta wall snapping](https://mixed-news.com/en/horizon-os-2-9-quest-window-anchor-removed-wall-snapping-rollout) | Alto | Medio | Bajo |
| 6 | Menú de palma (palm menu) con umbral de activación por altura/pose, no por proximidad | Paneles, dock | [Laan Labs](http://labs.laan.com/blogs/airdraw-airscan-pico-space-pro) | Medio | Bajo | Bajo |
| 7 | Selección remota gaze+pinch y directa poke, sin mezclar ambas en el mismo target; hover claro | Paneles, carrusel | [PICO](https://developer.picoxr.com/document/spatial-design/motion-based-interaction/), [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/) | Alto | Medio | Medio |
| 8 | Feedback audiovisual obligatorio en cada gesto (halo, sonido espacializado del punto tocado) | Transversal | [Meta](https://developers.meta.com/vr/design/hands-ui-best-practices/), [MS audio](https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-sound-design) | Alto | Bajo | Bajo |
| 9 | Orbe-agente pequeño (~10–20 cm), a ~1,5 m y dentro de 30° del frente, con seguimiento suave y límites 0,5–2 m | Orbe-agente | [CHI 2025](https://doi.org/10.1145/3706598.3713110), [CHI 2019](https://doi.org/10.1145/3290605.3300511) | Alto | Medio | Medio |
| 10 | Estados visibles del orbe: idle, escuchando (mic), procesando (spinner), expresando (giro de cabeza/señales) | Orbe-agente | [CHI 2025](https://doi.org/10.1145/3706598.3713110) | Alto | Bajo | Bajo |
| 11 | Visibilidad on-demand y opacidad ajustable del agente; "dormir" cuando no se usa | Orbe-agente | [DIS 2026](https://dl.acm.org/doi/full/10.1145/3800645.3812948) | Alto | Bajo | Bajo |
| 12 | Señalización espacial: discos pulsantes bajo objetos referidos y mirada del agente al target | Orbe-agente, Agent Studio | [CHI 2025](https://doi.org/10.1145/3706598.3713110) | Alto | Medio | Bajo |
| 13 | Entrada/salida plausible del agente (fundido, materialización) en vez de teletransporte | Orbe-agente | [IEEE TVCG 2025](https://www.computer.org/csdl/journal/tg/2025/11/11192593/2aw45J1wr7O) | Medio | Bajo | Bajo |
| 14 | Side Chat como panel lateral a Z constante, con texto ≥0,6–0,7° y sin tapar el centro | Agent Studio / Side Chat | [MS Typography](https://learn.microsoft.com/en-us/windows/mixed-reality/design/typography), [PICO FOV](https://developer.picoxr.com/document/spatial-design/) | Alto | Medio | Bajo |
| 15 | Notificaciones periféricas agrupadas con contador; contenido completo solo al pausar | Transversal | [Hsieh 2020](https://dl.acm.org/doi/10.1145/3313831.3376228) | Alto | Bajo | Bajo |
| 16 | Dioramas/mapas anclados a mesa, escala controlable, base a ≥1 m y sin geometría sobre 0,9 m cerca | Mapas/dioramas | [Android XR env](https://developer.android.com/design/ui/xr/guides/environments) | Medio | Alto | Medio |
| 17 | Visor de archivos/terminal en ventana grande (≥1280×720 dp), tipografía ≥14 dp y alto contraste | Archivos/terminal | [PICO Window](https://developer.picoxr.com/document/spatial-design/window/), [Android XR](https://developer.android.com/design/ui/xr/guides/spatial-ui) | Alto | Medio | Bajo |
| 18 | Modo accesible: una mano, voz, dwell configurable y subtítulos movibles | Transversal | [Material XR](https://m3.material.io/foundations/xr/design/accessibility), [Apple Dwell](https://support.apple.com/guide/apple-vision-pro/perform-actions-with-your-eyes-tan0ba69a1f1/visionos) | Alto | Medio | Bajo |

**Prioridad sugerida (impacto alto / esfuerzo bajo):** #8, #10, #11, #15, #17. **Apuestas de diferenciación:** #3 (carrusel curvo), #9–#12 (orbe con presencia y señalización), #14 (Side Chat legible).

---

## 7. Fuentes consultadas

Todas consultadas el **2026-12-22**, salvo indicación de fecha de publicación.

**PICO**
- PICO OS 6 Overview: https://developer.picoxr.com/document/discover/pico-os-6-overview/
- PICO Design Guide: https://developer.picoxr.com/document/spatial-design/
- PICO Window: https://developer.picoxr.com/document/spatial-design/window/
- Motion-based interaction: https://developer.picoxr.com/document/spatial-design/motion-based-interaction/
- PICO Spatial UI: https://developer.picoxr.com/document/spatial-ui/
- Web Interaction: https://developer.picoxr.com/document/web/interaction/
- Spatial containers & space states: https://developer.picoxr.com/document/spatial-sdk/learn-about-spatial-containers-and-space-states/
- PICO Design landing: https://developer.picoxr.com/design/
- PICO OS 6 developer page: https://developer.picoxr.com/pico-os-6/
- PXRC app review: https://developer.picoxr.com/document/distribute/app-review-overview
- PICO Store (CN): https://store.picoxr.com/cn
- PICO 4 Ultra global app list (actualizado 2025-12-21): https://vr180g.com/pico/pico4ultralist.php?l=en
- PICO Community, 2025 Store Awards (2025-12-08): https://community.picoxr.com/eu/topic/7579584972856492085
- PICO blog sobre apps: https://www.picoxr.com/global/blog/vr-apps-for-pico-headset

**Prensa PICO Space Pro / OS 6**
- VR.org, launch (2026-12-02): https://vr.org/articles/pico-space-pro-china-launch-15999-yuan-264-grams-no-us-date-2026
- VR.org, ficha (actualizada 2026-12-21): https://vr.org/pico-space-pro
- OFweek, review (2026-12-03): https://wearable.ofweek.com/2026-12/ART-8330-5011-30714885.html
- anzhou, review (2026-12-15): https://www.anzhuo.cn/news/p_69008
- AIPick, hands-on (2026-12-04): https://aipick.news/en/story/1e53c113-fc9f-4f35-b5e9-d613555cd7af
- Laan Labs, dev blog (2026-11-29): http://labs.laan.com/blogs/airdraw-airscan-pico-space-pro
- heise, OS 6 announcement (2026-03-02): https://www.heise.de/en/news/Following-Apple-s-Pico-announces-spatial-operating-system-and-premium-VR-headset-11195323.html

**Apple**
- Designing for visionOS: https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos
- Spatial layout: https://developer.apple.com/design/human-interface-guidelines/spatial-layout
- Windows: https://developer.apple.com/design/human-interface-guidelines/windows
- Ornaments: https://developer.apple.com/design/human-interface-guidelines/ornaments
- Eyes: https://developer.apple.com/design/human-interface-guidelines/eyes
- Dwell Control: https://support.apple.com/guide/apple-vision-pro/perform-actions-with-your-eyes-tan0ba69a1f1/visionos
- visionOS 27 updates (2026-11-09): https://support.apple.com/en-us/149067
- visionOS: https://www.apple.com/os/visionos

**Meta**
- Hands UI best practices: https://developers.meta.com/vr/design/hands-ui-best-practices/
- Hands onboarding: https://developers.meta.com/vr/design/hands-onboarding-best-practices/
- Gesture design: https://developers.meta.com/horizon/design/hands-gesture-design
- Windows: https://developers.meta.com/horizon/design/windows
- Spatial audio: https://developers.meta.com/horizon/design/spatial_audio
- Audio: https://developers.meta.com/vr/design/audio
- Accessibility: https://developers.meta.com/horizon/design/accessibility
- Accessibility checklist: https://developers.meta.com/horizon/design/accessibility-checklist
- Quest release notes (2026-10-19): https://about.meta.com/help/quest/articles/whats-new/release-notes
- UploadVR, Horizon OS 2.9 (2026-10-05): https://www.uploadvr.com/quests-latest-ptc-overhauls-window-management-brings-back-classic-home-environments/
- UploadVR, Horizon OS 2.10 (2026-11-06): https://www.uploadvr.com/quests-latest-ptc-brings-streamlined-interface-theater-environment/
- Mixed-News, wall snapping (2026-10-21): https://mixed-news.com/en/horizon-os-2-9-quest-window-anchor-removed-wall-snapping-rollout

**Google / Android XR**
- Spatial UI: https://developer.android.com/design/ui/xr/guides/spatial-ui
- Visual design: https://developer.android.com/design/ui/xr/guides/visual-design
- Environments: https://developer.android.com/design/ui/xr/guides/environments
- Get started (2025-12-08): https://developer.android.com/design/ui/xr/guides/get-started
- Material Design XR accessibility: https://m3.material.io/foundations/xr/design/accessibility

**Microsoft**
- Typography: https://learn.microsoft.com/en-us/windows/mixed-reality/design/typography
- Spatial sound design: https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-sound-design

**Investigación / artículos**
- Dingler et al. 2018, VR Reading UIs: https://kaikunze.de/papers/pdf/dingler2018vr.pdf
- Novotny et al. 2024: https://vis.cs.brown.edu/docs/pdf/Novotny-2024-ETR.pdf
- Virtual Visus 2021: https://dl.gi.de/server/api/core/bitstreams/52a2f982-9bc4-473b-9211-f7a1e5296ac6/content
- Frontiers in Virtual Reality 2023: https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2023.1243387/full
- Shibata et al. 2011, Zone of comfort: https://pmc.ncbi.nlm.nih.gov/articles/PMC3369815/
- ARVO JOV 2022: https://jov.arvojournals.org/article.aspx?articleid=2784190
- CHI 2018, Depth conflict reduction: https://doi.org/10.1145/3173574.3173638
- Notification in VR 2019: https://doi.org/10.1145/3311350.3347190
- NotifiVR: https://doi.org/10.1109/tvcg.2018.2793698
- Hsieh et al., CHI 2020: https://dl.acm.org/doi/10.1145/3313831.3376228
- Dynamic notification placement 2025: https://doi.org/10.1016/j.entcom.2025.100993
- Virtual Agents for AR, CHI 2019: https://doi.org/10.1145/3290605.3300511
- Immersive AI Companions, DIS 2026: https://dl.acm.org/doi/full/10.1145/3800645.3812948
- Prompting an Embodied AI Agent, CHI 2025: https://doi.org/10.1145/3706598.3713110
- Entering Your Space, IEEE TVCG 2025: https://www.computer.org/csdl/journal/tg/2025/11/11192593/2aw45J1wr7O
- Auptimize, UIST 2024: https://dl.acm.org/doi/10.1145/3654777.3676424
- NN/g, usability heuristics applied to VR (2021-07-11): https://www.nngroup.com/articles/usability-heuristics-virtual-reality/
- NN/g, virtual tours: https://www.nngroup.com/articles/virtual-tours/
- W3C XR Accessibility User Requirements: https://www.w3.org/TR/xaur

**Limitaciones:** los reviews de Space Pro son experiencias individuales (`[anécdota]`); los ganadores de los PICO Store Awards 2025 no pudieron confirmarse (`[no verificado]`); la disponibilidad global de PICO OS 6 fuera de China no está confirmada a la fecha (`[no verificado]`).
