# Fuente: https://developer.picoxr.com/document/discover/xr-devices/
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

PICO devices

Two main types of XR hardware:ΓÇï

- VR/MR Head-Mounted Displays (HMDs, the mainstream development platform)ΓÇï

- AR GlassesΓÇï

ΓÇï

HMD includes the following types:ΓÇï

- Standalone VR/MR (the mainstream development platform)ΓÇï

- PC VR (Tethered VR)ΓÇï

- Mobile VRΓÇï

ΓÇï

Although true XR requires a new generation of hardware, traditional hardware also has some XR compatibilities, including:ΓÇï

- Mobile AR (including Web AR): Utilizing the sensors (camera, LIDAR, gyroscope, GPS) of certain mobile phone models and 2D screens, AR effects can be achieved (technically speaking, it actually belongs to MR). In terms of capabilities and development, it is the same as MR (for example, it is also based on the WebXR API, and the development tools and editors are the same). However, it is limited by screen space, requires holding the device, is inconvenient, can be tiring, and occupies one or two hands which cannot be used for other tasks, making it suitable for some short sessions (one minute or a few minutes) in mobile scenarios. Mobile AR (including Web AR) is currently widely used in fields such as marketing and advertising and has achieved significant market value.ΓÇï

- Inline Session Mode: Non-immersive. XR scenes are rendered on desktop devices or other 2D screens, such as in a partial area within a web page or in full-screen display. WebXR supports this mode. Since it is not possible to use XR interactions when accessing these 3D scenes outside of XR devices, it lacks an immersive experience, has limited use cases, and is sometimes suitable for previewing XR content.ΓÇï

ΓÇï

PICO Space ProΓÇï

PICO Spatial SDK, OpenXR Native, WebXR, WebSpatial, and PICO Unity/Unreal SDK with PICO Spatial support enable you to develop apps that run on PICO Space Pro series devices.ΓÇï

HighlightsΓÇï

- Exclusive custom next-generation MicroLED display system: Utilizes a next-generation MicroOLED display solution customized for XR scenarios, with a target pixel density of 4000 PPI, an overall average PPD of 40, and a central visual area exceeding 45, meeting the requirements of spatial computing for high-density displays in terms of detail and readability.ΓÇï

- Custom optical system and dual-eye 4K-level visual output: Combines custom optical design with dual-eye 4K-level visual output capability, maintaining image clarity and uniformity at high resolution to support prolonged immersive use.ΓÇï

- XR-dedicated chip developed for mixed reality: Targeting the complete perception and rendering pipeline of mixed reality, a dedicated XR chip has been designed since 2022 to handle multi-sensor perception, virtual-real fusion, and imaging computation, overcoming the performance and latency limitations of general-purpose hardware in MR scenarios.ΓÇï

- Chip-level multi-sensor perception and imaging fusion engine: Through a chip-level perception and imaging engine, data from multiple sensors is fused with ultra-low latency to build a stable and realistic representation of the physical world, supporting high-quality passthrough and precise spatial positioning.ΓÇï

- Stable Eye Tracking and Hand Tracking capabilities: Based on multi-sensor fusion and dedicated computing units, the device achieves stable Eye Tracking and Hand Tracking capabilities, providing a foundation for high-precision interaction.ΓÇï

- Extremely low end-to-end system latency: From real-world perception to display output, the end-to-end latency of the entire mixed reality experience is reduced to 12 milliseconds, significantly enhancing immersion and realism.ΓÇï

- Dual-chip architecture, flagship-level performance configuration: Adopts a dual-chip design featuring a self-developed XR chip and a flagship-level SoC, with CPU and GPU performance more than doubled compared to XR2 Gen 2, enabling stable operation in high-resolution and complex spatial computing scenarios.ΓÇï

- System-level deep collaboration with PICO OS 6: Hardware capabilities are deeply integrated with the system architecture of PICO OS 6 to achieve end-to-end optimization across sensing, computing, and display.ΓÇï

DesignΓÇï

Not disclosed.ΓÇï

