shader_type spatial;

// The zombie's skin, made bright enough to read and free of gore.
//
// The source texture is covered in blood and open wounds. Anything strongly red
// is repainted as plain skin, keeping only its light and dark, so wounds become
// wrinkles. Red is also reserved: on a zombie it means about to strike.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 skin : source_color = vec3(0.56, 0.66, 0.45);
uniform vec3 tint : source_color = vec3(1.0);
uniform float tint_strength : hint_range(0.0, 1.0) = 0.0;
uniform float brightness = 1.5;

void fragment() {
	vec3 c = texture(albedo_tex, UV).rgb;
	float light = max(c.r, max(c.g, c.b));
	// Brown trousers sit near 2 here and must survive; blood is far above it.
	float redness = c.r / (max(c.g, c.b) + 0.004);
	float gore = smoothstep(2.4, 3.6, redness);
	c = mix(c, skin * mix(0.45, 1.0, sqrt(light)), gore);
	float grey = dot(c, vec3(0.3, 0.5, 0.2));
	c = mix(c, tint * mix(0.25, 1.0, sqrt(grey)), tint_strength);
	ALBEDO = min(c * mix(brightness, 1.0, tint_strength), vec3(0.95));
	METALLIC = 0.0;
	ROUGHNESS = 0.85;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
}
