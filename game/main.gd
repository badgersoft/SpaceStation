extends Node3D
## Vesper Anchorage. Loads (or founds) the station, lets it run, and puts the
## visitor inside it.
##
## Flags after the bare "--":
##   --seed N     found a new station from this seed (ignores any save)
##   --new        found a new station from a random seed
##   --low        force the low-quality look (what the browser build uses)
##   --shots DIR  walk a fixed tour, save screenshots to DIR, and quit
##   --dock ID    with --shots: have a ship of this faction, or this named ship
##                (opal_chase), alongside for the pictures

const SAVE_PATH := "user://station.save"
## Real seconds per ten-minute simulation tick: an hour passes in 24 seconds.
const SECONDS_PER_TICK := 4.0

const DOING := {
	"work": "working", "sleep": "asleep", "drink": "drinking", "eat_out": "eating", "eat_home": "eating at home",
	"socialise": "passing the time", "reflect": "sitting quietly", "hobby": "busy with something of their own",
	"relax": "resting", "shop": "browsing", "wander": "walking", "travel": "on the way to", "skulk": "up to something",
	"idle": "between things",
}

var world: SimWorld
var layout: StationLayout
var narrator: Narrator
var online: OnlineNarrator
var station: StationBuilder
var visitor: Visitor
var hud: Hud

var _avatars: Dictionary = {}   # character id -> NpcAvatar
var _ships: Dictionary = {}     # ship id -> Node3D
var _pads: Dictionary = {}      # ship id -> small-craft pad it sits on
var _clock := 0.0
var _seen_event := 0
var _digest: Array[String] = []
var _here := ""
var _args: Dictionary = {}


func _ready() -> void:
	_args = _parse_args()
	_input_map()
	var low := Quality.is_low()

	if not _args.has("seed") and not _args.has("new"):
		world = SimWorld.load_file(SAVE_PATH)
	if world == null:
		var seed_value := int(_args.seed) if _args.has("seed") else int(Time.get_unix_time_from_system()) % 1000000
		world = SimWorld.create(seed_value)
	narrator = Narrator.new(world)
	_digest = narrator.digest(world.begin_visit())
	_seen_event = world.event_seq
	layout = StationLayout.load_for(world)

	var env := WorldEnvironment.new()
	env.environment = Quality.environment(low)
	add_child(env)

	# The local star: lights the ships outside and nothing indoors.
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.85, 0.92, 1.0)
	sun.light_energy = 0.65
	sun.light_cull_mask = ShipBuilder.HULL_LAYER
	# Shines outward from behind the station, so the side of a berthed ship
	# that faces the windows is the lit one.
	sun.rotation = Vector3(-0.45, 1.3, 0)
	add_child(sun)

	station = StationBuilder.new()
	add_child(station)
	station.build(world, layout, low)

	online = OnlineNarrator.new()
	add_child(online)
	online.setup(narrator)

	visitor = Visitor.new()
	visitor.position = Vector3(layout.spawn.x, 0.1, layout.spawn.y)
	add_child(visitor)
	visitor.look(-PI * 0.5)
	visitor.focused.connect(_on_focus)
	visitor.interacted.connect(_on_interact)

	hud = Hud.new()
	add_child(hud)

	if _args.has("shots") and _args.has("dock"):
		_stage_ship(str(_args.dock))
	_sync_people()
	_sync_ships(true)
	_save()

	if _args.has("shots"):
		_tour(str(_args.shots))
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	hud.say("Visit %d to %s. %s." % [world.visits, world.data.station.name, SimTime.stamp(world.tick)], "#7fe8ff")
	if _digest.is_empty():
		hud.say("Press Tab for the journal.", "#9aa7b5")
	else:
		_open_journal()


func _process(delta: float) -> void:
	_clock += delta
	while _clock >= SECONDS_PER_TICK:
		_clock -= SECONDS_PER_TICK
		world.step()
		station.refresh()
		_sync_people()
		_sync_ships(false)
		_report()
		if world.tick % SimTime.TICKS_PER_HOUR == 0:
			_save()
	_here = layout.place_at(visitor.position)
	hud.set_clock("%s   %s" % [SimTime.stamp(world.tick), world.name_of(_here) if _here != "" else ""])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("journal"):
		_open_journal()
	elif event.is_action_pressed("ui_cancel"):
		if hud.journal_open():
			_open_journal()
		elif hud.inspector_open():
			hud.hide_inspector()
		else:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and world:
		_save()


