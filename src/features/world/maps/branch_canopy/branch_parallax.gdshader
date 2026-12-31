shader_type spatial;
render_mode unshaded, cull_disabled, depth_prepass_alpha;

uniform sampler2D artwork : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D freedom : filter_linear, repeat_disable;
uniform vec2 shift;
uniform vec2 contact;
uniform vec2 correction;
uniform float haze;

void fragment() {
	vec2 uv = UV - shift * texture(freedom, UV).r;
	// Ease a few brush tips onto the authored silk endpoints at rest.
	float radius = length((uv - contact) * vec2(textureSize(artwork, 0)));
	uv += correction * (1.0 - smoothstep(10.0, 55.0, radius));
	vec4 ink = texture(artwork, uv) * COLOR;
	ALBEDO = mix(ink.rgb, vec3(0.62, 0.59, 0.68), haze);
	ALPHA = ink.a;
}
