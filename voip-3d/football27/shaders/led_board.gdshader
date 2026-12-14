shader_type spatial;
render_mode unshaded;
// Pitch-side LED board. Cycles original adverts from an atlas rendered by
// StadiumScreens (ads side by side, each `ad_aspect` wide : 1 high), scrolling
// in blocks, with animated interludes. Visible LED pixel grid up close.

uniform sampler2D ad_atlas : source_color, filter_linear_mipmap;
uniform float ad_count = 8.0;
uniform float ad_aspect = 6.4;
uniform float length_m = 100.0;
uniform float height_m = 0.9;
uniform float brightness = 1.5;
uniform float offset = 0.0;
uniform vec3 color_a : source_color = vec3(0.78, 1.0, 0.24);
uniform vec3 color_b : source_color = vec3(0.14, 0.88, 1.0);
uniform vec3 color_bg : source_color = vec3(0.03, 0.05, 0.12);

void fragment() {
	vec2 p = vec2(UV.x * length_m, (1.0 - UV.y) * height_m);
	float ad_len = height_m * ad_aspect;
	float t = TIME + offset;
	// 20 s per rotation: 16 s of adverts (slow scroll), 4 s interlude.
	float cyc = mod(t, 20.0);
	float rot = floor(t / 20.0);
	float scroll = cyc * 0.9;
	float u = (p.x + scroll) / ad_len;
	float idx = mod(floor(u) + rot * 3.0, ad_count);
	vec2 auv = vec2((idx + fract(u)) / ad_count, 1.0 - p.y / height_m);
	vec3 ad = texture(ad_atlas, auv).rgb;
	// Interlude: club colour chevrons sweeping.
	float chev = step(0.5, fract((p.x + abs(p.y - height_m * 0.5) * 2.0) * 0.25 - t * 1.2));
	vec3 inter = mix(color_bg, mix(color_a, color_b, 0.5 + 0.5 * sin(p.x * 0.05 + t)), chev);
	float blend = smoothstep(15.6, 16.0, cyc) * (1.0 - smoothstep(19.6, 20.0, cyc));
	vec3 col = mix(ad, inter, blend);
	// Wipe between rotations.
	float wipe = smoothstep(0.0, 0.4, cyc) ;
	col *= mix(0.2, 1.0, step(p.x / length_m, wipe * 1.2));
	vec2 px = fract(p * 42.0);
	float grid = 0.72 + 0.28 * step(0.18, px.x) * step(0.18, px.y);
	float fade = clamp(fwidth(p.x) * 30.0, 0.0, 1.0);
	col *= mix(grid, 0.86, fade);
	col = mix(col, vec3(0.015), step(p.y, height_m * 0.04) + step(height_m * 0.96, p.y));
	ALBEDO = col * brightness;
}
