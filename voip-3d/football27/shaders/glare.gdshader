shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Billboarded floodlight glare: soft core + faint star streaks. `intensity`
// follows the floodlights; `fog_boost` widens the halo in fog / rain.

uniform vec3 tint : source_color = vec3(1.0, 0.97, 0.9);
uniform float intensity = 0.0;
uniform float fog_boost = 0.0;

void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c);
	float core = exp(-r * r * 60.0);
	float halo = exp(-r * r * mix(9.0, 4.0, fog_boost)) * mix(0.25, 0.55, fog_boost);
	float streak = exp(-abs(c.y) * 90.0) * exp(-abs(c.x) * 5.0) * 0.35 + exp(-abs(c.x) * 90.0) * exp(-abs(c.y) * 7.0) * 0.18;
	ALBEDO = tint * (core * 1.6 + halo + streak) * intensity;
}
