class_name SimWorldGen
## Builds a station and its people from a seed. The layout and the jobs are
## authored (data/station.json); who fills them, what they are like, who they
## already love or resent, and what they are hiding all come from the seed.

const TRAITS := ["bold", "warm", "honest", "orderly", "curious"]


static func build(w: SimWorld) -> void:
	_places(w)
	_staff(w)
	_ties(w)
	for c in w.residents(true):
		give_inner_life(w, c)
	for c: SimCharacter in w.chars.values():
		c.loc = c.home
	w.flags["next_mystery_day"] = 1
	w.advance(SimWorld.WARMUP_DAYS * SimTime.TICKS_PER_DAY)


static func _places(w: SimWorld) -> void:
	for d: Dictionary in w.data.station.places:
		var p := SimPlace.new()
		p.id = d.id
		p.name = d.name
		p.kind = d.kind
		p.district = d.district
		p.aff.assign(d.aff)
		if d.has("open"):
			p.open_from = d.open[0]
			p.open_to = float(int(d.open[1]) % 24)
		p.needs_staff = d.get("staff", false)
		p.good = d.get("good", "")
		p.price = int(d.get("price", 0))
		p.cap = int(d.get("cap", 0))
		p.stock = int(d.get("stock", 0))
		w.places[p.id] = p
	var homes: Dictionary = w.data.station.homes
	for i in int(homes.count):
		var p := SimPlace.new()
		p.id = "home_%02d" % (i + 1)
		p.name = SimText.fill(homes.name, {"n": i + 1})
		p.kind = "home"
		p.district = homes.district
		w.places[p.id] = p


static func _staff(w: SimWorld) -> void:
	var next_home := 0
	var home_ids: Array = []
	for p: SimPlace in w.places.values():
		if p.is_home():
			home_ids.append(p.id)
	for job: Dictionary in w.data.station.jobs:
		var extra: bool = job.get("extra", false)
		var c := make_person(w, not extra)
		_assign(w, c, job)
		if extra:
			c.home = "dorm_c"
		else:
			c.home = home_ids[next_home]
			next_home += 1


static func _assign(w: SimWorld, c: SimCharacter, job: Dictionary) -> void:
	c.job_place = job.place
	c.job_title = job.title
	c.shift_start = int(job.shift)
	c.shift_len = int(job.get("len", 8))
	c.wage = int(job.wage)
	c.social_job = job.get("social", false)
	if job.get("owner", false):
		w.place(job.place).owner = c.id


## Finds a newcomer the first post nobody currently holds.
static func give_job(w: SimWorld, c: SimCharacter) -> void:
	for job: Dictionary in w.data.station.jobs:
		if job.get("extra", false):
			continue
		var held := false
		for other in w.residents():
			if other.job_place == job.place and other.job_title == job.title and other.shift_start == int(job.shift):
				held = true
				break
		if not held:
			_assign(w, c, job)
			return
	c.job_title = "Between work"


static func make_person(w: SimWorld, deep: bool) -> SimCharacter:
	var c := SimCharacter.new()
	c.id = w.next_id("c")
	c.deep = deep
	var species: Dictionary = w.data.people.species
	var keys: Array = species.keys()
	var weights: Array = keys.map(func(k: String) -> float: return species[k].weight)
	c.species = keys[w.rng.weighted(weights)]
	_name(w, c, species[c.species])
	c.age = w.rng.range_i(20, 44) + (w.rng.range_i(0, 26) if w.rng.chance(0.35) else 0)
	c.pronoun = w.rng.weighted([0.42, 0.42, 0.16])
	if c.species == "chassis":
		c.pronoun = w.rng.weighted([0.2, 0.2, 0.6])
	for t in TRAITS:
		# Two draws averaged: most people are near the middle, a few are not.
		c.traits[t] = snappedf((w.rng.f() + w.rng.f()) * 0.5 if w.rng.chance(0.6) else w.rng.f(), 0.01)
	c.needs = {"rest": w.rng.range_f(0.6, 1.0), "food": w.rng.range_f(0.5, 1.0), "social": w.rng.range_f(0.4, 0.9),
		"calm": w.rng.range_f(0.45, 0.85), "purpose": w.rng.range_f(0.4, 0.9)}
	c.money = w.rng.range_i(30, 320)
	w.chars[c.id] = c
	return c


static func _name(w: SimWorld, c: SimCharacter, sp: Dictionary) -> void:
	for attempt in 20:
		if sp.has("given"):
			c.given = w.rng.pick(sp.given)
		else:
			c.given = "%s%s" % [w.rng.pick(sp.syl_a), w.rng.pick(sp.syl_b)]
		c.name = "%s %s" % [c.given, w.rng.pick(sp.family)]
		var clash := false
		for other: SimCharacter in w.chars.values():
			# Nobody shares a full name with anyone, past or present; residents
			# also keep their given names distinct from everyone now aboard.
			if other.name == c.name or (other.active and other.id != c.id and other.given == c.given and (c.deep or other.deep)):
				clash = true
				break
		if not clash:
			return


