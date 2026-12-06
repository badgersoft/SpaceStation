class_name SimQuery
extends RefCounted
## The vocabulary storylet conditions are written in. A storylet's "when"
## clause is an expression evaluated against an instance of this class, so
## every method here is a word writers can use in data/storylets.json.

var w: SimWorld


func _init(world: SimWorld) -> void:
	w = world


func tag(a: SimCharacter, b: SimCharacter, t: String) -> bool:
	return a.has_tag(b.id, t)


func aff(a: SimCharacter, b: SimCharacter) -> float:
	return w.rel(a, b.id).aff


func trust(a: SimCharacter, b: SimCharacter) -> float:
	return w.rel(a, b.id).trust


func need(a: SimCharacter, key: String) -> float:
	return a.needs[key]


func temper(a: SimCharacter, key: String) -> float:
	return a.traits[key]


func flag(a: SimCharacter, key: String) -> Variant:
	return a.flags.get(key, 0)


func days_since(a: SimCharacter, key: String) -> int:
	if not a.flags.has(key):
		return 9999
	return w.day() - int(a.flags[key])


func at(a: SimCharacter, place_id: String) -> bool:
	return a.loc == place_id


func at_kind(a: SimCharacter, kind: String) -> bool:
	return a.loc != "" and w.place(a.loc).kind == kind


func awake(a: SimCharacter) -> bool:
	return a.awake() and a.loc != ""


func single(a: SimCharacter) -> bool:
	return a.single()


func hour() -> float:
	return w.hour()


func day() -> int:
	return w.day()
