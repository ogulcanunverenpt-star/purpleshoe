shader_type spatial;
// FOOTBALL 27 match ball: white shell with three orthogonal great-circle bands
// (lime, cyan, navy) so rotation and spin are easy to read at broadcast range.

uniform vec3 base_color : source_color = vec3(0.96, 0.97, 1.0);
uniform vec3 band_a : source_color = vec3(0.78, 1.0, 0.24);
uniform vec3 band_b : source_color = vec3(0.14, 0.88, 1.0);
uniform vec3 band_c : source_color = vec3(0.05, 0.07, 0.16);
uniform float band_width = 0.16;

varying vec3 obj_n;

void vertex() {
	obj_n = normalize(VERTEX);
}

float band(float d) {
	float w = fwidth(d) * 1.5;
	return 1.0 - smoothstep(band_width - w, band_width + w, abs(d));
}

void fragment() {
	vec3 n = normalize(obj_n);
	vec3 col = base_color;
	// Twisted bands look more like a modern match ball than straight rings.
	float twist = 0.35 * sin(n.y * 3.0);
	float a = band(n.x * cos(twist) + n.z * sin(twist));
	float b = band(n.y);
	float c = band(n.z * cos(twist) - n.x * sin(twist));
	col = mix(col, band_c, c);
	col = mix(col, band_b, b * 0.9);
	col = mix(col, band_a, a);
	ALBEDO = col;
	ROUGHNESS = 0.38;
	SPECULAR = 0.6;
	CLEARCOAT = 0.4;
	CLEARCOAT_ROUGHNESS = 0.3;
}
