shader_type spatial;
render_mode unshaded;
// Giant stadium video screen showing a live SubViewport (score, clock,
// messages) through an LED pixel grid with a dark bezel.

uniform sampler2D screen_tex : source_color, filter_linear;
uniform float brightness = 1.6;
uniform vec2 pixels = vec2(240.0, 104.0);

void fragment() {
	vec2 uv = UV;
	float bezel = step(0.015, uv.x) * step(uv.x, 0.985) * step(0.03, uv.y) * step(uv.y, 0.97);
	vec2 suv = (uv - vec2(0.015, 0.03)) / vec2(0.97, 0.94);
	vec2 cell = floor(suv * pixels) / pixels + 0.5 / pixels;
	vec3 c = texture(screen_tex, cell).rgb;
	vec2 f = fract(suv * pixels);
	float led = smoothstep(0.5, 0.3, length(f - 0.5));
	float fade = clamp(fwidth(suv.x * pixels.x) * 0.8, 0.0, 1.0);
	c *= mix(led * 1.25, 0.85, fade);
	ALBEDO = mix(vec3(0.02), c * brightness, bezel);
}