func _save() -> void:
	if not _args.has("shots"):
		world.save_file(SAVE_PATH)


# --- keeping the scene in step ---------------------------------------------------------

func _sync_people() -> void:
	for c: SimCharacter in world.chars.values():
		if c.active and not _avatars.has(c.id):
			var avatar := NpcAvatar.new()
			avatar.seconds_per_tick = SECONDS_PER_TICK
			add_child(avatar)
			avatar.setup(c, world, layout)
			_avatars[c.id] = avatar
	for id: String in _avatars.keys():
		if not is_instance_valid(_avatars[id]) or not world.chars[id].active:
			_avatars.erase(id)


func _sync_ships(instant: bool) -> void:
	for ship: SimShip in world.ships.values():
		var docked := ship.state == "docked"
		if docked and not _ships.has(ship.id):
			# Ships lie broadside to the concourse window, each berth further out
			# than the last, so an arrival slides across the whole view. Small
			# craft take a pad close under the window instead, at full size, or
			# they would be specks.
			var pads: Dictionary = layout.bays.get("pads", {})
			var small: bool = not pads.is_empty() and float(ship.spec.length) < float(pads.under)
			var dock: Dictionary = pads if small else layout.bays
			var node := ShipBuilder.build(ship, dock.scale)
			var slot: int = ship.bay
			if small:
				# Pads fill from the nearest out, whichever bay the ship is booked into.
				slot = 0
				while slot in _pads.values():
					slot += 1
				_pads[ship.id] = slot
			var b: Array = dock.berths[slot % dock.berths.size()]
			var length: float = ship.spec.length * dock.scale
			var berth := Vector3(b[0], b[1], b[2] - length * 0.5)
			node.rotation.y = PI * 0.5
			# Rolled a little towards the window, to show the deck and not just the flank.
			node.rotation.x = deg_to_rad(float(dock.get("bank", 0.0)))
			add_child(node)
			_ships[ship.id] = node
			if instant:
				node.position = berth
			else:
				node.position = berth + Vector3(0, 0, 500)
				create_tween().tween_property(node, "position", berth, 20.0).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		elif not docked and _ships.has(ship.id):
			var node: Node3D = _ships[ship.id]
			_ships.erase(ship.id)
			_pads.erase(ship.id)
			var tween := create_tween()
			tween.tween_property(node, "position", node.position + Vector3(-120, 30, -700), 22.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tween.tween_callback(node.queue_free)


## Tells the visitor what just happened: everything in the room they are in,
## and anything big enough to be station news.
func _report() -> void:
	for e in world.events_since(_seen_event):
		var near: bool = e.place == _here and _here != ""
		if near and e.data.has("fact") and e.kind in ["gossip", "leak", "confide", "affair", "argue"] and world.discover(e.data.fact):
			hud.say("Overheard: %s." % world.facts[e.data.fact].text, "#ffd86b")
		if near and e.sal >= 0.08:
			hud.say(narrator.line(e))
		elif e.sal >= 0.6:
			var n: int = e.n
			var shown := online.line(e, func(better: String) -> void: hud.say("%s" % better, "#ff8fc7"))
			hud.say("Station news: %s" % shown, "#ff8fc7")
			_seen_event = maxi(_seen_event, n)
	_seen_event = world.event_seq


# --- looking and reading ----------------------------------------------------------------

func _on_focus(target: Dictionary) -> void:
	if target.is_empty():
		hud.set_prompt("")
		return
	match target.kind:
		"npc":
			hud.set_prompt("E  %s" % world.name_of(target.id))
		"clue":
			hud.set_prompt("E  Look closer")
		"item":
			hud.set_prompt("E  %s" % SimText.cap(world.items[target.id].name) if world.items.has(target.id) else "")
		"home":
			hud.set_prompt("E  %s" % world.name_of(target.id))


func _on_interact(target: Dictionary) -> void:
	match target.kind:
		"npc":
			hud.show_inspector(_person_card(world.person(target.id)))
		"home":
			hud.show_inspector(_home_card(world.place(target.id)))
		"item":
			if world.items.has(target.id):
				var it: Dictionary = world.items[target.id]
				hud.show_inspector("[b]%s[/b]\n\n%s" % [SimText.cap(it.name), it.origin if it.origin != "" else "It has been here a while."])
		"clue":
			var f: Dictionary = world.facts[target.id]
			world.discover(target.id)
			station.refresh()
			hud.show_inspector("[color=#ffd86b][b]Something here[/b][/color]\n\n%s.\n\n[color=#9aa7b5]Added to your casebook.[/color]" % f.text)
			hud.say("Found: %s." % f.text, "#ffd86b")


func _person_card(c: SimCharacter) -> String:
	var where := world.name_of(c.loc if c.loc != "" else c.dest)
	var mood := c.mood()
	var mood_word := "in a bad way" if mood < 0.3 else ("worn thin" if mood < 0.45 else ("getting by" if mood < 0.62 else ("doing well" if mood < 0.8 else "content")))
	var out := "[color=#7fe8ff][b]%s[/b][/color]\n" % c.name
	if c.deep:
		out += "%s\n\n" % c.bio
	else:
		out += "%s. One of the faces you pass.\n\n" % SimText.cap(c.job_title)
	out += "[b]Right now[/b]  %s %s, and %s.\n" % [SimText.cap(DOING.get(c.act, c.act)), ("at " + where) if c.act != "travel" else where, mood_word]
	if not c.deep:
		return out
	out += "\n[b]Diary[/b]\n"
	for d in range(maxi(0, world.day() - 1), world.day() + 1):
		out += "[color=#9aa7b5]Day %d[/color]  [i]%s[/i]\n" % [d + 1, narrator.diary(c, d)]
	var ties := ""
	for id in c.rel:
		var r: Dictionary = c.rel[id]
		if not r.tags.is_empty() and world.chars[id].active:
			ties += "%s  [color=#9aa7b5]%s[/color]\n" % [world.name_of(id), ", ".join(PackedStringArray(r.tags)).replace("_", " ")]
	if ties != "":
		out += "\n[b]People[/b]\n" + ties
	var known := ""
	for fid in world.casebook:
		var f: Dictionary = world.facts[fid]
		if f.about == c.id or f.other == c.id:
			known += "· %s.\n" % f.text
	out += "\n[b]What you have learned[/b]\n" + (known if known != "" else "[color=#9aa7b5]Nothing yet. People talk; be in the room when they do.[/color]\n")
	return out


func _home_card(home: SimPlace) -> String:
	var d := SimHomes.describe(world, home)
	var out := "[color=#ffb37a][b]%s[/b][/color]\n" % home.name
	out += ("Home of %s.\n\n" % " and ".join(PackedStringArray(d.occupants))) if not d.occupants.is_empty() else "Unoccupied.\n\n"
	out += "%s\n" % d.state
	if not d.objects.is_empty():
		out += "\n[b]What is here[/b]\n"
		for o in d.objects:
			out += "· %s%s\n" % [SimText.cap(o.text), ("  [color=#9aa7b5]%s[/color]" % o.origin) if o.origin != "" else ""]
	return out


func _open_journal() -> void:
	var open := hud.toggle_journal(_journal())
	visitor.enabled = not open
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED


func _journal() -> String:
	var out := "[color=#ff5fb0][b]%s[/b][/color]   visit %d   %s\n\n" % [world.data.station.name.to_upper(), world.visits, SimTime.stamp(world.tick)]
	out += "[b]Since you were last here[/b]\n"
	if _digest.is_empty():
		out += "[color=#9aa7b5]This is your first time aboard. Walk. Listen. Read the name plates.[/color]\n"
	for line in _digest:
		out += "· %s\n" % line

	out += "\n[b]Stories on the station[/b]\n"
	var arcs := world.arcs.duplicate()
	arcs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.last_day > b.last_day)
	for a in arcs.slice(0, 8):
		out += "· %s\n" % a.title
	if arcs.is_empty():
		out += "[color=#9aa7b5]Nothing has a name yet. Give it a few days.[/color]\n"

	out += "\n[b]Casebook[/b]\n"
	var any := false
	for m in world.mysteries:
		if not m.found:
			continue
		any = true
		var what := "Sabotage at" if m.kind == "sabotage" else "%s gone from" % SimText.cap(m.item)
		var status: String = {"open": "unsolved", "cold": "gone cold", "solved": "closed by Security", "buried": "closed without a name"}.get(m.state, m.state)
		out += "[color=#ffd86b]%s %s[/color]  [color=#9aa7b5]%s[/color]\n" % [what, world.name_of(m.place), status]
		for fid in m.facts:
			if fid in world.casebook:
				out += "    · %s.\n" % world.facts[fid].text
	if not any:
		out += "[color=#9aa7b5]Nothing has gone missing. Yet.[/color]\n"
	var overheard := ""
	for fid in world.casebook:
		if world.facts[fid].mystery == "":
			overheard += "· %s.\n" % world.facts[fid].text
	if overheard != "":
		out += "\n[b]Overheard[/b]\n" + overheard

	out += "\n[b]At the docks[/b]\n"
	for ship in SimShips.docked(world):
		out += "· Bay %d: %s, %s of the %s. Leaves %s.\n" % [ship.bay + 1, ship.name, ship.cls, ship.faction_name, SimTime.stamp(ship.depart)]
	for ship in SimShips.upcoming(world):
		out += "[color=#9aa7b5]· Expected %s: %s (%s)[/color]\n" % [SimTime.stamp(ship.arrive), ship.name, ship.faction_name]
	return out


