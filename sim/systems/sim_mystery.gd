class_name SimMystery
## Mysteries are built truth-first. The system decides who did what and why,
## stages it in the live simulation at a real time and place, and lets the
## evidence fall where it falls: a mark at the scene, whoever happened to be
## awake nearby, the thing itself hidden under a bunk. Then the station's own
## investigator works the case, and so can the visitor.

const COLD_AFTER_DAYS := 9
const KEY_FACTS_TO_SOLVE := 3.0


static func open_cases(w: SimWorld) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in w.mysteries:
		if m.state in ["planned", "open"]:
			out.append(m)
	return out


static func tick(w: SimWorld) -> void:
	for m in w.mysteries:
		if m.state == "planned" and w.tick >= m.tick:
			_commit(w, m)


static func daily(w: SimWorld) -> void:
	for m in w.mysteries:
		if m.state != "open":
			continue
		if not m.found:
			_discover(w, m)
		_investigate(w, m)
		if m.state == "open" and w.day() - int(m.day) > COLD_AFTER_DAYS:
			m.state = "cold"
			w.flags["next_mystery_day"] = w.day() + w.rng.range_i(2, 4)
			w.emit("case_cold", m.place, [], {"mystery": m.id}, 0.6)
	if open_cases(w).is_empty() and w.day() >= int(w.flags.get("next_mystery_day", 1)):
		_plan(w)


# --- planning the truth -----------------------------------------------------------

static func _plan(w: SimWorld) -> void:
	var kind: String = w.rng.pick(["theft", "theft", "missing_cargo", "sabotage"])
	var targets: Array = []
	for p: SimPlace in w.places.values():
		match kind:
			"theft":
				if p.kind in ["shop", "bar", "diner"] and p.owner != "":
					targets.append(p)
			"missing_cargo":
				if p.kind == "cargo":
					targets.append(p)
			"sabotage":
				if p.kind in ["plant", "shop", "diner"] and p.flags.get("broken_until", -1) <= w.day():
					targets.append(p)
	if targets.is_empty():
		return
	var place: SimPlace = w.rng.pick(targets)
	var victim := w.person(place.owner) if place.owner != "" else w.find_title("Dockmaster")
	var culprit := _pick_culprit(w, place, victim, kind)
	if culprit == null:
		return

	var goods_key := "cargo" if kind == "missing_cargo" else (place.good if place.good != "" else "parts")
	var item := "" if kind == "sabotage" else String(w.rng.pick(w.data.people.valuables[goods_key]))
	# Tonight, in the dead hours, when the place is shut.
	# (This runs at midnight, so "tonight" starts now.)
	var crime_tick := w.tick + w.rng.range_i(1 * 6, 4 * 6)
	if place.open_from != place.open_to and place.open_to > 1.0 and place.open_to < 8.0:
		crime_tick = w.tick + int(place.open_to * 6) + w.rng.range_i(3, 9)
	w.mysteries.append({
		"id": w.next_id("m"), "kind": kind, "state": "planned", "place": place.id,
		"culprit": culprit.id, "victim": victim.id if victim else "", "item": item,
		"motive": _motive(w, culprit, victim), "tick": crime_tick, "day": SimTime.day(crime_tick),
		"found": false, "facts": [], "loot": "", "outcome": "",
	})


static func _pick_culprit(w: SimWorld, place: SimPlace, victim: SimCharacter, kind: String) -> SimCharacter:
	var pool: Array[SimCharacter] = []
	var weights: Array = []
	for c in w.residents(true):
		if (victim and c.id == victim.id) or c.job_title.begins_with("Security"):
			continue
		var s: float = 0.05 + (1.0 - c.traits.honest) * 0.9
		if c.money < 0:
			s += 1.0 if kind != "sabotage" else 0.2
		if victim and w.rel(c, victim.id).aff < -0.2:
			s += 1.2 if kind == "sabotage" else 0.6
		if c.job_place == place.id:
			s += 0.4
		if c.needs.calm < 0.3:
			s += 0.3
		pool.append(c)
		weights.append(s)
	var i := w.rng.weighted(weights)
	return pool[i] if i >= 0 else null


static func _motive(w: SimWorld, culprit: SimCharacter, victim: SimCharacter) -> String:
	if victim and w.rel(culprit, victim.id).aff < -0.2:
		return "grudge"
	if culprit.money < 90:
		return "money"
	return "nerve"