SpecΓÇï

ΓÇï

ΓÇï

PICO Space ProΓÇï

ResolutionΓÇï

ΓÇï

- 4K-level visual output for both eyesΓÇï

- Display system based on custom MicroOLEDΓÇï

- Pixel density: 4000 PPIΓÇï

- Average PPD: 40ΓÇï

- Central visual area PPD: >45ΓÇï

Refresh RateΓÇï

Not disclosedΓÇï

FOVΓÇï

Not disclosedΓÇï

CPUΓÇï

Flagship-level SoC forms a dual-chip architecture with a self-developed XR dedicated chip.ΓÇï

RAMΓÇï

Not disclosedΓÇï

ROMΓÇï

Not disclosedΓÇï

Wi-FiΓÇï

Not disclosedΓÇï

BluetoothΓÇï

Not disclosedΓÇï

TrackingΓÇï

Multi-sensor fusion spatial tracking that supports precise spatial positioning.ΓÇï

ControllerΓÇï

Not disclosedΓÇï

Content PlatformΓÇï

Runs on PICO OS 6ΓÇï

BatteryΓÇï

Not disclosedΓÇï

CameraΓÇï

Multi-sensor camera system for mixed reality seethrough, spatial perception, and tracking. Specific quantity and parameters not yet disclosed.ΓÇï

ΓÇï

PICO 4 Ultra seriesΓÇï

You can use the PICO Unity Integration SDK to develop apps that can run on PICO 4 Ultra devices.ΓÇï

HighlightsΓÇï

- Mixed reality is made possible with 3 types of high-precision sensors: environment tracking cameras, 32MP color passthrough cameras, and depth-sensing camera.ΓÇï

- Provides a high-quality color passthrough with low distortion. Coming in at 8MP and 20.6 PPD. MR image frame alignment also features at up to 72 Hz for a smooth, natural experience.┬╣ΓÇï

- Compatible with a Wi-Fi 7 wireless connection. When connected to a Wi-Fi 7 router, the transmission speed can reach over 3.0 Gbps, and the wireless streaming latency can be as low as 5 milliseconds. This is reduced by up to 30% when compared with previous models.ΓÇï

- Through AV1 video codec, the compression efficiency is significantly improved. And with fragment decoding, the decoding latency is reduced by about 2 milliseconds.ΓÇï

- Supports capturing spatial videos at up to 2048 ├ù 1536 pixels, 60 FPS, and 50 Mbps. The headset also supports spatial audio recording.ΓÇï

DesignΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

SpecsΓÇï

ΓÇï

ΓÇï

PICO 4 UltraΓÇï

ResolutionΓÇï

- Resolution: 2160 ├ù 2160 (├ù 2), 1200 PPI (pixels per inch)ΓÇï

- Rendering resolution: 1920 ├ù 1920 (├ù 2)ΓÇï

Refresh RateΓÇï

90HzΓÇï

FOVΓÇï

105┬░ΓÇï

CPUΓÇï

Snapdragon XR2 Gen 2ΓÇï

RAMΓÇï

12GBΓÇï

ROMΓÇï

256GBΓÇï

Wi-FiΓÇï

Wi-Fi 7ΓÇï

BluetoothΓÇï

5.3ΓÇï

TrackingΓÇï

6 DoFΓÇï

ControllerΓÇï

2 x 6 DoF broadband haptic motion controller (infrared tracking)ΓÇï

Content PlatformΓÇï

PICO StoreΓÇï

BatteryΓÇï

5700 mAh rated capacity, 5774 mAh typical capacityΓÇï

CameraΓÇï

- 32 MP color passthrough camera ├ù 2ΓÇï

- iToF depth-sensing camera ├ù 1ΓÇï

- Environment tracking camera ├ù 4ΓÇï

ΓÇï

PICO 4 seriesΓÇï

You can use the PICO Unity Integration SDK to develop apps that can run on PICO 4 devices, including PICO 4, PICO 4 Pro, and PICO 4 Enterprise.ΓÇï

