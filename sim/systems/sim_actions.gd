class_name SimActions
## Decides what each person does next and applies the result when they finish.
##
## Every option is scored against the person's needs and temperament, and the
## best one wins. Places advertise what can be done in them, so a new kind of
## room changes behaviour without touching this code.

## Chance that finishing an action leads to a conversation with someone there.
const TALK_CHANCE := {"socialise": 1.0, "drink": 0.8, "eat_out": 0.5, "wander": 0.4, "shop": 0.6, "reflect": 0.2, "work": 0.25}


static func update(w: SimWorld, c: SimCharacter) -> void:
	if c.act == "travel":
		if w.tick >= c.act_until:
			c.loc = c.dest
			c.dest = ""
			_begin(w, c, c.pending.act, c.pending.dur)
		return
	if c.act == "work":
		c.flags["accrued"] = c.flags.get("accrued", 0.0) + c.wage / float(c.shift_len * SimTime.TICKS_PER_HOUR)
		SimNeeds.add(c, "calm", -0.002 * (1.2 - c.traits.orderly))
		SimNeeds.add(c, "purpose", 0.003)
		if not in_shift(w, c):
			c.act_until = w.tick
	elif c.act == "sleep" and c.needs.rest > 0.6 and in_shift(w, c) and c.flags.get("skip_day", -1) != w.day():
		c.act_until = w.tick
	if w.tick >= c.act_until:
		_finish(w, c)
		_choose(w, c)


static func in_shift(w: SimWorld, c: SimCharacter) -> bool:
	if c.job_place == "":
		return false
	return SimTime.in_window(w.hour(), c.shift_start, (c.shift_start + c.shift_len) % 24)


## Put someone straight into an action, bypassing choice. Used for scripted beats.
static func force(w: SimWorld, c: SimCharacter, act: String, place_id: String, dur: int) -> void:
	if c.act == "work":
		_pay(c)
	c.loc = place_id
	c.dest = ""
	c.act = act
	c.act_started = w.tick
	c.act_until = w.tick + dur


# --- choosing ---------------------------------------------------------------

static func _choose(w: SimWorld, c: SimCharacter) -> void:
	var n := c.needs
	var t := c.traits
	var working := in_shift(w, c)
	var options: Array = []   # [score, act, place, duration]

	var sleep_score := pow(1.0 - n.rest, 2.0) * 2.4
	if n.rest < 0.35 and not working:
		sleep_score += 0.6
	options.append([sleep_score, "sleep", c.home, clampi(ceili((1.0 - n.rest) / 0.0156), 12, 56)])

	var hunger := pow(1.0 - n.food, 2.0) * 2.6 + (0.3 if n.food < 0.3 else 0.0)
	options.append([hunger, "eat_home", c.home, 3])
	var diner := _best_place(w, c, "eat")
	if diner != "" and c.money >= w.place(diner).price:
		options.append([hunger * (0.75 + 0.5 * t.warm), "eat_out", diner, w.rng.range_i(4, 5)])

	if working and _reports_for_work(w, c):
		var left := _ticks_left_in_shift(w, c)
		options.append([1.9 + 0.5 * t.orderly, "work", c.job_place, clampi(left, 1, 12)])

	var bar := _best_place(w, c, "drink")
	if bar != "" and c.money >= w.place(bar).price * 2:
		var habit := minf(c.flags.get("drinks", 0) * 0.01, 0.4)
		options.append([0.2 + (1.0 - n.calm) * 0.9 + (1.0 - n.social) * 0.5 + habit, "drink", bar, w.rng.range_i(6, 10)])

	var hangout := _best_place(w, c, "socialise")
	if hangout != "":
		options.append([0.1 + (1.0 - n.social) * 1.5 * (0.5 + t.warm), "socialise", hangout, w.rng.range_i(4, 7)])

	var quiet := _best_place(w, c, "reflect")
	if quiet != "":
		options.append([(1.0 - n.calm) * 0.7 + (1.0 - n.purpose) * 0.4 * t.curious, "reflect", quiet, w.rng.range_i(4, 6)])

	var shop := _best_place(w, c, "shop")
	if shop != "" and c.money >= w.place(shop).price + 30:
		options.append([0.12 + (0.15 if c.money > 160 else 0.0), "shop", shop, w.rng.range_i(2, 3)])

	var stroll := _best_place(w, c, "wander")
	if stroll != "":
		options.append([0.25 + 0.3 * t.curious, "wander", stroll, w.rng.range_i(3, 5)])

	options.append([0.1 + (1.0 - n.purpose) * 1.0 + 0.1 * t.orderly, "hobby", c.home, w.rng.range_i(6, 10)])
	options.append([0.3 + 0.25 * (1.0 - t.bold), "relax", c.home, w.rng.range_i(5, 8)])

	var best: Array = options[0]
	var best_score := -1.0
	for o in options:
		var s: float = o[0] + w.rng.f() * 0.3
		if s > best_score:
			best_score = s
			best = o
	_go(w, c, best[1], best[2], best[3])


