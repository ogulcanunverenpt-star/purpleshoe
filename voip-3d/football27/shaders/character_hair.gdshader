shader_type spatial;
// Hair cards, eyebrows and eyelashes (CC0 MakeHuman textures). The texture's
// luminance carries the strand detail; colour comes from `hair_color`.
render_mode cull_disabled, depth_prepass_alpha;

uniform sampler2D tex : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 hair_color : source_color = vec4(0.1, 0.07, 0.05, 1.0);
uniform float alpha_cut = 0.35;
uniform float roughness = 0.55;
uniform float anisotropy = 0.6;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

void fragment() {
	vec4 t = texture(tex, UV);
	float lum = dot(t.rgb, vec3(0.299, 0.587, 0.114));
	// fine strands across the card (U) so even near-black hair shows texture
	float strand = hash(vec2(floor(UV.x * 900.0), 0.0));
	float shade = mix(0.3, 1.35, lum) * mix(0.75, 1.15, strand);
	vec3 base = max(hair_color.rgb, vec3(0.025, 0.02, 0.018));
	ALBEDO = base * shade;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ALPHA_ANTIALIASING_EDGE = alpha_cut;
	ROUGHNESS = clamp(roughness + 0.15 + (1.0 - strand) * 0.15, 0.0, 1.0);
	SPECULAR = 0.22;
	ANISOTROPY = anisotropy;
	ANISOTROPY_FLOW = vec2(0.0, 1.0);
	BACKLIGHT = base * 0.25;
}
