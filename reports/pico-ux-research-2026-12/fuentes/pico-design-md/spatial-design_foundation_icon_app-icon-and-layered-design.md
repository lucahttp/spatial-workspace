<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_icon_app-icon-and-layered-design.md | Fecha de consulta: 2026-12-22 -->

App icons are an important vehicle for app identification, carrying both brand images and functional recognition.
This guide provides the essential guidelines and resources for PICO app icon design, covering mesh layout, shape, decorative elements, and the technical requirements for creating two- or three-layer icons that support dynamic hover effects. For assistance with app icon design, refer to these guidelines and design resources.
## Graphic design
### Mesh
The mesh layout structure of PICO app icons consists of three parts:

* **Central area**:
   * This is the core part of icon design, typically the position of the most important and recognizable element in the icon.
   * The main graphic, logo, or symbol should be placed in this area.
* **Expansion area**:
   * Located on the periphery of the central area, this space is used to accommodate auxiliary design elements or details.
   * Auxiliary elements may optionally be placed in the expansion area to enhance the icon's sense of layering and richness.
* **Buffer area**:
   * This is the reserved blank space between the icon edge and design elements.
   * Whitespace plays a critical role in PICO OS 6 app icon design, providing a "breathing space" for the icon and preventing the icon from looking crowded or cluttered. Unless there are special circumstances, priority should be given to maintaining sufficient blank space in the buffer area.

Please use the standard mesh layout in the app icon creation template to ensure visual consistency of icons across different sizes and use cases.

### Shape
For different proportions of icon elements, refer to the standard icon mesh layout when drawing to maintain a consistent sense of volume.
The main purpose of the mesh layout is to serve as a volume reference; some icons may break the mesh boundaries as needed to achieve the desired sense of volume.

## Decorative elements
A streamlined and consistent icon design not only improves user recognition efficiency in virtual reality environments, but also enhances the overall aesthetic and professional appearance of the interface, optimizes the interaction experience, reduces visual distractions, and enables users to focus more on the content itself. Circular icons are visually more compact, leaving less space for placing additional decorative elements such as badges and banners, which can easily lead to visual clutter and information overlap, thereby affecting the recognition of the main icon.
Therefore, it is recommended to avoid using additional decorative elements such as badges and banners when designing application icons. If you have specific requirements, please follow the design principles below:

* Badges and banners must not cover the top of application icons
   The top area of circular icons is relatively small and more prone to being obscured. To maintain the integrity and recognition of the icon, it is not recommended to place badges or banners over the top of application icons.

* Recommended placement area
   Without obscuring the main part of the icon, it is recommended to place badges or banners at the bottom.

## Layered design
When publishing an application, you must provide a layered application icon, which is an icon divided into a background layer and one or two foreground layers. PICO supports displaying layered icons with a maximum of three layers and a minimum of two layers. Layered icons float along the Z-axis on hover, and each layer has its own highlights and shadows, creating a better visual presentation.
PICO supports two upload modes for layered icons:

1. Manual upload mode: Each layer of the layered icon is created and uploaded by the developer, and the system only handles the visual presentation. In this mode, the system supports displaying layered icons with a maximum of three layers and a minimum of two layers.
2. AI layering mode: AI will automatically expand, blur, crop, and generate two layered files based on the 1:1 application icon uploaded by the developer to create the layered icon effect. However, the quality of the AI layering effect is not guaranteed. Please use it with caution. It is recommended that developers upload layered icons themselves.

### Layered design specification
| **Layer name** | **Required or optional** | **Function** | **Design requirements** |
| --- | --- | --- | --- |
| icon_bg.png (background layer) | ✅ Required | Displays the background content of the application icon. It is recommended to use this layer for background colors, textures, or atmospheric elements. | 1. Image format: .png ;  2. Image size: 1024*1024px ;  3. File size: Each file must not exceed 4MB ;  4. Color space: Display P3 is recommended, sRGB is also acceptable ;  5. Icon content: The icon content must be properly cropped and contained within the inscribed circle of the 1024×1024 px square canvas (Note: Transparent pixels are prohibited in the inscribed circle area of the square canvas). |
| icon_fg2.png (second layer) | ✅ Required | Displays the main content of the application icon | 1. Image format: .png ;  2. Image size: 1024*1024px ;  3. File size: Each file must not exceed 4MB ;  4. Color space: Display P3 is recommended, sRGB is also acceptable ;  5. Icon content: The icon content must be properly cropped and contained within the inscribed circle of the 1024×1024 px square canvas (Note: The edges of the main content should be clear and sharp. Do not use semi-transparent pixel transitions, semi-transparent shadows, reflections, highlights, or similar effects). |
| icon_fg3.png (third layer) | ⭕ Optional | Displays the main content of the application icon | 1. Image format: .png ;  2. Image size: 1024*1024px ;  3. File size: Each file must not exceed 4MB ;  4. Color space: Display P3 is recommended; sRGB is also acceptable ;  5. Icon content: The icon content must be properly cropped and kept within the inscribed circle of a 1024×1024 px square canvas (Caution: The main subject must have clear and sharp edges. Do not use semi-transparent pixel transitions, semi-transparent shadows, reflections, highlights, or similar effects.) |
For example, the layered icon files for the system browser application are as follows:

icon_bg.png (background layer)

icon_fg2.png (second layer)

icon_fg3.png (third layer)

### Layered design requirements
Note the following layered design requirements.
* The icon background layer must not be fully transparent or semi-transparent. That is, within the inscribed circle of the 1024 × 1024 px square canvas, transparent or semi-transparent pixels are not allowed. Otherwise, the application will fail the review during the submission process.
* The second layer must not be fully transparent. Otherwise, the application will fail the review during the submission process.

* The system automatically adds highlights and shadows to layered icons. Do not manually add shadow or highlight effects to layered icons.
* To achieve better highlight and shadow effects, avoid using pure black or deep black backgrounds.

## Design resources
<a href="https://p9-arcosite.byteimg.com/tos-cn-i-goo7wpa0wc/bd8663b17bb74305953e61eddd26c47b~tplv-goo7wpa0wc-image.image" filename="mesh.svg" download>mesh.svg</a>

