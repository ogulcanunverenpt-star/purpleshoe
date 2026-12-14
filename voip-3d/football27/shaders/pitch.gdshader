shader_type spatial;
// Procedural football pitch. Mowing pattern (stripes / checkerboard /
// diagonal / wide stripes) with view-dependent sheen (blades lean with the
// mower), multi-scale colour variation, wear (goal mouths, penalty spots,
// centre, assistant referees' running strips), divots, technical areas and
// every IFAB marking drawn analytically with screen-space anti-aliasing.
// Wet mode darkens, glosses and ripples the surface. Sizes in metres.

uniform vec3 grass_a : source_color = vec3(0.2, 0.45, 0.13);
uniform vec3 grass_b : source_color = vec3(0.155, 0.37, 0.105);
uniform vec3 grass_outer : source_color = vec3(0.14, 0.33, 0.1);
uniform vec3 worn_color : source_color = vec3(0.36, 0.33, 0.18);
uniform vec3 line_color : source_color = vec3(0.93, 0.95, 0.93);
uniform float half_length = 52.5;
uniform float half_width = 34.0;
uniform float line_width = 0.12;
uniform float stripe_width = 5.25;
uniform float detail = 1.0;
uniform int mow = 0;
uniform float wetness = 0.0;
uniform float rain = 0.0;
uniform float wear_amount = 1.0;
uniform vec2 pitch_origin = vec2(0.0);
uniform bool tech_areas = true;
// Markings follow the mesh's own axes (so the stadium can be rotated) instead of world XZ.
uniform bool local_space = false;
uniform vec2 tech_x = vec2(6.5, 17.5);    // bench technical area |x| range (main-stand side)

varying vec3 wpos;
varying vec2 lpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	lpos = VERTEX.xz;
}

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h);
}

float rect_outline(vec2 p, vec2 c, vec2 h) {
	vec2 d = abs(p - c) - h;
	return abs(length(max(d, 0.0)) + min(max(d.x, d.y), 0.0));
}

float markings(vec2 p, out float spot) {
	float lw2 = line_width * 0.5;
	float hl = half_length;
	float hw = half_width;
	float d = rect_outline(p, vec2(0.0), vec2(hl - lw2, hw - lw2));
	d = min(d, seg(p, vec2(0.0, -hw), vec2(0.0, hw)));
	d = min(d, abs(length(p) - (9.15 - lw2)));
	spot = length(p) - 0.15;
	vec2 m = vec2(abs(p.x), p.y);
	d = min(d, rect_outline(m, vec2(hl - 8.25, 0.0), vec2(8.25 - lw2, 20.16 - lw2)));
	d = min(d, rect_outline(m, vec2(hl - 2.75, 0.0), vec2(2.75 - lw2, 9.16 - lw2)));
	vec2 ps = vec2(hl - 11.0, 0.0);
	spot = min(spot, length(m - ps) - 0.13);
	float arc = abs(length(m - ps) - (9.15 - lw2));
	if (m.x > hl - 16.5) {
		arc = 1e3;
	}
	d = min(d, arc);
	vec2 q = abs(p);
	float corner = abs(length(q - vec2(hl, hw)) - (1.0 - lw2));
	if (q.x > hl || q.y > hw) {
		corner = 1e3;
	}
	d = min(d, corner);
	// Optional 9.15 m marks off the corner arcs (outside the field).
	d = min(d, seg(q, vec2(hl - 9.15, hw), vec2(hl - 9.15, hw + 0.3)));
	d = min(d, seg(q, vec2(hl, hw - 9.15), vec2(hl + 0.3, hw - 9.15)));
	if (tech_areas && p.y < -hw) {
		// Technical areas: dashed outline 1 m from the touchline (main-stand side).
		float tx = abs(p.x);
		float dash = step(0.5, fract((tx + p.y) / 0.6));
		float ta = 1e3;
		ta = min(ta, seg(vec2(tx, p.y), vec2(tech_x.x, -hw - 1.0), vec2(tech_x.y, -hw - 1.0)));
		ta = min(ta, seg(vec2(tx, p.y), vec2(tech_x.x, -hw - 1.0), vec2(tech_x.x, -hw - 3.8)));
		ta = min(ta, seg(vec2(tx, p.y), vec2(tech_x.y, -hw - 1.0), vec2(tech_x.y, -hw - 3.8)));
		d = min(d, ta + (1.0 - dash) * 1e3);
	}
	return d;
}

float mow_pattern(vec2 p) {
	float sx = floor((p.x + half_length) / stripe_width);
	if (mow == 1) {
		return mod(sx + floor((p.y + half_width) / (half_width * 2.0 / 8.0)), 2.0);
	} else if (mow == 2) {
		return mod(floor((p.x + p.y * 0.85) / (stripe_width * 1.2)), 2.0);
	} else if (mow == 3) {
		float wide = mod(floor((p.x + half_length) / (stripe_width * 2.0)), 2.0);
		float ring = mod(floor(length(p) / 3.05), 2.0);
		return length(p) < 9.15 ? ring : wide;
	}
	return mod(sx, 2.0);
}

