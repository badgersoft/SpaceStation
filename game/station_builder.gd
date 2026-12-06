class_name StationBuilder
extends Node3D
## Builds the walkable station from the floor plan and keeps its lights, door
## signs, clue markers and room contents in step with the simulation.
##
## The structure is boxes with the right proportions, clad in plate metal and
## lit the way the final art will be lit. The furniture is still greybox: each
## of those boxes is where a model goes later.

const WALL := 0.3
## Tiling metal textures, made by tools/art/metal_textures.py.
const METAL := "res://assets/station/materials/"
## Metres between the structural ribs on a wall and the beams under a ceiling.
const RIB_PITCH := 3.2
const BEAM_PITCH := 4.0
const INTERACT_LAYER := 2

var world: SimWorld
var layout: StationLayout
var low_quality := false

var _solid: StaticBody3D
var _mat_floor: StandardMaterial3D
var _mat_wall: StandardMaterial3D
var _mat_ceiling: StandardMaterial3D
var _mat_prop: StandardMaterial3D
var _mat_glass: StandardMaterial3D
var _accent: Dictionary = {}       # colour html -> emissive material
var _lights: Dictionary = {}       # place id -> OmniLight3D
var _door_signs: Dictionary = {}   # place id -> Label3D
var _plates: Dictionary = {}       # home id -> Label3D
var _dynamic: Dictionary = {}      # key -> Node3D (clue markers, item props)


func build(p_world: SimWorld, p_layout: StationLayout, p_low_quality: bool) -> void:
	world = p_world
	layout = p_layout
	low_quality = p_low_quality
	_materials()
	_solid = StaticBody3D.new()
	_solid.name = "Solid"
	add_child(_solid)
	for id: String in layout.spaces:
		_build_space(id)
	_build_pier()
	refresh()


# --- outside --------------------------------------------------------------------

## The docking pier the berths hang off: one model laid end to end, running
## out overhead from above the concourse window, every other segment turned
## round so the joins do not repeat. Masts reach from it to the berths that are
## not alongside, and floodlights under it light whatever is moored below.
func _build_pier() -> void:
	var p := layout.pier
	if p.is_empty():
		return
	var start := Vector3(p.start[0], p.start[1], p.start[2])
	var segment: float = p.segment
	var deep := 0.0
	var wide := 0.0
	for i in int(p.count):
		var piece := ShipBuilder.fit_model(p.model, segment)
		if piece == null:
			return
		deep = (piece.get_meta("size") as Vector3).y
		wide = (piece.get_meta("size") as Vector3).z
		piece.position = start + Vector3(-segment * i, -deep * 0.5, 0)
		if i % 2 == 1:
			piece.rotation.y = PI
			piece.position.x -= segment
		add_child(piece)
	for m: Dictionary in p.get("masts", []):
		var rises: bool = float(m.to) > start.y
		var from := start.y if rises else start.y - deep
		var mast := ShipBuilder.fit_model(p.model, absf(float(m.to) - from))
		if mast == null:
			return
		mast.rotation.z = -PI * 0.5 if rises else PI * 0.5
		mast.position = Vector3(m.x, from, start.z)
		add_child(mast)
	var run: float = segment * int(p.count)
	var lamps := int(run / float(p.get("lamp_pitch", run * 2.0)))
	for i in lamps:
		var lamp := OmniLight3D.new()
		lamp.light_color = Color(1.0, 0.9, 0.75)
		lamp.light_energy = 5.0
		lamp.omni_range = 38.0
		lamp.omni_attenuation = 1.3
		lamp.shadow_enabled = false
		# These light the pier and the ships, not the rooms behind the glass.
		lamp.light_cull_mask = ShipBuilder.HULL_LAYER
		# Out to one side then the other, so they light its flanks, not just its belly.
		var side := 1.0 if i % 2 == 0 else -1.0
		lamp.position = start + Vector3(-run * (i + 0.5) / lamps, -deep * 0.6, side * (wide * 0.5 + 5.0))
		add_child(lamp)


