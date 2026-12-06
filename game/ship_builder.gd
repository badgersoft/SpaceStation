class_name ShipBuilder
## Assembles a hull from a ship's design spec.
##
## Most are block-outs: primitives arranged so that each hull type has its own
## silhouette and each faction its own colours and habits. They settle the
## proportions, where the engines and windows go, and what makes one faction
## read differently from another at a distance. The spec (hull type, length,
## engines, pods, modules, palette, wear) and the faction's style line are the
## brief the finished models are made from. A hull type listed in MODELS has
## its finished model, which is used in place of a block-out.
##
## A ship lies along -X: nose at the origin, tail at -length.

## Every hull type the builder knows. Anything else gets a box freighter.
const HULLS := ["spine_hauler", "box_freighter", "liner", "yacht", "cutter", "tramp", "pilgrim", "salvage_rig", "courier", "gunship"]

## Finished models, by hull type. Each is modelled nose towards -X.
const MODELS := {
	"courier": "res://assets/ships/smuggler_courier/smuggler_courier.glb",
	"gunship": "res://assets/ships/opal_chase/opal_chase.glb",
}

## Hulls sit on their own render layer so the distant sun can light them
## without washing through the station's walls.
const HULL_LAYER := 2

## Turns a mesh whose long axis is Y to lie along the ship: +Y becomes the nose.
const AXIAL := Basis(Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1))
## Lays a prism flat, point to the nose, so it reads as a wedge from above.
const PLAN := Basis(Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0))

const WARM_WINDOW := Color(1.0, 0.85, 0.55)
const HAZARD := Color(0.92, 0.7, 0.1)
const MAX_PORTS_PER_ROW := 40


static func build(ship: SimShip, length_scale: float) -> Node3D:
	var root := Node3D.new()
	root.name = ship.name
	var k := Kit.new(root, ship.spec, float(ship.spec.length) * length_scale)
	var hull := str(ship.spec.hull)
	if not (MODELS.has(hull) and _model(k, MODELS[hull])):
		var mounts: Dictionary
		match hull:
			"spine_hauler":
				mounts = _spine_hauler(k)
			"liner":
				mounts = _liner(k)
			"yacht":
				mounts = _yacht(k)
			"cutter":
				mounts = _cutter(k)
			"tramp":
				mounts = _tramp(k)
			"pilgrim":
				mounts = _pilgrim(k)
			"salvage_rig":
				mounts = _salvage_rig(k)
			_:
				mounts = _box_freighter(k)
		_engines(k, mounts)
		_modules(k, mounts)

	# A docking light at the nose, so each berth glows its faction's colour.
	# Small craft sit close under the windows and carry a smaller lamp.
	var light := OmniLight3D.new()
	light.light_color = k.lamp
	light.light_energy = 3.0 * clampf(k.length / 40.0, 0.3, 1.0)
	light.omni_range = clampf(k.length * 0.75, 12.0, 30.0)
	light.position = Vector3(2.0, k.length * 0.1, 0)
	root.add_child(light)
	return root


# --- finished models --------------------------------------------------------------

## Fits a finished model to the ship's length. False if it could not be loaded,
## in which case the caller falls back to a block-out.
static func _model(k: Kit, path: String) -> bool:
	# A tired ship's running lights are dimmer.
	var model := fit_model(path, k.length, lerpf(1.0, 0.45, k.wear))
	if model == null:
		return false
	k.root.add_child(model)
	return true


## Loads a model made nose-towards -X and returns it turned to face +X, scaled
## to `length` and with its nose on the origin, on the hull layer and out of
## the station's fog. `glow` scales whatever light it gives off. The fitted
## size is left on the node as the "size" meta. Null if it cannot be loaded.
## Anything that sits out in space with the ships can be fitted this way.
static func fit_model(path: String, length: float, glow := 1.0) -> Node3D:
	var scene := load(path) as PackedScene
	if scene == null:
		push_warning("model missing: %s" % path)
		return null
	var model := scene.instantiate() as Node3D
	var first := true
	var box := AABB()
	for node in model.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		var to_model := Transform3D.IDENTITY
		var up: Node = part
		while up != model:
			to_model = (up as Node3D).transform * to_model
			up = up.get_parent()
		var part_box := to_model * part.get_aabb()
		box = part_box if first else box.merge(part_box)
		first = false

		part.layers = HULL_LAYER
		for i in part.mesh.get_surface_count():
			var paint := part.mesh.surface_get_material(i).duplicate() as BaseMaterial3D
			if paint == null:
				continue
			paint.disable_fog = true
			paint.emission_energy_multiplier *= glow
			part.set_surface_override_material(i, paint)
	if first or box.size.x <= 0.0:
		model.free()
		return null

	var s := length / box.size.x
	var centre := box.get_center()
	model.transform = Transform3D(
		Basis(Vector3.UP, PI).scaled(Vector3.ONE * s),
		Vector3(s * box.position.x, -s * centre.y, s * centre.z))
	var holder := Node3D.new()
	holder.add_child(model)
	holder.set_meta("size", box.size * s)
	return holder


# --- hull types -----------------------------------------------------------------

