shader_type spatial;
// Outer stadium skin. UV.x = metres around the building, UV.y = height (m).
// kind: 0 brick, 1 glass curtain wall, 2 metal ribbon fins, 3 inflated
// cushions (glow at night), 4 corrugated cladding over a brick plinth.

uniform int kind = 0;
uniform vec3 base_color : source_color = vec3(0.45, 0.17, 0.13);
uniform vec3 glow_color : source_color = vec3(0.85, 0.1, 0.15);
uniform float lights_on = 0.0;
uniform float height = 40.0;

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

// Anti-aliased stripe: 1 inside lines of width w (fraction of the period).
float lines(float x, float w) {
	float fw = fwidth(x) * 1.2;
	float f = abs(fract(x) - 0.5);
	return 1.0 - smoothstep(0.5 - w - fw, 0.5 - w + fw, f);
}

void fragment() {
	float x = UV.x;
	float y = UV.y;
	vec3 col = base_color;
	float rough = 0.85;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	vec3 nrm_t = vec3(0.0, 0.0, 1.0);
	if (kind == 0) {
		// Brick courses (fade to average with distance), stone bands, windows.
		float bw = 0.225;
		float bh = 0.075;
		float row = floor(y / bh);
		float bx = x / bw + 0.5 * mod(row, 2.0);
		float mortar = max(lines(y / bh + 0.5, 0.08), lines(bx + 0.5, 0.05));
		float fade = clamp(fwidth(x) * 6.0, 0.0, 1.0);
		vec3 brick = base_color * (0.8 + 0.35 * hash(vec2(floor(bx), row)));
		col = mix(mix(brick, vec3(0.62, 0.6, 0.56), mortar), base_color * 0.95, fade);
		float band = step(fract(y / 7.0), 0.06);
		col = mix(col, vec3(0.7, 0.68, 0.63), band);
		float win = step(1.2, mod(y, 7.0)) * step(mod(y, 7.0), 5.6) * step(0.25, fract(x / 7.5)) * step(fract(x / 7.5), 0.75) * step(3.0, y) * step(y, height - 4.0);
		col = mix(col, vec3(0.06, 0.08, 0.1), win);
		rough = mix(rough, 0.1, win);
		emit = vec3(1.0, 0.84, 0.6) * win * step(0.4, hash(vec2(floor(x / 7.5), floor(y / 7.0)))) * lights_on * 0.7;
	} else if (kind == 1) {
		float mull = max(lines(x / 1.6 + 0.5, 0.04), lines(y / 3.2 + 0.5, 0.05));
		vec3 glass = base_color * 0.45;
		col = mix(glass, vec3(0.75, 0.77, 0.8), mull);
		rough = mix(0.06, 0.35, mull);
		metal = mix(0.75, 0.8, mull);
		float lit = step(0.35, hash(vec2(floor(x / 1.6), floor(y / 3.2)))) * (1.0 - mull);
		emit = vec3(0.95, 0.9, 0.78) * lit * lights_on * 0.9;
		float base = step(y, 3.2);
		col = mix(col, vec3(0.3), base * 0.6);
	} else if (kind == 2) {
		// Undulating horizontal metal ribbons.
		float wave = sin(x * 0.05) * 1.6 + sin(x * 0.013 + 1.0) * 3.0;
		float r = fract((y + wave) / 1.4);
		float gap = smoothstep(0.0, 0.08, r) * smoothstep(1.0, 0.85, r);
		col = mix(vec3(0.05, 0.06, 0.08), base_color * (0.8 + 0.25 * r), gap);
		metal = 0.85 * gap;
		rough = mix(0.6, 0.28, gap);
		nrm_t = normalize(vec3(0.0, (r - 0.5) * 1.2 * gap, 1.0));
		float led = step(0.94, r) * step(fract(x / 40.0 + TIME * 0.05), 0.5);
		emit = glow_color * led * lights_on * 2.0;
	} else if (kind == 3) {
		// Diamond cushions: rotate 45 degrees, dome shading per cell.
		vec2 p = vec2(x + y, x - y) * 0.7071 / 4.2;
		vec2 cell = floor(p);
		vec2 f = fract(p) - 0.5;
		float dome = 1.0 - dot(f, f) * 2.6;
		float seam = 1.0 - smoothstep(0.42, 0.49, max(abs(f.x), abs(f.y)));
		col = base_color * (0.72 + 0.32 * dome) * mix(0.55, 1.0, seam);
		nrm_t = normalize(vec3(f.x * 1.4, f.y * 1.4, 1.0));
		rough = 0.3;
		metal = 0.05;
		float flick = 0.85 + 0.15 * hash(cell);
		emit = glow_color * seam * flick * lights_on * 1.6 * (0.6 + 0.4 * dome);
	} else {
		float rib = 0.5 + 0.5 * sin(x * 6.2831 / 0.2);
		float fade = clamp(fwidth(x) * 10.0, 0.0, 1.0);
		col = base_color * mix(0.82 + 0.25 * rib, 0.95, fade);
		metal = 0.5;
		rough = 0.5;
		nrm_t = normalize(vec3((rib - 0.5) * 0.6 * (1.0 - fade), 0.0, 1.0));
		float plinth = step(y, 3.0);
		col = mix(col, vec3(0.42, 0.2, 0.15), plinth);
		metal *= 1.0 - plinth;
		float door = step(fract(x / 24.0), 0.08) * step(y, 2.8);
		col = mix(col, vec3(0.1), door);
		emit = vec3(1.0, 0.9, 0.7) * door * lights_on;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
	NORMAL_MAP = nrm_t * 0.5 + 0.5;
}
