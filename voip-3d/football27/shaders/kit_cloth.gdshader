shader_type spatial;
// Football kit fabric. UV2 ("UVKit" from the Blender pipeline) holds rest-space
// coordinates: shirt/shorts/socks (x [+10 on the front], z); boots/gloves (y, z).
// Draws the club pattern, collar/cuff trims, name + number (text_tex), a knit
// micro-normal and sheen.

uniform int piece = 0;            // 0 shirt, 1 shorts, 2 socks, 3 boots, 4 gloves
uniform vec3 c_primary : source_color = vec3(0.8, 0.1, 0.1);
uniform vec3 c_secondary : source_color = vec3(1.0);
uniform vec3 c_trim : source_color = vec3(1.0);
uniform int pattern = 0;          // 0 plain, 1 stripes, 2 hoops, 3 halves, 4 sash, 5 pinstripes, 6 gradient
uniform sampler2D text_tex : source_color, filter_linear_mipmap;
uniform bool has_text = false;
uniform vec3 text_color : source_color = vec3(1.0);
uniform float collar_z = 1.445;
uniform float detail = 1.0;

varying vec2 kuv;

void vertex() {
	kuv = vec2(UV2.x, 1.0 - UV2.y);   // glTF stores V flipped: undo it to get rest-space height
}

float knit(vec2 p) {
	return sin(p.x * 2200.0) * 0.5 + sin(p.y * 1700.0 + sin(p.x * 900.0)) * 0.5;
}

vec4 text_at(vec2 uv) {
	if (!has_text || uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
		return vec4(0.0);
	}
	return texture(text_tex, uv);
}

void fragment() {
	bool front = kuv.x > 5.0;
	float x = front ? kuv.x - 10.0 : kuv.x;
	float z = kuv.y;
	vec3 col = c_primary;
	float rough = 0.72;
	float sheen = 0.25;
	if (piece == 0 || piece == 1) {
		float pm = 0.0;
		if (pattern == 1) pm = step(0.5, fract(x * 7.0 + 0.25));
		else if (pattern == 2) pm = step(0.5, fract(z * 6.0));
		else if (pattern == 3) pm = step(0.0, x) ;
		else if (pattern == 4) pm = step(abs(x * 0.9 + (z - 1.25) * (front ? 1.0 : -1.0)), 0.07);
		else if (pattern == 5) pm = step(0.9, fract(x * 22.0));
		else if (pattern == 6) pm = smoothstep(0.95, 1.45, z);
		if (piece == 1) pm = 0.0;
		col = mix(c_primary, c_secondary, pm);
		if (piece == 0) {
			float cz = collar_z - (front ? 0.03 : 0.0);
			col = mix(col, c_trim, smoothstep(cz - 0.018, cz - 0.012, z));
			// back: name + big number. Viewer behind the player: +x is on their left.
			vec2 nuv = vec2((0.15 - x) / 0.30, (1.43 - z) / 0.34);
			// front: small number on the right chest, crest on the left chest
			vec2 fuv = vec2((x + 0.135) / 0.075, (1.37 - z) / 0.065);
			vec4 t = front ? text_at(vec2(0.0, 0.25) + fuv * vec2(1.0, 0.75)) * step(0.0, fuv.x) * step(fuv.x, 1.0) : text_at(nuv);
			if (front) {
				t = has_text ? texture(text_tex, vec2(fuv.x, 0.25 + fuv.y * 0.75)) * step(0.0, fuv.x) * step(fuv.x, 1.0) * step(0.0, fuv.y) * step(fuv.y, 1.0) : vec4(0.0);
				vec2 crest = vec2(x - 0.1, z - 1.335);
				float shield = step(length(crest * vec2(1.0, 0.8)), 0.032);
				float inner = step(length(crest * vec2(1.0, 0.8)), 0.022);
				col = mix(col, c_trim, shield);
				col = mix(col, c_secondary == c_primary ? c_trim * 0.5 : c_secondary, inner);
			}
			col = mix(col, text_color, t.a);
			rough = mix(rough, 0.45, t.a);
		} else {
			// shorts: small number on the front left leg
			vec2 suv = vec2((x - 0.05) / 0.06, (0.80 - z) / 0.06);
			vec4 t = front && has_text ? texture(text_tex, vec2(suv.x, 0.25 + suv.y * 0.75)) * step(0.0, suv.x) * step(suv.x, 1.0) * step(0.0, suv.y) * step(suv.y, 1.0) : vec4(0.0);
			col = mix(col, text_color, t.a);
			col = mix(col, c_trim, smoothstep(0.012, 0.0, abs(z - 0.995)) * 0.0);
		}
	} else if (piece == 2) {
		// socks: two bands under the turnover
		float band = step(0.43, z) * step(z, 0.455) + step(0.405, z) * step(z, 0.415);
		col = mix(c_primary, c_secondary, band);
		rough = 0.85;
	} else if (piece == 3) {
		// boots: kuv = (y, z). Sole, heel counter and a side accent.
		float sole = step(z, 0.016);
		float accent = step(abs((z - 0.045) + (x + 0.02) * 0.35), 0.008);
		col = mix(c_primary, c_secondary, accent);
		col = mix(col, c_trim, sole);
		rough = mix(0.32, 0.6, sole);
		sheen = 0.05;
	} else {
		// gloves: palm grip in the secondary colour on the lower part
		col = mix(c_primary, c_secondary, step(0.5, fract(z * 40.0)) * 0.25);
		rough = 0.6;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	float k = knit(kuv) * detail;
	NORMAL_MAP = normalize(vec3(0.5 + k * 0.04, 0.5 + k * 0.03, 1.0));
	NORMAL_MAP_DEPTH = 0.5;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = col * rim * sheen * 0.15;
}