## Kharan bulk hauler: a bare spine with containers clamped round it, a command
## block at one end and an engine block at the other.
static func _spine_hauler(k: Kit) -> Dictionary:
	var l := k.length
	var u := l * 0.045   # one container's cross-section
	k.box(Vector3(l * 0.74, u * 0.6, u * 0.6), Vector3(-l * 0.5, 0, 0), k.dark)
	for i in 13:
		k.box(Vector3(l * 0.008, u * 1.5, u * 1.5), Vector3(-l * (0.15 + i * 0.058), 0, 0), k.dark)

	k.box(Vector3(l * 0.1, u * 2.4, u * 3.0), Vector3(-l * 0.06, u * 0.2, 0), k.hull)
	k.box(Vector3(l * 0.03, u * 1.0, u * 2.0), Vector3(-l * 0.015, -u * 0.6, 0), k.accent)
	k.box(Vector3(l * 0.006, u * 0.35, u * 2.6), Vector3(-l * 0.008, u * 0.9, 0), k.glow(WARM_WINDOW, 3.0))
	k.box(Vector3(l * 0.012, u * 2.5, u * 3.1), Vector3(-l * 0.1, u * 0.2, 0), k.mat(HAZARD, 0.7, 0.2))
	k.box(Vector3(l * 0.02, u * 3.0, u * 3.4), Vector3(-l * 0.125, 0, 0), k.accent)

	var pods := int(k.spec.pods)
	var stations := maxi(1, ceili(pods / 4.0))
	var step := minf(l * 0.66 / stations, l * 0.14)
	var slots := [Vector3(0, 0.85, 0), Vector3(0, 0, 0.85), Vector3(0, 0, -0.85), Vector3(0, -0.85, 0)]
	for i in pods:
		var slot: Vector3 = slots[i % 4]
		var x := -l * 0.16 - step * 0.5 - (i / 4) * step
		k.box(Vector3(step * 0.9, u, u), Vector3(x, slot.y * u, slot.z * u), k.mat(k.crate(i), 0.85, 0.3))

	k.box(Vector3(l * 0.13, u * 3.2, u * 3.6), Vector3(-l * 0.91, 0, 0), k.hull)
	k.box(Vector3(l * 0.012, u * 3.3, u * 3.7), Vector3(-l * 0.86, 0, 0), k.mat(HAZARD, 0.7, 0.2))
	for side: float in [-1.0, 1.0]:
		k.tube(u * 0.85, u * 0.85, l * 0.09, Vector3(-l * 0.79, 0, side * u * 1.7), k.accent)
	return {"top": u * 1.4, "girth": u * 1.6, "half_beam": u * 1.4, "tail_x": -l * 0.975,
		"engine_r": u * 0.75, "spread": u * 2.6}


## The common freighter: a ribbed hold between a command block and an engine
## block, with containers bolted to the flanks and roof.
static func _box_freighter(k: Kit) -> Dictionary:
	var l := k.length
	var beam := l * 0.15
	var tall := l * 0.11
	k.box(Vector3(l * 0.6, tall, beam), Vector3(-l * 0.52, 0, 0), k.hull)
	for i in 9:
		k.box(Vector3(l * 0.012, tall * 1.06, beam * 1.06), Vector3(-l * (0.24 + i * 0.07), 0, 0), k.dark)
	for x: float in [-0.225, -0.815]:
		k.box(Vector3(l * 0.016, tall * 1.03, beam * 1.03), Vector3(l * x, 0, 0), k.mat(HAZARD, 0.7, 0.2))

	k.box(Vector3(l * 0.1, tall * 0.5, beam * 0.5), Vector3(-l * 0.17, 0, 0), k.dark)
	k.box(Vector3(l * 0.12, tall * 0.9, beam * 0.85), Vector3(-l * 0.07, tall * 0.15, 0), k.accent)
	k.box(Vector3(l * 0.05, tall * 0.4, beam * 0.6), Vector3(-l * 0.03, -tall * 0.4, 0), k.hull)
	k.box(Vector3(l * 0.006, tall * 0.14, beam * 0.7), Vector3(-l * 0.008, tall * 0.4, 0), k.glow(WARM_WINDOW, 3.0))

	var pods := int(k.spec.pods)
	var rows := maxi(1, ceili(pods / 3.0))
	var step := l * 0.52 / rows
	for i in pods:
		var x := -l * 0.26 - step * 0.5 - (i / 3) * step
		var pod_mat := k.mat(k.crate(i), 0.85, 0.3)
		match i % 3:
			0:
				k.box(Vector3(step * 0.85, tall * 0.55, beam * 0.3), Vector3(x, -tall * 0.1, beam * 0.65), pod_mat)
			1:
				k.box(Vector3(step * 0.85, tall * 0.55, beam * 0.3), Vector3(x, -tall * 0.1, -beam * 0.65), pod_mat)
			_:
				k.box(Vector3(step * 0.85, tall * 0.4, beam * 0.6), Vector3(x, tall * 0.7, 0), pod_mat)

	k.box(Vector3(l * 0.14, tall * 1.15, beam * 1.1), Vector3(-l * 0.89, 0, 0), k.accent)
	k.ports(l * 0.1, l * 0.84, Vector3(0, tall * 0.3, beam * 0.55 + 0.03), k.lamp, 0.5)
	return {"top": tall * 0.92, "girth": beam * 0.55, "half_beam": beam * 0.5, "tail_x": -l * 0.96,
		"engine_r": tall * 0.3, "spread": beam * 0.8}


