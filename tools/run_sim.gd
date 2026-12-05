extends SceneTree
## Runs the station headless and prints what happened.
##
##   godot --headless --path . --script res://tools/run_sim.gd -- --days 10 --seed 7
##
## Options (after the bare "--"):
##   --seed N      world seed (default 1)
##   --days N      days to simulate after the warm-up (default 7)
##   --min-sal X   only print events at least this notable (default 0.4)
##   --cast        print the cast list and stop
##   --who NAME    follow one person: bio, diary, relationships, quarters


func _init() -> void:
	var args := _args()
	var w := SimWorld.create(int(args.get("seed", 1)))
	var narrator := Narrator.new(w)
	if args.has("cast"):
		_print_cast(w)
		quit()
		return

	var days := int(args.get("days", 7))
	var min_sal := float(args.get("min-sal", 0.4))
	var printed := w.event_seq
	for d in days:
		w.advance(SimTime.TICKS_PER_DAY)
		print("\n=== Day %d ===" % w.day())
		for e in w.events_since(printed):
			if e.sal >= min_sal:
				var text := narrator.line(e)
				if text != "":
					print("  %s  %s" % [SimTime.clock(e.t), text])
		printed = w.event_seq

	print("\n=== Stories in progress ===")
	for a in w.arcs:
		print("  [%s] %s" % [a.kind, a.title])
	print("\n=== Cases ===")
	for m in w.mysteries:
		print("  %s at %s: %s (culprit: %s, motive: %s)" % [m.kind, w.name_of(m.place), m.state, w.name_of(m.culprit), m.motive])
		for fid in m.facts:
			var f: Dictionary = w.facts[fid]
			print("      %s %s  [known to %d]" % ["*" if f.key else " ", f.text, w.knowers(fid).size()])

	if args.has("who"):
		_print_person(w, narrator, str(args.who))
	else:
		print("\n=== Station ===")
		var deep := w.residents(true)
		var broke := deep.filter(func(c: SimCharacter) -> bool: return c.money < 0).size()
		var couples := deep.filter(func(c: SimCharacter) -> bool: return not c.single()).size()
		print("  %d residents in depth, %d background, %d events logged" % [deep.size(), w.residents().size() - deep.size(), w.event_seq])
		@warning_ignore("integer_division")
		print("  %d in debt, %d couples, %d ships have called" % [broke, couples / 2, w.ships.values().filter(func(s: SimShip) -> bool: return s.state in ["docked", "departed"]).size()])
	quit()


func _args() -> Dictionary:
	var out := {}
	var raw := OS.get_cmdline_user_args()
	var i := 0
	while i < raw.size():
		var key := raw[i].trim_prefix("--")
		if i + 1 < raw.size() and not raw[i + 1].begins_with("--"):
			out[key] = raw[i + 1]
			i += 2
		else:
			out[key] = true
			i += 1
	return out


func _print_cast(w: SimWorld) -> void:
	for c in w.residents(true):
		print("%s\n    secret: %s\n    credits: %d\n" % [c.bio, w.facts[c.secret].text, c.money])


func _print_person(w: SimWorld, narrator: Narrator, query: String) -> void:
	for c in w.residents(true):
		if not c.name.to_lower().contains(query.to_lower()):
			continue
		print("\n=== %s ===\n%s" % [c.name, c.bio])
		print("Secret: %s" % w.facts[c.secret].text)
		print("Credits: %d   Mood: %.2f   Now: %s at %s" % [c.money, c.mood(), c.act, w.name_of(c.loc)])
		print("\nPeople:")
		var ids: Array = c.rel.keys()
		ids.sort_custom(func(x: String, y: String) -> bool: return absf(c.rel[x].aff) > absf(c.rel[y].aff))
		for id in ids.slice(0, 8):
			var r: Dictionary = c.rel[id]
			print("  %-28s affection %+.2f  trust %.2f  %s" % [w.name_of(id), r.aff, r.trust, ", ".join(PackedStringArray(r.tags))])
		print("\nDiary:")
		for d in range(maxi(0, w.day() - 5), w.day()):
			print("  Day %d: %s" % [d + 1, narrator.diary(c, d)])
		var home := SimHomes.describe(w, w.place(c.home))
		print("\n%s: %s" % [w.name_of(c.home), home.state])
		for o in home.objects:
			print("  - %s%s" % [o.text, ("  (%s)" % o.origin) if o.origin != "" else ""])
		return
	print("No resident matches '%s'." % query)
