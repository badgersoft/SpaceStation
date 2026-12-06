class_name StationLayout
extends RefCounted
## The floor plan: where every place in the simulation sits in space, where its
## door is, and how to walk between any two of them.

const DEFAULT_DOOR_W := 1.6

var spaces: Dictionary = {}    # place id -> {rect, h, parent, door, door_w, walkway, window, open, colour}
var links: Array = []
var bays: Dictionary
var pier: Dictionary
var spawn: Vector2
var door_height: float
var _astar := AStar3D.new()
var _centre_node: Dictionary = {}   # place id -> astar point id
var _next_node := 0


static func load_for(world: SimWorld) -> StationLayout:
	var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/layout.json"))
	var lay := StationLayout.new()
	lay.links = raw.links
	lay.bays = raw.bays
	lay.pier = raw.get("pier", {})
	lay.spawn = Vector2(raw.spawn[0], raw.spawn[1])
	lay.door_height = raw.door_height
	for id: String in raw.spaces:
		lay.spaces[id] = raw.spaces[id]
	# Homes are stamped out along the residential corridor, alternating sides.
	var h: Dictionary = raw.homes
	var row: Array = raw.spaces[h.along].rect
	var index := 0
	for p: SimPlace in world.places.values():
		if not p.is_home():
			continue
		@warning_ignore("integer_division")
		var x: float = h.start_x + (index / 2) * h.pitch
		var north := index % 2 == 0
		var z0: float = row[3] if north else row[1] - h.depth
		var edge: float = row[3] if north else row[1]
		lay.spaces[p.id] = {"rect": [x, z0, x + h.width, z0 + h.depth], "h": h.h, "parent": h.along,
			"door": [x + h.width * 0.5, edge], "door_w": 1.3, "colour": h.colour, "home": true}
		index += 1
	lay._build_graph()
	return lay


func rect(id: String) -> Rect2:
	var r: Array = spaces[id].rect
	return Rect2(r[0], r[1], r[2] - r[0], r[3] - r[1])


func height(id: String) -> float:
	return spaces[id].h


func colour(id: String) -> Color:
	return Color(spaces[id].get("colour", "#ffffff"))


func centre(id: String) -> Vector3:
	var c := rect(id).get_center()
	return Vector3(c.x, 0.0, c.y)


## A standing spot inside a place, stable for a given salt.
func spot(id: String, salt: String) -> Vector3:
	var r := rect(id).grow(-0.9)
	return Vector3(r.position.x + r.size.x * SimRng.hash01(salt + "x"), 0.0, r.position.y + r.size.y * SimRng.hash01(salt + "z"))


## Which place contains this point, preferring rooms over the walkways they open onto.
func place_at(pos: Vector3) -> String:
	var found := ""
	for id: String in spaces:
		if rect(id).has_point(Vector2(pos.x, pos.z)):
			if not spaces[id].get("walkway", false):
				return id
			found = spaces[id].get("part_of", id)
	return found


## Which side of `id`'s rectangle a point sits on: w, e, s (low z) or n (high z).
func side_of(id: String, point: Vector2) -> String:
	var r: Array = spaces[id].rect
	if absf(point.x - r[0]) < 0.01: return "w"
	if absf(point.x - r[2]) < 0.01: return "e"
	if absf(point.y - r[1]) < 0.01: return "s"
	if absf(point.y - r[3]) < 0.01: return "n"
	return ""


## Walking route between two points, through doors and along walkways.
func path(from: Vector3, from_place: String, to: Vector3, to_place: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	if from_place == to_place or not _centre_node.has(from_place) or not _centre_node.has(to_place):
		out.append(to)
		return out
	var ids := _astar.get_id_path(_centre_node[from_place], _centre_node[to_place])
	# Drop the two room centres: we start and end at exact spots instead.
	for i in range(1, ids.size() - 1):
		out.append(_astar.get_point_position(ids[i]))
	out.append(to)
	return out


func _build_graph() -> void:
	var on_walkway := {}   # walkway id -> [astar ids]
	for id: String in spaces:
		_centre_node[id] = _add(centre(id))
		if spaces[id].get("walkway", false):
			on_walkway[id] = [_centre_node[id]]
	for id: String in spaces:
		var s: Dictionary = spaces[id]
		if not s.has("parent"):
			continue
		var door := Vector2(s.door[0], s.door[1])
		var inward := (rect(id).get_center() - door).normalized()
		var inside := _add(Vector3(door.x + inward.x * 0.8, 0, door.y + inward.y * 0.8))
		var outside := _add(Vector3(door.x - inward.x * 0.9, 0, door.y - inward.y * 0.9))
		_astar.connect_points(_centre_node[id], inside)
		_astar.connect_points(inside, outside)
		on_walkway[s.parent].append(outside)
	for l: Dictionary in links:
		var node := _add(Vector3(l.at[0], 0, l.at[1]))
		on_walkway[l.a].append(node)
		on_walkway[l.b].append(node)
	# Walkways are plain rectangles, so any two points in one can see each other.
	for id: String in on_walkway:
		var nodes: Array = on_walkway[id]
		for i in nodes.size():
			for j in range(i + 1, nodes.size()):
				_astar.connect_points(nodes[i], nodes[j])


func _add(pos: Vector3) -> int:
	_next_node += 1
	_astar.add_point(_next_node, pos)
	return _next_node