## Sable star liner: a long pale tube with a glass prow, a gilded keel, a
## promenade deck along the back and row upon row of warm windows.
static func _liner(k: Kit) -> Dictionary:
	var l := k.length
	var r := l * 0.05
	var squash := Vector2(0.85, 1.0)
	k.tube(r * 0.22, r, l * 0.19, Vector3(-l * 0.095, 0, 0), k.hull, squash)
	k.tube(r, r, l * 0.62, Vector3(-l * 0.5, 0, 0), k.hull, squash)
	k.tube(r, r * 0.6, l * 0.14, Vector3(-l * 0.88, 0, 0), k.hull, squash)
	k.ball(r * 0.34, Vector3(-l * 0.012, 0, 0), k.glow(Color(0.6, 0.85, 1.0), 1.6), Vector3(1.6, 0.85, 1.0))

	k.box(Vector3(l * 0.7, r * 0.14, r * 0.5), Vector3(-l * 0.5, -r * 0.84, 0), k.accent)
	k.box(Vector3(l * 0.62, r * 0.05, r * 2.03), Vector3(-l * 0.5, -r * 0.42, 0), k.accent)

	var deck := k.mat(k.main.lightened(0.1), 0.4, 0.4)
	k.box(Vector3(l * 0.4, r * 0.5, r * 1.1), Vector3(-l * 0.47, r * 0.95, 0), deck)
	k.box(Vector3(l * 0.37, r * 0.14, r * 1.13), Vector3(-l * 0.47, r * 1.0, 0), k.glow(WARM_WINDOW, 2.2))
	k.box(Vector3(l * 0.08, r * 0.35, r * 0.7), Vector3(-l * 0.33, r * 1.35, 0), deck)
	k.box(Vector3(l * 0.006, r * 0.14, r * 0.6), Vector3(-l * 0.289, r * 1.4, 0), k.glow(WARM_WINDOW, 3.0))

	for row: float in [-0.15, 0.15, 0.45]:
		var y := r * 0.85 * row
		var z := r * sqrt(1.0 - row * row) + 0.03
		k.ports(l * 0.6, l * 0.2, Vector3(0, y, z), WARM_WINDOW, 0.25 + 0.1 * absf(row))

	k.fin(r * 1.5, l * 0.13, r * 0.12, Vector3(-l * 0.86, r * 1.4, 0), k.accent)
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(l * 0.08, r * 0.1, r * 0.9), Vector3(-l * 0.9, 0, side * r * 1.1), k.accent)
	return {"top": r * 1.18, "girth": r, "half_beam": r, "tail_x": -l * 0.945,
		"engine_r": r * 0.42, "spread": r * 2.6}


## Sable yacht: all nose and wing, with a canopy where a liner has decks.
static func _yacht(k: Kit) -> Dictionary:
	var l := k.length
	var r := l * 0.045
	var squash := Vector2(0.7, 1.0)
	k.tube(r * 0.06, r, l * 0.42, Vector3(-l * 0.21, 0, 0), k.hull, squash)
	k.tube(r, r, l * 0.3, Vector3(-l * 0.57, 0, 0), k.hull, squash)
	k.tube(r, r * 0.5, l * 0.24, Vector3(-l * 0.84, 0, 0), k.hull, squash)

	k.wedge(r * 6.5, l * 0.34, r * 0.14, Vector3(-l * 0.73, -r * 0.1, 0), k.hull)
	k.box(Vector3(l * 0.012, r * 0.16, r * 6.5), Vector3(-l * 0.9, -r * 0.1, 0), k.accent)
	k.fin(r * 1.7, l * 0.16, r * 0.1, Vector3(-l * 0.84, r * 1.3, 0), k.accent)

	k.box(Vector3(l * 0.14, r * 0.2, r * 0.55), Vector3(-l * 0.36, r * 0.58, 0), k.glow(Color(0.6, 0.85, 1.0), 1.8))
	k.box(Vector3(l * 0.5, r * 0.06, r * 2.02), Vector3(-l * 0.6, -r * 0.2, 0), k.accent)
	k.ports(l * 0.3, l * 0.42, Vector3(0, r * 0.2, r * 0.96 + 0.03), WARM_WINDOW, 0.3)
	return {"top": r * 0.7, "girth": r * 0.85, "half_beam": r, "tail_x": -l * 0.955,
		"engine_r": r * 0.4, "spread": r * 2.2}


