extends Node3D
## Renders one ship of every hull type and saves the pictures.
##
##   godot --path . res://tools/ship_gallery.tscn -- --out DIR [--seed N]
##
## Writes one image per hull, plus lineup.png with all of them. Needs a
## display: it draws real frames.

const LENGTH_SCALE := 0.4
const COLUMNS := 2

var _camera: Camera3D
var _title: Label
var _detail: Label


func _ready() -> void:
	var args := _args()
	var out := str(args.get("out", "user://ships"))
	DirAccess.make_dir_recursive_absolute(out)
	var world := SimWorld.create(int(args.get("seed", 1)))

	var found := {}
	for attempt in 600:
		var ship := SimShips.generate(world, 0)
		if not found.has(ship.spec.hull):
			found[ship.spec.hull] = ship
		if found.size() == ShipBuilder.HULLS.size():
			break
	# Named ships are not rolled: they have a hull of their own.
	for r: Dictionary in world.data.ships.get("regulars", []):
		if not found.has(r.hull):
			found[r.hull] = SimShips.regular(world, r, 0)

	_stage()
	var shots: Array[Image] = []
	for hull: String in ShipBuilder.HULLS:
		if not found.has(hull):
			continue
		var ship: SimShip = found[hull]
		var node := ShipBuilder.build(ship, LENGTH_SCALE)
		# The berth light is for the station's benefit and floods a portrait.
		for child in node.get_children():
			if child is OmniLight3D:
				child.visible = false
		add_child(node)
		_frame(ship)
		for i in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.save_png("%s/%s.png" % [out, hull])
		shots.append(image)
		print("saved ", hull, ": ", ship.name)
		node.queue_free()
		await get_tree().process_frame

	if not shots.is_empty():
		var cell := shots[0].get_size() * 3 / 4
		var sheet := Image.create(cell.x * COLUMNS, cell.y * ceili(shots.size() / float(COLUMNS)), false, shots[0].get_format())
		for i in shots.size():
			var small := shots[i].duplicate() as Image
			small.resize(cell.x, cell.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(small, Rect2i(Vector2i.ZERO, cell), Vector2i((i % COLUMNS) * cell.x, (i / COLUMNS) * cell.y))
		sheet.save_png("%s/lineup.png" % out)
		print("saved lineup")
	get_tree().quit()


func _stage() -> void:
	var env := Quality.environment(true)
	env.fog_enabled = false
	env.ambient_light_color = Color(0.3, 0.36, 0.5)
	env.ambient_light_energy = 0.55
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var key := DirectionalLight3D.new()
	key.light_color = Color(1.0, 0.96, 0.9)
	key.light_energy = 1.7
	add_child(key)
	key.look_at_from_position(Vector3(40, 90, 60), Vector3.ZERO)
	var rim := DirectionalLight3D.new()
	rim.light_color = Color(0.45, 0.6, 1.0)
	rim.light_energy = 0.7
	add_child(rim)
	rim.look_at_from_position(Vector3(-60, 10, -80), Vector3.ZERO)

	_camera = Camera3D.new()
	_camera.fov = 32.0
	_camera.far = 4000.0
	add_child(_camera)

	var layer := CanvasLayer.new()
	add_child(layer)
	_title = Label.new()
	_title.position = Vector2(36, 24)
	_title.add_theme_font_size_override("font_size", 34)
	layer.add_child(_title)
	_detail = Label.new()
	_detail.position = Vector2(38, 72)
	_detail.add_theme_font_size_override("font_size", 17)
	_detail.add_theme_color_override("font_color", Color(0.75, 0.82, 0.9))
	_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.custom_minimum_size = Vector2(760, 0)
	layer.add_child(_detail)


func _frame(ship: SimShip) -> void:
	var length := float(ship.spec.length) * LENGTH_SCALE
	var target := Vector3(-length * 0.5, 0, 0)
	_camera.look_at_from_position(target + Vector3(0.62, 0.3, 0.85).normalized() * length * 1.22, target)
	_title.text = ship.name
	var fitted := "" if ship.spec.modules.is_empty() else "Fitted: %s\n" % ", ".join(PackedStringArray(ship.spec.modules))
	_detail.text = "%s  ·  %s (%s hull)  ·  %d m  ·  %d engines\n%s%s" % [
		ship.faction_name, ship.cls, str(ship.spec.hull).replace("_", " "), int(ship.spec.length), int(ship.spec.engines),
		fitted, str(ship.spec.style)]


func _args() -> Dictionary:
	var out := {}
	var raw := OS.get_cmdline_user_args()
	var i := 0
	while i < raw.size():
		if raw[i].begins_with("--"):
			var key := raw[i].substr(2)
			if i + 1 < raw.size() and not raw[i + 1].begins_with("--"):
				out[key] = raw[i + 1]
				i += 1
			else:
				out[key] = true
		i += 1
	return out