HighlightsΓÇï

Compared with PICO Neo3, PICO 4 has made the following improvements:ΓÇï

- Smaller displays and pancake optics make it more comfortable to wear by reducing device size and weight.ΓÇï

- Higher-resolution displays deliver better visual effects.ΓÇï

- HD color cameras enhance the mixed reality effect and thereby provide a more intuitive metaverse experience.ΓÇï

- Dual broadband haptic motion controllers bring more vivid and realistic vibration effects.ΓÇï

- Built-in automatic IPD adjustment capability enables greater visual compatibility and adaptability.ΓÇï

- Four-eye monochrome fisheye cameras enable head inside-out tracking as well as hand and gesture tracking.ΓÇï

DesignΓÇï

PICO 4ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

PICO 4 Pro & PICO 4 EnterpriseΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

SpecsΓÇï

ΓÇï

ΓÇï

PICO 4ΓÇï

PICO 4 ProΓÇï

PICO 4 EnterpriseΓÇï

ResolutionΓÇï

4K (4320 ├ù 2160)ΓÇï

4K (4320 ├ù 2160)ΓÇï

4K (4320 ├ù 2160)ΓÇï

Refresh RateΓÇï

72/90HzΓÇï

72/90HzΓÇï

72/90HzΓÇï

FOVΓÇï

105┬░ΓÇï

105┬░ΓÇï

105┬░ΓÇï

CPUΓÇï

Qualcomm Snapdragon XR2ΓÇï

Qualcomm Snapdragon XR2ΓÇï

Qualcomm Snapdragon XR2ΓÇï

RAMΓÇï

8GBΓÇï

8GBΓÇï

8GBΓÇï

ROMΓÇï

128/256GBΓÇï

512GBΓÇï

256GBΓÇï

Wi-FiΓÇï

Wi-Fi 6ΓÇï

Wi-Fi 6ΓÇï

Wi-Fi 6ΓÇï

BluetoothΓÇï

5.1ΓÇï

5.1ΓÇï

5.1ΓÇï

TrackingΓÇï

6 DoFΓÇï

6 DoFΓÇï

6 DoFΓÇï

ControllerΓÇï

2 x 6 DoF broadband haptic motion controller (infrared tracking)ΓÇï

2 x 6 DoF broadband haptic motion controller (infrared tracking)ΓÇï

2 x 6 DoF broadband haptic motion controller (infrared tracking)ΓÇï

Content PlatformΓÇï

PICO StoreΓÇï

PICO StoreΓÇï

PICO StoreΓÇï

BatteryΓÇï

5300mAhΓÇï

6000mAhΓÇï

5300mAhΓÇï

CameraΓÇï

- 4 x monochrome fisheye camerasΓÇï

- 1 x RGB cameraΓÇï

- 4 x monochrome fisheye camerasΓÇï

- 1 x RGB cameraΓÇï

- 2 x eye tracking camerasΓÇï

- 1 x face tracking cameraΓÇï

- 4 x monochrome fisheye camerasΓÇï

- 1 x RGB cameraΓÇï

- 2 x eye tracking camerasΓÇï

- 1 x face tracking cameraΓÇï

ΓÇï

PICO Neo3 seriesΓÇï

You can use the PICO Unity Integration SDK to develop apps that can run on PICO Neo3 devices, including PICO Neo3 Link, PICO Neo3 Pro, and PICO Neo3 Pro Eye.ΓÇï

DesignΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

SpecsΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ΓÇï | Neo3 LinkΓÇï | Neo3 ProΓÇï | Neo3 Pro EyeΓÇï |
| DisplayΓÇï | 4K (3,664 ├ù 1,920)ΓÇï | 4K (3,664 ├ù 1,920)ΓÇï | 4K (3,664 ├ù 1,920)ΓÇï |
| Refresh RateΓÇï | 72/90/120HzΓÇï | 72/90/120HzΓÇï | 72/90/120HzΓÇï |
| FOVΓÇï | 98┬░ΓÇï | 98┬░ΓÇï | 98┬░ΓÇï |
| CPUΓÇï | Qualcomm Snapdragon XR2ΓÇï | Qualcomm Snapdragon XR2ΓÇï | Qualcomm Snapdragon XR2ΓÇï |
| RAMΓÇï | 6GBΓÇï | 6GBΓÇï | 8GBΓÇï |
| ROMΓÇï | 256GBΓÇï | 256GBΓÇï | 256GBΓÇï |
| Wi-FiΓÇï | Wi-Fi 6ΓÇï | Wi-Fi 6ΓÇï | Wi-Fi 6ΓÇï |
| BluetoothΓÇï | 5.1ΓÇï | 5.1ΓÇï | 5.1ΓÇï |
| TrackingΓÇï | 6 DoFΓÇï | 6 DoFΓÇï | 6 DoFΓÇï |
| ControllerΓÇï | 2 x 6 DoF Controller (infrared tracking)ΓÇï | 2 x 6 DoF Controller (infrared tracking)ΓÇï | 2 x 6 DoF Controller (infrared tracking)ΓÇï |
| Content PlatformΓÇï | PICO StoreΓÇï | PICO StoreΓÇï | PICO StoreΓÇï |
| BatteryΓÇï | 5300mAhΓÇï | 5300mAhΓÇï | 5300mAhΓÇï |
| CameraΓÇï | 4 x mono fisheye camerasΓÇï | 4 x mono fisheye camerasΓÇï | 4 x mono fisheye camerasΓÇï |
| Eye TrackingΓÇï | N/AΓÇï | N/AΓÇï | 60/90Hz Dual EyeΓÇï |

ΓÇï

PICO Motion TrackerΓÇï

BetaΓÇï

PICO Motion Tracker (Beta) supports tracking users' movements, recognizing subtle leg movements as small as 0.5┬░, capturing motion frequency of up to 80Hz, and it has a low latency of about 30ms.ΓÇï

You can use PICO Motion Tracker to experience the body tracking capability provided by the PICO SDK and develop VR apps involving body tracking. To learn more, refer to "[Body tracking](https://developer.picoxr.com/document/unity/en_body-tracking)" guide.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

OfficialΓÇï