## Compact patrol cutter: a flat armoured wedge. No windows; recessed red
## running lights, a sensor mast, two turrets.
static func _cutter(k: Kit) -> Dictionary:
	var l := k.length
	var beam := l * 0.2
	var tall := l * 0.07
	k.wedge(beam, l * 0.5, tall, Vector3(-l * 0.25, 0, 0), k.hull)
	k.box(Vector3(l * 0.48, tall, beam), Vector3(-l * 0.74, 0, 0), k.hull)
	k.wedge(beam * 0.58, l * 0.36, tall * 0.55, Vector3(-l * 0.32, tall * 0.75, 0), k.accent)
	k.box(Vector3(l * 0.42, tall * 0.55, beam * 0.58), Vector3(-l * 0.71, tall * 0.75, 0), k.accent)
	k.box(Vector3(l * 0.12, tall * 0.45, beam * 0.3), Vector3(-l * 0.6, tall * 1.25, 0), k.hull)

	var running := k.glow(k.lamp, 3.5)
	for side: float in [-1.0, 1.0]:
		k.box(Vector3(l * 0.3, tall * 0.75, beam * 0.12), Vector3(-l * 0.76, -tall * 0.05, side * beam * 0.56), k.accent)
		k.box(Vector3(l * 0.44, tall * 0.07, 0.06), Vector3(-l * 0.73, tall * 0.3, side * (beam * 0.62 + 0.02)), running)
		k.box(Vector3(l * 0.36, tall * 0.06, 0.06), Vector3(-l * 0.71, tall * 1.02, side * (beam * 0.29 + 0.02)), running)
	k.box(Vector3(0.08, tall * 0.1, beam * 0.5), Vector3(-l * 0.5, tall * 1.0, 0), running)

	k.box(Vector3(l * 0.007, tall * 2.0, l * 0.007), Vector3(-l * 0.63, tall * 2.4, 0), k.dark)
	k.box(Vector3(l * 0.03, tall * 0.1, l * 0.05), Vector3(-l * 0.63, tall * 3.0, 0), k.dark)
	k.ball(l * 0.004, Vector3(-l * 0.63, tall * 3.45, 0), running)
	for x: float in [-0.4, -0.82]:
		var turret := Vector3(l * x, tall * 1.15, 0)
		k.upright(beam * 0.08, tall * 0.3, turret, k.dark)
		k.box(Vector3(l * 0.07, tall * 0.08, tall * 0.08), turret + Vector3(l * 0.04, tall * 0.05, 0), k.dark)
	return {"top": tall * 1.02, "girth": beam * 0.4, "half_beam": beam * 0.5, "tail_x": -l * 0.98,
		"engine_r": tall * 0.4, "spread": beam * 0.75}


## Free trader: nothing lines up. Offset cockpit, three paint jobs, cargo down
## one side only, engines from different yards, and one thing welded on.
static func _tramp(k: Kit) -> Dictionary:
	var l := k.length
	var beam := l * 0.16
	var tall := l * 0.11
	var palette: Array = k.spec.palette
	var paint := Color(palette[int(k.r("paint") * palette.size()) % palette.size()])
	var body := k.mat(paint, 0.6 + 0.35 * k.wear, 0.4)
	k.box(Vector3(l * 0.55, tall, beam), Vector3(-l * 0.5, 0, 0), body)
	k.box(Vector3(l * 0.17, tall * 0.8, beam * 0.7), Vector3(-l * 0.145, -tall * 0.05, beam * 0.1), body)
	k.wedge(beam * 0.7, l * 0.06, tall * 0.8, Vector3(-l * 0.03, -tall * 0.05, beam * 0.1), k.accent)
	k.box(Vector3(l * 0.09, tall * 0.5, beam * 0.35), Vector3(-l * 0.13, tall * 0.55, -beam * 0.15), k.accent)
	k.box(Vector3(l * 0.006, tall * 0.2, beam * 0.3), Vector3(-l * 0.083, tall * 0.6, -beam * 0.15), k.glow(WARM_WINDOW, 3.0))
	k.box(Vector3(l * 0.2, tall * 1.15, beam * 0.9), Vector3(-l * 0.87, tall * 0.05, 0), k.accent)

	for i in 9:
		var colour := Color(palette[i % palette.size()]).darkened(0.25 * k.r("patch shade %d" % i))
		var x := -l * (0.26 + 0.5 * k.r("patch x %d" % i))
		var w := l * (0.04 + 0.07 * k.r("patch w %d" % i))
		var patch := k.mat(colour, 0.9, 0.2)
		if i % 3 == 0:
			k.box(Vector3(w, 0.06, beam * (0.3 + 0.4 * k.r("patch d %d" % i))), Vector3(x, tall * 0.5 + 0.02, beam * (k.r("patch z %d" % i) - 0.5) * 0.5), patch)
		else:
			var side := 1.0 if i % 3 == 1 else -1.0
			k.box(Vector3(w, tall * (0.3 + 0.5 * k.r("patch h %d" % i)), 0.06), Vector3(x, tall * (k.r("patch y %d" % i) - 0.5) * 0.4, side * (beam * 0.5 + 0.02)), patch)

	var pods := int(k.spec.pods)
	for i in pods:
		var tier := i / 4
		var x := -l * (0.3 + (i % 4) * 0.11)
		var shade := Color(palette[(i + 1) % palette.size()]).darkened(0.3 + 0.3 * k.r("pod %d" % i))
		k.box(Vector3(l * 0.095, tall * 0.5, beam * 0.34), Vector3(x, -tall * 0.2 + tier * tall * 0.55, -beam * 0.69), k.mat(shade, 0.85, 0.3))

	# The thing that should not be there.
	if k.r("welded") < 0.5:
		k.ball(tall * 0.48, Vector3(-l * 0.58, tall * 0.62, beam * 0.24), k.mat(Color(0.75, 0.72, 0.62), 0.6, 0.5))
		k.box(Vector3(tall * 1.1, tall * 0.08, tall * 0.08), Vector3(-l * 0.58, tall * 0.62, beam * 0.24), k.dark)
	else:
		var skew := Basis(Vector3.UP, 0.22) * Basis(Vector3.RIGHT, 0.08)
		k.box(Vector3(l * 0.16, tall * 0.4, beam * 0.4), Vector3(-l * 0.5, tall * 0.72, beam * 0.12), k.mat(Color(palette[palette.size() - 1]), 0.9, 0.2), skew)
		k.box(Vector3(l * 0.01, tall * 0.44, beam * 0.44), Vector3(-l * 0.5, tall * 0.72, beam * 0.12), k.mat(HAZARD, 0.8, 0.2), skew)
	k.ports(l * 0.4, l * 0.26, Vector3(0, tall * 0.2, beam * 0.5 + 0.07), k.lamp, 0.55)
	return {"top": tall * 0.5, "girth": beam * 0.5, "half_beam": beam * 0.5, "tail_x": -l * 0.97,
		"engine_r": tall * 0.36, "spread": beam * 0.72, "mismatch": true}


