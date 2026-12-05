class_name SimData
extends RefCounted
## Authored content, loaded once from res://data. Never saved with the world.

var station: Dictionary
var people: Dictionary
var ships: Dictionary
var storylets: Array
var text: Dictionary
## storylet id -> compiled Expression for its "when" clause
var compiled: Dictionary = {}


static func load_all() -> SimData:
	var d := SimData.new()
	d.station = _json("res://data/station.json")
	d.people = _json("res://data/people.json")
	d.ships = _json("res://data/ships.json")
	d.storylets = _json("res://data/storylets.json")
	d.text = _json("res://data/text.json")
	return d


static func _json(path: String) -> Variant:
	var raw := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(raw)
	assert(parsed != null, "Could not parse %s" % path)
	return parsed
