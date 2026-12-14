shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;
// One spectator per instance: a 0.56 x 1.1 m card facing the pitch on which
// the fragment shader draws a seated / standing person (shirt, trousers,
// head, hair or hat, scarf, arms). Animation is all GPU-side: idle bob and
// sway, standing up, jumping and arms up when their team scores, hands on
// heads for a near miss, clapping, and a Mexican wave travelling round.
//
// COLOR = shirt colour (a = hair darkness).
// INSTANCE_CUSTOM: x allegiance (0 home, 1 away, 0.5 neutral), y random,
//                  z skin tone, w >= 0.5 for safe-standing supporters.

uniform vec3 home_color : source_color = vec3(0.8, 0.1, 0.15);
uniform vec3 away_color : source_color = vec3(0.1, 0.3, 0.85);
uniform float cheer_home = 0.0;
uniform float cheer_away = 0.0;
uniform float ooh = 0.0;
uniform float applause = 0.0;
uniform float wave_angle = 0.0;
uniform float wave_amp = 0.0;
uniform float rain = 0.0;

varying float v_cheer;
varying float v_stand;
varying float v_rnd;
varying float v_arms;
varying float v_ooh;
varying float v_clap;
varying float v_alleg;
varying float v_skin;

float hash1(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void vertex() {
	float alleg = INSTANCE_CUSTOM.x;
	float rnd = INSTANCE_CUSTOM.y;
	v_rnd = rnd;
	v_alleg = alleg;
	v_skin = INSTANCE_CUSTOM.z;
	float cheer = mix(cheer_home, cheer_away, alleg);
	// Neutral fans react to both, a little.
	cheer = mix(cheer, max(cheer_home, cheer_away) * 0.35, step(0.25, alleg) * step(alleg, 0.75));
	float terrace = step(0.5, INSTANCE_CUSTOM.w);
	vec3 wp = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float ang = atan(wp.z, wp.x);
	float da = abs(mod(ang - wave_angle + 3.14159265, 6.2831853) - 3.14159265);
	float wave = wave_amp * exp(-da * da / 0.035);
	float jumper = step(0.35, rnd);
	float stand = max(terrace, max(cheer * step(0.15, rnd), max(wave, ooh * step(0.4, rnd))));
	v_stand = stand;
	v_cheer = cheer;
	v_ooh = ooh * step(0.3, fract(rnd * 7.3));
	v_arms = max(cheer * step(0.25, fract(rnd * 3.7)), wave * 0.9);
	v_clap = max(applause, terrace * 0.35) * step(0.3, fract(rnd * 5.1));
	float t = TIME;
	float jump = cheer * jumper * max(0.0, sin(t * (7.0 + rnd * 4.0) + rnd * 40.0)) * 0.22;
	jump += terrace * (0.03 + 0.05 * step(0.6, fract(rnd * 11.0))) * max(0.0, sin(t * 5.5 + rnd * 12.0));
	float bob = sin(t * (1.1 + rnd * 1.5) + rnd * 60.0) * 0.015;
	VERTEX.y += stand * 0.34 + jump + bob;
	VERTEX.x += sin(t * (0.6 + rnd) + rnd * 30.0) * 0.025 * UV.y * (1.0 - UV.y * 0.0);
	// Lean slightly forward when tense.
	VERTEX.z += (v_ooh * 0.08 + cheer * 0.04) * (1.0 - UV.y);
}

float box(vec2 p, vec2 c, vec2 h, float r) {
	vec2 d = abs(p - c) - h + r;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - r;
}

float capsule(vec2 p, vec2 a, vec2 b, float r) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
	return length(pa - ba * h) - r;
}