## Ouroth pilgrim ark: grown, not built. A ribbed body with glowing seams, a
## blunt head, membrane sails and trailing tendrils.
static func _pilgrim(k: Kit) -> Dictionary:
	var l := k.length
	var r := l * 0.075
	var squash := Vector2(1.0, 0.78)
	var skin := k.mat(k.main, 0.5, 0.25)
	var rib := k.mat(k.main.lightened(0.12), 0.55, 0.2)
	var seam := k.glow(k.accent_colour, 2.4)

	var body := CapsuleMesh.new()
	body.radius = r
	body.height = l * 0.8
	k.add(body, Vector3(-l * 0.5, 0, 0), skin, AXIAL * Basis.from_scale(Vector3(squash.x, 1, squash.y)))
	k.ball(r * 1.12, Vector3(-l * 0.115, r * 0.05, 0), skin, Vector3(1.25, 0.95, 0.85))
	for side: float in [-1.0, 1.0]:
		k.ball(r * 0.13, Vector3(-l * 0.045, r * 0.3, side * r * 0.55), seam)

	for i in 12:
		var x := -l * (0.22 + i * 0.051)
		k.ring(r * 1.04, r * 0.07, Vector3(x, 0, 0), rib, squash)
		k.ring(r * 1.0, r * 0.025, Vector3(x - l * 0.0255, 0, 0), seam, squash)
	k.box(Vector3(l * 0.62, r * 0.04, r * 0.06), Vector3(-l * 0.5, r * 1.0, 0), seam)

	var membrane := StandardMaterial3D.new()
	membrane.albedo_color = Color(k.lamp, 0.5)
	membrane.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	membrane.cull_mode = BaseMaterial3D.CULL_DISABLED
	membrane.emission_enabled = true
	membrane.emission = k.lamp
	membrane.emission_energy_multiplier = 0.5
	membrane.roughness = 0.4
	membrane.disable_fog = true
	# Each sail: how far round the body it stands, its height, length and position.
	for sail: Array in [[0.0, 3.4, 0.42, -0.5], [1.95, 2.6, 0.34, -0.56], [-1.95, 2.6, 0.34, -0.56]]:
		var roll: float = sail[0]
		var high: float = r * float(sail[1])
		var long: float = l * float(sail[2])
		var foot := Vector3(l * float(sail[3]), r * 0.85 + high * 0.5, 0)
		k.fin(high, long, r * 0.03, foot, membrane, roll)
		k.box(Vector3(r * 0.07, high, r * 0.07), foot - Vector3(long * 0.5, 0, 0), rib, Basis(Vector3.RIGHT, roll), true)

	for i in 3:
		var angle := TAU * i / 3.0 + 0.5
		var off := Vector3(0, cos(angle), sin(angle) * squash.y) * r * 0.45
		k.tube(r * 0.24, r * 0.03, l * 0.2, Vector3(-l * 0.97, 0, 0) + off, skin)
		k.ball(r * 0.09, Vector3(-l * 1.07, 0, 0) + off, seam)

	for i in int(k.spec.pods):
		var x := -l * (0.36 + i * 0.13)
		k.ball(r * 0.42, Vector3(x, -r * 0.95, 0), k.mat(k.accent_colour.darkened(0.55), 0.35, 0.2), Vector3(1.3, 0.9, 1.0))
	return {"top": r, "girth": r * 0.9, "half_beam": r * squash.y, "tail_x": -l * 0.87,
		"engine_r": r * 0.3, "spread": r * 1.1, "organic": true}


