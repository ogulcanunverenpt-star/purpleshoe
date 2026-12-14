shader_type sky;
// Procedural sky for the stadium atmosphere presets: three-colour gradient,
// sun disc + halo, drifting fbm cloud layer lit from the sun, overcast
// darkening, stars and a moon at night. The scene's key light does not draw a
// disc (night floodlight key); the sun / moon direction comes from uniforms.

uniform vec3 top_color : source_color = vec3(0.16, 0.32, 0.62);
uniform vec3 horizon_color : source_color = vec3(0.7, 0.75, 0.82);
uniform vec3 ground_color : source_color = vec3(0.12, 0.13, 0.15);
uniform vec3 sun_dir = vec3(0.3, 0.8, -0.5);       // toward the sun
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.85);
uniform float sun_size = 0.9997;
uniform float sun_intensity = 6.0;
uniform float halo = 0.35;
uniform float cloud_cover = 0.35;                   // 0 clear .. 1 overcast
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shadow : source_color = vec3(0.55, 0.58, 0.65);
uniform float stars = 0.0;
uniform vec3 moon_dir = vec3(-0.4, 0.5, 0.6);
uniform float moon = 0.0;
uniform float exposure = 1.0;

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

float fbm(vec2 p, int oct) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < oct; i++) {
		v += a * noise(p);
		p = p * 2.07 + vec2(13.1, 7.7);
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sd = normalize(sun_dir);
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.55));
	} else {
		col = mix(horizon_color * 0.8, ground_color, clamp(-h * 6.0, 0.0, 1.0));
	}
	float cos_s = dot(d, sd);
	// Atmospheric glow round the sun (stronger near the horizon at sunset).
	col += sun_color * halo * pow(max(cos_s, 0.0), 8.0) * (0.4 + 0.6 * (1.0 - clamp(h * 2.0, 0.0, 1.0)));
	float cover = cloud_cover;
	float cloud_a = 0.0;
	if (h > 0.0) {
		vec2 uv = d.xz / (h + 0.12) * 1.6 + vec2(TIME * 0.006, TIME * 0.002);
		int oct = AT_CUBEMAP_PASS ? 3 : 5;
		float n = fbm(uv, oct);
		float density = smoothstep(1.0 - cover - 0.05, 1.0 - cover + 0.35, n + cover * 0.25);
		density *= smoothstep(0.0, 0.12, h);
		density = max(density, smoothstep(0.75, 1.0, cover) * 0.92 * smoothstep(0.0, 0.08, h));
		float lit = clamp(0.55 + 0.45 * cos_s + (n - 0.5) * 0.8, 0.0, 1.0);
		vec3 cc = mix(cloud_shadow, cloud_color, lit * (1.0 - cover * 0.45));
		cc += sun_color * pow(max(cos_s, 0.0), 12.0) * 0.6 * (1.0 - density);
		col = mix(col, cc, density);
		cloud_a = density;
	}
	// Sun disc (hidden by clouds).
	float disc = smoothstep(sun_size, sun_size + 0.00015, cos_s);
	col += sun_color * sun_intensity * disc * (1.0 - cloud_a) * step(0.0, sd.y + 0.02);
	if (stars > 0.0 && h > 0.0) {
		vec2 sp = d.xz / (h + 0.3) * 220.0;
		float s = step(0.9965, hash(floor(sp)));
		float tw = 0.6 + 0.4 * sin(TIME * 2.0 + hash(floor(sp) + 3.0) * 30.0);
		col += vec3(0.9, 0.93, 1.0) * s * tw * stars * (1.0 - cloud_a) * smoothstep(0.05, 0.3, h);
	}
	if (moon > 0.0) {
		float cm = dot(d, normalize(moon_dir));
		col += vec3(0.85, 0.88, 0.95) * smoothstep(0.99955, 0.9997, cm) * moon * 3.0 * (1.0 - cloud_a * 0.8);
		col += vec3(0.25, 0.3, 0.4) * pow(max(cm, 0.0), 40.0) * moon * 0.4;
	}
	COLOR = col * exposure;
}
