shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
// Diamond-mesh goal net. `size` = panel size in metres so the mesh cells stay square.

uniform vec2 size = vec2(2.0, 2.0);
uniform float cell = 0.12;
uniform float thread = 0.008;
uniform vec3 net_color : source_color = vec3(0.95, 0.96, 1.0);

void fragment() {
	vec2 p = UV * size;
	vec2 r = vec2(p.x + p.y, p.x - p.y) * 0.70710678 / cell;
	vec2 g = abs(fract(r) - 0.5);
	float d = min(g.x, g.y) * cell;
	float aa = max(fwidth(d), 0.0005);
	float a = 1.0 - smoothstep(thread - aa, thread + aa, d);
	if (a < 0.35) {
		discard;
	}
	ALBEDO = net_color;
	ROUGHNESS = 0.8;
}