## Vanta salvage rig: a matte-black working hull with a low fore deck, cutting
## arms, grapple prongs, and somebody else's wreck lashed alongside.
static func _salvage_rig(k: Kit) -> Dictionary:
	var l := k.length
	var beam := l * 0.2
	var tall := l * 0.12
	var black := k.mat(k.main, 0.95, 0.1)
	var work_lamp := k.glow(k.accent_colour, 3.0)
	var steel := k.mat(k.lamp.darkened(0.2), 0.8, 0.5)
	k.box(Vector3(l * 0.5, tall, beam * 0.8), Vector3(-l * 0.62, 0, 0), black)
	k.box(Vector3(l * 0.32, tall * 0.45, beam), Vector3(-l * 0.24, -tall * 0.27, 0), black)
	k.box(Vector3(l * 0.1, tall * 0.7, beam * 0.4), Vector3(-l * 0.42, tall * 0.62, 0), black)
	k.box(Vector3(l * 0.006, tall * 0.18, beam * 0.34), Vector3(-l * 0.368, tall * 0.72, 0), work_lamp)
	k.box(Vector3(l * 0.3, tall * 0.06, beam * 1.02), Vector3(-l * 0.24, -tall * 0.04, 0), k.mat(k.accent_colour.darkened(0.25), 0.8, 0.2))

	for side: float in [-1.0, 1.0]:
		k.box(Vector3(l * 0.14, tall * 0.25, beam * 0.13), Vector3(-l * 0.07, -tall * 0.3, side * beam * 0.42), steel)
		k.box(Vector3(l * 0.02, tall * 0.27, beam * 0.14), Vector3(-l * 0.008, -tall * 0.3, side * beam * 0.42), work_lamp)

	var arms := 2 + int(k.r("arms") * 2.0)
	for i in arms:
		var side := -1.0 if i % 2 == 0 else 1.0
		var base := Vector3(-l * (0.3 - (i / 2) * 0.09), -tall * 0.05, side * beam * 0.3)
		var lift := 0.9 + 0.4 * k.r("arm lift %d" % i)
		var reach := Basis(Vector3.BACK, lift)
		var elbow := base + reach * Vector3(l * 0.13, 0, 0)
		var drop := Basis(Vector3.BACK, lift - 1.5)
		var tip := elbow + drop * Vector3(l * 0.12, 0, 0)
		k.box(Vector3(l * 0.13, l * 0.011, l * 0.011), (base + elbow) * 0.5, steel, reach)
		k.box(Vector3(l * 0.12, l * 0.008, l * 0.008), (elbow + tip) * 0.5, steel, drop)
		k.ball(l * 0.009, elbow, k.mat(k.accent_colour, 0.6, 0.4))
		k.ball(l * 0.008, tip, k.glow(Color(1.0, 0.45, 0.12), 5.0))

	# The catch: a dead hull strapped to the port side.
	var wreck := k.mat(Color(0.34, 0.35, 0.38).darkened(0.3 * k.wear), 0.95, 0.3)
	var cant := Basis(Vector3.RIGHT, 0.25) * Basis(Vector3.UP, -0.07)
	var berth := Vector3(-l * 0.62, -tall * 0.05, beam * 0.72)
	k.box(Vector3(l * 0.3, tall * 0.55, beam * 0.36), berth, wreck, cant)
	k.box(Vector3(l * 0.1, tall * 0.4, beam * 0.3), berth + Vector3(l * 0.22, tall * 0.1, beam * 0.04), wreck, cant * Basis(Vector3.UP, 0.35))
	k.box(Vector3(l * 0.07, tall * 0.3, beam * 0.2), berth + Vector3(-l * 0.2, -tall * 0.05, 0), wreck, cant)
	for x: float in [-0.1, 0.0, 0.1]:
		k.box(Vector3(l * 0.008, tall * 0.62, beam * 0.5), berth + Vector3(l * x, 0, -beam * 0.08), k.mat(k.accent_colour.darkened(0.2), 0.8, 0.2), cant)

	for i in int(k.spec.pods):
		var x := -l * (0.5 + (i / 2) * 0.09)
		k.box(Vector3(l * 0.08, tall * 0.4, beam * 0.28), Vector3(x, tall * 0.7, (-0.2 if i % 2 == 0 else 0.15) * beam), k.mat(k.lamp.darkened(0.4 + 0.3 * k.r("pod %d" % i)), 0.9, 0.3))
	k.box(Vector3(l * 0.005, tall * 1.2, l * 0.005), Vector3(-l * 0.44, tall * 1.5, beam * 0.12), steel)
	k.ball(l * 0.006, Vector3(-l * 0.44, tall * 2.12, beam * 0.12), work_lamp)
	return {"top": tall * 0.5, "girth": beam * 0.4, "half_beam": beam * 0.4, "tail_x": -l * 0.87,
		"engine_r": tall * 0.3, "spread": beam * 0.55}


# --- shared fittings --------------------------------------------------------------

static func _engines(k: Kit, m: Dictionary) -> void:
	var count := int(k.spec.engines)
	var spread: float = m.spread
	var pitch := spread / maxf(1.0, count - 1.0)
	var flame := k.lamp.lerp(Color(0.5, 0.8, 1.0), 0.5)
	for i in count:
		var z := (i - (count - 1) * 0.5) * pitch
		var radius: float = m.engine_r
		if count > 1:
			radius = minf(radius, pitch * 0.46)
		if m.get("mismatch", false):
			radius *= 0.65 + 0.6 * k.r("engine %d" % i)
		var at := Vector3(float(m.tail_x), 0, z)
		if m.get("organic", false):
			k.ball(radius, at, k.glow(k.accent_colour, 4.0), Vector3(1.6, 1.0, 1.0))
			continue
		k.tube(radius * 0.7, radius * 0.7, radius * 1.4, at + Vector3(radius * 0.4, 0, 0), k.dark)
		k.tube(radius * 0.6, radius, radius * 1.8, at - Vector3(radius * 0.9, 0, 0), k.mat(Color(0.12, 0.12, 0.14), 0.4, 0.8))
		k.tube(radius * 0.84, radius * 0.84, 0.15, at - Vector3(radius * 1.75, 0, 0), k.glow(flame, 5.0))


