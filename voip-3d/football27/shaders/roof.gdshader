shader_type spatial;
// Stadium roof slab (StandMesher.roof_profile / gable_profile). UV.x metres
// along the roof, UV.y: 1 top sheeting, 3 front fascia, -3 concrete/steel,
// >= 100 underside (100 + distance from the front edge).

uniform vec3 roof_color : source_color = vec3(0.85, 0.86, 0.9);
uniform vec3 fascia_color : source_color = vec3(0.92, 0.93, 0.95);
uniform vec3 steel : source_color = vec3(0.32, 0.34, 0.38);
uniform float lights_on = 0.0;

void fragment() {
	float v = UV.y;
	float x = UV.x;
	vec3 col = steel;
	float rough = 0.5;
	float metal = 0.6;
	vec3 emit = vec3(0.0);
	if (v >= 99.0) {
		float dist = v - 100.0;
		// Rafters every 8 m, purlins every 2 m, light gantry near the front.
		float rafter = step(0.93, fract(x / 8.0));
		float purlin = step(0.9, fract(dist / 2.0));
		col = steel * (0.55 + 0.25 * max(rafter, purlin));
		float gantry = step(1.0, dist) * step(dist, 2.2);
		float lamp = gantry * step(0.55, fract(x / 3.0));
		col = mix(col, vec3(0.9), lamp * 0.4);
		emit = vec3(1.0, 0.97, 0.9) * lamp * mix(0.0, 6.0, lights_on);
	} else if (v > 2.5) {
		col = fascia_color;
		rough = 0.35;
		metal = 0.3;
		col *= 1.0 - 0.15 * step(0.97, fract(x / 5.0));
	} else if (v > 0.5) {
		// Profiled metal sheeting with ribs along the slope.
		float rib = smoothstep(0.0, 0.15, abs(fract(x / 0.6) - 0.5));
		col = roof_color * (0.85 + 0.15 * rib);
		col *= 1.0 - 0.18 * step(0.985, fract(x / 18.0));
		rough = 0.45;
		metal = 0.55;
	} else {
		col = steel * 0.8;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	EMISSION = emit;
}
