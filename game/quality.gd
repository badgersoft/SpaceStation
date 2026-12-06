class_name Quality
## Two looks from one scene. "High" is the desktop target on Forward+:
## volumetric fog, screen-space reflections on the wet floors, ambient
## occlusion. "Low" is what the browser build gets on the Compatibility
## renderer: the same neon and bloom, with depth fog standing in for the rest.


static func is_low() -> bool:
	return OS.has_feature("web") or RenderingServer.get_current_rendering_method() == "gl_compatibility" \
		or "--low" in OS.get_cmdline_user_args()


static func environment(low: bool) -> Environment:
	var env := Environment.new()
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = load("res://game/shaders/starfield.gdshader")
	sky.sky_material = sky_mat
	env.sky = sky
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.2, 0.24, 0.36)
	# The Compatibility renderer has no fog scattering to lift the shadows, so it gets more fill.
	env.ambient_light_energy = 1.1 if low else 0.5
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05

	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	env.glow_hdr_threshold = 0.95
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	env.fog_enabled = true
	env.fog_light_color = Color(0.12, 0.08, 0.2)
	env.fog_density = 0.012 if low else 0.004
	env.fog_sky_affect = 0.0

	if not low:
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = 0.012
		env.volumetric_fog_albedo = Color(0.75, 0.8, 1.0)
		env.volumetric_fog_emission = Color(0.02, 0.01, 0.04)
		env.volumetric_fog_length = 70.0
		env.volumetric_fog_sky_affect = 0.0
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.ssr_fade_out = 2.0
		env.ssao_enabled = true
		env.ssao_intensity = 2.2
		env.ssao_radius = 1.4
	return env