# --- plumbing -------------------------------------------------------------------------

func _input_map() -> void:
	var keys := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D,
		"run": KEY_SHIFT, "interact": KEY_E, "journal": KEY_TAB}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		var ev := InputEventKey.new()
		ev.physical_keycode = keys[action]
		InputMap.action_add_event(action, ev)


func _parse_args() -> Dictionary:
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


## Brings a ship straight in for the screenshot tour: a named ship, or one of
## the given faction.
func _stage_ship(wanted: String) -> void:
	# The nearest berth is the one the camera sees best, so whoever is in it goes.
	for other in SimShips.docked(world):
		if other.bay == 0:
			SimShips._depart(world, other)
	for r: Dictionary in world.data.ships.get("regulars", []):
		if str(r.name).to_lower().replace(" ", "_") == wanted.to_lower():
			var named := SimShips.regular(world, r, world.tick)
			world.ships[named.id] = named
			SimShips._try_dock(world, named)
			return
	if not world.data.ships.factions.any(func(f: Dictionary) -> bool: return f.id == wanted):
		push_warning("no such ship or faction: %s" % wanted)
		return
	while true:
		var ship := SimShips.generate(world, world.tick)
		if ship.faction == wanted:
			world.ships[ship.id] = ship
			SimShips._try_dock(world, ship)
			return


