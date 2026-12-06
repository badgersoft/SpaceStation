shader_type spatial;
// The base worker, recoloured per person. The suit's pale panels take the
// person's own colour; the skin takes their tone, or their species' colour.
// Everything else (dark cloth, metal, the lit trim) is left as painted.

uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap;
// As glTF packs it: roughness in green, metalness in blue.
uniform sampler2D surface_map : hint_default_white, filter_linear_mipmap;
uniform sampler2D emission_map : source_color, hint_default_black, filter_linear_mipmap;
uniform vec3 suit : source_color = vec3(1.0);
uniform vec3 skin_tone : source_color = vec3(1.0);
uniform vec3 species : source_color = vec3(1.0);
// 0 keeps human skin; 1 replaces it with the species colour.
uniform float species_share : hint_range(0.0, 1.0) = 0.0;
uniform float glow = 2.0;

void fragment() {
	vec3 a = texture(albedo_map, UV).rgb;
	float hi = max(a.r, max(a.g, a.b));
	float lo = min(a.r, min(a.g, a.b));
	float sat = (hi - lo) / max(hi, 0.001);
	float pale = (1.0 - smoothstep(0.22, 0.4, sat)) * smoothstep(0.1, 0.32, hi);
	float flesh = smoothstep(0.42, 0.58, sat) * step(a.b, a.g) * step(a.g, a.r) * smoothstep(0.06, 0.16, hi);
	a = mix(a, a * suit, pale);
	a = mix(a, a * skin_tone, flesh);
	a = mix(a, vec3(dot(a, vec3(0.35, 0.5, 0.15))) * species * 2.2, flesh * species_share);
	ALBEDO = a;
	vec3 s = texture(surface_map, UV).rgb;
	ROUGHNESS = s.g;
	METALLIC = s.b;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	EMISSION = texture(emission_map, UV).rgb * glow;
}