# --- the night it happens -----------------------------------------------------------

static func _commit(w: SimWorld, m: Dictionary) -> void:
	var culprit := w.person(m.culprit)
	var place := w.place(m.place)
	if culprit == null or not culprit.active:
		m.state = "void"
		w.flags["next_mystery_day"] = w.day() + 1
		return
	m.state = "open"
	SimActions.force(w, culprit, "skulk", place.id, 2)
	SimNeeds.add(culprit, "calm", -0.2)
	var when := SimTime.clock(w.tick)

	# The scene itself gives something away about who was there.
	var scene := _scene_text(w, culprit, place)
	_clue(w, m, {"kind": "scene", "place": place.id, "about": culprit.id, "text": scene, "weight": 0.6, "valence": -0.4, "key": true}, place)

	# Anyone awake nearby saw something. How much depends on whether they know the face.
	var seen := 0
	for c in w.rng.shuffled(w.residents()):
		var who: SimCharacter = c
		if seen >= 2 or who.id == culprit.id or not who.awake():
			continue
		var near: bool = who.loc != "" and w.place(who.loc).district == place.district and not w.place(who.loc).is_home()
		var passing: bool = who.loc == "" and who.dest != "" and w.place(who.dest).district == place.district
		if not (near or passing):
			continue
		var knows_face: bool = w.rel(who, culprit.id).fam > 0.12
		var described: String = culprit.name if knows_face else "someone %s, in a hurry" % _build(w, culprit)
		var f := _clue(w, m, {"kind": "witness", "place": place.id, "about": culprit.id, "other": who.id,
			"text": "%s saw %s near %s at about %s" % [who.name, described, place.name, when],
			"weight": 0.7, "valence": -0.4, "key": true, "vague": not knows_face}, null)
		w.learn(who, f, "", "saw")
		seen += 1

	# Why. Someone close to the culprit may already half know.
	var motive_text := "%s was desperate for money that week" % culprit.name
	if m.motive == "grudge" and m.victim != "":
		motive_text = "%s has been nursing a grudge against %s" % [culprit.name, w.name_of(m.victim)]
	elif m.motive == "nerve":
		motive_text = "%s had been talking about doing something reckless" % culprit.name
	var motive := _clue(w, m, {"kind": "motive", "about": culprit.id, "text": motive_text, "secret": true,
		"weight": 0.55, "valence": -0.3, "key": true}, null)
	w.learn(culprit, motive, "", "self")
	var closest := _closest(w, culprit)
	if closest:
		w.learn(closest, motive, culprit.id, "confided")

	# What was taken has to be somewhere.
	if m.kind == "sabotage":
		place.flags["broken_until"] = w.day() + 3
		place.sign_text = "OUT OF ORDER"
	else:
		var broker := w.find_title("Pawnbroker")
		var cash: bool = m.item.ends_with("takings")
		if m.motive == "money" and not cash and broker and broker.id != culprit.id and m.place != "paper_moon":
			var sold := _clue(w, m, {"kind": "fence", "about": culprit.id, "other": broker.id, "place": "paper_moon",
				"text": "%s sold %s to %s, no questions asked" % [culprit.name, m.item, broker.name],
				"secret": true, "weight": 0.75, "valence": -0.5, "key": true}, w.place("paper_moon"))
			w.learn(broker, sold, culprit.id, "self")
			w.learn(culprit, sold, "", "self")
			culprit.money += 150
			var id := w.add_item(broker.id, "paper_moon", "loot", m.item, "Bought from a seller who would not give a name.")
			m.loot = id
		else:
			var home := w.place(culprit.home)
			var id := w.add_item(culprit.id, culprit.home, "loot", m.item, "Wrapped in a work shirt and pushed to the back.")
			w.items[id].hidden = true
			m.loot = id
			_clue(w, m, {"kind": "loot", "about": culprit.id, "place": culprit.home,
				"text": "%s is hidden under the bunk in %s, where %s lives" % [SimText.cap(m.item), home.name, culprit.name],
				"secret": true, "weight": 0.9, "valence": -0.6, "key": true}, home)

	# And the lie the culprit will tell if anyone asks.
	var alibi := _clue(w, m, {"kind": "alibi", "about": culprit.id, "truth": false,
		"text": "%s was asleep at home all that night" % culprit.name, "weight": 0.4, "valence": 0.2}, null)
	w.learn(culprit, alibi, "", "self")