PICO Motion Tracker (Official) is used to track users' full-body movements and the position of objects. It is equipped with an IMU sensor and 12 infrared sensors to enable 6DoF tracking with a frequency up to 200Hz. Users can experience 6DoF motion tracking across 24 different skeleton points from just two lightweight ankle trackers. With PICO Motion Tracker (Official), users can enjoy a super low latency of 20 milliseconds, which is all it takes to replicate users' moves. Users can also experience positional deviations of just 5cm, angular deviations as low as 6┬░ and step recognition accuracy no less than 98%. For more information, go to [this webpage](https://www.picoxr.com/global/products/pico-motion-tracker).ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Supported languagesΓÇï

PICO Neo3 series, PICO 4 series, and PICO 4 Ultra series devices support the following languages:ΓÇï

- EnglishΓÇï

- English (UK)ΓÇï

- Spanish (Latam)ΓÇï

- Spanish (Spain)ΓÇï

- RussianΓÇï

- DanishΓÇï

- PortugueseΓÇï

- Portuguese (Brazil)ΓÇï

- FrenchΓÇï

- TurkishΓÇï

- GermanΓÇï

- JapanesseΓÇï

- ItalianΓÇï

- RomanianΓÇï

- PolishΓÇï

- CzechΓÇï

- DutchΓÇï

- KoreanΓÇï

- SwedishΓÇï

- NorwegianΓÇï

- GreekΓÇï

- FinnishΓÇï

- Simplified ChineseΓÇï

- Traditional Chinese (Taiwan, China)ΓÇï

- Traditional Chinese (Hong Kong, China)ΓÇï

- ThaiΓÇï

- MalayΓÇï

Video encoding formats for PICO devicesΓÇï

Below are the video encoding formats for PICO Neo3 and PICO 4 series devices. For 3D 360┬░ videos, it is recommended to have a resolution of 4096*4096. The maximum resolution supported for 3D 360┬░ videos is 5760*5760.ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ResolutionΓÇï | Frame Rate (fps)ΓÇï | Bitrate (Mbps)ΓÇï | Video encoding standardΓÇï |
| 7680 x 4320ΓÇï | 60ΓÇï | 50ΓÇï | H.264 or H.265ΓÇï |
| 4096 x 4096ΓÇï | 60ΓÇï | 50ΓÇï | H.264 or H.265ΓÇï |
| 8192 x 4320ΓÇï | 30ΓÇï | 100ΓÇï | H.264 or H.265ΓÇï |
| 5760 x 5760ΓÇï | 30ΓÇï | 100ΓÇï | H.264 or H.265ΓÇï |

ΓÇï

Below are the video encoding formats for PICO 4 Ultra devices.ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ResolutionΓÇï | Frame Rate (fps)ΓÇï | Bitrate (Mbps)ΓÇï | Video encoding standardΓÇï |
| 8192*8192 (3D 360┬░ video)ΓÇï | 30ΓÇï | 80ΓÇï | H.264, H.265, VP9, or AV1ΓÇï |
| 8192*4320ΓÇï | 30ΓÇï | 100ΓÇï | H.264,H.265,VP9,or AV1ΓÇï |
| 7680*4320ΓÇï | 60ΓÇï | 50ΓÇï | H.264,H.265,VP9,or AVΓÇï |
| 5760*5760 ΓÇï | 30ΓÇï | 100ΓÇï | H.264,H.265,VP9,or AV1ΓÇï |
| 4096*4096 ΓÇï | 60ΓÇï | 50ΓÇï | H.264,H.265,VP9,or AV1ΓÇï |

ΓÇï

ΓÇï

Learn moreΓÇï

You can learn more about PICO devices on [PICO's website](https://www.picoxr.com/global).ΓÇï

Prev

Standalone & PC VR

Next

Spatial app types

σà│Θù¡

[PICO Space Pro](https://developer.picoxr.com/document/discover/xr-devices/#e48a4b88)

[Highlights](https://developer.picoxr.com/document/discover/xr-devices/#ec36f739)

[Design](https://developer.picoxr.com/document/discover/xr-devices/#f84a402e)

[Spec](https://developer.picoxr.com/document/discover/xr-devices/#0865f265)

[PICO 4 Ultra series](https://developer.picoxr.com/document/discover/xr-devices/#ac1585e2)

[Highlights](https://developer.picoxr.com/document/discover/xr-devices/#a89bbc36)

[Design](https://developer.picoxr.com/document/discover/xr-devices/#c99b1264)

[Specs](https://developer.picoxr.com/document/discover/xr-devices/#9cee6b16)

[PICO 4 series](https://developer.picoxr.com/document/discover/xr-devices/#71eef3d5)

[Highlights](https://developer.picoxr.com/document/discover/xr-devices/#38d93aca)

[Design](https://developer.picoxr.com/document/discover/xr-devices/#59203fa3)

[Specs](https://developer.picoxr.com/document/discover/xr-devices/#fce589a5)

[PICO Neo3 series](https://developer.picoxr.com/document/discover/xr-devices/#c55b6b04)

[Design](https://developer.picoxr.com/document/discover/xr-devices/#cffecd77)

[Specs](https://developer.picoxr.com/document/discover/xr-devices/#9e851de4)

[PICO Motion Tracker](https://developer.picoxr.com/document/discover/xr-devices/#057499f5)

[Beta](https://developer.picoxr.com/document/discover/xr-devices/#b4751a52)

[Official](https://developer.picoxr.com/document/discover/xr-devices/#2c09b89c)

[Supported languages](https://developer.picoxr.com/document/discover/xr-devices/#6d3e9458)

[Video encoding formats for PICO devices](https://developer.picoxr.com/document/discover/xr-devices/#c6a3db8e)

[Learn more](https://developer.picoxr.com/document/discover/xr-devices/#00ae9a50)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