## Decides, once per shift, whether this person turns up at all.
static func _reports_for_work(w: SimWorld, c: SimCharacter) -> bool:
	var today := w.day()
	if c.flags.get("skip_day", -1) == today:
		return false
	if w.place(c.job_place).flags.get("broken_until", -1) > today:
		return false
	if c.needs.rest < 0.08 or c.needs.food < 0.08:
		return false
	if c.flags.get("shift_day", -1) != today:
		c.flags["shift_day"] = today
		if c.deep and c.needs.calm < 0.25 and w.rng.chance(0.4 * (1.0 - c.traits.orderly)):
			c.flags["skip_day"] = today
			c.flags["missed"] = c.flags.get("missed", 0) + 1
			w.emit("missed_shift", c.job_place, [c.id], {}, 0.45)
			var p := w.place(c.job_place)
			if p.needs_staff and p.owner == c.id:
				w.emit("closed_unstaffed", p.id, [c.id], {}, 0.4)
			return false
	return true


static func _ticks_left_in_shift(w: SimWorld, c: SimCharacter) -> int:
	var end_h := float((c.shift_start + c.shift_len) % 24)
	var left := fposmod(end_h - w.hour(), 24.0)
	return int(round(left * SimTime.TICKS_PER_HOUR))


static func _best_place(w: SimWorld, c: SimCharacter, what: String) -> String:
	var best := ""
	var best_score := -INF
	var from := c.loc if c.loc != "" else c.home
	for p: SimPlace in w.places.values():
		if not w.serving(p, what):
			continue
		var s := minf(c.haunts.get(p.id, 0), 10.0) * 0.06 + w.rng.f() * 0.5 - w.travel_ticks(from, p.id) * 0.08
		for other in w.present(p.id, true):
			if c.has_tag(other.id, "friend") or c.has_tag(other.id, "partner"):
				s += 0.2
			elif c.has_tag(other.id, "rival"):
				s -= 0.15
		if s > best_score:
			best_score = s
			best = p.id
	return best


static func _go(w: SimWorld, c: SimCharacter, act: String, place_id: String, dur: int) -> void:
	if place_id == c.loc:
		_begin(w, c, act, dur)
		return
	c.pending = {"act": act, "dur": dur}
	c.from_place = c.loc
	c.dest = place_id
	c.act = "travel"
	c.act_started = w.tick
	c.act_until = w.tick + w.travel_ticks(c.loc, place_id)
	c.loc = ""


static func _begin(w: SimWorld, c: SimCharacter, act: String, dur: int) -> void:
	var p := w.place(c.loc)
	var needs_service := {"drink": "drink", "eat_out": "eat", "shop": "shop"}
	if needs_service.has(act) and not w.serving(p, needs_service[act]):
		# Arrived to find the shutters down or the shelves bare.
		c.act = "idle"
		c.act_until = w.tick
		return
	c.act = act
	c.act_started = w.tick
	c.act_until = w.tick + dur
	if act in ["drink", "eat_out", "shop", "socialise", "reflect", "wander"]:
		c.haunts[c.loc] = c.haunts.get(c.loc, 0) + 1


# --- finishing ----------------------------------------------------------------

static func _finish(w: SimWorld, c: SimCharacter) -> void:
	var p := w.place(c.loc)
	match c.act:
		"work":
			_pay(c)
		"eat_home":
			SimNeeds.add(c, "food", 0.7)
			if c.money > 6:
				c.money -= 6
		"eat_out":
			if _buy(w, c, p, 1):
				SimNeeds.add(c, "food", 0.85)
				SimNeeds.add(c, "social", 0.1)
			else:
				SimNeeds.add(c, "food", 0.3)
		"drink":
			var rounds := 2 if c.needs.calm > 0.4 else 3
			if _buy(w, c, p, rounds):
				SimNeeds.add(c, "calm", 0.2)
				SimNeeds.add(c, "social", 0.15)
				SimNeeds.add(c, "rest", -0.03)
				c.flags["drinks"] = c.flags.get("drinks", 0) + rounds
		"socialise":
			SimNeeds.add(c, "social", 0.12)
		"reflect":
			SimNeeds.add(c, "calm", 0.25)
			SimNeeds.add(c, "purpose", 0.1)
			c.flags["reflects"] = c.flags.get("reflects", 0) + 1
		"hobby":
			SimNeeds.add(c, "purpose", 0.2)
			SimNeeds.add(c, "calm", 0.08)
		"relax":
			SimNeeds.add(c, "calm", 0.15)
		"shop":
			if _buy(w, c, p, 1):
				SimNeeds.add(c, "purpose", 0.05)
	if p and TALK_CHANCE.has(c.act) and w.rng.chance(TALK_CHANCE[c.act]):
		SimSocial.interact(w, c)
	c.act = "idle"


static func _pay(c: SimCharacter) -> void:
	var earned := int(round(c.flags.get("accrued", 0.0)))
	c.money += earned
	c.flags["accrued"] = 0.0


static func _buy(w: SimWorld, c: SimCharacter, p: SimPlace, qty: int) -> bool:
	qty = mini(qty, p.stock)
	var cost := p.price * qty
	if qty <= 0 or c.money < cost:
		return false
	c.money -= cost
	p.till += cost
	p.stock -= qty
	if p.stock <= 0:
		p.sign_text = "SOLD OUT. Waiting on the next ship."
		w.emit("sold_out", p.id, [], {"good": p.good}, 0.5)
	return true