static func _clue(w: SimWorld, m: Dictionary, f: Dictionary, leave_at: SimPlace) -> String:
	f["mystery"] = m.id
	var id := w.add_fact(f)
	m.facts.append(id)
	if leave_at:
		leave_at.clues.append(id)
	return id


static func _scene_text(w: SimWorld, culprit: SimCharacter, place: SimPlace) -> String:
	var where := place.name
	match culprit.job_place:
		"cargo_bay", "customs":
			return "The lock at %s was opened with a dock-issue manifest key" % where
		"reclamation":
			return "A panel at %s was unseated with a plant-pattern torque driver, and put back neatly" % where
		"brightwork":
			return "The latch at %s was cut with a salvage torch; the bead is a professional's" % where
		"clinic":
			return "Whoever got into %s wore clinic gloves; there is powder on the frame" % where
	if culprit.traits.orderly > 0.65:
		return "Whoever got into %s wiped every surface afterwards. Methodical." % where
	if culprit.traits.bold > 0.65:
		return "The corridor camera outside %s had a jacket thrown over it. Brazen." % where
	if culprit.species != "human":
		return "There are prints at %s that are not human: %s" % [where, _build(w, culprit)]
	return "A scuffed bootprint at %s, worn hard on the left heel" % where


static func _build(w: SimWorld, c: SimCharacter) -> String:
	match c.species:
		"tessari": return "tall and narrow, Tessari by the walk"
		"orrun": return "broad and heavy, an Orrun"
		"vey": return "small and quick, a Vey"
		"chassis": return "with an alloy sheen, a Chassis"
	return "human, %s" % ("older" if c.age > 45 else "young")


static func _closest(w: SimWorld, c: SimCharacter) -> SimCharacter:
	var best: SimCharacter = null
	var best_aff := 0.5
	for id in c.rel:
		var other := w.person(id)
		if other and other.active and other.deep and c.rel[id].aff > best_aff:
			best_aff = c.rel[id].aff
			best = other
	return best


# --- the morning after, and the days that follow -----------------------------------

static func _discover(w: SimWorld, m: Dictionary) -> void:
	m.found = true
	var place := w.place(m.place)
	var victim := w.person(m.victim)
	if m.kind == "sabotage":
		w.emit("sabotage_found", m.place, [m.victim] if victim else [], {"mystery": m.id}, 0.8)
	else:
		w.emit("crime_found", m.place, [m.victim] if victim else [],
			{"mystery": m.id, "item": m.item, "victim": victim.name if victim else "The dock crew"}, 0.8)
	if victim:
		SimNeeds.add(victim, "calm", -0.25)
	var public := _clue(w, m, {"kind": "crime", "place": m.place,
		"text": ("%s was sabotaged in the night" % place.name) if m.kind == "sabotage" else ("%s went missing from %s in the night" % [SimText.cap(m.item), place.name]),
		"weight": 0.6}, null)
	for c in w.residents():
		if c.loc != "" and w.place(c.loc).district == place.district:
			w.learn(c, public, "", "saw")


static func investigator(w: SimWorld) -> SimCharacter:
	var chief := w.find_title("Security Chief")
	return chief if chief else w.find_title("Security Deputy")


