class_name SimNeeds
## Needs drain with time and pull people toward the actions that refill them.


static func tick(_w: SimWorld, c: SimCharacter) -> void:
	var n := c.needs
	if c.act == "sleep":
		n.rest += 0.0156
		n.food -= 0.004
		n.calm += 0.002
	else:
		n.rest -= 0.0078
		n.food -= 0.011
		n.social -= 0.004 * (0.6 + 0.8 * c.traits.warm)
		n.calm += (0.7 - n.calm) * 0.004
		n.purpose -= 0.0015
	if c.money < 0:
		n.calm -= 0.0015
	for key in n:
		n[key] = clampf(n[key], 0.0, 1.0)


static func add(c: SimCharacter, need: String, amount: float) -> void:
	c.needs[need] = clampf(c.needs[need] + amount, 0.0, 1.0)
