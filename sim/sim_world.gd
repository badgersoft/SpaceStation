class_name SimWorld
extends RefCounted
## The whole station as data, plus the clock that drives it.
##
## Nothing in here knows about nodes, scenes or rendering. The game layer reads
## this state and draws it; tools and tests run it headless.

const SAVE_VERSION := 1
## How much station time passes between one visit and the next.
const VISIT_ADVANCE_DAYS := 1
## Days simulated before the first visit, so the station already has a past.
const WARMUP_DAYS := 3

var seed_value: int = 0
var tick: int = 0
var rng: SimRng
var data: SimData

var places: Dictionary = {}   # id -> SimPlace
var chars: Dictionary = {}    # id -> SimCharacter
var ships: Dictionary = {}    # id -> SimShip
var facts: Dictionary = {}    # id -> Dictionary
var items: Dictionary = {}    # id -> Dictionary
var events: Array[Dictionary] = []
var arcs: Array[Dictionary] = []
var mysteries: Array[Dictionary] = []
var flags: Dictionary = {}
var counters: Dictionary = {}
var event_seq: int = 0
var visits: int = 0
## What the visitor has personally uncovered: fact ids.
var casebook: Array = []


static func create(p_seed: int, p_data: SimData = null) -> SimWorld:
	var w := SimWorld.new()
	w.seed_value = p_seed
	w.rng = SimRng.new(p_seed)
	w.data = p_data if p_data else SimData.load_all()
	SimWorldGen.build(w)
	return w


# --- time -----------------------------------------------------------------

func day() -> int:
	return SimTime.day(tick)


func hour() -> float:
	return SimTime.hour(tick)


func step() -> void:
	tick += 1
	SimShips.update(self)
	for c: SimCharacter in chars.values():
		if c.active:
			SimNeeds.tick(self, c)
			SimActions.update(self, c)
	SimMystery.tick(self)
	if tick % SimTime.TICKS_PER_HOUR == 0:
		SimStorylets.hourly(self)
	if tick % SimTime.TICKS_PER_DAY == 0:
		SimEconomy.daily(self)
		SimMystery.daily(self)
		SimHomes.daily(self)
		SimSifter.daily(self)
		_trim_events()


func advance(ticks: int) -> void:
	for i in ticks:
		step()


## Call when the player arrives. The first visit finds the world as generated;
## every later one finds it a fixed span further on. Returns the events worth
## telling the visitor about.
func begin_visit() -> Array[Dictionary]:
	var since := event_seq
	if visits > 0:
		advance(VISIT_ADVANCE_DAYS * SimTime.TICKS_PER_DAY)
	visits += 1
	return _where(func(e: Dictionary) -> bool: return e.n > since and e.sal >= 0.5)


# --- lookups --------------------------------------------------------------

func person(id: String) -> SimCharacter:
	return chars.get(id)


func place(id: String) -> SimPlace:
	return places.get(id)


func name_of(id: String) -> String:
	if chars.has(id):
		return chars[id].name
	if places.has(id):
		return places[id].name
	if ships.has(id):
		return ships[id].name
	return id


func next_id(prefix: String) -> String:
	counters[prefix] = int(counters.get(prefix, 0)) + 1
	return "%s%d" % [prefix, counters[prefix]]


func present(place_id: String, awake_only: bool = false) -> Array[SimCharacter]:
	var out: Array[SimCharacter] = []
	for c: SimCharacter in chars.values():
		if c.active and c.loc == place_id and (not awake_only or c.act != "sleep"):
			out.append(c)
	return out


func residents(deep_only: bool = false) -> Array[SimCharacter]:
	var out: Array[SimCharacter] = []
	for c: SimCharacter in chars.values():
		if c.active and c.ship == "" and (c.deep or not deep_only):
			out.append(c)
	return out


func occupants(home_id: String) -> Array[SimCharacter]:
	var out: Array[SimCharacter] = []
	for c: SimCharacter in chars.values():
		if c.active and c.home == home_id:
			out.append(c)
	return out


func find_title(title: String) -> SimCharacter:
	for c: SimCharacter in chars.values():
		if c.active and c.job_title == title:
			return c
	return null


func rel(a: SimCharacter, other: String) -> Dictionary:
	if not a.rel.has(other):
		a.rel[other] = {"aff": 0.0, "trust": 0.3, "fam": 0.0, "rom": 0.0, "tags": []}
	return a.rel[other]


func travel_ticks(from_id: String, to_id: String) -> int:
	if from_id == to_id or from_id == "" or to_id == "":
		return 1
	var a: String = places[from_id].district
	var b: String = places[to_id].district
	if a == b:
		return 1
	if b in data.station.districts[a]:
		return 2
	return 3


func is_open(p: SimPlace) -> bool:
	if p.flags.get("broken_until", -1) > day():
		return false
	return SimTime.in_window(hour(), p.open_from, p.open_to)


func is_staffed(p: SimPlace) -> bool:
	if not p.needs_staff:
		return true
	for c: SimCharacter in chars.values():
		if c.active and c.loc == p.id and c.job_place == p.id and c.act == "work":
			return true
	return false


## Can a visitor do `what` here right now?
func serving(p: SimPlace, what: String) -> bool:
	if not (what in p.aff):
		return false
	if not is_open(p) or not is_staffed(p):
		return false
	if what in ["drink", "eat", "shop"] and p.stock <= 0:
		return false
	return true


