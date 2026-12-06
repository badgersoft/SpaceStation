class_name NpcAvatar
extends StaticBody3D
## The visible body of one simulated person. It holds no opinions: it reads the
## character's state each frame and walks to wherever the simulation says they are.
##
## The body is the rigged base worker (PersonModel), resized by species and
## recoloured per person. If that model is missing, a capsule with a head
## stands in.

const SPECIES_TINT := {
	"human": Color(0.85, 0.62, 0.48), "tessari": Color(0.55, 0.75, 0.95), "orrun": Color(0.45, 0.47, 0.5),
	"vey": Color(0.95, 0.7, 0.25), "chassis": Color(0.75, 0.78, 0.8),
}
const SPECIES_HEIGHT := {"human": 1.72, "tessari": 1.98, "orrun": 1.78, "vey": 1.3, "chassis": 1.8}
const SPECIES_GIRTH := {"human": 0.24, "tessari": 0.2, "orrun": 0.34, "vey": 0.2, "chassis": 0.26}

var character: SimCharacter
var world: SimWorld
var layout: StationLayout
var seconds_per_tick := 4.0

var _route := PackedVector3Array()
var _at_place := ""
var _target_place := ""
var _body: MeshInstance3D
var _model: PersonModel
var _label: Label3D
var _height := 1.72


func setup(c: SimCharacter, w: SimWorld, lay: StationLayout) -> void:
	character = c
	world = w
	layout = lay
	collision_layer = StationBuilder.INTERACT_LAYER
	collision_mask = 0
	set_meta("npc", c.id)
	_height = SPECIES_HEIGHT.get(c.species, 1.72) * (0.94 + 0.12 * SimRng.hash01(c.id + "h"))
	var girth: float = SPECIES_GIRTH.get(c.species, 0.24)

	# Named residents wear a colour of their own; passers-through wear grey.
	var suit := Color.from_hsv(SimRng.hash01(c.id + "hue"), 0.42 if c.deep else 0.1, 1.0 if c.deep else 0.62)
	_model = PersonModel.create(_height, clampf(girth / 0.24, 0.88, 1.3), suit, c.species, c.id)
	if _model:
		add_child(_model)
	else:
		_stand_in(c, girth)

	var shape := CapsuleShape3D.new()
	shape.radius = girth + 0.08
	shape.height = _height
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = _height * 0.5
	add_child(cs)

	_label = Label3D.new()
	_label.text = c.name if c.deep else c.given
	_label.font_size = 40
	_label.pixel_size = 0.0035
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = Color(1, 1, 1, 0.9) if c.deep else Color(0.7, 0.7, 0.7, 0.7)
	_label.position.y = _height + 0.28
	_label.visibility_range_end = 14.0
	add_child(_label)

	_at_place = _sim_place()
	_target_place = _at_place
	position = layout.spot(_at_place, c.id)


## A capsule and a head, for when the model is not there.
func _stand_in(c: SimCharacter, girth: float) -> void:
	var tint: Color = SPECIES_TINT.get(c.species, Color.WHITE)
	var cloth := Color.from_hsv(SimRng.hash01(c.id + "hue"), 0.45, 0.5 if c.deep else 0.28)
	var capsule := CapsuleMesh.new()
	capsule.radius = girth
	capsule.height = _height - 0.26
	_body = MeshInstance3D.new()
	_body.mesh = capsule
	_body.material_override = _mat(cloth)
	_body.position.y = (_height - 0.26) * 0.5
	add_child(_body)
	var head := SphereMesh.new()
	head.radius = 0.13 if c.species != "vey" else 0.16
	head.height = head.radius * 2.0
	var head_mi := MeshInstance3D.new()
	head_mi.mesh = head
	head_mi.material_override = _mat(tint)
	head_mi.position.y = _height - 0.13
	add_child(head_mi)
	if c.species == "tessari" or c.species == "chassis":
		# Tessari freckles and a Chassis status light both glow.
		var mark := MeshInstance3D.new()
		var dot := SphereMesh.new()
		dot.radius = 0.035
		dot.height = 0.07
		mark.mesh = dot
		var glow := StandardMaterial3D.new()
		glow.emission_enabled = true
		glow.emission = Color(0.4, 1.0, 0.9) if c.species == "tessari" else Color(1.0, 0.5, 0.2)
		glow.emission_energy_multiplier = 4.0
		mark.material_override = glow
		mark.position = Vector3(0, _height - 0.12, 0.12)
		add_child(mark)


func _mat(colour: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = colour
	m.roughness = 0.8
	return m


## Where the simulation has this person: their place, or where they are headed.
func _sim_place() -> String:
	var id := character.loc if character.loc != "" else character.dest
	return id if layout.spaces.has(id) else character.home


func _process(delta: float) -> void:
	if not character.active:
		queue_free()
		return
	var want := _sim_place()
	if want != _target_place:
		_target_place = want
		var spot := layout.spot(want, "%s%d" % [character.id, character.act_started])
		_route = layout.path(position, _at_place, spot, want)
	var pace := 0.0
	if not _route.is_empty():
		var target := _route[0]
		var to := target - position
		to.y = 0
		var remaining := to.length()
		for i in range(1, _route.size()):
			remaining += _route[i - 1].distance_to(_route[i])
		# Hurry if the simulation is already ahead of the walk, but stay on foot.
		var time_left := maxf(1.0, (character.act_until - world.tick) * seconds_per_tick) if character.act == "travel" else 6.0
		var speed := clampf(remaining / time_left, 1.3, 5.0)
		pace = speed
		var step := speed * delta
		if to.length() <= step:
			position = Vector3(target.x, 0, target.z)
			_route.remove_at(0)
			if _route.is_empty():
				_at_place = _target_place
		else:
			position += to.normalized() * step
			rotation.y = lerp_angle(rotation.y, atan2(to.x, to.z), minf(1.0, delta * 8.0))
			_at_place = layout.place_at(position) if layout.place_at(position) != "" else _at_place

	if _model:
		_model.move(pace)

	# Sleepers lie down; everyone else stands.
	var lying := character.act == "sleep" and _route.is_empty()
	var tilt := -PI * 0.5 if lying else 0.0
	rotation.x = lerp_angle(rotation.x, tilt, minf(1.0, delta * 4.0))
	position.y = lerpf(position.y, 0.55 if lying else 0.0, minf(1.0, delta * 4.0))
