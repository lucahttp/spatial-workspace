shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform sampler2D content_tex : source_color, filter_linear_mipmap;
uniform float corner_radius : hint_range(0.0, 0.25) = 0.032;
uniform float aspect_ratio = 1.62;
uniform float border_width : hint_range(0.001, 0.03) = 0.004;
uniform vec4 border_color : source_color = vec4(0.949, 0.941, 0.961, 0.14);
uniform vec4 glass_tint : source_color = vec4(0.0471, 0.0392, 0.0549, 0.95);
uniform vec3 ambient_color_a : source_color = vec3(0.45, 0.10, 0.18);
uniform vec3 ambient_color_b : source_color = vec3(0.18, 0.10, 0.30);
uniform float ambient_strength : hint_range(0.0, 0.35) = 0.10;
uniform float hover_mix : hint_range(0.0, 1.0) = 0.0;
uniform float focus_dim : hint_range(0.4, 1.0) = 1.0;
uniform float panel_alpha : hint_range(0.0, 1.0) = 1.0;
uniform float circle_mask : hint_range(0.0, 1.0) = 0.0;
uniform float pure_content_circle : hint_range(0.0, 1.0) = 0.0;

// Cheap Gaussian-lookalike ambient falloff: quartic clamped polynomial
// matched to the former exponential profile near the blob core
// ((1 - x/4)^4 closely tracks the old curve for x = dot(d, d) * decay).
// No SFU transcendentals in the fragment path.
float _soft_blob(vec2 d, float decay) {
	float x = dot(d, d) * decay;
	float t = clamp(1.0 - x * 0.25, 0.0, 1.0);
	return t * t * t * t;
}

void fragment() {
	if (pure_content_circle > 0.5) {
		vec2 e_pure = (UV - vec2(0.5)) * 2.0;
		float d_pure = (length(e_pure) - 0.992) * 0.5;
		float m_pure = 1.0 - smoothstep(-0.003, 0.003, d_pure);
		vec4 tex_pure = texture(content_tex, UV);
		ALBEDO = clamp(tex_pure.rgb * focus_dim, 0.0, 1.0);
		ALPHA = m_pure * panel_alpha;
	} else {
		vec2 half_ext = vec2(max(aspect_ratio * 0.5, 0.1) - corner_radius, 0.5 - corner_radius);
		vec2 p = (UV - vec2(0.5)) * vec2(max(aspect_ratio, 0.2), 1.0);
		vec2 q = abs(p) - half_ext;
		float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_radius;
		if (circle_mask > 0.5) {
			vec2 e = (UV - vec2(0.5)) * 2.0;
			d = (length(e) - 0.985) * 0.5;
		}

		float mask = 1.0 - smoothstep(-0.0025, 0.0025, d);
		float border_band = (1.0 - smoothstep(-0.0018, 0.0018, d)) * smoothstep(-border_width - 0.0018, -border_width + 0.0018, d);

		// Kawarp-inspired dual-blob warm obsidian ambient glow + readability scrim.
		float blob_a = _soft_blob(UV - vec2(0.18, 0.18), 5.2);
		float blob_b = _soft_blob(UV - vec2(0.84, 0.80), 4.4);
		vec3 ambient = (ambient_color_a * blob_a + ambient_color_b * blob_b) * ambient_strength;
		float scrim = mix(0.08, 0.38, UV.y);
		vec3 obsidian = mix(glass_tint.rgb + ambient, vec3(0.025, 0.020, 0.032), scrim);

		vec4 tex = texture(content_tex, UV);
		vec3 tinted_bg = mix(obsidian, tex.rgb, tex.a);
		float base_a = max(tex.a, glass_tint.a);
		vec3 rgb = tinted_bg * focus_dim;
		rgb += vec3(0.95, 0.94, 0.96) * (hover_mix * 0.04);
		float rim_strength = border_band * border_color.a * mix(0.85, 1.35, hover_mix);
		rgb = mix(rgb, border_color.rgb, clamp(rim_strength, 0.0, 0.78));
		float final_a = mask * clamp(max(base_a, rim_strength) * panel_alpha, 0.0, 1.0);

		ALBEDO = clamp(rgb, 0.0, 1.0);
		ALPHA = final_a;
	}
}
