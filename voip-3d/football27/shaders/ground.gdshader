shader_type spatial;
// Land around the stadium, zoned by distance from the stadium's outer ring:
// paved plaza, ring road, corner car parks, then (by `kind`) a city street
// grid, suburban grass with roads, or training-ground fields. World-space,
// so one big plane covers everything.

uniform int kind = 0;               // 0 city, 1 suburb, 2 training
uniform vec2 outer_half = vec2(110.0, 90.0);
uniform float outer_radius = 30.0;
uniform float wetness = 0.0;
uniform float lights_on = 0.0;
uniform float plaza = 16.0;
uniform float night = 0.0;   // surroundings are lit by street lights, not the floodlight key

varying vec3 wpos;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float rrect(vec2 p, vec2 h, float r) {
	vec2 d = abs(p) - h + r;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float d = rrect(p, outer_half, outer_radius);
	float n = noise(p * 0.05);
	vec3 grass = mix(vec3(0.2, 0.33, 0.12), vec3(0.28, 0.36, 0.15), n) * (0.85 + 0.3 * noise(p * 0.4));
	vec3 asphalt = vec3(0.12, 0.125, 0.13) * (0.9 + 0.2 * noise(p * 0.8));
	vec3 paving = vec3(0.36, 0.35, 0.33) * (0.9 + 0.1 * step(0.95, max(fract(p.x / 1.2), fract(p.y / 1.2)))) * (0.9 + 0.2 * n);
	vec3 col = grass;
	float rough = 0.9;
	float pz = kind == 2 ? 6.0 : plaza;
	if (d < pz) {
		col = paving;
		rough = 0.8;
	} else if (d < pz + 14.0 && kind != 2) {
		col = asphalt;
		float lane = step(abs(d - pz - 7.0), 0.08) * step(0.5, fract((p.x + p.y) / 6.0));
		col = mix(col, vec3(0.85, 0.8, 0.4), lane);
		rough = 0.7;
	} else {
		vec2 q = abs(p);
		// Corner car parks with bays.
		bool park = kind != 2 && q.x > outer_half.x * 0.35 && q.y > outer_half.y * 0.2 && d < pz + 110.0;
		if (kind == 2) {
			park = q.x < 60.0 && p.y < -outer_half.y - 30.0 && p.y > -outer_half.y - 90.0;
		}
		if (park) {
			col = asphalt;
			float bay = step(0.94, fract(p.x / 2.6)) * step(0.15, fract(p.y / 12.0)) * step(fract(p.y / 12.0), 0.85);
			col = mix(col, vec3(0.8), bay * 0.8);
			rough = 0.7;
		} else if (kind == 0) {
			vec2 g = fract(p / 95.0);
			vec2 block = floor(p / 95.0);
			float street = step(min(g.x, g.y), 0.14);
			float lot = hash(block);
			vec3 lot_col = lot < 0.3 ? grass * 0.9 : (lot < 0.6 ? vec3(0.3, 0.29, 0.28) : vec3(0.22, 0.22, 0.23));
			lot_col *= 0.85 + 0.3 * noise(p * 0.15);
			col = mix(lot_col, asphalt, street);
			rough = 0.8;
		} else if (kind == 1) {
			vec2 g = fract(p / vec2(140.0, 70.0));
			float street = step(min(g.x, g.y), 0.08);
			col = mix(grass, asphalt, street);
		} else {
			float path = step(abs(fract(p.x / 130.0) - 0.5), 0.02) + step(abs(fract(p.y / 110.0) - 0.5), 0.015);
			col = mix(grass * mix(0.95, 1.08, step(0.5, fract(p.x / 6.0))), vec3(0.45, 0.42, 0.38), clamp(path, 0.0, 1.0));
		}
	}
	// Wet surfaces darken and gloss.
	col *= mix(1.0, 0.65, wetness);
	rough = mix(rough, 0.25, wetness * step(0.6, rough) * (1.0 - step(0.85, rough)) + wetness * 0.3);
	// Distance from the stadium: floodlight spill near the walls only.
	float spill = 1.0 - smoothstep(0.0, 60.0, d);
	ALBEDO = col * mix(1.0, mix(0.07, 0.6, spill), night);
	// Street lights along roads at night.
	float road = step(pz, d) * step(d, pz + 14.0);
	EMISSION = vec3(1.0, 0.75, 0.45) * road * night * 0.05 * (0.6 + 0.4 * step(0.7, fract((p.x + p.y) / 30.0)));
	ROUGHNESS = rough;
}
