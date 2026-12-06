class_name SimShips
## Traffic. Ships are the station's weather: they bring stock, strangers and
## news, and now and then they carry a resident away for good.

const QUEUE_AHEAD := 3
const MAX_VISITORS := 14
const TARGET_DEEP_POPULATION := 30
const FARE := 700


static func update(w: SimWorld) -> void:
	_top_up_queue(w)
	for ship: SimShip in w.ships.values():
		match ship.state:
			"inbound", "holding":
				if w.tick >= ship.arrive:
					_try_dock(w, ship)
			"docked":
				if w.tick >= ship.depart:
					_depart(w, ship)
				elif _wary(w, ship):
					_depart(w, ship, true)


static func docked(w: SimWorld) -> Array[SimShip]:
	var out: Array[SimShip] = []
	for ship: SimShip in w.ships.values():
		if ship.state == "docked":
			out.append(ship)
	return out


static func upcoming(w: SimWorld) -> Array[SimShip]:
	var out: Array[SimShip] = []
	for ship: SimShip in w.ships.values():
		if ship.state == "inbound" or ship.state == "holding":
			out.append(ship)
	return out


# --- generation -----------------------------------------------------------------

static func _top_up_queue(w: SimWorld) -> void:
	_send_regulars(w)
	var pending := upcoming(w)
	var last: int = int(w.flags.get("last_arrival", w.tick))
	while pending.size() < QUEUE_AHEAD:
		last = maxi(last, w.tick) + w.rng.range_i(30, 130)
		var ship := generate(w, last)
		w.ships[ship.id] = ship
		pending.append(ship)
	w.flags["last_arrival"] = last


## Named ships that keep coming back. Each has a flag holding the tick she is
## next due, or -1 while she is inbound or alongside.
static func _send_regulars(w: SimWorld) -> void:
	for r: Dictionary in w.data.ships.get("regulars", []):
		var key := "regular %s" % r.name
		if not w.flags.has(key):
			w.flags[key] = w.tick + w.rng.range_i(0, int(r.away_days[1]) * SimTime.TICKS_PER_DAY)
		var due := int(w.flags[key])
		if due >= 0 and w.tick >= due:
			var ship := regular(w, r, w.tick + w.rng.range_i(6, 40))
			w.ships[ship.id] = ship
			w.flags[key] = -1


## One call by a named ship. She is the same ship every time: same hull, same
## length, same wear.
static func regular(w: SimWorld, r: Dictionary, arrive_tick: int) -> SimShip:
	var fac := _faction(w, r.faction)
	var ship := SimShip.new()
	ship.id = w.next_id("s")
	ship.faction = r.faction
	ship.faction_name = fac.get("name", "")
	ship.cls = r.cls
	ship.name = r.name
	ship.arrive = arrive_tick
	ship.depart = arrive_tick + w.rng.range_i(int(r.dock_hours[0]), int(r.dock_hours[1])) * SimTime.TICKS_PER_HOUR
	for good in r.cargo:
		ship.cargo[good] = w.rng.range_i(int(r.cargo[good][0]), int(r.cargo[good][1]))
	ship.spec = {
		"hull": r.hull, "style": r.style, "length": int(r.length), "engines": int(r.engines), "pods": 0,
		"palette": r.palette.duplicate(), "modules": [], "wear": float(r.wear), "seed": 0, "regular": true,
		"visitors": w.rng.range_i(int(r.visitors[0]), int(r.visitors[1])),
	}
	return ship


static func _faction(w: SimWorld, id: String) -> Dictionary:
	for fac: Dictionary in w.data.ships.factions:
		if fac.id == id:
			return fac
	return {}


static func generate(w: SimWorld, arrive_tick: int) -> SimShip:
	var factions: Array = w.data.ships.factions
	var weights: Array = factions.map(func(f: Dictionary) -> float: return f.weight)
	var fac: Dictionary = factions[w.rng.weighted(weights)]
	var cls: Dictionary = w.rng.pick(fac.classes)
	var ship := SimShip.new()
	ship.id = w.next_id("s")
	ship.faction = fac.id
	ship.faction_name = fac.name
	ship.cls = cls.cls
	ship.name = _unique_name(w, fac)
	ship.arrive = arrive_tick
	ship.depart = arrive_tick + w.rng.range_i(int(cls.dock_hours[0]), int(cls.dock_hours[1])) * SimTime.TICKS_PER_HOUR
	for good in cls.cargo:
		ship.cargo[good] = w.rng.range_i(int(cls.cargo[good][0]), int(cls.cargo[good][1]))
	ship.spec = _spec(w, fac, cls)
	ship.spec["visitors"] = w.rng.range_i(int(cls.visitors[0]), int(cls.visitors[1]))
	return ship


static func _unique_name(w: SimWorld, fac: Dictionary) -> String:
	for attempt in 12:
		var candidate: String = "%s %s" % [w.rng.pick(fac.name_a), w.rng.pick(fac.name_b)]
		var taken := false
		for other: SimShip in w.ships.values():
			if other.name == candidate and other.state != "departed":
				taken = true
		if not taken:
			return candidate
	return "%s %s" % [w.rng.pick(fac.name_a), w.rng.pick(fac.name_b)]


