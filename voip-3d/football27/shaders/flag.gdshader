shader_type spatial;
render_mode cull_disabled;
// Waving cloth (corner flags, supporters' flags, banners). The quad's UV.x = 0
// edge is attached (pole side); waves grow along UV.x. Instance colour + the
// `pattern` uniform / INSTANCE_CUSTOM.x pick stripes, halves or plain.
// For pole flags (`with_pole`), the lower part of the quad is just the pole.

uniform vec3 color_a : source_color = vec3(0.8, 0.1, 0.15);
uniform vec3 color_b : source_color = vec3(1.0, 1.0, 1.0);
uniform int pattern = -1;          // -1: per instance
uniform float amplitude = 0.12;
uniform float speed = 6.0;
uniform bool with_pole = false;
uniform float flag_from = 0.62;    // UV.y below which only the pole shows (pole flags)
uniform bool use_instance_color = false;

varying float v_pat;
varying vec3 v_col;

void vertex() {
	float seed = INSTANCE_CUSTOM.y * 40.0;
	v_pat = pattern >= 0 ? float(pattern) : floor(INSTANCE_CUSTOM.x * 3.99);
	v_col = use_instance_color ? COLOR.rgb : color_a;
	float w = UV.x;
	float flag_part = with_pole ? step(UV.y, flag_from) : 1.0;
	float wave = sin(UV.x * 7.0 - TIME * speed + seed) * amplitude * w;
	wave += sin(UV.x * 13.0 - TIME * speed * 1.7 + seed * 1.3) * amplitude * 0.35 * w;
	VERTEX.z += wave * flag_part;
	VERTEX.y -= w * w * 0.04 * flag_part;
	// Waving supporters' flags swing on the pole.
	if (with_pole) {
		float swing = sin(TIME * 2.2 + seed) * 0.35 * INSTANCE_CUSTOM.z;
		VERTEX.x += swing * (1.0 - UV.y);
	}
}

void fragment() {
	vec2 uv = UV;
	vec3 a = v_col;
	vec3 b = color_b;
	vec3 col = a;
	if (v_pat < 0.5) {
		col = mix(a, b, step(0.5, fract(uv.y * 2.5)));
	} else if (v_pat < 1.5) {
		col = mix(a, b, step(0.5, uv.x));
	} else if (v_pat < 2.5) {
		col = mix(a, b, step(abs(uv.y - 0.5), 0.12));
	}
	float alpha = 1.0;
	if (with_pole) {
		float pole = step(uv.x, 0.035);
		float flag = step(uv.y, flag_from);
		col = mix(col, vec3(0.75), pole);
		alpha = max(pole, flag);
	}
	ALBEDO = col;
	ROUGHNESS = 0.85;
	BACKLIGHT = col * 0.35;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
