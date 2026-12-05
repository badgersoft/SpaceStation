class_name SimSocial
## Conversations and what they do to people: friendship, grudges, romance,
## gossip and the slow leak of secrets.


static func interact(w: SimWorld, a: SimCharacter) -> void:
	var b := _pick_partner(w, a)
	if b == null:
		if a.act == "drink" and a.deep and a.needs.calm < 0.35:
			w.emit("drank_alone", a.loc, [a.id], {}, 0.3)
		return
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	ra.fam = minf(1.0, ra.fam + 0.05)
	rb.fam = minf(1.0, rb.fam + 0.05)
	SimNeeds.add(a, "social", 0.1)
	SimNeeds.add(b, "social", 0.08)

	if not (a.deep and b.deep):
		_small_talk(w, a, b)
		return

	var chem := chemistry(w, a, b)
	var mood: float = (a.needs.calm + b.needs.calm) * 0.5
	var p_good := clampf(0.35 + 0.35 * chem + 0.25 * (ra.aff + rb.aff) * 0.5 + 0.2 * (mood - 0.5), 0.05, 0.95)

	if w.rng.chance(p_good):
		var fact_id := _gossip_pick(w, a, b)
		var kinds := ["chat", "bond", "gossip", "confide", "flirt", "help"]
		var weights := [
			1.0,
			0.6 + a.traits.warm,
			(0.9 if fact_id != "" else 0.0),
			(0.8 if _can_confide(w, a, b) else 0.0),
			(1.3 if _may_flirt(w, a, b) else 0.0),
			(0.7 if b.money < 0 and ra.aff > 0.45 and a.money > 180 else 0.0),
		]
		match kinds[w.rng.weighted(weights)]:
			"chat": _chat(w, a, b)
			"bond": _bond(w, a, b)
			"gossip": _gossip(w, a, b, fact_id)
			"confide": _confide(w, a, b)
			"flirt": _flirt(w, a, b)
			"help": _help(w, a, b)
	else:
		# Rows need a reason: frayed nerves, bad blood, or enough history to care.
		var bad_blood: float = maxf(0.0, -(ra.aff + rb.aff) * 0.5)
		var p_row := clampf(0.04 + 0.15 * a.traits.bold + 0.45 * maxf(0.0, 0.55 - mood) + 0.6 * bad_blood + 0.12 * minf(ra.fam, 0.6) - 0.15 * chem, 0.02, 0.85)
		if w.rng.chance(p_row):
			_argue(w, a, b)
		else:
			_shift(ra, "aff", -0.02)
			_shift(rb, "aff", -0.02)
			w.emit("awkward", a.loc, [a.id, b.id], {}, 0.12)
	update_tags(w, a, b)


## How naturally two people get on, 0..1. Fixed for the pair.
static func chemistry(w: SimWorld, a: SimCharacter, b: SimCharacter) -> float:
	var ids := [a.id, b.id]
	ids.sort()
	var diff := 0.0
	for key in a.traits:
		diff += absf(a.traits[key] - b.traits[key])
	var likeness: float = 1.0 - diff / a.traits.size()
	return 0.5 * likeness + 0.5 * SimRng.hash01("chem%d%s%s" % [w.seed_value, ids[0], ids[1]])


## How drawn a is to b, 0..1. Not symmetric, which is where the trouble starts.
static func spark(w: SimWorld, a: SimCharacter, b: SimCharacter) -> float:
	if not (a.deep and b.deep) or a.has_tag(b.id, "family"):
		return 0.0
	return SimRng.hash01("spark%d%s>%s" % [w.seed_value, a.id, b.id])


