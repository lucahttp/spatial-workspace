shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform sampler2D content_tex : source_color, filter_linear_mipmap;
uniform float corner_radius : hint_range(0.0, 0.25) = 0.045;
uniform float aspect_ratio = 1.62;
uniform float border_width : hint_range(0.001, 0.03) = 0.007;
uniform vec4 border_color : source_color = vec4(0.86, 0.95, 1.0, 0.48);
uniform vec4 glass_tint : source_color = vec4(0.88, 0.94, 1.0, 0.10);
uniform float hover_mix : hint_range(0.0, 1.0) = 0.0;
uniform float focus_dim : hint_range(0.4, 1.0) = 1.0;
uniform float panel_alpha : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 half_ext = vec2(max(aspect_ratio * 0.5, 0.1) - corner_radius, 0.5 - corner_radius);
	vec2 p = (UV - vec2(0.5)) * vec2(max(aspect_ratio, 0.2), 1.0);
	vec2 q = abs(p) - half_ext;
	float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner_radius;

	float mask = 1.0 - smoothstep(-0.003, 0.003, d);
	float border_band = (1.0 - smoothstep(-0.002, 0.002, d)) * smoothstep(-border_width - 0.002, -border_width + 0.002, d);
	float spec_grad = clamp(1.0 - (UV.x * 0.55 + UV.y * 0.65), 0.25, 1.0);
	float rim_strength = border_band * border_color.a * mix(spec_grad, 1.25, hover_mix);

	vec4 tex = texture(content_tex, UV);
	vec3 tinted_bg = mix(glass_tint.rgb, tex.rgb, tex.a);
	float base_a = max(tex.a, glass_tint.a);
	vec3 rgb = mix(tinted_bg * focus_dim, border_color.rgb, clamp(rim_strength, 0.0, 0.85));
	float final_a = mask * clamp(max(base_a, rim_strength) * panel_alpha, 0.0, 1.0);

	ALBEDO = rgb;
	ALPHA = final_a;
}
