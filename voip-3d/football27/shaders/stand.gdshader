shader_type spatial;
// Surfaces of a swept stand tier (see StandMesher.tier_profile). UV.x = metres
// along the stand, UV.y = material class:
//   v >= 0      seating rows: row index + fraction (tread 0..0.75, riser 0.75..1)
//   -3          concrete      -4 soffit (underside, light fittings)
//   -10 - dist  front fascia (dist from its top; LED ribbon on upper tiers)
//   -30 + h     wall behind the last row (glazed hospitality boxes)
// Seats are painted so distant / unoccupied rows still read as seats; with
// `painted_crowd` on (Low quality) spectators are painted too.

uniform vec3 seat_a : source_color = vec3(0.6, 0.05, 0.08);
uniform vec3 seat_b : source_color = vec3(0.95, 0.95, 0.95);
uniform int seat_pattern = 0;
uniform vec3 concrete : source_color = vec3(0.55, 0.55, 0.57);
uniform vec3 fascia_color : source_color = vec3(0.12, 0.13, 0.16);
uniform bool ribbon_led = false;
uniform sampler2D ad_atlas : source_color, filter_linear_mipmap;
uniform float ad_count = 8.0;
uniform float ad_aspect = 6.4;
uniform float lights_on = 0.0;
uniform float painted_crowd = 0.0;
uniform float occupancy = 0.9;
uniform vec3 home_color : source_color = vec3(0.8, 0.1, 0.15);
uniform vec3 away_color : source_color = vec3(0.95, 0.95, 0.97);
uniform float excitement = 0.0;
uniform float aisle_spacing = 14.0;
instance uniform float tier_index = 0.0;
instance uniform float away_from = 1e9;
instance uniform float away_to = -1e9;

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

vec3 seat_color(float row, float seat) {
	if (seat_pattern == 1) {
		return mod(tier_index, 2.0) < 0.5 ? seat_a : seat_b;
	} else if (seat_pattern == 2) {
		// Accent rows and vertical blocks in the second colour.
		float accent = max(step(fract(row / 12.0), 0.17), step(fract(seat / 64.0), 0.06));
		return mix(seat_a, seat_b, accent);
	} else if (seat_pattern == 3) {
		return mix(seat_a, seat_b, step(0.7, hash(vec2(floor(seat / 9.0), floor(row / 3.0)))));
	}
	return seat_a;
}

void fragment() {
	float v = UV.y;
	float x = UV.x;
	vec3 col = concrete;
	float rough = 0.9;
	float metal = 0.0;
	vec3 emit = vec3(0.0);
	// Panel seams on concrete.
	float seam = step(0.97, fract(x / 6.0));
	if (v >= 0.0) {
		float row = floor(v);
		float f = fract(v);
		float seat_i = floor(x / 0.5);
		float sx = fract(x / 0.5);
		float aisle = step(fract(x / aisle_spacing), 1.2 / aisle_spacing);
		if (f > 0.749) {
			// Riser: concrete step face, darker.
			col = concrete * 0.62;
			if (aisle > 0.5) {
				col = concrete * 0.75;
			}
		} else {
			float t = f / 0.75;
			vec3 sc = seat_color(row, seat_i);
			col = concrete * 0.8;
			// Seat pan (front half) and seat back (rear), with gaps between seats.
			float in_seat = step(0.08, sx) * step(sx, 0.92);
			float pan = step(0.25, t) * step(t, 0.6);
			float back = step(0.7, t) * step(t, 0.97);
			col = mix(col, sc * 0.85, pan * in_seat);
			col = mix(col, sc, back * in_seat);
			rough = mix(0.9, 0.45, max(pan, back) * in_seat);
			if (aisle > 0.5) {
				col = concrete * (0.8 + 0.15 * step(0.5, fract(t * 2.0)));
				rough = 0.9;
			}
			if (painted_crowd > 0.5 && aisle < 0.5) {
				float h = hash(vec2(seat_i, row));
				if (h < occupancy) {
					float h2 = hash(vec2(seat_i + 17.3, row));
					float bob = sin(TIME * (1.5 + h2 * 2.0 + excitement * 6.0) + h * 40.0) * (0.03 + excitement * 0.1);
					vec2 c = vec2(sx - 0.5, t - 0.55 - bob);
					bool away = x > away_from && x < away_to;
					vec3 shirt = mix(home_color, away ? away_color : vec3(h2, fract(h2 * 7.0), fract(h2 * 13.0)), step(0.8, h2));
					if (away) {
						shirt = mix(away_color, vec3(0.15), step(0.75, h2));
					}
					shirt *= 0.7 + 0.35 * hash(vec2(seat_i, row + 3.1));
					float body = 1.0 - smoothstep(0.3, 0.36, length(c * vec2(1.0, 1.4)));
					vec3 skin = mix(vec3(0.93, 0.74, 0.6), vec3(0.3, 0.19, 0.12), hash(vec2(row, seat_i + 9.0)));
					float head = 1.0 - smoothstep(0.12, 0.16, length(c - vec2(0.0, 0.18)));
					col = mix(col, shirt, body);
					col = mix(col, skin, head);
				}
			}
		}
	} else if (v > -3.5) {
		col = concrete * (1.0 - 0.15 * seam);
	} else if (v > -4.5) {
		// Soffit: dark with ribs and light fittings.
		col = concrete * 0.45 * (1.0 - 0.3 * step(0.9, fract(x / 4.0)));
		float lamp = step(0.92, fract(x / 8.0)) * step(0.5, fract(x / 16.0));
		emit = vec3(1.0, 0.94, 0.82) * lamp * mix(0.3, 2.5, lights_on);
	} else if (v > -16.0) {
		float dist = -10.0 - v;
		col = fascia_color;
		rough = 0.5;
		if (ribbon_led && tier_index > 0.5 && dist < 1.1) {
			float u = (x + TIME * 1.6) / (1.1 * ad_aspect);
			float idx = mod(floor(u) + floor(TIME / 12.0), ad_count);
			vec2 auv = vec2((idx + fract(u)) / ad_count, clamp(dist / 1.1, 0.0, 1.0));
			vec3 ad = texture(ad_atlas, auv).rgb;
			vec2 px = fract(vec2(x * 30.0, dist * 30.0));
			ad *= 0.7 + 0.3 * step(0.2, px.x) * step(0.2, px.y);
			col = ad * 0.2;
			emit = ad * 1.4;
		} else {
			col *= 1.0 - 0.2 * step(0.985, fract(x / 4.0));
		}
	} else {
		// Wall behind the last row: glazed boxes when tall enough.
		float h = v + 30.0;
		float glazed = step(0.7, h) * step(h, 3.4) * step(0.04, fract(x / 4.0));
		col = mix(concrete * 0.7, vec3(0.05, 0.07, 0.1), glazed);
		rough = mix(0.85, 0.08, glazed);
		metal = 0.3 * glazed;
		float room = step(0.45, hash(vec2(floor(x / 4.0), 3.0)));
		emit = vec3(1.0, 0.85, 0.62) * glazed * room * mix(0.04, 0.6, lights_on);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