static func update_tags(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	var aff: float = (ra.aff + rb.aff) * 0.5
	var fam: float = minf(ra.fam, rb.fam)
	var friends: bool = "friend" in ra.tags

	if not friends and aff >= 0.45 and fam >= 0.3 and not ("rival" in ra.tags):
		_tag_both(ra, rb, "friend")
		_untag_both(ra, rb, "estranged")
		w.emit("became_friends", a.loc, [a.id, b.id], {}, 0.6)
	elif friends and aff < 0.15:
		_untag_both(ra, rb, "friend")
		_tag_both(ra, rb, "estranged")
		w.emit("fell_out", a.loc, [a.id, b.id], {}, 0.65)

	if not ("rival" in ra.tags) and aff <= -0.4:
		_tag_both(ra, rb, "rival")
		_untag_both(ra, rb, "friend")
		w.emit("became_rivals", a.loc, [a.id, b.id], {}, 0.65)
	elif "rival" in ra.tags and aff > -0.1:
		_untag_both(ra, rb, "rival")

	if not ("partner" in ra.tags) and ra.rom > 0.6 and rb.rom > 0.6 and aff > 0.45 and a.single() and b.single():
		_tag_both(ra, rb, "partner")
		_untag_both(ra, rb, "ex")
		a.flags["couple_day"] = w.day()
		b.flags["couple_day"] = w.day()
		w.emit("became_couple", a.loc, [a.id, b.id], {}, 0.9)
		var f := w.add_fact({"kind": "couple", "about": a.id, "other": b.id, "weight": 0.5, "valence": 0.1,
			"text": "%s and %s are together" % [a.name, b.name]})
		w.learn(a, f, "", "self")
		w.learn(b, f, "", "self")


static func breakup(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	_untag_both(ra, rb, "partner")
	_tag_both(ra, rb, "ex")
	ra.rom = 0.0
	rb.rom = 0.0
	_shift(ra, "aff", -0.2)
	_shift(rb, "aff", -0.3)
	SimNeeds.add(a, "calm", -0.25)
	SimNeeds.add(b, "calm", -0.35)
	a.flags["breakup_day"] = w.day()
	b.flags["breakup_day"] = w.day()
	if a.home == b.home:
		SimHomes.move_out(w, a)
	# Gifts from the ex stay, but get turned to the wall.
	for it: Dictionary in w.items.values():
		if it.kind == "gift" and ((it.owner == a.id and it.get("from", "") == b.id) or (it.owner == b.id and it.get("from", "") == a.id)):
			it.state = "facedown"


# --- partner choice -----------------------------------------------------------

static func _pick_partner(w: SimWorld, a: SimCharacter) -> SimCharacter:
	var pool: Array[SimCharacter] = []
	var weights: Array = []
	for b in w.present(a.loc, true):
		if b.id == a.id:
			continue
		if b.act == "work" and not b.social_job and a.act != "work":
			continue
		var r := w.rel(a, b.id)
		pool.append(b)
		weights.append(0.3 + r.fam + maxf(r.aff, 0.0) + (1.0 if "partner" in r.tags else 0.0))
	var i := w.rng.weighted(weights)
	return pool[i] if i >= 0 else null


# --- the kinds of conversation --------------------------------------------------

static func _small_talk(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	_shift(w.rel(a, b.id), "aff", 0.01)
	_shift(w.rel(b, a.id), "aff", 0.01)
	# Visitors carry news from outside; it enters the station through talk.
	for pair in [[a, b], [b, a]]:
		var teller: SimCharacter = pair[0]
		var hearer: SimCharacter = pair[1]
		if teller.ship != "" and w.ships.has(teller.ship):
			var news: String = w.ships[teller.ship].news
			if news != "" and w.learn(hearer, news, teller.id, "gossip") and hearer.deep:
				w.emit("gossip", a.loc, [teller.id, hearer.id], {"fact": news}, 0.3)
				return
	w.emit("chat", a.loc, [a.id, b.id], {}, 0.08)


static func _chat(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	_shift(w.rel(a, b.id), "aff", 0.03)
	_shift(w.rel(b, a.id), "aff", 0.03)
	w.emit("chat", a.loc, [a.id, b.id], {}, 0.1)


static func _bond(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	_shift(ra, "aff", 0.08)
	_shift(rb, "aff", 0.08)
	_shift(ra, "trust", 0.05)
	_shift(rb, "trust", 0.05)
	SimNeeds.add(a, "calm", 0.05)
	SimNeeds.add(b, "calm", 0.05)
	a.flags["talked:" + b.id] = a.flags.get("talked:" + b.id, 0) + 1
	w.emit("bond", a.loc, [a.id, b.id], {}, 0.25)


static func _argue(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	_shift(ra, "aff", -0.1)
	_shift(rb, "aff", -0.12)
	_shift(rb, "trust", -0.05)
	SimNeeds.add(a, "calm", -0.1)
	SimNeeds.add(b, "calm", -0.12)
	var close: bool = "friend" in ra.tags or "partner" in ra.tags or "family" in ra.tags
	var e := w.emit("argue", a.loc, [a.id, b.id], {}, 0.55 if close else 0.4)
	var f := w.add_fact({"kind": "row", "about": a.id, "other": b.id, "place": a.loc, "weight": 0.35, "valence": -0.15,
		"text": "%s and %s had a row in %s" % [a.name, b.name, w.name_of(a.loc)]})
	e.data["fact"] = f
	for onlooker in w.present(a.loc, true):
		if onlooker.id != a.id and onlooker.id != b.id:
			w.learn(onlooker, f, "", "saw")


static func _gossip_pick(w: SimWorld, a: SimCharacter, b: SimCharacter) -> String:
	var ids: Array = []
	var weights: Array = []
	for fid in a.know:
		var f: Dictionary = w.facts.get(fid, {})
		if f.is_empty() or f.about == b.id or f.other == b.id or f.weight < 0.3:
			continue
		var k: Dictionary = a.know[fid]
		if f.about == a.id and f.truth:
			continue   # your own business is confided, not gossiped
		if f.secret and k.how == "confided" and w.rng.f() < a.traits.honest:
			continue   # a kept confidence
		var age_days := float(w.tick - k.t) / SimTime.TICKS_PER_DAY
		ids.append(fid)
		weights.append(f.weight / (1.0 + age_days * 0.5))
	var i := w.rng.weighted(weights)
	return ids[i] if i >= 0 else ""


static func _gossip(w: SimWorld, a: SimCharacter, b: SimCharacter, fact_id: String) -> void:
	var f: Dictionary = w.facts[fact_id]
	var how: String = a.know[fact_id].how
	var fresh := w.learn(b, fact_id, a.id, "gossip")
	_shift(w.rel(a, b.id), "aff", 0.03)
	_shift(w.rel(b, a.id), "aff", 0.03)
	if not fresh:
		w.emit("chat", a.loc, [a.id, b.id], {}, 0.1)
		return
	if f.about != "" and f.about != a.id and w.chars.has(f.about):
		_shift(w.rel(b, f.about), "aff", f.valence * 0.12 * (0.5 + f.weight))
		_shift(w.rel(b, f.about), "trust", minf(f.valence, 0.0) * 0.1)
	var leak: bool = f.secret and how == "confided"
	if leak and f.leaked_by == "":
		f.leaked_by = a.id
	w.emit("leak" if leak else "gossip", a.loc, [a.id, b.id], {"fact": fact_id, "about": f.about}, 0.6 if leak else 0.3)
	if f.secret and not f.exposed and f.about != "" and w.knowers(fact_id).size() >= 5:
		_expose(w, f)


static func _expose(w: SimWorld, f: Dictionary) -> void:
	f.exposed = true
	f.secret = false
	var subject := w.person(f.about)
	if subject == null or not subject.active:
		return
	SimNeeds.add(subject, "calm", -0.3)
	subject.flags["exposed_day"] = w.day()
	w.emit("exposed", subject.loc, [subject.id], {"fact": f.id}, 0.85)
	if f.leaked_by != "" and w.chars.has(f.leaked_by):
		var r := w.rel(subject, f.leaked_by)
		_shift(r, "trust", -0.4)
		_shift(r, "aff", -0.35)
		update_tags(w, subject, w.person(f.leaked_by))


static func _can_confide(w: SimWorld, a: SimCharacter, b: SimCharacter) -> bool:
	if a.secret == "" or b.know.has(a.secret) or w.facts[a.secret].exposed:
		return false
	return w.rel(a, b.id).trust > 0.5 and (a.needs.calm < 0.55 or w.rel(a, b.id).aff > 0.6)


static func _confide(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	w.learn(b, a.secret, a.id, "confided")
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	_shift(ra, "trust", 0.1)
	_shift(rb, "trust", 0.1)
	_shift(rb, "aff", 0.06)
	SimNeeds.add(a, "calm", 0.12)
	w.emit("confide", a.loc, [a.id, b.id], {"fact": a.secret}, 0.55)


static func _may_flirt(w: SimWorld, a: SimCharacter, b: SimCharacter) -> bool:
	if spark(w, a, b) < 0.68 or w.rel(a, b.id).aff < 0.12:
		return false
	if a.flags.get("rebuffed:" + b.id, 0) >= 3:
		return false   # has finally taken the hint
	if a.has_tag(b.id, "partner"):
		return true
	return a.single() or a.traits.honest < 0.3


static func _flirt(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var ra := w.rel(a, b.id)
	var rb := w.rel(b, a.id)
	ra.rom = minf(1.0, ra.rom + 0.14)
	if a.has_tag(b.id, "partner"):
		rb.rom = minf(1.0, rb.rom + 0.1)
		_shift(ra, "aff", 0.05)
		_shift(rb, "aff", 0.05)
		w.emit("bond", a.loc, [a.id, b.id], {}, 0.2)
		return
	var returned: bool = spark(w, b, a) > 0.5 and (b.single() or b.traits.honest < 0.3)
	if returned:
		rb.rom = minf(1.0, rb.rom + 0.14)
		_shift(ra, "aff", 0.06)
		_shift(rb, "aff", 0.06)
		w.emit("flirt", a.loc, [a.id, b.id], {}, 0.4)
		if not a.single() or not b.single():
			var cheat := a if not a.single() else b
			var other := b if cheat == a else a
			var f := w.add_fact({"kind": "affair", "about": cheat.id, "other": other.id, "place": a.loc,
				"secret": true, "weight": 0.85, "valence": -0.5,
				"text": "%s has been seen far too close to %s" % [cheat.name, other.name]})
			w.learn(a, f, "", "self")
			w.learn(b, f, "", "self")
			for onlooker in w.present(a.loc, true):
				if onlooker.id != a.id and onlooker.id != b.id and w.rng.chance(0.5):
					w.learn(onlooker, f, "", "saw")
			w.emit("affair", a.loc, [cheat.id, other.id], {"fact": f}, 0.7)
	else:
		_shift(ra, "aff", -0.03)
		_shift(rb, "aff", -0.02)
		SimNeeds.add(a, "calm", -0.06)
		a.flags["rebuffed:" + b.id] = a.flags.get("rebuffed:" + b.id, 0) + 1
		w.emit("rebuffed", a.loc, [a.id, b.id], {}, 0.45)


static func _help(w: SimWorld, a: SimCharacter, b: SimCharacter) -> void:
	var amount := mini(a.money - 100, -b.money + 40)
	if amount <= 0:
		_bond(w, a, b)
		return
	a.money -= amount
	b.money += amount
	_shift(w.rel(b, a.id), "aff", 0.15)
	_shift(w.rel(b, a.id), "trust", 0.15)
	SimNeeds.add(b, "calm", 0.15)
	SimNeeds.add(a, "purpose", 0.1)
	w.emit("help", a.loc, [a.id, b.id], {"amount": amount}, 0.5)


# --- small helpers --------------------------------------------------------------

static func _shift(r: Dictionary, key: String, amount: float) -> void:
	var lo := -1.0 if key == "aff" else 0.0
	r[key] = clampf(r[key] + amount, lo, 1.0)


static func _tag_both(ra: Dictionary, rb: Dictionary, tag: String) -> void:
	if not (tag in ra.tags):
		ra.tags.append(tag)
	if not (tag in rb.tags):
		rb.tags.append(tag)


static func _untag_both(ra: Dictionary, rb: Dictionary, tag: String) -> void:
	ra.tags.erase(tag)
	rb.tags.erase(tag)