static func _investigate(w: SimWorld, m: Dictionary) -> void:
	var inv := investigator(w)
	if inv == null:
		return
	var culprit := w.person(m.culprit)

	# Walk the scene.
	for fid in w.place(m.place).clues:
		if w.facts[fid].mystery == m.id and not inv.know.has(fid) and w.rng.chance(0.45 + 0.5 * inv.traits.orderly):
			w.learn(inv, fid, "", "found")
			w.emit("found_clue", m.place, [inv.id], {"mystery": m.id, "fact": fid}, 0.4)

	# Ask around. People talk if they are honest, trust the badge, or have no reason to shield anyone.
	var asked := 0
	for c in w.rng.shuffled(w.residents()):
		var who: SimCharacter = c
		if asked >= 1 or who.id == inv.id or who.id == m.culprit:
			continue
		var holding: Array = []
		for fid in m.facts:
			var f: Dictionary = w.facts[fid]
			if f.key and who.know.has(fid) and not inv.know.has(fid):
				holding.append(fid)
		if holding.is_empty():
			continue
		asked += 1
		var p_tell: float = 0.3 + 0.45 * who.traits.honest + 0.3 * w.rel(who, inv.id).trust
		if w.rel(who, m.culprit).aff > 0.4:
			p_tell -= 0.55
		w.emit("interview", who.loc if who.loc != "" else "security", [inv.id, who.id], {"mystery": m.id, "place": w.name_of(m.place)}, 0.3)
		if w.rng.chance(p_tell):
			for fid in holding:
				w.learn(inv, fid, who.id, "interview")

	# With a name in mind, search their quarters.
	var score := _case_strength(w, m, inv)
	if score >= 2.0 and culprit and culprit.active:
		for fid in w.place(culprit.home).clues:
			if w.facts[fid].mystery == m.id and not inv.know.has(fid) and w.rng.chance(0.4):
				w.learn(inv, fid, "", "found")
				w.emit("found_clue", culprit.home, [inv.id], {"mystery": m.id, "fact": fid}, 0.5)
		score = _case_strength(w, m, inv)

	if score >= KEY_FACTS_TO_SOLVE:
		_resolve(w, m, inv)


static func _case_strength(w: SimWorld, m: Dictionary, inv: SimCharacter) -> float:
	var score := 0.0
	for fid in m.facts:
		var f: Dictionary = w.facts[fid]
		if f.key and inv.know.has(fid):
			score += 0.5 if f.vague else 1.0
	return score


static func _resolve(w: SimWorld, m: Dictionary, inv: SimCharacter) -> void:
	var culprit := w.person(m.culprit)
	var place := w.place(m.place)
	w.flags["next_mystery_day"] = w.day() + w.rng.range_i(2, 4)

	# An investigator who is close to the culprit, and not too scrupulous, may let it go.
	if w.rel(inv, culprit.id).aff > 0.45 and inv.traits.honest < 0.6:
		m.state = "buried"
		m.outcome = "buried"
		var f := w.add_fact({"kind": "cover_up", "about": inv.id, "other": culprit.id, "mystery": m.id,
			"text": "%s knows who did it at %s and closed the file to protect %s" % [inv.name, place.name, culprit.name],
			"secret": true, "weight": 0.9, "valence": -0.6})
		w.learn(inv, f, "", "self")
		w.learn(culprit, f, "", "self")
		inv.secret = f if inv.secret == "" else inv.secret
		SimNeeds.add(inv, "calm", -0.2)
		w.emit("case_buried", "security", [inv.id], {"mystery": m.id, "place": place.name}, 0.8)
		return

	m.state = "solved"
	m.outcome = "solved"
	culprit.money -= 200
	culprit.flags["convicted_day"] = w.day()
	SimNeeds.add(culprit, "calm", -0.35)
	if culprit.goal != "leave":
		culprit.goal = "leave"
	if m.loot != "" and w.items.has(m.loot):
		w.items.erase(m.loot)
	if m.kind == "sabotage":
		place.flags["broken_until"] = w.day()
		place.sign_text = ""
	var verdict := w.add_fact({"kind": "verdict", "about": culprit.id, "place": m.place, "mystery": m.id,
		"text": "%s was behind what happened at %s" % [culprit.name, place.name], "weight": 0.8, "valence": -0.7})
	for c in w.residents():
		if c.id in [inv.id, culprit.id, m.victim] or c.loc == "security" or w.rng.chance(0.25):
			w.learn(c, verdict, inv.id, "gossip")
	var victim := w.person(m.victim)
	if victim and victim.active:
		var r := w.rel(victim, culprit.id)
		r.aff = clampf(r.aff - 0.5, -1.0, 1.0)
		r.trust = 0.0
		SimSocial.update_tags(w, victim, culprit)
	SimNeeds.add(inv, "purpose", 0.3)
	var extra := {"mystery": m.id, "culprit": culprit.name, "item": m.item, "place": place.name}
	if m.kind == "sabotage":
		extra["text"] = "%s has put a name to it: %s wrecked %s, and has admitted as much." % [inv.name, culprit.name, place.name]
	w.emit("case_solved", "security", [inv.id, culprit.id], extra, 0.9)
