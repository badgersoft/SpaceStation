extends SceneTree
## Headless checks on the simulation.
##
##   godot --headless --path . --script res://tests/run_tests.gd

var _failed := 0
var _passed := 0


func _init() -> void:
	var data := SimData.load_all()
	_test_determinism(data)
	_test_save_round_trip(data)
	_test_invariants(data)
	_test_visits(data)
	_test_storylets_parse(data)
	_test_ships(data)
	print("\n%d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
		print("  ok    %s" % what)
	else:
		_failed += 1
		print("  FAIL  %s" % what)


func _test_determinism(data: SimData) -> void:
	print("determinism")
	var a := SimWorld.create(42, data)
	var b := SimWorld.create(42, data)
	a.advance(4 * SimTime.TICKS_PER_DAY)
	b.advance(4 * SimTime.TICKS_PER_DAY)
	_check(a.save_bytes() == b.save_bytes(), "same seed gives the same station after 7 days")
	var c := SimWorld.create(43, data)
	_check(c.save_bytes() != SimWorld.create(42, data).save_bytes(), "a different seed gives a different station")


func _test_save_round_trip(data: SimData) -> void:
	print("save and load")
	var a := SimWorld.create(7, data)
	a.advance(2 * SimTime.TICKS_PER_DAY)
	var saved := a.save_bytes()
	var b := SimWorld.load_bytes(saved, data)
	_check(b != null, "a save loads")
	_check(b.save_bytes() == saved, "a loaded save writes back identically")
	a.advance(3 * SimTime.TICKS_PER_DAY)
	b.advance(3 * SimTime.TICKS_PER_DAY)
	_check(a.save_bytes() == b.save_bytes(), "a loaded world continues exactly as the original would have")


func _test_invariants(data: SimData) -> void:
	print("invariants over 30 days")
	var w := SimWorld.create(3, data)
	var bad_need := false
	var bad_place := false
	var bad_rel := false
	for d in 30:
		w.advance(SimTime.TICKS_PER_DAY)
		for c: SimCharacter in w.chars.values():
			if not c.active:
				continue
			for key in c.needs:
				if c.needs[key] < 0.0 or c.needs[key] > 1.0 or is_nan(c.needs[key]):
					bad_need = true
			if c.loc != "" and not w.places.has(c.loc):
				bad_place = true
			if c.loc == "" and c.act != "travel":
				bad_place = true
			if not w.places.has(c.home):
				bad_place = true
			for id in c.rel:
				var r: Dictionary = c.rel[id]
				if r.aff < -1.0 or r.aff > 1.0 or r.trust < 0.0 or r.trust > 1.0:
					bad_rel = true
				if "partner" in r.tags and w.chars[id].active and not w.chars[id].has_tag(c.id, "partner"):
					bad_rel = true
	_check(not bad_need, "needs stay within 0..1")
	_check(not bad_place, "everyone is always somewhere real, or on the way there")
	_check(not bad_rel, "relationships stay in range and partnerships are mutual")
	var deep := w.residents(true).size()
	_check(deep >= 22 and deep <= 32, "the station keeps roughly thirty residents (%d)" % deep)
	_check(w.mysteries.size() >= 3, "mysteries keep happening (%d)" % w.mysteries.size())
	_check(w.arcs.size() >= 5, "the sifter finds stories (%d)" % w.arcs.size())
	var docked := 0
	for s: SimShip in w.ships.values():
		if s.state == "docked":
			docked += 1
	_check(docked <= int(data.ships.bays), "no more ships docked than there are bays")
	for r: Dictionary in data.ships.get("regulars", []):
		var calls := 0
		var here := 0
		for s: SimShip in w.ships.values():
			if s.name == r.name:
				calls += 1
				if s.state != "departed":
					here += 1
		_check(calls >= 2 and here <= 1, "the %s keeps coming back, one of her at a time (%d calls)" % [r.name, calls])
	var slept := 0
	for c in w.residents(true):
		if c.needs.rest > 0.15:
			slept += 1
	_check(slept >= deep - 3, "people are getting sleep (%d of %d rested)" % [slept, deep])


func _test_visits(data: SimData) -> void:
	print("visits")
	var w := SimWorld.create(5, data)
	var t0 := w.tick
	var first := w.begin_visit()
	_check(w.tick == t0 and first.is_empty(), "the first visit finds the station as it stands")
	var second := w.begin_visit()
	_check(w.tick == t0 + SimWorld.VISIT_ADVANCE_DAYS * SimTime.TICKS_PER_DAY, "each later visit finds it a fixed span further on")
	_check(not second.is_empty(), "and there is news of what happened in between (%d items)" % second.size())
	var narrator := Narrator.new(w)
	var blank := 0
	for e in w.events:
		if narrator.line(e) == "":
			blank += 1
	_check(blank == 0, "every logged event can be told in words (%d could not)" % blank)


func _test_storylets_parse(data: SimData) -> void:
	print("storylets")
	var bad := 0
	for s: Dictionary in data.storylets:
		var e := Expression.new()
		if e.parse(s.when, ["a", "b"]) != OK:
			bad += 1
			print("        %s: %s" % [s.id, e.get_error_text()])
	_check(bad == 0, "all %d storylet conditions parse" % data.storylets.size())


func _test_ships(data: SimData) -> void:
	print("ships")
	var unknown: Array = []
	for fac: Dictionary in data.ships.factions:
		for hull: String in fac.hulls:
			if hull not in ShipBuilder.HULLS:
				unknown.append(hull)
	_check(unknown.is_empty(), "every faction's hulls are ones the builder can make %s" % str(unknown))
	for r: Dictionary in data.ships.get("regulars", []):
		_check(r.hull in ShipBuilder.HULLS and not SimShips._faction(SimWorld.create(1, data), r.faction).is_empty(),
			"the %s has a hull the builder can make and a faction that exists" % r.name)
	for hull: String in ShipBuilder.MODELS:
		_check(ResourceLoader.exists(ShipBuilder.MODELS[hull]), "the %s hull's finished model is in the project" % hull)

	# An empty dock, one patrol cutter and one courier.
	var w := SimWorld.create(11, data)
	for s: SimShip in w.ships.values():
		s.state = "departed"
	var cutter := _ship_of(w, "compact")
	var courier := _ship_of(w, "nightpost")
	SimShips._try_dock(w, cutter)
	SimShips._try_dock(w, courier)
	_check(cutter.state == "docked" and courier.state == "holding", "a courier stands off while a patrol cutter is alongside")
	SimShips._depart(w, cutter)
	SimShips._try_dock(w, courier)
	_check(courier.state == "docked", "and comes in once the cutter has gone")
	_check(courier.visitors.size() == 1, "one pilot steps off a one-seat courier (%d)" % courier.visitors.size())
	var second := _ship_of(w, "compact")
	SimShips._try_dock(w, second)
	SimShips.update(w)
	_check(courier.state == "departed" and not w.person(courier.visitors[0]).active, "a docked courier slips away, pilot and all, when a cutter arrives")
	var narrator := Narrator.new(w)
	var told := 0
	for e in w.events:
		if e.kind in ["ship_lurking", "ship_slipped"] and narrator.line(e) != "" and not "{" in narrator.line(e):
			told += 1
	_check(told == 2, "and both moments can be told in words (%d of 2)" % told)


func _ship_of(w: SimWorld, faction: String) -> SimShip:
	for attempt in 2000:
		var ship := SimShips.generate(w, w.tick)
		if ship.faction == faction:
			ship.depart = w.tick + 10 * SimTime.TICKS_PER_HOUR
			w.ships[ship.id] = ship
			return ship
	return null
