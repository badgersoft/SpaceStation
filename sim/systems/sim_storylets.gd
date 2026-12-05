class_name SimStorylets
## Authored story fragments that fire when the simulation happens to set them
## up. Each one names its cast by role, says when it applies, and lists what it
## changes. They live in data/storylets.json so they can be written without
## touching code.

const TRIES_PER_STORYLET := 8


static func hourly(w: SimWorld) -> void:
	var query := SimQuery.new(w)
	var cast := w.rng.shuffled(w.residents(true))
	for s: Dictionary in w.data.storylets:
		if w.day() - int(w.flags.get("sl:" + s.id, -999)) < int(s.cooldown_days):
			continue
		var tries := 0
		for a: SimCharacter in cast:
			if tries >= TRIES_PER_STORYLET:
				break
			if not _fits(a, s.roles.a) or _on_cooldown(w, a, s):
				continue
			tries += 1
			var b := _bind_second(w, query, s, a)
			if s.roles.has("b") and b == null:
				continue
			if not s.roles.has("b") and not _passes(w, query, s, a, null):
				continue
			if not w.rng.chance(s.chance):
				continue
			_fire(w, s, a, b)
			break


static func _fits(c: SimCharacter, role: Dictionary) -> bool:
	if role.has("deep") and c.deep != role.deep:
		return false
	if role.has("visitor") and (c.ship != "") != role.visitor:
		return false
	if role.has("title") and c.job_title != role.title:
		return false
	return true


static func _on_cooldown(w: SimWorld, c: SimCharacter, s: Dictionary) -> bool:
	return w.day() - int(c.flags.get("sl:" + s.id, -999)) < int(s.char_cooldown_days)


static func _bind_second(w: SimWorld, query: SimQuery, s: Dictionary, a: SimCharacter) -> SimCharacter:
	if not s.roles.has("b"):
		return null
	var role: Dictionary = s.roles.b
	var pool: Array = []
	match role.get("from", "any"):
		"same_place":
			if a.loc != "":
				pool = w.present(a.loc)
		"tag":
			for id in a.tagged(role.tag):
				pool.append(w.person(id))
		"title":
			var holder := w.find_title(role.title)
			if holder:
				pool.append(holder)
		"boss":
			var p := w.place(a.job_place)
			if p and p.owner != "" and p.owner != a.id:
				pool.append(w.person(p.owner))
		_:
			pool = w.residents(true)
	for b: SimCharacter in w.rng.shuffled(pool):
		if b == null or b.id == a.id or not b.active or not _fits(b, role):
			continue
		if _passes(w, query, s, a, b):
			return b
	return null


static func _passes(w: SimWorld, query: SimQuery, s: Dictionary, a: SimCharacter, b: SimCharacter) -> bool:
	var expr: Expression = w.data.compiled.get(s.id)
	if expr == null:
		expr = Expression.new()
		var err := expr.parse(s.when, ["a", "b"])
		assert(err == OK, "Storylet %s: %s" % [s.id, expr.get_error_text()])
		w.data.compiled[s.id] = expr
	var result = expr.execute([a, b], query, false)
	if expr.has_execute_failed():
		push_error("Storylet %s failed: %s" % [s.id, expr.get_error_text()])
		return false
	return bool(result)