# --- events, facts, items ---------------------------------------------------

func emit(kind: String, place_id: String, actors: Array, extra: Dictionary = {}, sal: float = 0.3) -> Dictionary:
	event_seq += 1
	var e := {"n": event_seq, "t": tick, "kind": kind, "place": place_id, "actors": actors, "data": extra, "sal": sal}
	events.append(e)
	if sal >= 0.35:
		for id in actors:
			var c := person(id)
			if c:
				c.memories.append(event_seq)
				if c.memories.size() > 60:
					c.memories.pop_front()
	return e


func add_fact(f: Dictionary) -> String:
	var id := next_id("f")
	var full := {"id": id, "kind": "rumour", "about": "", "other": "", "place": "", "t": tick, "text": "",
		"truth": true, "secret": false, "weight": 0.3, "valence": 0.0, "mystery": "", "key": false,
		"vague": false, "exposed": false, "leaked_by": ""}
	full.merge(f, true)
	facts[id] = full
	return id


## Returns true if this was news to them.
func learn(c: SimCharacter, fact_id: String, src: String, how: String) -> bool:
	if c.know.has(fact_id):
		return false
	c.know[fact_id] = {"t": tick, "src": src, "how": how}
	return true


func knowers(fact_id: String) -> Array[SimCharacter]:
	var out: Array[SimCharacter] = []
	for c: SimCharacter in chars.values():
		if c.active and c.know.has(fact_id):
			out.append(c)
	return out


func add_item(owner_id: String, place_id: String, kind: String, item_name: String, origin: String) -> String:
	var id := next_id("i")
	items[id] = {"id": id, "kind": kind, "name": item_name, "owner": owner_id, "place": place_id,
		"origin": origin, "day": day(), "state": "", "hidden": false}
	return id


func items_at(place_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for it: Dictionary in items.values():
		if it.place == place_id:
			out.append(it)
	return out


## The visitor has seen this for themselves.
func discover(fact_id: String) -> bool:
	if fact_id in casebook or not facts.has(fact_id):
		return false
	casebook.append(fact_id)
	return true


func events_for(char_id: String, on_day: int = -1) -> Array[Dictionary]:
	return _where(func(e: Dictionary) -> bool:
		return char_id in e.actors and (on_day < 0 or SimTime.day(e.t) == on_day))


func events_since(n: int) -> Array[Dictionary]:
	return _where(func(e: Dictionary) -> bool: return e.n > n)


func _where(test: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in events:
		if test.call(e):
			out.append(e)
	return out


func _trim_events() -> void:
	var cutoff := tick - 8 * SimTime.TICKS_PER_DAY
	events = _where(func(e: Dictionary) -> bool: return e.sal >= 0.5 or e.t > cutoff)


# --- save / load ------------------------------------------------------------

func to_save() -> Dictionary:
	var s := {"version": SAVE_VERSION, "seed": seed_value, "tick": tick, "rng": rng.get_state(),
		"facts": facts, "items": items, "events": events, "arcs": arcs, "mysteries": mysteries,
		"flags": flags, "counters": counters, "event_seq": event_seq, "visits": visits,
		"casebook": casebook, "places": [], "chars": [], "ships": []}
	for p in places.values():
		s.places.append(SimSerde.to_dict(p))
	for c in chars.values():
		s.chars.append(SimSerde.to_dict(c))
	for sh in ships.values():
		s.ships.append(SimSerde.to_dict(sh))
	return s


static func from_save(s: Dictionary, p_data: SimData = null) -> SimWorld:
	var w := SimWorld.new()
	w.data = p_data if p_data else SimData.load_all()
	w.seed_value = s.seed
	w.tick = s.tick
	w.rng = SimRng.new(s.seed)
	w.rng.set_state(s.rng)
	w.facts = s.facts
	w.items = s.items
	w.events.assign(s.events)
	w.arcs.assign(s.arcs)
	w.mysteries.assign(s.mysteries)
	w.flags = s.flags
	w.counters = s.counters
	w.event_seq = s.event_seq
	w.visits = s.visits
	w.casebook = s.casebook
	for d: Dictionary in s.places:
		var p := SimPlace.new()
		SimSerde.from_dict(p, d)
		w.places[p.id] = p
	for d: Dictionary in s.chars:
		var c := SimCharacter.new()
		SimSerde.from_dict(c, d)
		w.chars[c.id] = c
	for d: Dictionary in s.ships:
		var sh := SimShip.new()
		SimSerde.from_dict(sh, d)
		w.ships[sh.id] = sh
	return w


## Saves are binary so every float survives exactly; a world loaded from a save
## must carry on tick-for-tick as the original would have.
func save_bytes() -> PackedByteArray:
	return var_to_bytes(to_save())


static func load_bytes(bytes: PackedByteArray, p_data: SimData = null) -> SimWorld:
	var s = bytes_to_var(bytes)
	if not (s is Dictionary) or int(s.get("version", 0)) != SAVE_VERSION:
		return null
	return from_save(s, p_data)


## Readable dump for debugging. Not for loading: text loses the last bit of a float.
func dump_text() -> String:
	return var_to_str(to_save())


func save_file(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(save_bytes())
	return true


static func load_file(path: String, p_data: SimData = null) -> SimWorld:
	if not FileAccess.file_exists(path):
		return null
	return load_bytes(FileAccess.get_file_as_bytes(path), p_data)