## Goal, secret, a possession or two, and the line that sums them up.
static func give_inner_life(w: SimWorld, c: SimCharacter) -> void:
	var owner := w.place(c.job_place) != null and w.place(c.job_place).owner == c.id
	var goals: Array = []
	for g: Dictionary in w.data.people.goals:
		if g.get("owner", false) == owner or (not g.has("owner") and w.rng.chance(0.25)):
			goals.append(g)
	var goal: Dictionary = w.rng.pick(goals)
	c.goal = goal.id

	var secret: Dictionary = w.rng.pick(w.data.people.secrets)
	for attempt in 6:
		var used := false
		for other in w.residents(true):
			if other.secret != "" and w.facts[other.secret].kind == "secret:" + secret.id:
				used = true
		if not used:
			break
		secret = w.rng.pick(w.data.people.secrets)
	c.secret = w.add_fact({"kind": "secret:" + secret.id, "about": c.id, "secret": true,
		"weight": secret.weight, "valence": secret.valence, "text": SimText.fill(secret.text, {"a": c.name})})
	w.learn(c, c.secret, "", "self")
	if secret.has("money"):
		c.money = int(secret.money) + w.rng.range_i(-40, 40)
	if c.goal == "debts" and c.money > 0:
		c.money = -w.rng.range_i(40, 140)

	var top := "warm"
	for t in TRAITS:
		if absf(c.traits[t] - 0.5) > absf(c.traits[top] - 0.5):
			top = t
	var hobbies: Array = w.data.people.hobbies.filter(func(h: Dictionary) -> bool: return h["trait"] == top)
	if c.traits[top] > 0.5 and not hobbies.is_empty() and w.place(c.home).is_home():
		w.add_item(c.id, c.home, "hobby", w.rng.pick(hobbies).item, "")

	var words: Array = w.data.people.trait_words[top]
	var word: String = words[0 if c.traits[top] < 0.36 else (1 if c.traits[top] < 0.64 else 2)]
	var post := c.job_title
	if w.places.has(c.job_place):
		post = "%s at %s" % [c.job_title, w.place(c.job_place).name]
	c.bio = "%s, %d. %s. %s; %s by nature. %s %s." % [c.name, c.age, w.data.people.species[c.species].look.capitalize(),
		post, word, c.given, goal.text]


## The relationships people arrive with: households, kin, workmates, old grudges.
static func _ties(w: SimWorld) -> void:
	var deep := w.residents(true)
	var pool := w.rng.shuffled(deep)

	# Four established couples sharing a unit.
	for i in 4:
		var a: SimCharacter = pool.pop_back()
		var b: SimCharacter = pool.pop_back()
		_bind(w, a, b, 0.55 + w.rng.f() * 0.35, 0.7, 0.9, ["partner"])
		w.rel(a, b.id).rom = 0.8
		w.rel(b, a.id).rom = 0.8
		a.flags["couple_day"] = -30
		b.flags["couple_day"] = -30
		b.home = a.home
	# Two pairs of kin.
	for i in 2:
		var a: SimCharacter = pool.pop_back()
		var b: SimCharacter = pool.pop_back()
		_bind(w, a, b, w.rng.range_f(0.1, 0.7), 0.6, 0.9, ["family"])
		if a.species == b.species:
			b.name = "%s %s" % [b.given, a.name.substr(a.given.length() + 1)]
	# Workmates know each other.
	for a in deep:
		for b in deep:
			if a.id < b.id and a.job_place == b.job_place:
				_bind(w, a, b, w.rng.range_f(-0.1, 0.35), 0.4, 0.45, [])
	# A scatter of acquaintance across the station.
	for i in 34:
		var a: SimCharacter = w.rng.pick(deep)
		var b: SimCharacter = w.rng.pick(deep)
		if a.id != b.id and not a.rel.has(b.id):
			_bind(w, a, b, w.rng.range_f(-0.15, 0.4), 0.3, w.rng.range_f(0.15, 0.4), [])
	# A few friendships that predate anything the visitor will see.
	for i in 6:
		var a: SimCharacter = w.rng.pick(deep)
		var b: SimCharacter = w.rng.pick(deep)
		if a.id != b.id and not a.has_tag(b.id, "partner") and not a.has_tag(b.id, "family"):
			_bind(w, a, b, w.rng.range_f(0.5, 0.75), 0.6, 0.7, ["friend"])
	# And three grudges with a history.
	for i in 3:
		var a: SimCharacter = w.rng.pick(deep)
		var b: SimCharacter = w.rng.pick(deep)
		if a.id == b.id or a.rel.has(b.id) and not w.rel(a, b.id).tags.is_empty():
			continue
		_bind(w, a, b, w.rng.range_f(-0.75, -0.45), 0.1, 0.6, ["rival"])
		var f := w.add_fact({"kind": "grudge", "about": a.id, "other": b.id, "weight": 0.45, "valence": -0.1,
			"text": "%s and %s have not forgiven each other for something that happened before either came here" % [a.name, b.name]})
		w.learn(a, f, "", "self")
		w.learn(b, f, "", "self")


static func _bind(w: SimWorld, a: SimCharacter, b: SimCharacter, aff: float, trust: float, fam: float, tags: Array) -> void:
	for pair in [[a, b], [b, a]]:
		var r := w.rel(pair[0], pair[1].id)
		r.aff = clampf(aff + w.rng.range_f(-0.08, 0.08), -1.0, 1.0)
		r.trust = trust
		r.fam = fam
		for t in tags:
			if not (t in r.tags):
				r.tags.append(t)