void fragment() {
	// Card space in metres: x -0.28..0.28, y 0..1.1 (bottom to top).
	vec2 p = vec2((UV.x - 0.5) * 0.56, (1.0 - UV.y) * 1.1);
	float rnd = v_rnd;
	vec3 shirt = COLOR.rgb;
	float alleg = v_alleg;
	vec3 team = mix(home_color, away_color, step(0.5, alleg));
	float skin_t = v_skin;
	vec3 skin = mix(vec3(0.93, 0.74, 0.6), vec3(0.3, 0.19, 0.12), skin_t);
	float hair_dark = COLOR.a;
	vec3 hair = mix(vec3(0.55, 0.42, 0.26), vec3(0.05, 0.04, 0.035), hair_dark);
	hair = mix(hair, vec3(0.62), step(0.93, fract(rnd * 17.0)));
	float width = mix(0.86, 1.12, fract(rnd * 13.0));
	vec2 q = vec2(p.x / width, p.y);

	// Torso + shoulders, trousers below.
	float torso = box(q, vec2(0.0, 0.42), vec2(0.17, 0.26), 0.07);
	float legs = box(q, vec2(0.0, 0.09), vec2(0.15, 0.12), 0.03);
	float neck = box(q, vec2(0.0, 0.7), vec2(0.04, 0.05), 0.02);
	vec2 hc = vec2(0.0, 0.8 + 0.01 * sin(rnd * 50.0));
	float head = length((q - hc) * vec2(1.0, 0.86)) - 0.1;
	float hair_cap = max(head, -(q.y - (hc.y + 0.02 - 0.03 * fract(rnd * 29.0))));
	float hat = step(0.82, fract(rnd * 23.0)) + rain * step(0.4, fract(rnd * 23.0));
	// Arms: down at the sides, raised, hands on head (ooh) or clapping.
	float up = clamp(v_arms, 0.0, 1.0);
	float wave_a = sin(TIME * 9.0 + rnd * 20.0) * 0.03 * up;
	vec2 sh_l = vec2(-0.17, 0.62);
	vec2 sh_r = vec2(0.17, 0.62);
	vec2 hand_down_l = vec2(-0.2, 0.3);
	vec2 hand_down_r = vec2(0.2, 0.3);
	vec2 hand_up_l = vec2(-0.25 + wave_a, 1.02);
	vec2 hand_up_r = vec2(0.25 - wave_a, 1.02);
	vec2 hand_head_l = vec2(-0.09, 0.9);
	vec2 hand_head_r = vec2(0.09, 0.9);
	float clap = abs(sin(TIME * 11.0 + rnd * 30.0));
	vec2 hand_clap_l = vec2(-0.03 - 0.05 * clap, 0.5);
	vec2 hand_clap_r = vec2(0.03 + 0.05 * clap, 0.5);
	vec2 hl = mix(hand_down_l, hand_clap_l, v_clap);
	vec2 hr = mix(hand_down_r, hand_clap_r, v_clap);
	hl = mix(hl, hand_head_l, v_ooh);
	hr = mix(hr, hand_head_r, v_ooh);
	hl = mix(hl, hand_up_l, up);
	hr = mix(hr, hand_up_r, up);
	float arm_l = capsule(q, sh_l, hl, 0.045);
	float arm_r = capsule(q, sh_r, hr, 0.045);
	float arms = min(arm_l, arm_r);
	float hands = min(length(q - hl), length(q - hr)) - 0.04;
	// Scarf: round the neck, or held up between raised hands.
	float has_scarf = step(0.55, fract(rnd * 31.0)) * step(alleg, 0.75) + step(0.75, alleg) * step(0.5, fract(rnd * 31.0));
	float scarf_neck = box(q, vec2(0.0, 0.64), vec2(0.13, 0.035), 0.02);
	float scarf_up = capsule(q, hl + vec2(0.0, 0.02), hr + vec2(0.0, 0.02), 0.035);
	float scarf = mix(scarf_neck, scarf_up, step(0.6, up) * step(0.5, fract(rnd * 3.3)));
	scarf = has_scarf > 0.5 ? scarf : 1.0;

	float body = min(min(torso, legs), min(neck, min(head, min(arms, hands))));
	body = min(body, scarf);
	float aa = fwidth(body) * 0.75 + 0.002;
	float alpha = 1.0 - smoothstep(-aa, aa, body);

	vec3 col = shirt;
	col = mix(col, mix(vec3(0.08, 0.09, 0.12), vec3(0.2, 0.22, 0.3), fract(rnd * 5.0)), step(legs, 0.0) * step(0.0, torso));
	col = mix(col, skin, step(neck, 0.0));
	col = mix(col, skin * 0.95, step(head, 0.0));
	col = mix(col, hair, step(hair_cap, 0.0));
	col = mix(col, mix(team, vec3(0.1), step(0.5, fract(rnd * 41.0)) * 0.6), step(hair_cap, 0.0) * step(0.5, hat));
	col = mix(col, shirt, step(arms, 0.0));
	col = mix(col, skin, step(hands, 0.0));
	float stripes = step(0.5, fract(q.x * 14.0 + q.y * 3.0));
	vec3 scarf_col = mix(team, vec3(0.95), stripes * 0.8);
	col = mix(col, scarf_col, step(scarf, 0.0));
	// Simple facial shading at close range.
	float eyes = step(length((q - hc - vec2(-0.035, 0.0)) * vec2(1.0, 1.6)), 0.012) + step(length((q - hc - vec2(0.035, 0.0)) * vec2(1.0, 1.6)), 0.012);
	col = mix(col, vec3(0.05), eyes * step(head, 0.0) * step(0.0, hair_cap) * 0.7 * float(FRONT_FACING));
	if (!FRONT_FACING) {
		col = mix(col, hair, step(head, 0.0));
		col *= 0.85;
	}
	// Cheap volume: darker toward the silhouette edge.
	col *= 0.78 + 0.22 * smoothstep(0.0, -0.06, body);
	ALBEDO = col;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	ALPHA = alpha;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(64.0, 128.0);
}
