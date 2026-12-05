class_name SimEconomy
## Rent, takings and deliveries. Deliberately small: enough that money is a
## pressure on people's lives, not a spreadsheet to balance.


static func daily(w: SimWorld) -> void:
	var rent: int = int(w.data.station.rent_per_day)
	for c in w.residents():
		var sharing := maxi(1, w.occupants(c.home).size())
		@warning_ignore("integer_division")
		c.money -= rent / sharing if w.place(c.home).is_home() else rent / 3
		if c.money < 0:
			c.flags["debt_days"] = c.flags.get("debt_days", 0) + 1
			SimNeeds.add(c, "calm", -0.05)
		else:
			c.flags["debt_days"] = 0
	for p: SimPlace in w.places.values():
		if p.owner != "" and p.till > 0 and w.chars.has(p.owner):
			# Sixty percent is the owner's; the rest covers the lease and the lights.
			w.person(p.owner).money += int(p.till * 0.6)
			p.till = 0


## A docked ship sells what it carries to whoever stocks that good.
static func restock(w: SimWorld, ship: SimShip) -> void:
	for p: SimPlace in w.places.values():
		if p.good == "" or p.cap <= 0:
			continue
		var available: int = int(ship.cargo.get(p.good, 0))
		var want := p.cap - p.stock
		var qty := mini(available, want)
		if qty <= 0:
			continue
		var was_empty := p.stock <= 0
		ship.cargo[p.good] = available - qty
		p.stock += qty
		var owner := w.person(p.owner)
		if owner:
			@warning_ignore("integer_division")
			owner.money -= qty * p.price / 6
		if was_empty or qty > p.cap / 2.0:
			if was_empty:
				p.sign_text = ""
			w.emit("restocked", p.id, [], {"ship": ship.id, "good": p.good}, 0.4 if was_empty else 0.2)
