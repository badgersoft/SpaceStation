shader_type sky;
// Deep space: three layers of hashed stars and a faint band of nebula.
// Cheap enough for the Compatibility renderer, so the web build keeps it.

uniform vec3 nebula_a : source_color = vec3(0.10, 0.02, 0.16);
uniform vec3 nebula_b : source_color = vec3(0.00, 0.07, 0.11);

float hash(vec3 p) {
	p = fract(p * vec3(443.897, 441.423, 437.195));
	p += dot(p, p.yzx + 19.19);
	return fract((p.x + p.y) * p.z);
}

float noise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float stars(vec3 dir, float density, float cutoff) {
	vec3 cell = floor(dir * density);
	float h = hash(cell);
	vec3 centre = (cell + 0.5) / density;
	float d = length(dir - centre) * density;
	return step(cutoff, h) * smoothstep(0.35, 0.0, d) * (0.5 + 0.5 * hash(cell + 7.0));
}

vec3 space(vec3 d) {
	float s = stars(d, 90.0, 0.985) + stars(d, 160.0, 0.99) * 0.7 + stars(d, 260.0, 0.992) * 0.45;
	float band = smoothstep(0.55, 0.0, abs(d.y * 0.8 + d.x * 0.35 + 0.1));
	float cloud = noise(d * 3.0) * 0.6 + noise(d * 7.0) * 0.3 + noise(d * 15.0) * 0.1;
	vec3 neb = mix(nebula_b, nebula_a, noise(d * 2.0 + 4.0)) * band * cloud * 1.6;
	return neb + vec3(s) * mix(vec3(0.8, 0.9, 1.0), vec3(1.0, 0.85, 0.7), hash(floor(d * 90.0)));
}

void sky() {
	vec3 d = normalize(EYEDIR);
	if (AT_CUBEMAP_PASS) {
		// What polished metal reflects. Stars alone would leave it black, so the
		// reflection is a soft glow instead, brightest overhead, as if from the
		// station's own lighting, with a warmer patch to one side.
		vec3 glow = mix(vec3(0.02, 0.025, 0.035), vec3(0.20, 0.25, 0.34), smoothstep(-0.3, 0.7, d.y));
		glow += vec3(0.16, 0.11, 0.07) * smoothstep(0.55, 1.0, dot(d, normalize(vec3(0.6, 0.35, 0.7))));
		COLOR = glow;
	} else {
		COLOR = space(d);
	}
}