void fragment() {
	vec2 p = (local_space ? lpos : wpos.xz) - pitch_origin;
	vec2 q = abs(p);
	bool on_pitch = q.x < half_length + 1.5 && q.y < half_width + 1.5;
	float stripe = mow_pattern(p);
	vec3 view_w = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	// Blades lean along the mowing direction: the stripe's look flips with view.
	vec2 mow_dir = mow == 2 ? normalize(vec2(1.0, 0.85)) : vec2(1.0, 0.0);
	if (mow == 1 && mod(floor((p.y + half_width) / (half_width / 4.0)), 2.0) > 0.5) {
		mow_dir = vec2(0.0, 1.0);
	}
	float lean = dot(view_w.xz, mow_dir);
	float sheen = 0.5 + 0.5 * lean * (stripe * 2.0 - 1.0);
	vec3 col = mix(grass_b, grass_a, mix(stripe, sheen, 0.4));
	if (!on_pitch) {
		col = grass_outer * (0.95 + 0.1 * stripe);
	}
	// Colour variation: large patches (drainage / sun), medium clumps, fine blades.
	float n_large = fbm(p * 0.06);
	float n_mid = vnoise(p * 1.7);
	float dist = length(wpos - CAMERA_POSITION_WORLD);
	float fine_fade = clamp(1.0 - dist / 60.0, 0.0, 1.0) * detail;
	float n_fine = mix(0.5, vnoise(p * 22.0) * 0.6 + vnoise(p * 61.0) * 0.4, fine_fade);
	col *= 0.86 + 0.24 * n_large;
	col *= 0.95 + 0.1 * n_mid;
	col *= 0.9 + 0.2 * n_fine;
	col = mix(col, col * vec3(1.1, 1.05, 0.78), smoothstep(0.58, 0.85, fbm(p * 0.19 + 7.0)) * 0.45);

	// Wear: goal mouths, penalty spots, centre, keepers' lines, ARs' strips.
	float wear = 0.0;
	vec2 gm = vec2(q.x - (half_length - 3.5), p.y);
	wear = max(wear, (1.0 - smoothstep(0.8, 4.5, length(gm * vec2(0.75, 0.42)))) * 0.42);
	wear = max(wear, (1.0 - smoothstep(0.3, 2.0, length(vec2(q.x - (half_length - 11.0), p.y)))) * 0.3);
	wear = max(wear, (1.0 - smoothstep(0.0, 2.6, length(p))) * 0.32);
	float ar = step(0.0, p.x * sign(p.y)) * (1.0 - smoothstep(0.4, 1.4, abs(q.y - half_width - 1.2))) * step(q.x, half_length - 2.0);
	wear = max(wear, ar * 0.22);
	wear *= (0.45 + 0.55 * smoothstep(0.3, 0.7, fbm(p * 0.9))) * wear_amount;
	col = mix(col, worn_color, wear);
	// Divots and repaired patches.
	vec2 dc = floor(p / 1.6);
	float dh = hash(dc);
	if (on_pitch && dh > 0.985) {
		vec2 dp = fract(p / 1.6) - vec2(0.3 + 0.4 * hash(dc + 3.0), 0.3 + 0.4 * hash(dc + 5.0));
		float div = 1.0 - smoothstep(0.03, 0.06, length(dp * vec2(1.0, 1.8)));
		col = mix(col, dh > 0.993 ? worn_color * 0.7 : col * 1.18, div * 0.8 * wear_amount);
	}

	float spot;
	float d = markings(p, spot);
	float aa = max(fwidth(d), 0.002) * 1.2;
	float lw2 = line_width * 0.5;
	float line_mask = 1.0 - smoothstep(lw2 - aa, lw2 + aa, d);
	float aas = max(fwidth(spot), 0.002);
	line_mask = max(line_mask, 1.0 - smoothstep(-aas, aas, spot));
	line_mask *= 0.86 + 0.14 * n_fine;
	col = mix(col, line_color, line_mask);

	// Wet pitch: darker, glossier, puddle sheen in the worn areas.
	float puddle = smoothstep(0.25, 0.4, wear) * wetness;
	col *= mix(vec3(1.0), vec3(0.74, 0.8, 0.72), wetness);
	ALBEDO = col;
	float rough = mix(0.92, 0.75, line_mask);
	rough = mix(rough, mix(0.38, 0.12, puddle), wetness);
	ROUGHNESS = rough;
	SPECULAR = mix(0.25, 0.45, wetness);
	vec2 g = vec2(vnoise(p * 14.0), vnoise(p * 14.0 + 31.0)) - 0.5;
	vec2 g2 = vec2(vnoise(p * 47.0 + 3.0), vnoise(p * 47.0 + 11.0)) - 0.5;
	vec2 nrm = (g * 0.35 + g2 * 0.25 * fine_fade) * detail * (1.0 - puddle * 0.8);
	if (rain > 0.0) {
		// Rain ripples: expanding rings in random cells.
		vec2 rc = floor(p / 0.7);
		float t0 = hash(rc) * 1.3;
		float age = fract(TIME * 0.8 + t0);
		vec2 rp = fract(p / 0.7) - 0.5 - (vec2(hash(rc + 1.7), hash(rc + 4.1)) - 0.5) * 0.5;
		float r = length(rp);
		float ring = sin((r - age * 0.45) * 60.0) * exp(-abs(r - age * 0.45) * 30.0) * (1.0 - age);
		nrm += rp / max(r, 0.001) * ring * 0.4 * rain * fine_fade;
	}
	NORMAL_MAP = normalize(vec3(nrm, 1.0)) * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
}