## Whatever else this one has bolted on.
static func _modules(k: Kit, m: Dictionary) -> void:
	var l := k.length
	var top: float = m.top
	var girth: float = m.girth
	var half_beam: float = m.half_beam
	for module: String in k.spec.modules:
		match module:
			"sensor mast":
				k.box(Vector3(l * 0.006, l * 0.09, l * 0.006), Vector3(-l * 0.3, top + l * 0.045, half_beam * 0.3), k.dark)
				k.box(Vector3(l * 0.03, l * 0.004, l * 0.012), Vector3(-l * 0.3, top + l * 0.07, half_beam * 0.3), k.dark)
				k.ball(l * 0.004, Vector3(-l * 0.3, top + l * 0.094, half_beam * 0.3), k.glow(k.lamp, 4.0))
			"habitat ring":
				k.ring(girth * 1.7, girth * 0.16, Vector3(-l * 0.45, 0, 0), k.mat(k.main.lightened(0.15), 0.6, 0.4))
				k.box(Vector3(l * 0.012, girth * 3.4, l * 0.012), Vector3(-l * 0.45, 0, 0), k.dark)
				k.box(Vector3(l * 0.012, l * 0.012, girth * 3.4), Vector3(-l * 0.45, 0, 0), k.dark)
			"radiator fins":
				for side: float in [-1.0, 1.0]:
					k.box(Vector3(l * 0.18, l * 0.003, girth * 1.5), Vector3(-l * 0.72, 0, side * (half_beam + girth * 0.75)), k.glow(Color(1.0, 0.35, 0.1), 0.8))
					k.box(Vector3(l * 0.006, l * 0.006, girth * 1.5), Vector3(-l * 0.72, 0, side * (half_beam + girth * 0.75)), k.dark)
			"comm dish":
				var dish := CylinderMesh.new()
				dish.top_radius = girth * 0.5
				dish.bottom_radius = girth * 0.06
				dish.height = girth * 0.25
				var at := Vector3(-l * 0.38, top + girth * 0.45, -half_beam * 0.3)
				k.add(dish, at, k.mat(k.accent_colour.lightened(0.3), 0.3, 0.9), Basis(Vector3.BACK, -0.6))
				k.box(Vector3(l * 0.004, girth * 0.45, l * 0.004), at - Vector3(0, girth * 0.25, 0), k.dark)
			"dorsal crane":
				var crane := k.mat(HAZARD, 0.6, 0.5)
				k.box(Vector3(l * 0.25, l * 0.008, l * 0.008), Vector3(-l * 0.56, top + l * 0.035, 0), crane)
				for x: float in [-0.48, -0.64]:
					k.box(Vector3(l * 0.008, l * 0.035, l * 0.008), Vector3(l * x, top + l * 0.0175, 0), crane)
				k.box(Vector3(l * 0.012, l * 0.012, l * 0.012), Vector3(-l * 0.46, top + l * 0.025, 0), k.dark)
			"shuttle cradle":
				var shuttle := k.mat(k.accent_colour.lightened(0.25), 0.5, 0.5)
				k.box(Vector3(l * 0.05, l * 0.014, l * 0.024), Vector3(-l * 0.63, top + l * 0.012, 0), shuttle)
				k.wedge(l * 0.024, l * 0.025, l * 0.014, Vector3(-l * 0.5925, top + l * 0.012, 0), shuttle)
				k.box(Vector3(l * 0.07, l * 0.004, l * 0.03), Vector3(-l * 0.62, top + l * 0.002, 0), k.dark)
			"fuel bladders":
				for side: float in [-1.0, 1.0]:
					k.ball(girth * 0.5, Vector3(-l * 0.6, -top * 0.75, side * half_beam * 0.7), k.mat(Color(0.7, 0.55, 0.3), 0.7, 0.1), Vector3(1.9, 0.9, 1.0))
			"observation blister":
				k.ball(girth * 0.32, Vector3(-l * 0.22, top, 0), k.glow(Color(0.6, 0.85, 1.0), 1.2), Vector3(1.3, 0.8, 1.0))


