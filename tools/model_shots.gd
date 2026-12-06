extends SceneTree
## Loads a GLB and saves renders of it from four angles.
##
##   godot --path . --script res://tools/model_shots.gd -- MODEL.glb OUT_DIR [COLOUR_TEXTURE] [--night]
##
## COLOUR_TEXTURE, if given, replaces the model's colour map: this is how a
## livery is tried on. --night dims the lights and turns bloom on, to show
## what glows. Needs a display: it draws real frames.

const VIEWS := {
	"quarter_a": Vector3(-0.75, 0.3, 0.6),
	"quarter_b": Vector3(0.75, 0.32, 0.6),
	"side": Vector3(0.05, 0.12, 1.0),
	"top": Vector3(0.15, 1.0, 0.25),
}


func _initialize() -> void:
	var args := Array(OS.get_cmdline_user_args())
	var night := args.has("--night")
	args.erase("--night")
	if args.size() < 2:
		push_error("usage: -- MODEL.glb OUT_DIR [COLOUR_TEXTURE]")
		quit(1)
		return
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(args[0], state) != OK:
		push_error("could not load %s" % args[0])
		quit(1)
		return
	var model := doc.generate_scene(state) as Node3D
	root.add_child(model)
	await process_frame

	var livery: Texture2D = null
	if args.size() > 2:
		var image := Image.load_from_file(args[2])
		if image == null:
			push_error("could not load %s" % args[2])
			quit(1)
			return
		image.generate_mipmaps()
		livery = ImageTexture.create_from_image(image)

	var box := AABB()
	var first := true
	var triangles := 0
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var bounds := mi.global_transform * mi.get_aabb()
		box = bounds if first else box.merge(bounds)
		first = false
		for surface in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surface)
			var indices: Variant = arrays[Mesh.ARRAY_INDEX]
			var corners: int = indices.size() if indices != null and indices.size() > 0 else arrays[Mesh.ARRAY_VERTEX].size()
			triangles += corners / 3
			if livery != null:
				var material := mi.get_active_material(surface).duplicate() as BaseMaterial3D
				material.albedo_texture = livery
				mi.set_surface_override_material(surface, material)
	print("size ", box.size, "  triangles ", triangles)
	var centre := box.get_center()
	var span := box.size.length()

	var env := Quality.environment(true)
	env.fog_enabled = false
	env.glow_enabled = night
	env.ambient_light_color = Color(0.34, 0.4, 0.52)
	env.ambient_light_energy = 0.25 if night else 0.7
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)
	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.96, 0.9)
	key.light_energy = 0.5 if night else 2.2
	key.shadow_enabled = true
	root.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.45, 0.6, 1.0)
	rim.light_energy = 0.5 if night else 0.9
	root.add_child(rim)
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.near = span * 0.01
	camera.far = span * 20.0
	root.add_child(camera)

	DirAccess.make_dir_recursive_absolute(args[1])
	for view: String in VIEWS:
		var dir: Vector3 = (VIEWS[view] as Vector3).normalized()
		camera.look_at_from_position(centre + dir * span * 1.45, centre)
		key.look_at_from_position(centre + (dir + Vector3(-0.5, 0.9, 0.3)).normalized() * span * 10.0, centre)
		rim.look_at_from_position(centre - dir * span * 10.0 + Vector3(0, span * 2.0, 0), centre)
		for i in 4:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [args[1], view])
		print("saved ", view)
	quit()