## Screenshot tour, for checking the look without a person at the keys.
func _tour(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var stops := [
		["long_walk", Vector3(-27, 0, 0), -PI * 0.5, -0.02],
		["slow_burn", Vector3(-22, 0, 4.5), PI, 0.0],
		["concourse", Vector3(-36, 0, 1), PI * 0.5, 0.1],
		["dock_window", Vector3(-51, 0, 0), PI * 0.5, 0.05],
		["home", Vector3(34.2, 0, 4.2), 2.4, -0.2],
		["undercroft", Vector3(18, 0, -17), PI * 0.5, 0.0],
		["spindle_row", Vector3(33, 0, 0), -PI * 0.5, 0.0],
		["gallery", Vector3(0, 0, 5), PI, 0.1],
	]
	for i in 30:
		await get_tree().process_frame
	for stop in stops:
		visitor.position = stop[1]
		visitor.look(stop[2], stop[3])
		for i in 12:
			await get_tree().process_frame
		var image := get_viewport().get_texture().get_image()
		image.save_png("%s/%s.png" % [dir, stop[0]])
		print("saved %s" % stop[0])
	_on_interact({"kind": "npc", "id": world.residents(true)[0].id})
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/inspector.png" % dir)
	hud.hide_inspector()
	hud.toggle_journal(_journal())
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("%s/journal.png" % dir)
	get_tree().quit()