## Shared state and primitive helpers for one hull.
class Kit extends RefCounted:
	var root: Node3D
	var spec: Dictionary
	var length: float
	var wear: float
	var main: Color
	var accent_colour: Color
	var lamp: Color
	var hull: StandardMaterial3D
	var accent: StandardMaterial3D
	var dark: StandardMaterial3D
	var _port_mesh: BoxMesh

	func _init(node: Node3D, design: Dictionary, hull_length: float) -> void:
		root = node
		spec = design
		length = hull_length
		wear = float(design.wear)
		var palette: Array = design.palette
		main = Color(palette[0]).darkened(0.18 * wear)
		# Even white paint keeps back some of the light. Pure white under the
		# sun burns out to a flat shape with no shading on it.
		main.v = minf(main.v, 0.7)
		accent_colour = Color(palette[1 % palette.size()])
		lamp = Color(palette[2 % palette.size()])
		hull = mat(main, 0.45 + 0.45 * wear, 0.5)
		accent = mat(accent_colour.darkened(0.15 * wear), 0.5 + 0.3 * wear, 0.6)
		dark = mat(Color(0.1, 0.105, 0.12), 0.6, 0.7)
		_port_mesh = BoxMesh.new()
		_port_mesh.size = Vector3(0.6, 0.25, 0.08)

	## A repeatable 0..1 value for this ship and this purpose.
	func r(tag: String) -> float:
		return SimRng.hash01("%d %s" % [int(spec.seed), tag])

	func mat(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.roughness = roughness
		m.metallic = metallic
		# The station's fog is air. There is none between the window and the ship.
		m.disable_fog = true
		return m

	## The paint on the i-th cargo container: fleet colours mixed with whatever
	## the last port had, dulled by how hard the ship has been used.
	func crate(i: int) -> Color:
		var paints := [main, lamp.darkened(0.25), accent_colour.lightened(0.2),
			Color(0.5, 0.22, 0.13), Color(0.2, 0.34, 0.38), Color(0.55, 0.52, 0.45)]
		var paint: Color = paints[int(r("crate %d" % i) * paints.size()) % paints.size()]
		return paint.darkened(0.1 + 0.3 * wear * r("crate wear %d" % i))

	func glow(colour: Color, energy: float) -> StandardMaterial3D:
		var m := StandardMaterial3D.new()
		m.albedo_color = colour
		m.emission_enabled = true
		m.emission = colour
		m.emission_energy_multiplier = energy
		m.disable_fog = true
		return m

	func add(mesh: Mesh, pos: Vector3, material: Material, basis := Basis.IDENTITY) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = material
		mi.transform = Transform3D(basis, pos)
		mi.layers = ShipBuilder.HULL_LAYER
		root.add_child(mi)
		return mi

	## `swing` also carries the position round by `basis`, for parts that are
	## placed in the frame of something already turned.
	func box(size: Vector3, pos: Vector3, material: Material, basis := Basis.IDENTITY, swing := false) -> void:
		var mesh := BoxMesh.new()
		mesh.size = size
		add(mesh, basis * pos if swing else pos, material, basis)

	## A round section lying along the ship, with its own radius at each end.
	## `squash` flattens it: x scales the height, y the beam.
	func tube(r_nose: float, r_tail: float, long: float, pos: Vector3, material: Material, squash := Vector2.ONE) -> void:
		var mesh := CylinderMesh.new()
		mesh.top_radius = r_nose
		mesh.bottom_radius = r_tail
		mesh.height = long
		mesh.radial_segments = 24
		add(mesh, pos, material, ShipBuilder.AXIAL * Basis.from_scale(Vector3(squash.x, 1, squash.y)))

	## A cylinder standing upright: turret rings and the like.
	func upright(radius: float, high: float, pos: Vector3, material: Material) -> void:
		var mesh := CylinderMesh.new()
		mesh.top_radius = radius
		mesh.bottom_radius = radius
		mesh.height = high
		add(mesh, pos, material)

	## A flat triangle seen from above, point toward the nose.
	func wedge(beam: float, long: float, tall: float, pos: Vector3, material: Material) -> void:
		var mesh := PrismMesh.new()
		mesh.size = Vector3(beam, long, tall)
		add(mesh, pos, material, ShipBuilder.PLAN)

	## A fin or sail standing on the hull: upright trailing edge, raked leading
	## edge. `roll` swings it round the ship's long axis.
	func fin(high: float, long: float, thick: float, pos: Vector3, material: Material, roll := 0.0) -> void:
		var mesh := PrismMesh.new()
		mesh.size = Vector3(high, long, thick)
		mesh.left_to_right = 1.0
		var turn := Basis(Vector3.RIGHT, roll)
		add(mesh, turn * pos, material, turn * ShipBuilder.AXIAL)

	func ball(radius: float, pos: Vector3, material: Material, stretch := Vector3.ONE) -> void:
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		add(mesh, pos, material, Basis.from_scale(stretch))

	## A hoop round the ship's long axis.
	func ring(radius: float, thick: float, pos: Vector3, material: Material, squash := Vector2.ONE) -> void:
		var mesh := TorusMesh.new()
		mesh.inner_radius = radius - thick
		mesh.outer_radius = radius + thick
		mesh.rings = 32
		mesh.ring_segments = 8
		add(mesh, pos, material, ShipBuilder.AXIAL * Basis.from_scale(Vector3(squash.x, 1, squash.y)))

	## A row of lit ports down both flanks, running aft for `run` metres from
	## `start` metres behind the nose. `at.y` is the row's height and `at.z` how
	## far out from the centreline it sits. `dark_share` of the ports are unlit.
	func ports(run: float, start: float, at: Vector3, colour: Color, dark_share: float) -> void:
		var count := mini(int(run / 1.3), ShipBuilder.MAX_PORTS_PER_ROW)
		if count <= 0:
			return
		var lit := glow(colour, 2.5)
		var tag := "port %d" % int(at.y * 100.0)
		for i in count:
			if r("%s %d" % [tag, i]) < dark_share:
				continue
			var x := -start - (i + 0.5) * run / count
			for side: float in [-1.0, 1.0]:
				add(_port_mesh, Vector3(x, at.y, side * at.z), lit)
