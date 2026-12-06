class_name SimSifter
## Reads back over what has happened and names the stories in it. The
## simulation produces incident; this is what notices that three arguments in a
## week are a feud, or that a confidence followed by a whisper is a betrayal.

const WINDOW_DAYS := 6


static func daily(w: SimWorld) -> void:
	var since := w.tick - WINDOW_DAYS * SimTime.TICKS_PER_DAY
	var recent: Array[Dictionary] = []
	for e in w.events:
		if e.t >= since:
			recent.append(e)

	var rows := {}       # "a|b" -> count
	var rounds := {}     # "a|b" -> shared drinks/talks
	var confided := {}   # fact -> [teller, hearer]
	for e in recent:
		var key := _pair(e.actors)
		match e.kind:
			"argue", "bar_brawl":
				rows[key] = rows.get(key, 0) + 1
			"bond":
				if e.place != "" and w.place(e.place).kind == "bar":
					rounds[key] = rounds.get(key, 0) + 1
			"confide":
				confided[e.data.fact] = e.actors
			"leak":
				if confided.has(e.data.fact) and confided[e.data.fact][1] == e.actors[0]:
					var teller: String = confided[e.data.fact][0]
					_arc(w, "betrayal", [teller, e.actors[0]], "%s trusted %s with a secret. %s told." % [w.name_of(teller), w.name_of(e.actors[0]), w.name_of(e.actors[0])])
			"became_couple":
				_arc(w, "romance", e.actors, "%s and %s, together." % [w.name_of(e.actors[0]), w.name_of(e.actors[1])])
			"breakup":
				_arc(w, "heartbreak", e.actors, "%s and %s, over." % [w.name_of(e.actors[0]), w.name_of(e.actors[1])])
			"left_station":
				_arc(w, "departure", e.actors, "%s left the Anchorage for good." % w.name_of(e.actors[0]))
			"arrived_resident":
				_arc(w, "arrival", e.actors, "%s is new on the station, and nobody yet knows why." % w.name_of(e.actors[0]))
			"exposed":
				_arc(w, "exposure", e.actors, "%s's secret is common knowledge now." % w.name_of(e.actors[0]))
			"case_buried":
				_arc(w, "cover_up", e.actors, "%s closed a case that was not finished." % w.name_of(e.actors[0]))

	for key: String in rows:
		if rows[key] >= 3:
			var ids := Array(key.split("|"))
			_arc(w, "feud", ids, "%s and %s keep going at each other." % [w.name_of(ids[0]), w.name_of(ids[1])])
	for key: String in rounds:
		if rounds[key] >= 3:
			var ids := Array(key.split("|"))
			_arc(w, "regulars", ids, "%s and %s have become a fixture at the same end of the bar." % [w.name_of(ids[0]), w.name_of(ids[1])])

	for c in w.residents(true):
		for key: String in c.flags:
			if key.begins_with("rebuffed:") and c.flags[key] >= 3:
				var other := key.trim_prefix("rebuffed:")
				_arc(w, "unrequited", [c.id, other], "%s keeps hoping about %s. %s does not feel the same." % [c.name, w.name_of(other), w.name_of(other)])
		if c.flags.get("debt_days", 0) >= 4 and not c.tagged("owes").is_empty():
			_arc(w, "debt_spiral", [c.id], "%s borrowed to get clear and is deeper in than before." % c.name)
		if c.needs.social < 0.15 and c.needs.calm < 0.35:
			c.flags["low_days"] = c.flags.get("low_days", 0) + 1
			if c.flags["low_days"] >= 3:
				_arc(w, "withdrawn", [c.id], "%s has stopped turning up to things. Somebody should knock." % c.name)
		else:
			c.flags["low_days"] = 0


static func _pair(actors: Array) -> String:
	if actors.size() < 2:
		return ""
	var ids := [actors[0], actors[1]]
	ids.sort()
	return "%s|%s" % ids


## Records an arc once; seeing it again just keeps it current.
static func _arc(w: SimWorld, kind: String, actors: Array, title: String) -> void:
	var ids := Array(actors)
	ids.sort()
	var key := "%s:%s" % [kind, "|".join(PackedStringArray(ids))]
	for a in w.arcs:
		if a.key == key:
			a.last_day = w.day()
			return
	w.arcs.append({"key": key, "kind": kind, "actors": ids, "title": title, "day": w.day(), "last_day": w.day()})
