shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, blend_mix;
// Translucent polycarbonate inner roof band with steel ribs.

uniform vec3 tint : source_color = vec3(0.82, 0.88, 0.92);
uniform vec3 steel : source_color = vec3(0.35, 0.37, 0.4);

void fragment() {
	float x = UV.x;
	float rib = step(0.9, fract(x / 4.0));
	float d = UV.y >= 99.0 ? UV.y - 100.0 : 0.0;
	float cross_rib = step(0.9, fract(d / 3.0));
	float frame = max(rib, cross_rib);
	ALBEDO = mix(tint, steel, frame);
	ALPHA = mix(0.38, 1.0, frame);
	ROUGHNESS = mix(0.15, 0.5, frame);
	METALLIC = 0.2;
	SPECULAR = 0.6;
}
