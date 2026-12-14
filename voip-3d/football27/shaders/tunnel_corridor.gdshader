shader_type spatial;
render_mode unshaded;
// Players' tunnel mouth: a painted, lit corridor leading to the dressing
// rooms (walls, ceiling strip lights and floor converging to a far door).

uniform vec3 accent : source_color = vec3(0.8, 0.1, 0.15);

void fragment() {
	vec2 p = vec2(UV.x - 0.5, 0.5 - UV.y);          // centre origin, y up
	vec2 vp = vec2(0.0, 0.08);                        // vanishing point
	vec2 q = p - vp;
	// Depth from the corridor's box: walls |x| = 0.42, floor -0.5, ceiling 0.42.
	float depth_x = 0.42 / max(abs(q.x), 0.001);
	float depth_y = q.y > 0.0 ? 0.34 / max(q.y, 0.001) : 0.58 / max(-q.y, 0.001);
	float depth = min(depth_x, depth_y);
	bool wall = depth_x < depth_y;
	float door = step(abs(q.x), 0.07) * step(abs(q.y + 0.04), 0.1);
	vec3 col;
	if (door > 0.5) {
		col = vec3(1.0, 0.95, 0.85) * 1.6;
	} else if (wall) {
		float stripe = step(0.85, fract(depth * 0.6));
		col = mix(vec3(0.16, 0.17, 0.2), accent * 0.7, step(-0.18, q.y) * step(q.y, -0.1));
		col *= 1.0 / (1.0 + depth * 0.12);
		col += vec3(0.05) * stripe;
	} else if (q.y > 0.0) {
		float lamp = step(abs(q.x), 0.05 * q.y / 0.34 * 3.0) * step(0.6, fract(depth * 0.5));
		col = vec3(0.12) / (1.0 + depth * 0.1) + vec3(1.0, 0.96, 0.88) * lamp * 1.5;
	} else {
		col = vec3(0.2, 0.22, 0.25) / (1.0 + depth * 0.1);
		col = mix(col, accent * 0.5, step(abs(q.x) / -q.y, 0.25) * 0.5);
	}
	float frame = 1.0 - step(abs(p.x), 0.47) * step(abs(p.y), 0.47);
	ALBEDO = mix(col, vec3(0.05), frame);
}
