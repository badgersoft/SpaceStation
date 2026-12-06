extends SceneTree
## Renders the base worker as each species, standing, walking and running.
##
##   godot --path . --script res://tools/people_shots.gd -- OUT_DIR
##
## Writes people.png: one row per gait, one column per species. Needs a
## display: it draws real frames.

const SPECIES := ["human", "human", "tessari", "orrun", "vey", "chassis"]
const HEIGHT := {"human": 1.72, "tessari": 1.98, "orrun": 1.78, "vey": 1.3, "chassis": 1.8}
const BUILD := {"human": 1.0, "tessari": 0.9, "orrun": 1.3, "vey": 0.9, "chassis": 1.08}
const GAITS := [0.0, 1.45, 3.8]
const GAP := 1.5


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0] if args.size() > 0 else "user://people"
	DirAccess.make_dir_recursive_absolute(out)

	var env := Quality.environment(false)
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.09, 0.1, 0.13)
	env.ambient_light_color = Color(0.5, 0.55, 0.65)
	env.ambient_light_energy = 0.8
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	root.add_child(world_env)
	var key := DirectionalLight3D.new()
	key.light_energy = 1.6
	root.add_child(key)
	key.look_at_from_position(Vector3(3, 5, 6), Vector3.ZERO)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	var grey := StandardMaterial3D.new()
	grey.albedo_color = Color(0.2, 0.21, 0.24)
	floor_mesh.material_override = grey
	root.add_child(floor_mesh)

	var people: Array[PersonModel] = []
	var width := (SPECIES.size() - 1) * GAP
	for i in SPECIES.size():
		var kind: String = SPECIES[i]
		var suit := Color.from_hsv(SimRng.hash01("suit %d" % i), 0.42, 1.0)
		var person := PersonModel.create(HEIGHT[kind], BUILD[kind], suit, kind, "person %d" % i)
		if person == null:
			push_error("the worker model is missing")
			quit(1)
			return
		person.position = Vector3(i * GAP - width * 0.5, 0, 0)
		person.rotation.y = 0.5
		root.add_child(person)
		people.append(person)

	var camera := Camera3D.new()
	camera.fov = 30.0
	root.add_child(camera)
	camera.look_at_from_position(Vector3(0, 1.25, 6.6), Vector3(0, 1.0, 0))

	var rows: Array[Image] = []
	for speed: float in GAITS:
		for person in people:
			person.move(speed)
		# Long enough for the change of gait to blend through.
		for i in 50:
			await process_frame
		await RenderingServer.frame_post_draw
		rows.append(root.get_texture().get_image())
	var size := rows[0].get_size()
	var sheet := Image.create(size.x, size.y * rows.size(), false, rows[0].get_format())
	for i in rows.size():
		sheet.blit_rect(rows[i], Rect2i(Vector2i.ZERO, size), Vector2i(0, size.y * i))
	sheet.save_png("%s/people.png" % out)
	print("saved %s/people.png" % out)
	quit()
