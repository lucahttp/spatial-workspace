# Flat Design Pastel + Vidrio Esmerilado en XR — investigación visual

Solo lectura. 6 temas, 18 fuentes. Workspace PICO/visionOS (R3F + uikit + GSAP).

## Resumen ejecutivo

- **El vidrio "real" no es viable en XR immersive.** `transmission` no funciona en modo AR porque three.js no renderiza la cámara al render target (three.js #21911). El esmerilado XR se resuelve con **alfa + rim especular (fresnel) + sombra proyectada**, no con refracción.
- **Thinking Orbs ya está integrado bien**: el proyecto usa el motor matemático (`MODE_FRAMES`/`resolvePreset`), no el componente DOM. El salto pendiente no es el estado, es el **material**: hoy el color vive en los puntos (`Orb.tsx:32-42`), no en el vidrio que lo contiene.
- **El talón de Aquiles visual es el borde de los paneles**: el Border Beam solo existe en el HUD y modales DOM (`App.tsx:364`, `App.tsx:438`), y el drag es 1:1 sin inercia (`interaction.ts:26`): nada se siente físico.

## Referencias curadas

| Técnica | Ejemplo real | URL | Cómo se aplica aquí |
|---|---|---|---|
| Glassmorphism espacial + WebXR | mind-body-xr (frosted glass + UI diegética) | github.com/aenyioha/mind-body-xr | Marcas de esquina redondeadas, no rectas |
| Jerarquía de 3 planos | Empire UI (far/mid/near) | empire-ui.com/blog/spatial-ui-design-2026 | Opacidad+blur crecientes por profundidad |
| Material adaptativo | Apple HIG Materials / Liquid Glass | developer.apple.com/design/human-interface-guidelines/materials | Vidrio solo en capa funcional, no en contenido |
| Thinking Orbs (9 estados) | Libraries.dev (MIT) | libraries.dev/orbs | Motor ya integrado; falta teñir material |
| Border Beam perimetral | Magic UI | magicui.design/docs/components/border-beam | Portar de DOM a perimeter de panel 3D |
| Magnetic / tethers | Motion `useMagnetic` | motion.dev/ui/components/magnetic-pull | Atracción con `maxPull` clamp + spring |
| Voice glow reactivo | voice-glow (npm, mismo autor) | github.com/Jakubantalik/Libraries.dev/tree/main/packages/voice-glow | Attack/release + curva perceptual |
| Motion espacial GSAP | web3d-integration-patterns | github.com/freshtechbro/claudedesignskills | `back.out` en release, damping cinemático |

## Recetas concretas

**1. Border Beam en perimeter 3D (shader)**
Frame = `Shape`+hole con UV.x = longitud de arco; el haz viaja sobre `u`.
```glsl
float s = vUv.x;                                  // arco normalizado 0..1
float head = fract(uTime * 0.12 + uOffset);
float d = abs(fract(s - head + 0.5) - 0.5);
float beam = exp(-d*d * 900.0) * smoothstep(0.0, 0.06, 1.0-abs(d)*8.0);
vec3 col = mix(uFrom, uTo, s);
gl_FragColor = vec4(col, beam * uIntensity);
```
`uIntensity` sube con hover/arrastre → el panel "se enciende" al moverlo.

**2. Vidrio esmerilado XR-safe**
```ts
<meshPhysicalMaterial
  color={color.glassPanel}
  transparent opacity={0.72} roughness={0.28} metalness={0}
  clearcoat={1} clearcoatRoughness={0.15}
  envMapIntensity={1.2} depthWrite={false} />
```
Encima, un rim de fresnel (ShaderMaterial) da el brillo especular de canto: `pow(1.0 - dot(N, V), 3.0)`. En XR **no** usar `transmission`.

**3. Tether elástico + release cinemático**
```ts
useFrame((_, dt) => {
  const k = 90, c = 2 * Math.sqrt(k) * 0.85;      // amortiguamiento casi crítico
  const a = target.current.clone().sub(p.current).multiplyScalar(k)
           .addScaledVector(v.current, -c);
  v.current.addScaledVector(a, dt);
  p.current.addScaledVector(v.current, dt);
});
// al soltar:
gsap.to(mesh.position, { x: home.x, y: home.y, duration: 0.55, ease: 'back.out(1.6)' });
```
`back.out(1.2)` para asentamiento suave; `back.out(2.5)` solo en confirmación.

**4. Voice ring reactivo (sin re-render)**
```ts
analyser.getByteTimeDomainData(buf);
let sum = 0; for (const v of buf) { const d = (v-128)/128; sum += d*d; }
const rms = Math.sqrt(sum / buf.length);          // curva perceptual
level += (Math.min(1, rms * 3.2) - level) * (rms > level ? 0.35 : 0.08); // attack/release
```
Lee en `useFrame` y escribe en `material.opacity`/`pointLight.intensity`: **cero `setState` por frame**.**5. Planos de profundidad (DOM/CSS)**
```css
.glass-far { background: rgba(255,255,255,.05); backdrop-filter: blur(8px);  border: 1px solid rgba(255,255,255,.08) }
.glass-mid { background: rgba(255,255,255,.12); backdrop-filter: blur(16px); }
.glass-near{ background: rgba(255,255,255,.20); backdrop-filter: blur(24px); border: 1px solid rgba(255,255,255,.28) }
```
Las tarjetas pastel (`#e0f2fe`, `#ede9fe` de `theme.ts:20-24`) van **opacas** en la capa de contenido.

## 5 mejoras visuales priorizadas

1. **Portar Border Beam al perimeter 3D de Panel/Dock/Carousel** (impacto alto, costo bajo). Hoy el perímetro XR es plano; el haz es la señal más reconocible de "vivo".
2. **Rim de fresnel + clearcoat en paneles** (alto). Reemplaza el look "plástico gris" por vidrio esmerilado con canto especular, sin coste de `transmission`.
3. **Inercia y tether en el drag** (alto). Hoy el objeto se pega al puntero: con spring + `back.out` al soltar, el workspace se siente físico.
4. **Sacar el nivel de voz del ciclo de render de React** (alto, rendimiento). `useMicLevel.ts:36` llama `setLevel` por frame → re-render global; migrar a ref + `useFrame`.
5. **Reservar el vidrio a la capa funcional** (medio). Dock, píldoras y headers en vidrio; tarjetas y contenido en pastel opaco — evita el "vidrio sobre vidrio" que Apple HIG desaconseja.

## Fuentes

- github.com/Jakubantalik/Libraries.dev · libraries.dev/orbs · npmjs.com/package/thinking-orbs
- magicui.design/docs/components/border-beam · github.com/magicuidesign/magicui
- motion.dev/ui/components/magnetic-pull · animate-ui.com/docs/primitives/animate-ui/magnetic · ui.aceternity.com/components/magnetic-button
- gsap.com/docs/v3/Eases/ · gsap.com/docs/v3/Eases/CustomEase/
- getstream.io/chat/docs/sdk/react/v14/ai-components/voice-visualizations · github.com/Jakubantalik/Libraries.dev/tree/main/packages/voice-glow
- threejs.org/docs/pages/MeshPhysicalMaterial.html · github.com/mrdoob/three.js/issues/21911 · drei.docs.pmnd.rs/shaders/mesh-transmission-material
- developer.apple.com/design/human-interface-guidelines/materials · developer.apple.com/videos/play/wwdc2025/219
- github.com/aenyioha/mind-body-xr · empire-ui.com/blog/spatial-ui-design-2026 · github.com/freshtechbro/claudedesignskills
