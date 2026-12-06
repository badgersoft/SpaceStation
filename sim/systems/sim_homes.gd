class_name SimHomes
## People furnish their own lives. What sits in a unit, and the state it is
## kept in, comes from what has happened to whoever lives there.

const AUTO_KINDS := ["debt", "bottles", "two_cups", "duffel", "shrine"]


static func daily(w: SimWorld) -> void:
	for c in w.residents(true):
		var home := w.place(c.home)
		if home == null or not home.is_home():
			continue
		home.flags["tidy"] = clampf(c.traits.orderly * 0.65 + c.needs.calm * 0.35, 0.0, 1.0)
		_auto(w, c, "debt", c.money < -20)
		_auto(w, c, "bottles", c.flags.get("drinks", 0) > 40)
		_auto(w, c, "two_cups", not c.single())
		_auto(w, c, "duffel", c.goal == "leave" and c.money > 250)
		_auto(w, c, "shrine", c.flags.get("reflects", 0) > 12)
	for p: SimPlace in w.places.values():
		if p.needs_staff and p.sign_text == "Mind the broken glass." and w.rng.chance(0.5):
			p.sign_text = ""


## Adds or removes one of the objects that simply reflect how someone is living.
static func _auto(w: SimWorld, c: SimCharacter, kind: String, wanted: bool) -> void:
	var found := ""
	for it: Dictionary in w.items.values():
		if it.owner == c.id and it.kind == kind:
			found = it.id
			break
	if wanted and found == "":
		w.add_item(c.id, c.home, kind, w.data.text.home[kind], "")
	elif not wanted and found != "":
		w.items.erase(found)


static func vacant_home(w: SimWorld) -> String:
	for p: SimPlace in w.places.values():
		if p.is_home() and w.occupants(p.id).is_empty():
			return p.id
	return ""


## a gives up their unit and joins b.
static func move_in(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var old := a.home
	a.home = b.home
	for it: Dictionary in w.items.values():
		if it.owner == a.id and it.place == old:
			it.place = b.home
	w.place(old).flags["vacant_since"] = w.day()


## a leaves a shared unit for an empty one, taking what is theirs.
static func move_out(w: SimWorld, a: SimCharacter) -> void:
	var fresh := vacant_home(w)
	if fresh == "":
		return
	var old := a.home
	a.home = fresh
	for it: Dictionary in w.items.values():
		if it.owner == a.id and it.place == old:
			it.place = fresh


## Someone has left the station for good. Clear the unit, but something stays.
static func clear_out(w: SimWorld, c: SimCharacter) -> void:
	var kept := false
	for id in w.items.keys():
		var it: Dictionary = w.items[id]
		if it.owner != c.id:
			continue
		if not kept and it.kind in ["hobby", "gift", "find"]:
			kept = true
			it.kind = "left_behind"
			it.origin = "Left behind by %s, who departed on day %d." % [c.name, w.day() + 1]
			it.owner = ""
		else:
			w.items.erase(id)
	if w.occupants(c.home).is_empty():
		w.place(c.home).flags["vacant_since"] = w.day()


## Plain-language description of a unit, for the inspector and the narrator.
static func describe(w: SimWorld, home: SimPlace) -> Dictionary:
	var who := w.occupants(home.id)
	var lines: Array = []
	for it in w.items_at(home.id):
		if it.hidden:
			continue
		var line: String = it.name
		if it.state == "facedown":
			line = SimText.fill(w.data.text.home.facedown, {"item": it.name})
		elif it.kind == "left_behind":
			line = SimText.fill(w.data.text.home.left_behind, {"item": it.name})
		lines.append({"text": line, "origin": it.origin, "kind": it.kind})
	var state: String = w.data.text.home.empty
	if not who.is_empty():
		var tidy: float = home.flags.get("tidy", 0.5)
		state = w.data.text.home.tidy[0 if tidy > 0.66 else (1 if tidy > 0.38 else 2)]
	var names: Array = []
	for c in who:
		names.append(c.name)
	return {"occupants": names, "state": state, "objects": lines}