static func _fire(w: SimWorld, s: Dictionary, a: SimCharacter, b: SimCharacter) -> void:
	var today := w.day()
	w.flags["sl:" + s.id] = today
	a.flags["sl:" + s.id] = today
	var place_id := a.loc if a.loc != "" else (b.loc if b and b.loc != "" else a.home)
	var vars := {"a": a.name, "place": w.name_of(place_id)}
	var actors := [a.id]
	if b:
		b.flags["sl:" + s.id] = today
		vars["b"] = b.name
		actors.append(b.id)
		if b.ship != "":
			vars["ship"] = w.name_of(b.ship)
	var cast := {"a": a, "b": b}

	var fact_id := ""
	if s.has("fact"):
		var f: Dictionary = s.fact.duplicate()
		f["text"] = SimText.fill(f.text, vars)
		f["about"] = cast[f.get("about", "a")].id
		f["other"] = b.id if b else ""
		f["place"] = place_id
		f["kind"] = s.id
		fact_id = w.add_fact(f)
		w.learn(a, fact_id, "", "self")
		if b:
			w.learn(b, fact_id, "", "self")

	for e: Array in s.effects:
		_apply(w, e, cast, vars, place_id, fact_id)

	vars["text"] = SimText.fill(w.rng.pick(s.text), vars)
	var extra := vars.duplicate()
	extra["storylet"] = s.id
	if fact_id != "":
		extra["fact"] = fact_id
	w.emit(s.id, place_id, actors, extra, s.sal)
	if b and a.deep and b.deep:
		SimSocial.update_tags(w, a, b)


static func _apply(w: SimWorld, e: Array, cast: Dictionary, vars: Dictionary, place_id: String, fact_id: String) -> void:
	match e[0]:
		"money":
			cast[e[1]].money += int(e[2])
		"transfer":
			cast[e[1]].money -= int(e[3])
			cast[e[2]].money += int(e[3])
		"need":
			SimNeeds.add(cast[e[1]], e[2], e[3])
		"rel":
			var r := w.rel(cast[e[1]], cast[e[2]].id)
			r[e[3]] = clampf(r[e[3]] + e[4], -1.0 if e[3] == "aff" else 0.0, 1.0)
		"tag":
			var r := w.rel(cast[e[1]], cast[e[2]].id)
			if not (e[3] in r.tags):
				r.tags.append(e[3])
		"untag":
			w.rel(cast[e[1]], cast[e[2]].id).tags.erase(e[3])
		"flag":
			cast[e[1]].flags[e[2]] = e[3]
		"flag_day":
			cast[e[1]].flags[e[2]] = w.day()
		"station_flag":
			w.flags[e[1]] = w.day()
		"sign":
			w.place(place_id).sign_text = e[1]
		"witness":
			# Everyone else in the room now knows what happened here.
			if fact_id != "":
				for onlooker in w.present(place_id, true):
					w.learn(onlooker, fact_id, "", "saw")
		"gamble":
			var a: SimCharacter = cast[e[1]]
			var b: SimCharacter = cast[e[2]]
			var amount := mini(w.rng.range_i(int(e[3]), int(e[4])), mini(a.money, b.money))
			var a_wins := w.rng.chance(0.5 + (a.traits.bold - b.traits.bold) * 0.15)
			var winner := a if a_wins else b
			var loser := b if a_wins else a
			winner.money += amount
			loser.money -= amount
			w.rel(loser, winner.id).aff = clampf(w.rel(loser, winner.id).aff - 0.06, -1.0, 1.0)
			SimNeeds.add(loser, "calm", -0.1)
			vars["winner"] = winner.name
			vars["loser"] = loser.name
			vars["amount"] = amount
		"gift":
			var giver: SimCharacter = cast[e[1]]
			var taker: SimCharacter = cast[e[2]]
			var gift: String = w.rng.pick(w.data.people.gifts)
			var id := w.add_item(taker.id, taker.home, "gift", gift, "A gift from %s, day %d." % [giver.name, w.day() + 1])
			w.items[id]["from"] = giver.id
			vars["item"] = gift
		"find":
			var finder: SimCharacter = cast[e[1]]
			var thing: String = w.rng.pick(w.data.people.finds)
			w.add_item(finder.id, finder.home, "find", thing, "Found in the Undercroft, day %d." % (w.day() + 1))
			vars["item"] = thing
		"tale":
			vars["tale"] = w.rng.pick(w.data.people.tales)
		"move_in":
			SimHomes.move_in(w, cast[e[1]], cast[e[2]])
		"breakup":
			SimSocial.breakup(w, cast[e[1]], cast[e[2]])
		_:
			push_error("Unknown storylet effect: %s" % str(e[0]))
