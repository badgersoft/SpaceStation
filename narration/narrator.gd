class_name Narrator
extends RefCounted
## Turns simulation state into words. The simulation decides what is true;
## a narrator only decides how to say it. This base class is the offline
## narrator: authored templates, chosen deterministically, no network.
##
## OnlineNarrator (narration/online_narrator.gd) wraps one of these and asks a
## language model to rephrase, falling back to these lines whenever it cannot.

var w: SimWorld


func _init(world: SimWorld) -> void:
	w = world


## One line for the station log.
func line(e: Dictionary) -> String:
	if e.data.has("text"):
		return e.data.text
	var options: Array = w.data.text.events.get(e.kind, [])
	if options.is_empty():
		return ""
	return SimText.fill(SimText.variant(options, "ev%d" % e.n), _vars(e))


func stamped(e: Dictionary) -> String:
	return "[%s] %s" % [SimTime.stamp(e.t), line(e)]


## The structured facts behind an event, for a model to phrase and for nothing else to invent.
func grounding(e: Dictionary) -> Dictionary:
	var g := {"when": SimTime.stamp(e.t), "kind": e.kind, "where": w.name_of(e.place), "people": [], "plain": line(e)}
	for id in e.actors:
		var c := w.person(id)
		if c:
			g.people.append({"name": c.name, "species": c.species, "job": c.job_title, "mood": snappedf(c.mood(), 0.01)})
	if e.data.has("fact") and w.facts.has(e.data.fact):
		g["fact"] = w.facts[e.data.fact].text
	return g


## A first-person diary entry for one day of someone's life.
func diary(c: SimCharacter, on_day: int) -> String:
	var lines: Array = []
	for e in w.events_for(c.id, on_day):
		if e.sal < 0.25:
			continue
		var key: String = e.kind if w.data.text.diary.has(e.kind) else ""
		if e.kind in ["gift_partner", "gift_friend"] and e.actors.size() > 1 and e.actors[1] == c.id:
			key = "gift"
		if key == "":
			continue
		var other := ""
		for id in e.actors:
			if id != c.id:
				other = w.person(id).given
		lines.append(SimText.fill(SimText.variant(w.data.text.diary[key], "d%d%s" % [e.n, c.id]), {"other": other}))
		if lines.size() >= 3:
			break
	var mood := c.mood()
	var tone := "generic_low" if mood < 0.4 else ("generic_ok" if mood < 0.68 else "generic_high")
	if lines.is_empty():
		lines.append(SimText.variant(w.data.text.diary[tone], "g%d%s" % [on_day, c.id]))
	return " ".join(PackedStringArray(lines))


## What the visitor is told on arriving: everything notable since they were last here.
func digest(happened: Array[Dictionary], limit: int = 12) -> Array[String]:
	var sorted := happened.duplicate()
	sorted.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.sal > y.sal)
	sorted = sorted.slice(0, limit)
	sorted.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return x.n < y.n)
	var out: Array[String] = []
	for e in sorted:
		var text := line(e)
		if text != "":
			out.append(text)
	return out


func _vars(e: Dictionary) -> Dictionary:
	var v := {"place": w.name_of(e.place)}
	if e.actors.size() > 0:
		v["a"] = w.name_of(e.actors[0])
	if e.actors.size() > 1:
		v["b"] = w.name_of(e.actors[1])
	for key in e.data:
		v[key] = e.data[key]
	if e.data.has("fact") and w.facts.has(e.data.fact):
		v["fact"] = w.facts[e.data.fact].text
	if e.data.has("ship") and w.ships.has(e.data.ship):
		var ship: SimShip = w.ships[e.data.ship]
		v["ship"] = ship.name
		v["faction"] = ship.faction_name
		v["cls"] = ship.cls
	if e.data.has("home"):
		v["home"] = w.name_of(e.data.home)
	if e.data.has("good"):
		v["good"] = {"drink": "drink", "food": "noodles", "produce": "fresh produce", "parts": "parts", "curios": "stock"}.get(e.data.good, e.data.good)
	return v
