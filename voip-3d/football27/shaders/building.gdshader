shader_type spatial;
// Instanced surrounding buildings (unit box, origin at the base centre).
// Window grids are computed from world position (no UVs). COLOR = facade
// colour; INSTANCE_CUSTOM: x kind (0 glass office, 1 brick housing,
// 2 industrial / warehouse), y random, z share of windows lit at night.

uniform float lights_on = 0.0;
uniform float night = 0.0;

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 v_custom;

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_custom = INSTANCE_CUSTOM.xyz;
}

void fragment() {
	vec3 base = COLOR.rgb;
	float kind = v_custom.x;
	float seed = v_custom.y;
	vec3 col = base;
	float rough = 0.85;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	if (wnrm.y > 0.5) {
		col = vec3(0.28, 0.29, 0.3) * (0.85 + 0.3 * hash(floor(wpos.xz / 3.0)));
	} else {
		float h = abs(wnrm.x) > 0.5 ? wpos.z : wpos.x;
		vec2 cell_size = kind < 0.5 ? vec2(2.0, 3.6) : (kind < 1.5 ? vec2(3.2, 3.0) : vec2(6.0, 5.0));
		vec2 g = vec2(h, wpos.y) / cell_size;
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float win_w = kind < 0.5 ? 0.9 : (kind < 1.5 ? 0.45 : 0.7);
		float win_h = kind < 0.5 ? 0.86 : (kind < 1.5 ? 0.5 : 0.25);
		float win = step(abs(f.x - 0.5), win_w * 0.5) * step(abs(f.y - 0.55), win_h * 0.5);
		if (kind > 1.5) {
			win *= step(0.6, f.y);
		}
		// Far away, windows average out instead of aliasing.
		float fade = clamp(max(fwidth(g.x), fwidth(g.y)) * 1.5 - 0.2, 0.0, 1.0);
		win = mix(win, win_w * win_h * (kind > 1.5 ? 0.4 : 1.0), fade);
		win *= step(2.5, wpos.y);
		vec3 glass = mix(vec3(0.06, 0.08, 0.11), vec3(0.3, 0.38, 0.46), kind < 0.5 ? 0.6 : 0.0);
		col = mix(base * (0.9 + 0.2 * hash(cell + seed * 10.0) * (1.0 - fade)), glass, win);
		rough = mix(rough, 0.12, win);
		metal = mix(0.0, 0.5, win * step(kind, 0.5));
		float lit = step(1.0 - v_custom.z, hash(cell + seed * 31.0));
		vec3 warm = mix(vec3(1.0, 0.82, 0.55), vec3(0.85, 0.92, 1.0), step(0.6, hash(cell + 7.0)));
		emit = warm * win * lit * lights_on * mix(1.1, 0.5, fade);
		// Ground floor shop fronts.
		float shop = step(wpos.y, 3.0) * step(0.5, fract(h / 9.0)) * step(kind, 1.5);
		col = mix(col, vec3(0.12, 0.13, 0.15), shop);
		emit += vec3(1.0, 0.9, 0.7) * shop * lights_on * 0.8;
	}
	ALBEDO = col * mix(1.0, 0.08, night);
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