# --- structure ------------------------------------------------------------------

func _materials() -> void:
	# Plate metal throughout. Without screen-space reflections a dark polished
	# floor has little to show, so the low tier's is lighter and less of a mirror.
	if low_quality:
		_mat_floor = _metal("floor", 2.0, Color(1.5, 1.5, 1.5), 0.6)
	else:
		_mat_floor = _metal("floor", 2.0, Color(0.8, 0.8, 0.8), 0.9)
	_mat_wall = _metal("wall", 2.4, Color(0.9, 0.9, 0.9), 0.75)
	_mat_ceiling = _metal("ceiling", 2.0, Color(0.8, 0.8, 0.8), 0.7)
	_mat_prop = _metal("trim", 1.0, Color(0.6, 0.62, 0.68), 0.85)
	_mat_glass = _mat(Color(0.5, 0.75, 1.0, 0.08), 0.05, 0.0)
	_mat_glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA


func _mat(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	return m


## A tiling metal from its three maps. It is laid on by world position, one
## tile every `tile` metres, so panels line up across boxes of any size.
## `metallic` below 1 keeps some of the paint-like body colour, which is what
## the room lights fall on.
func _metal(texture: String, tile: float, tint: Color, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load(METAL + texture + "_albedo.png")
	m.normal_enabled = true
	m.normal_texture = load(METAL + texture + "_normal.png")
	var surface: Texture2D = load(METAL + texture + "_orm.png")
	m.ao_enabled = true
	m.ao_texture = surface
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = surface
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.metallic = metallic
	m.metallic_texture = surface
	m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_triplanar_sharpness = 8.0
	m.uv1_scale = Vector3.ONE / tile
	return m


func _glow(colour: Color, energy: float = 2.5) -> StandardMaterial3D:
	var key := "%s%.1f" % [colour.to_html(), energy]
	if not _accent.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.emission_enabled = true
		m.emission = colour
		m.emission_energy_multiplier = energy
		_accent[key] = m
	return _accent[key]


func _build_space(id: String) -> void:
	var s: Dictionary = layout.spaces[id]
	var r := layout.rect(id)
	var h: float = s.h
	var colour := layout.colour(id)
	var c := r.get_center()
	_box(Vector3(r.size.x, 0.2, r.size.y), Vector3(c.x, -0.1, c.y), _mat_floor, true)
	_box(Vector3(r.size.x, 0.2, r.size.y), Vector3(c.x, h + 0.1, c.y), _mat_ceiling, false)

	for side in ["w", "e", "s", "n"]:
		if side in s.get("open", []):
			continue
		var span := _span(r, side)
		var gaps := _gaps(id, side)
		if s.get("window", "") == side:
			_window(r, side, h)
			continue
		var cursor: float = span.x
		gaps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.from < b.from)
		for g: Dictionary in gaps:
			if g.from > cursor:
				_wall(r, side, cursor, g.from, 0.0, h, colour)
			if g.top < h - 0.05:
				_wall(r, side, maxf(g.from, span.x), minf(g.to, span.y), g.top, h, colour)
			cursor = maxf(cursor, g.to)
		if cursor < span.y:
			_wall(r, side, cursor, span.y, 0.0, h, colour)

	# Beams under the ceiling, across the short way.
	var along_x := r.size.x >= r.size.y
	var beams := int((r.size.x if along_x else r.size.y) / BEAM_PITCH)
	for i in range(1, beams):
		var t := float(i) / beams
		if along_x:
			_box(Vector3(0.28, 0.3, r.size.y), Vector3(r.position.x + r.size.x * t, h - 0.15, c.y), _mat_prop, false)
		else:
			_box(Vector3(r.size.x, 0.3, 0.28), Vector3(c.x, h - 0.15, r.position.y + r.size.y * t), _mat_prop, false)

	_light(id, r, h, colour)
	if s.has("parent"):
		_door_dressing(id, s, colour)
	_furnish(id, r, colour)


## The extent of one side of a rectangle along its own axis.
func _span(r: Rect2, side: String) -> Vector2:
	if side == "w" or side == "e":
		return Vector2(r.position.y, r.end.y)
	return Vector2(r.position.x, r.end.x)


## Openings in one wall: doors of rooms that hang off it, links to other
## walkways, and (for a room) the stretch its parent walkway already walls.
func _gaps(id: String, side: String) -> Array:
	var out: Array = []
	var s: Dictionary = layout.spaces[id]
	if s.has("parent"):
		var door := Vector2(s.door[0], s.door[1])
		if layout.side_of(id, door) == side:
			var parent_span := _span(layout.rect(s.parent), side)
			out.append({"from": parent_span.x, "to": parent_span.y, "top": INF})
		return out
	for other: String in layout.spaces:
		var o: Dictionary = layout.spaces[other]
		if o.get("parent", "") != id:
			continue
		var door := Vector2(o.door[0], o.door[1])
		if layout.side_of(id, door) != side:
			continue
		var along := door.y if side in ["w", "e"] else door.x
		var half: float = o.get("door_w", StationLayout.DEFAULT_DOOR_W) * 0.5
		out.append({"from": along - half, "to": along + half, "top": layout.door_height})
	for l: Dictionary in layout.links:
		if l.a != id and l.b != id:
			continue
		var at := Vector2(l.at[0], l.at[1])
		if layout.side_of(id, at) != side:
			continue
		var along := at.y if side in ["w", "e"] else at.x
		var top: float = minf(layout.height(l.a), layout.height(l.b))
		out.append({"from": along - l.w * 0.5, "to": along + l.w * 0.5, "top": top})
	return out


func _wall(r: Rect2, side: String, from: float, to: float, y0: float, y1: float, colour: Color) -> void:
	if to - from < 0.02 or y1 - y0 < 0.02:
		return
	var length := to - from + (WALL if y0 == 0.0 else 0.0)
	var mid := (from + to) * 0.5
	var size: Vector3
	var pos: Vector3
	var y := (y0 + y1) * 0.5
	if side == "w" or side == "e":
		size = Vector3(WALL, y1 - y0, length)
		pos = Vector3(r.position.x if side == "w" else r.end.x, y, mid)
	else:
		size = Vector3(length, y1 - y0, WALL)
		pos = Vector3(mid, y, r.position.y if side == "s" else r.end.y)
	_box(size, pos, _mat_wall, true)
	# Structural ribs standing proud of the plating, on both faces.
	if y0 == 0.0:
		var ribs := int((to - from) / RIB_PITCH)
		for i in ribs:
			var at := from + (to - from) * (i + 0.5) / ribs
			if side in ["w", "e"]:
				_box(Vector3(WALL + 0.16, y1, 0.2), Vector3(pos.x, y1 * 0.5, at), _mat_prop, false)
			else:
				_box(Vector3(0.2, y1, WALL + 0.16), Vector3(at, y1 * 0.5, pos.z), _mat_prop, false)
	# A line of light where wall meets ceiling: the cheapest neon there is.
	if y1 - y0 > 1.0 or y0 > 0.0:
		var strip := size
		strip.y = 0.06
		if side in ["w", "e"]:
			strip.x = WALL + 0.08
		else:
			strip.z = WALL + 0.08
		_box(strip, Vector3(pos.x, y1 - 0.35, pos.z), _glow(colour, 1.8), false)


func _window(r: Rect2, side: String, h: float) -> void:
	var span := _span(r, side)
	_wall(r, side, span.x, span.y, 0.0, 0.9, Color(0.4, 0.7, 1.0))
	_wall(r, side, span.x, span.y, h - 0.8, h, Color(0.4, 0.7, 1.0))
	var length := span.y - span.x
	var mid := (span.x + span.y) * 0.5
	var size := Vector3(0.08, h - 1.7, length) if side in ["w", "e"] else Vector3(length, h - 1.7, 0.08)
	var pos := Vector3(r.position.x if side == "w" else r.end.x, h * 0.5, mid)
	if side in ["s", "n"]:
		pos = Vector3(mid, h * 0.5, r.position.y if side == "s" else r.end.y)
	_box(size, pos, _mat_glass, true)
	# Mullions, so the glass reads as glass.
	var count := int(length / 4.0)
	for i in range(1, count):
		var along := span.x + length * i / count
		var bar := Vector3(0.14, h - 1.7, 0.14)
		var bar_pos := Vector3(pos.x, h * 0.5, along) if side in ["w", "e"] else Vector3(along, h * 0.5, pos.z)
		_box(bar, bar_pos, _mat_prop, false)


func _box(size: Vector3, pos: Vector3, material: Material, collide: bool) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	add_child(mi)
	if collide:
		var shape := BoxShape3D.new()
		shape.size = size
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = pos
		_solid.add_child(cs)
	return mi


# --- light, signs, furniture ---------------------------------------------------------

func _light(id: String, r: Rect2, h: float, colour: Color) -> void:
	var s: Dictionary = layout.spaces[id]
	var long_axis := maxf(r.size.x, r.size.y)
	var count := 1
	if s.get("walkway", false):
		count = maxi(1, int(long_axis / (16.0 if low_quality else 9.0)))
	for i in count:
		var light := OmniLight3D.new()
		var t := (i + 0.5) / count
		var c := r.get_center()
		if r.size.x >= r.size.y:
			light.position = Vector3(r.position.x + r.size.x * t, h - 0.6, c.y)
		else:
			light.position = Vector3(c.x, h - 0.6, r.position.y + r.size.y * t)
		light.light_color = colour.lerp(Color(1.0, 0.92, 0.82), 0.3)
		light.omni_range = clampf(long_axis / count * 0.8 + h * 1.3, 7.0, 18.0)
		light.omni_attenuation = 1.15
		var energy := 1.8 if s.get("home", false) else 2.6
		if low_quality:
			energy *= 1.7   # fewer lights along each walkway, so each does more
		light.light_energy = energy
		light.shadow_enabled = false
		light.set_meta("base_energy", energy)
		add_child(light)
		if i == 0:
			_lights[id] = light


func _door_dressing(id: String, s: Dictionary, colour: Color) -> void:
	var door := Vector2(s.door[0], s.door[1])
	var outward := (door - layout.rect(id).get_center()).normalized()
	# Snap to the wall normal.
	outward = Vector2(signf(outward.x), 0) if absf(outward.x) > absf(outward.y) else Vector2(0, signf(outward.y))
	var facing := atan2(outward.x, outward.y)
	var place := world.place(id)

	var name_sign := Label3D.new()
	name_sign.text = place.name.to_upper()
	name_sign.font_size = 72 if not s.get("home", false) else 48
	name_sign.pixel_size = 0.004
	name_sign.modulate = colour * 1.6
	name_sign.outline_size = 0
	name_sign.shaded = false
	name_sign.position = Vector3(door.x + outward.x * 0.22, layout.door_height + 0.35, door.y + outward.y * 0.22)
	name_sign.rotation.y = facing
	add_child(name_sign)

	# A steel frame round the doorway.
	var door_half: float = s.get("door_w", StationLayout.DEFAULT_DOOR_W) * 0.5
	var across := Vector2(-outward.y, outward.x)
	var deep := WALL + 0.24
	for flip: float in [-1.0, 1.0]:
		var jamb: Vector2 = door + across * (door_half + 0.07) * flip
		var jamb_size := Vector3(0.14, layout.door_height, deep) if across.x != 0.0 else Vector3(deep, layout.door_height, 0.14)
		_box(jamb_size, Vector3(jamb.x, layout.door_height * 0.5, jamb.y), _mat_prop, false)
	var lintel := Vector3(door_half * 2.0 + 0.28, 0.16, deep) if across.x != 0.0 else Vector3(deep, 0.16, door_half * 2.0 + 0.28)
	_box(lintel, Vector3(door.x, layout.door_height + 0.08, door.y), _mat_prop, false)

	var notice := Label3D.new()
	notice.font_size = 44
	notice.pixel_size = 0.004
	notice.modulate = Color(1.0, 0.35, 0.3) * 1.5
	notice.shaded = false
	var half_door: float = s.get("door_w", StationLayout.DEFAULT_DOOR_W) * 0.5
	var side := Vector2(-outward.y, outward.x) * (half_door + 0.7)
	notice.position = Vector3(door.x + outward.x * 0.22 + side.x, 1.6, door.y + outward.y * 0.22 + side.y)
	notice.rotation.y = facing
	notice.width = 260
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(notice)
	_door_signs[id] = notice

	if s.get("home", false):
		# The name plate by a home's door can be read from the corridor.
		var plate := _interactable(Vector3(0.5, 0.35, 0.08), notice.position + Vector3(0, -0.35, 0), _glow(colour, 0.6), {"home": id})
		plate.rotation.y = facing
		var who := Label3D.new()
		who.font_size = 30
		who.pixel_size = 0.003
		who.shaded = false
		who.modulate = Color(1, 1, 1)
		who.position = notice.position + Vector3(outward.x * 0.06, -0.35, outward.y * 0.06)
		who.rotation.y = facing
		who.width = 150
		who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(who)
		_plates[id] = who
		notice.position.y = 2.1


func _furnish(id: String, r: Rect2, colour: Color) -> void:
	var place := world.place(id) if world.places.has(id) else null
	if place == null:
		return
	var c := r.get_center()
	match place.kind:
		"bar", "diner":
			# A counter along the back wall with a glowing edge, and stools.
			var back := r.end.y - 1.6 if c.y > 0 else r.position.y + 1.6
			if id == "null_void":
				back = r.position.y + 1.6
			_box(Vector3(r.size.x - 3.0, 1.1, 0.8), Vector3(c.x, 0.55, back), _mat_prop, true)
			_box(Vector3(r.size.x - 3.0, 0.05, 0.86), Vector3(c.x, 1.12, back), _glow(colour, 1.2), false)
			var toward := -1.0 if back > c.y else 1.0
			for i in int((r.size.x - 3.0) / 1.4):
				_box(Vector3(0.4, 0.7, 0.4), Vector3(r.position.x + 2.2 + i * 1.4, 0.35, back + toward * 1.0), _mat_prop, false)
		"shop":
			for i in 3:
				var x := r.position.x + r.size.x * (i + 1) / 4.0
				_box(Vector3(0.5, 2.0, r.size.y - 4.0), Vector3(x, 1.0, c.y + (1.0 if c.y < 0 else -1.0) * -0.5), _mat_prop, true)
				_box(Vector3(0.56, 0.05, r.size.y - 4.0), Vector3(x, 2.03, c.y + (1.0 if c.y < 0 else -1.0) * -0.5), _glow(colour, 1.0), false)
		"home":
			var far := r.end.y - 0.8 if c.y > 0 else r.position.y + 0.8
			_box(Vector3(2.0, 0.5, 1.0), Vector3(r.position.x + 1.3, 0.25, far), _mat_prop, true)          # bunk
			_box(Vector3(1.2, 0.75, 0.6), Vector3(r.end.x - 0.9, 0.375, far), _mat_prop, true)             # desk
			_box(Vector3(0.1, 1.2, 1.6), Vector3(r.end.x - 0.25, 1.5, c.y), _mat_prop, false)              # shelf
		"chapel":
			_box(Vector3(1.2, 1.0, 0.6), Vector3(c.x, 0.5, r.end.y - 1.0), _mat_prop, true)
			_box(Vector3(0.3, 0.3, 0.3), Vector3(c.x, 1.2, r.end.y - 1.0), _glow(colour, 3.0), false)
		"cargo", "plant":
			for i in 5:
				var px := r.position.x + 1.5 + SimRng.hash01("%s crate x %d" % [id, i]) * (r.size.x - 3.0)
				var pz := r.position.y + 1.5 + SimRng.hash01("%s crate z %d" % [id, i]) * (r.size.y - 5.0)
				var tall := 1.0 + SimRng.hash01("%s crate h %d" % [id, i]) * 1.6
				_box(Vector3(1.6, tall, 1.6), Vector3(px, tall * 0.5, pz), _mat_prop, true)
				_box(Vector3(1.64, 0.06, 1.64), Vector3(px, tall * 0.8, pz), _glow(colour, 0.9), false)


func _interactable(size: Vector3, pos: Vector3, material: Material, meta: Dictionary) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = INTERACT_LAYER
	body.collision_mask = 0
	body.position = pos
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	body.add_child(mi)
	var shape := BoxShape3D.new()
	shape.size = size + Vector3(0.15, 0.15, 0.15)
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	for key in meta:
		body.set_meta(key, meta[key])
	add_child(body)
	return body


# --- keeping in step with the simulation ------------------------------------------------

## Call after every simulation tick.
func refresh() -> void:
	for id: String in _lights:
		var place := world.place(id)
		if place == null:
			continue
		var lit := true
		if place.is_home():
			lit = false
			for c in world.present(id, true):
				lit = true
		elif place.needs_staff:
			lit = world.is_open(place) and world.is_staffed(place)
		var light: OmniLight3D = _lights[id]
		light.light_energy = light.get_meta("base_energy") * (1.0 if lit else 0.08)

	for id: String in _door_signs:
		var place := world.place(id)
		var text := place.sign_text
		if text == "" and place.needs_staff and not (world.is_open(place) and world.is_staffed(place)):
			text = "CLOSED"
		_door_signs[id].text = text
	for id: String in _plates:
		var names: Array = []
		for c in world.occupants(id):
			names.append(c.name)
		_plates[id].text = "\n".join(PackedStringArray(names)) if not names.is_empty() else "TO LET"

	_refresh_dynamic()


func _refresh_dynamic() -> void:
	var wanted := {}
	for id: String in layout.spaces:
		var place := world.place(id) if world.places.has(id) else null
		if place == null:
			continue
		for fid in place.clues:
			if not (fid in world.casebook):
				wanted["clue:" + fid] = {"place": id, "clue": fid}
		if place.is_home() or place.kind == "shop":
			for it in world.items_at(id):
				if not it.hidden:   # hidden things are found as clues, not seen on a shelf
					wanted["item:" + it.id] = {"place": id, "item": it.id}
	for key: String in _dynamic.keys():
		if not wanted.has(key):
			_dynamic[key].queue_free()
			_dynamic.erase(key)
	for key: String in wanted:
		if _dynamic.has(key):
			continue
		var info: Dictionary = wanted[key]
		var pos := layout.spot(info.place, key)
		var node: StaticBody3D
		if info.has("clue"):
			node = _interactable(Vector3(0.22, 0.22, 0.22), pos + Vector3(0, 0.35, 0), _glow(Color(1.0, 0.85, 0.2), 4.0), {"clue": info.clue})
			node.rotation = Vector3(0.6, 0.8, 0.0)
		else:
			node = _interactable(Vector3(0.35, 0.4, 0.35), pos + Vector3(0, 0.2, 0), _glow(Color(0.55, 0.8, 1.0), 0.5), {"item": info.item})
		_dynamic[key] = node
