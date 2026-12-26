# Fuente: https://developer.picoxr.com/document/discover/pico-os-6-overview/
# Fecha de consulta: 2026-12-22

GeneralDiscover

[Overview](https://developer.picoxr.com/document/discover/overview/)

PICO OS 6 Overview: General Spatial Computing

About VR, MR, and AR

About XR

6 DoF & 3 DoF

Standalone & PC VR

PICO devices

Spatial app types

Development resources

PICO developer tools

PICO-Developer Platform Services

PICO Space Pro & PICO OS 6 frequently asked questions

PICO OS 6 Overview: General Spatial Computing

As XR devices continue to advance in display, sensing, and computational capabilities, spatial computing is no longer just synonymous with ΓÇ£immersive experiences.ΓÇ¥ It is becoming a broader computing paradigm: digital content is no longer confined to isolated virtual spaces running independently, but instead integrates naturally into the physical environment. Users interact with content in space through intuitive actions, while the system coordinates these interactions under a unified set of rules ΓÇö making transitions between multitasking workflows and immersive experiences more fluid.ΓÇï

In PICO OS 6, we refer to this comprehensive system-level capability as General Spatial Computing.ΓÇï

The key to General Spatial Computing does not lie in any single application form or specific engine capability. Rather, it lies in the operating system establishing a unified spatial rendering and runtime mechanism. Under this mechanism, both 2D and 3D content from different applications can be presented, managed, and interacted with consistently within the same spatial framework.ΓÇï

Unified renderingΓÇï

In PICO OS 6, the foundation of General Spatial Computing is the PICO Spatial Engine. It is not only a runtime environment built on a Unified Rendering framework, but also a core system-level capability that enables the transition from "single-task immersive applications" to "multi-application spatial collaboration".ΓÇï

The PICO Spatial Engine provides a built-in unified rendering service that centrally manages all application rendering tasks at the system level. Through this centralized scheduling and control, technical processes involving sensitive user data are no longer delegated to individual applications, safeguarding user privacy by design.ΓÇï

At the same time, applications are no longer required to independently allocate rendering buffers or maintain separate graphics pipelines. All resource scheduling and layer management are coordinated by the system. This reduces overall system overhead and improves runtime efficiency. Because rendering is centrally managed under a unified spatial model, the system can reason about spatial relationships across applications as a whole. At the layer composition stage, this results in more accurate depth ordering and occlusion handling, maintaining visual consistency and comfort even when multiple applications are active.ΓÇï

Spatial app and app typesΓÇï

In PICO OS 6, the definition of a Spatial App follows principles of openness and compatibility.ΓÇï

From a broad perspective, any application capable of presenting content in space and supporting interaction can be considered a spatial app. From a professional technical standpoint, however, the term specifically refers to applications that deeply integrate with the PICO Spatial Engine and fully leverage its spatial capabilities to construct their experiences.ΓÇï

Based on the shared system foundation provided by the PICO Spatial Engine, traditional OpenXR and WebXR applications can coexist seamlessly with native applications built using the Kotlin-based Spatial SDK. Each approach serves different strengths, together forming a development ecosystem that combines multi-platform compatibility with deep system integration.ΓÇï

By relying on the standardized capabilities encapsulated by the engine, developers can focus on core business logic and experience innovation. Within the unified spatial computing framework, the ecosystem enables capability collaboration and continuous evolution.ΓÇï

Two spatial modes: Shared Space and Full SpaceΓÇï

To allow ΓÇ£multitasking spatial usageΓÇ¥ and ΓÇ£immersive focused experiencesΓÇ¥ to coexist within the same system, PICO OS 6 abstracts spatial usage into two spatial modes:ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Shared Space ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Full SpaceΓÇï

ΓÇï

Shared Space is the systemΓÇÖs default mode and is conceptually similar to a traditional desktop environment. Multiple applications can coexist within the same spatial environment and be displayed and used simultaneously.ΓÇï

To prevent interaction conflicts and protect user privacy, interactions in Shared Space are centrally managed by the Spatial Engine's interaction system and distributed in the form of events. Applications typically do not directly access low-level raw input data from controllers or interaction devices.ΓÇï

Full Space is conceptually closer to a ΓÇ£full-screenΓÇ¥ experience. In this mode, a single application dominates the current spatial experience, making it suitable for scenarios requiring higher immersion or greater interaction freedom.ΓÇï

When necessary, the system transitions the application into the appropriate runtime environment (such as OpenXR or WebXR). Subject to permissions, applications may also gain access to lower-level and more flexible interaction capabilities in Full Space to support more customized experiences.ΓÇï

Spatial container: WindowContainer and StageΓÇï

In PICO OS 6, ΓÇ£spaceΓÇ¥ does not directly host content as an abstract concept. Instead, content is organized through clearly defined hosting mechanisms. The system provides two primary spatial containers:ΓÇï

- WindowContainerΓÇï

- StageΓÇï

All visible and interactive content exists within one of these two container types.ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| Shared SpaceΓÇï | | ΓÇï | Full SpaceΓÇï |
| ΓÇï ΓÇïΓÇïΓÇï ΓÇï Planar Window ContainerΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï Volumetric Window ContainerΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï StageΓÇï | |

ΓÇï

WindowContainer is the most common content hosting mechanism in space. It emphasizes shareability, manageability, and clear boundaries.ΓÇï

It can exist in both Shared Space and Full Space, and provides system-level management capabilities such as closing, minimizing, and resizing, ensuring clarity and order in multitasking spatial usage.ΓÇï

To accommodate different content forms, WindowContainer offers two presentation styles:ΓÇï

- Planar ΓÇö more suitable for traditional 2D information displayΓÇï

- Volumetric ΓÇö more suitable for content emphasizing 3D presentation and spatial presenceΓÇï

Although their presentation styles differ, they follow the same system-level rules. The distinction primarily lies in visual representation and spatial occupancy.ΓÇï

Stage is designed for more immersive and unconstrained spatial experiences. It is used to host content without explicit boundaries or with stronger 3D environmental expression.ΓÇï

When an application displays a Stage, the system enters Full Space. When exiting Full Space, the Stage is automatically closed.ΓÇï

At the same time, multiple WindowContainers can still be attached within a Stage. This allows immersive scene-based experiences and window-based content to coexist within a single application flow, rather than forcing a choice between the two.ΓÇï

Next

About VR, MR, and AR

σà│Θù¡

[Unified rendering](https://developer.picoxr.com/document/discover/pico-os-6-overview/#2bcf2b29)

[Spatial app and app types](https://developer.picoxr.com/document/discover/pico-os-6-overview/#779b8ba1)

[Two spatial modes: Shared Space and Full Space](https://developer.picoxr.com/document/discover/pico-os-6-overview/#207fa011)

[Spatial container: WindowContainer and Stage](https://developer.picoxr.com/document/discover/pico-os-6-overview/#e86ec660)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


