shader_type spatial;
// Footballer skin: CC0 MakeHuman albedo + tint, subsurface scattering, procedural
// micro-detail, and facial hair / buzz cut drawn from vertex-colour zones that the
// Blender pipeline paints (R beard zone, G scalp, B |x| from face centre, A height).

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 tint = vec3(1.0);
uniform float roughness = 0.52;
uniform float sss = 0.32;
uniform vec4 hair_color : source_color = vec4(0.08, 0.06, 0.05, 1.0);
uniform float stubble = 0.0;       // 0..1 shadow of short facial hair
uniform float beard = 0.0;         // 0..1 full-beard density
uniform int beard_style = 0;       // 0 full, 1 goatee, 2 moustache + goatee, 3 chin strap
uniform float buzz = 0.0;          // 0..1 buzz-cut density on the scalp
uniform float sweat = 0.0;         // extra sheen late in matches
uniform float detail = 1.0;        // 0 at distance (cheaper)

varying vec4 zone;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	zone = COLOR;
}

void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb * tint;
	float beard_zone = zone.r;
	float xc = zone.b;     // 0 at the face centre line, 1 at the sides
	float edge_n = vnoise(UV * 700.0) - 0.5;   // ragged hair lines, not stencils
	float hz = zone.a + edge_n * 0.035;   // 0 under the chin, ~0.6 nose base, ~0.85 eyes
	xc += edge_n * 0.04;
	// The painted zone runs up to the eyes; facial hair grows below the nose
	// base (hz ~0.5) on the cheeks, a little higher towards the sideburns.
	float cheek_line = 0.62 + 0.1 * smoothstep(0.5, 0.95, xc);
	float lower = 1.0 - smoothstep(cheek_line - 0.04, cheek_line + 0.02, hz);
	// Lips stay clear (hz ~0.45-0.56 near the centre line).
	float lips = smoothstep(0.43, 0.46, hz) * (1.0 - smoothstep(0.54, 0.57, hz)) * (1.0 - smoothstep(0.26, 0.34, xc));
	lower *= 1.0 - lips;
	float tache = smoothstep(0.54, 0.57, hz) * (1.0 - smoothstep(0.61, 0.64, hz)) * (1.0 - smoothstep(0.3, 0.42, xc));
	float goatee = (1.0 - smoothstep(0.2, 0.3, xc)) * (1.0 - smoothstep(0.41, 0.45, hz));
	float style_mask = lower;
	if (beard_style == 1) {
		style_mask = goatee;
	} else if (beard_style == 2) {
		style_mask = max(goatee, tache);
	} else if (beard_style == 3) {
		style_mask = lower * max(smoothstep(0.5, 0.65, xc), 1.0 - smoothstep(0.12, 0.2, hz));
	}
	float strands = vnoise(UV * 2600.0) * 0.6 + vnoise(UV * 900.0) * 0.4;
	float full = 0.85 * beard_zone * style_mask * beard * smoothstep(0.3, 0.6, strands + beard * 0.3);
	// Stubble: dark, fine dots of hair under the skin across the whole beard area.
	float dots = smoothstep(0.45, 0.75, vnoise(UV * 3400.0));
	float shadow = beard_zone * lower * stubble * (0.45 + 0.55 * dots);
	float scalp = zone.g * buzz * (0.6 + 0.4 * vnoise(UV * 2200.0));
	vec3 col = base;
	col = mix(col, mix(col * 0.5, hair_color.rgb + col * 0.2, 0.5), clamp(shadow * 1.05, 0.0, 0.8));
	col = mix(col, hair_color.rgb, clamp(full + scalp * 0.85, 0.0, 1.0));
	ALBEDO = col;
	float pores = (vnoise(UV * 1800.0) - 0.5) * detail;
	ROUGHNESS = clamp(roughness + pores * 0.12 - sweat * 0.2 + (full + scalp) * 0.3, 0.2, 1.0);
	SPECULAR = 0.42;
	SSS_STRENGTH = sss * (1.0 - full);
	// micro relief from the same noise
	float n1 = vnoise(UV * 1800.0 + vec2(0.37, 0.0));
	float n2 = vnoise(UV * 1800.0 + vec2(0.0, 0.37));
	NORMAL_MAP = normalize(vec3(0.5 + (n1 - pores - 0.5) * 0.25 * detail, 0.5 + (n2 - pores - 0.5) * 0.25 * detail, 1.0));
	NORMAL_MAP_DEPTH = 0.6;
}