## The design brief for one hull. The greybox builder reads it today; the same
## fields are what a Meshy prompt or a kitbash generator would be driven from.
static func _spec(w: SimWorld, fac: Dictionary, cls: Dictionary) -> Dictionary:
	# Hull, trim and lamp colour, in the faction's order, so a fleet reads as
	# one fleet. Ships differ by hull type, size, fittings and wear instead.
	var palette: Array = fac.palette.duplicate()
	var modules: Array = []
	var fittings: Array = cls.get("fittings", [1, 3])
	for m in w.rng.shuffled(w.data.ships.modules).slice(0, w.rng.range_i(int(fittings[0]), int(fittings[1]))):
		modules.append(m)
	return {
		"hull": w.rng.pick(fac.hulls),
		"style": fac.style,
		"length": w.rng.range_i(int(cls.length[0]), int(cls.length[1])),
		"engines": w.rng.range_i(int(cls.engines[0]), int(cls.engines[1])),
		"pods": w.rng.range_i(int(cls.pods[0]), int(cls.pods[1])),
		"palette": palette,
		"modules": modules,
		"wear": snappedf(w.rng.f(), 0.01),
		"seed": w.rng.range_i(0, 999999),
	}


# --- docking --------------------------------------------------------------------

## True while a ship this one's faction keeps clear of is alongside.
static func _wary(w: SimWorld, ship: SimShip) -> bool:
	var avoids: Array = _faction(w, ship.faction).get("avoids", [])
	if avoids.is_empty():
		return false
	for other in docked(w):
		if other.faction in avoids:
			return true
	return false


static func _try_dock(w: SimWorld, ship: SimShip) -> void:
	if _wary(w, ship):
		if ship.state != "holding":
			ship.state = "holding"
			w.emit("ship_lurking", "concourse", [], {"ship": ship.id}, 0.3)
		return
	var used := {}
	for other in docked(w):
		used[other.bay] = true
	var bay := -1
	for i in int(w.data.ships.bays):
		if not used.has(i):
			bay = i
			break
	if bay < 0:
		if ship.state != "holding":
			ship.state = "holding"
			w.emit("ship_holding", "concourse", [], {"ship": ship.id}, 0.3)
		return
	var stay := ship.depart - ship.arrive
	ship.arrive = w.tick
	ship.depart = w.tick + stay
	ship.state = "docked"
	ship.bay = bay
	var calls := 0
	if ship.spec.get("regular", false):
		calls = int(w.flags.get("calls %s" % ship.name, 0))
		w.flags["calls %s" % ship.name] = calls + 1
	w.emit("ship_returned" if calls > 0 else "ship_docked", "concourse", [], {"ship": ship.id, "bay": bay + 1}, 0.5)

	ship.news = w.add_fact({"kind": "news", "weight": 0.35, "text": w.rng.pick(w.data.people.news)})
	SimEconomy.restock(w, ship)

	var room := MAX_VISITORS - _visitor_count(w)
	for i in mini(int(ship.spec.get("visitors", 2)), room):
		var v := SimWorldGen.make_person(w, false)
		v.ship = ship.id
		v.home = "layover"
		v.loc = "concourse"
		v.money = w.rng.range_i(60, 260)
		v.job_title = "off the %s" % ship.name
		w.learn(v, ship.news, "", "self")
		ship.visitors.append(v.id)

	# Sometimes a passenger does not get back aboard.
	if ship.faction in ["sable", "free", "ouroth"] and w.residents(true).size() < TARGET_DEEP_POPULATION and w.rng.chance(0.6):
		var home := SimHomes.vacant_home(w)
		if home != "":
			var newcomer := SimWorldGen.make_person(w, true)
			newcomer.home = home
			newcomer.loc = "concourse"
			newcomer.flags["arrived_day"] = w.day()
			SimWorldGen.give_job(w, newcomer)
			SimWorldGen.give_inner_life(w, newcomer)
			w.emit("arrived_resident", "concourse", [newcomer.id], {"ship": ship.id, "home": home}, 0.8)


## `slipped` is a ship leaving ahead of time to keep out of someone's way.
static func _depart(w: SimWorld, ship: SimShip, slipped := false) -> void:
	ship.state = "departed"
	if ship.spec.get("regular", false):
		for r: Dictionary in w.data.ships.get("regulars", []):
			if r.name == ship.name:
				w.flags["regular %s" % r.name] = w.tick + w.rng.range_i(int(r.away_days[0]), int(r.away_days[1])) * SimTime.TICKS_PER_DAY
	for id in ship.visitors:
		var v := w.person(id)
		if v:
			v.active = false
			v.loc = ""
	for c in w.residents(true):
		if c.goal == "leave" and c.money >= FARE + 40 and c.awake() and w.rng.chance(0.2):
			_leave(w, c, ship)
			break
	w.emit("ship_slipped" if slipped else "ship_departed", "concourse", [], {"ship": ship.id}, 0.5 if slipped else 0.3)
	ship.bay = -1


static func _leave(w: SimWorld, c: SimCharacter, ship: SimShip) -> void:
	c.money -= FARE
	w.emit("left_station", "concourse", [c.id], {"ship": ship.id}, 1.0)
	for other in w.residents(true):
		if other.id == c.id:
			continue
		var r := w.rel(other, c.id)
		if "partner" in r.tags or "friend" in r.tags:
			SimNeeds.add(other, "calm", -0.25)
			SimNeeds.add(other, "social", -0.2)
		r.tags.erase("partner")
	c.active = false
	c.loc = ""
	SimHomes.clear_out(w, c)
	var p := w.place(c.job_place)
	if p and p.owner == c.id:
		p.owner = ""


static func _visitor_count(w: SimWorld) -> int:
	var n := 0
	for c: SimCharacter in w.chars.values():
		if c.active and c.ship != "":
			n += 1
	return n
