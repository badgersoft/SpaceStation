class_name ShipBuilder
## Assembles a hull from a ship's design spec. Greybox today: boxes and
## cylinders in the faction's colours. The spec it reads (hull type, length,
## engines, pods, modules, palette, wear) is the same brief a Meshy prompt or a
## proper kitbash set would be driven by, so every ship stays distinct later.

## Hulls sit on their own render layer so the distant sun can light them
## without washing through the station's walls.
const HULL_LAYER := 2


static func build(ship: SimShip, length_scale: float) -> Node3D:
	var root := Node3D.new()
	root.name = ship.name
	var spec: Dictionary = ship.spec
	var palette: Array = spec.palette
	var main := Color(palette[0])
	var trim := Color(palette[1 % palette.size()])
	var lamp := Color(palette[2 % palette.size()])
	var length: float = spec.length * length_scale
	var beam := length * 0.14
	var tall := length * 0.1
	match spec.hull:
		"liner", "yacht":
			beam = length * 0.1
			tall = length * 0.09
		"cutter":
			beam = length * 0.2
			tall = length * 0.07
		"spine_hauler":
			beam = length * 0.06
			tall = length * 0.06
		"pilgrim":
			beam = length * 0.16
			tall = length * 0.14

	# The ship lies along -X, nose toward the station at the origin.
	var hull_mat := _mat(main, 0.55 + 0.4 * float(spec.wear), 0.5)
	if spec.hull == "pilgrim":
		_capsule(root, tall * 0.9, length, Vector3(-length * 0.5, 0, 0), hull_mat)
	else:
		_box(root, Vector3(length, tall, beam), Vector3(-length * 0.5, 0, 0), hull_mat)
		_box(root, Vector3(length * 0.12, tall * 0.7, beam * 0.7), Vector3(-length * 0.03, 0, 0), _mat(trim, 0.5, 0.6))
	# Bridge, with lit windows.
	_box(root, Vector3(length * 0.1, tall * 0.5, beam * 0.6), Vector3(-length * 0.14, tall * 0.7, 0), _mat(trim, 0.5, 0.6))
	_box(root, Vector3(length * 0.07, tall * 0.12, beam * 0.62), Vector3(-length * 0.13, tall * 0.75, 0), _glow(Color(1.0, 0.9, 0.6), 3.0))
	# A row of ports down each flank.
	var ports := int(length / 3.0)
	for i in ports:
		if SimRng.hash01("%d port %d" % [spec.seed, i]) < 0.35:
			continue
		for side in [-1.0, 1.0]:
			_box(root, Vector3(0.6, 0.25, 0.06), Vector3(-length * 0.2 - i * (length * 0.7 / ports), tall * 0.15, side * (beam * 0.5 + 0.02)), _glow(lamp, 2.5))
	# Cargo pods slung under and beside the spine.
	for i in int(spec.pods):
		var px := -length * 0.3 - (i / 2) * (length * 0.6 / maxf(1.0, spec.pods * 0.5))
		var side: float = -1.0 if i % 2 == 0 else 1.0
		_box(root, Vector3(length * 0.08, tall * 0.8, beam * 0.7), Vector3(px, -tall * 0.2, side * beam * 0.95), _mat(trim.darkened(0.2 + 0.3 * SimRng.hash01("%d pod %d" % [spec.seed, i])), 0.8, 0.3))
	# Engines, lit.
	var engines := int(spec.engines)
	for i in engines:
		var ez := (i - (engines - 1) * 0.5) * beam * 0.6
		_cyl(root, tall * 0.3, length * 0.1, Vector3(-length - length * 0.04, 0, ez), _mat(Color(0.12, 0.12, 0.14), 0.4, 0.8))
		_cyl(root, tall * 0.24, 0.2, Vector3(-length - length * 0.09, 0, ez), _glow(lamp.lerp(Color(0.5, 0.8, 1.0), 0.5), 5.0))
	# Whatever else this one has bolted on.
	for m: String in spec.modules:
		match m:
			"sensor mast":
				_box(root, Vector3(0.3, tall * 1.6, 0.3), Vector3(-length * 0.25, tall * 1.2, 0), _mat(trim, 0.4, 0.8))
			"habitat ring":
				_cyl(root, beam * 0.95, length * 0.03, Vector3(-length * 0.45, 0, 0), _mat(main.lightened(0.15), 0.6, 0.4))
			"radiator fins":
				for side in [-1.0, 1.0]:
					_box(root, Vector3(length * 0.2, 0.15, beam * 0.9), Vector3(-length * 0.75, 0, side * beam * 0.95), _glow(Color(1.0, 0.35, 0.1), 0.8))
			"comm dish":
				_cyl(root, beam * 0.25, 0.15, Vector3(-length * 0.35, tall * 0.9, beam * 0.2), _mat(trim.lightened(0.3), 0.3, 0.9))
			"dorsal crane":
				_box(root, Vector3(length * 0.25, 0.4, 0.4), Vector3(-length * 0.55, tall * 0.9, 0), _mat(Color(0.9, 0.7, 0.1), 0.6, 0.5))
			_:
				_box(root, Vector3(length * 0.06, tall * 0.5, beam * 0.4), Vector3(-length * 0.62, tall * 0.7, 0), _mat(trim, 0.6, 0.5))
	# A docking light at the nose, so each berth glows its faction's colour.
	var light := OmniLight3D.new()
	light.light_color = lamp
	light.light_energy = 3.0
	light.omni_range = 30.0
	light.position = Vector3(2.0, tall, 0)
	root.add_child(light)
	return root


static func _mat(colour: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = roughness
	m.metallic = metallic
	return m


static func _glow(colour: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.emission_enabled = true
	m.emission = colour
	m.emission_energy_multiplier = energy
	return m


static func _box(root: Node3D, size: Vector3, pos: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	_add(root, mesh, pos, material, Vector3.ZERO)


static func _cyl(root: Node3D, radius: float, length: float, pos: Vector3, material: Material) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	_add(root, mesh, pos, material, Vector3(0, 0, PI * 0.5))


static func _capsule(root: Node3D, radius: float, length: float, pos: Vector3, material: Material) -> void:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = length
	_add(root, mesh, pos, material, Vector3(0, 0, PI * 0.5))


static func _add(root: Node3D, mesh: Mesh, pos: Vector3, material: Material, rot: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	mi.rotation = rot
	mi.layers = HULL_LAYER
	root.add_child(mi)
