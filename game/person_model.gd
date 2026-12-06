class_name PersonModel
extends Node3D
## The body of one person: the rigged base worker, resized and recoloured, with
## a standing, walking and running gait. It knows nothing about the simulation;
## NpcAvatar tells it how fast it is moving.

const MODEL := "res://assets/people/worker/worker.glb"
const RUN_CLIP := "res://assets/people/worker/worker_run.glb"
const SHADER := "res://game/shaders/person.gdshader"
## The model's own height, and the ground speeds its clips were made for.
const MODEL_HEIGHT := 1.8
const WALK_SPEED := 1.45
const RUN_SPEED := 3.8
## Faster than this and a walk turns into a run.
const RUN_FROM := 2.5
const BLEND := 0.25

## Skin colour by species, and how much of the human skin it replaces.
const SPECIES_SKIN := {
	"human": [Color(1, 1, 1), 0.0],
	"tessari": [Color(0.42, 0.66, 1.0), 0.8],
	"orrun": [Color(0.55, 0.57, 0.6), 0.85],
	"vey": [Color(1.0, 0.72, 0.25), 0.7],
	"chassis": [Color(0.78, 0.84, 0.9), 1.0],
}

static var _gaits: AnimationLibrary

var _player: AnimationPlayer
var _gait := ""


## Null if the model is not in the project, so the caller can fall back.
static func create(height: float, build: float, suit: Color, species: String, who: String) -> PersonModel:
	var scene := load(MODEL) as PackedScene
	if scene == null:
		return null
	var body := scene.instantiate() as Node3D
	var person := PersonModel.new()
	var tall := height / MODEL_HEIGHT
	body.scale = Vector3(tall * build, tall, tall * build)
	person.add_child(body)

	var look: Array = SPECIES_SKIN.get(species, SPECIES_SKIN.human)
	# People are not all one colour: from pale to deep brown, by person.
	var tone := Color(1, 1, 1).lerp(Color(0.42, 0.3, 0.24), SimRng.hash01(who + "skin") ** 1.5)
	for node in body.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		for i in part.mesh.get_surface_count():
			var painted := part.mesh.surface_get_material(i) as BaseMaterial3D
			if painted == null:
				continue
			var m := ShaderMaterial.new()
			m.shader = load(SHADER)
			m.set_shader_parameter("albedo_map", painted.albedo_texture)
			m.set_shader_parameter("normal_map", painted.normal_texture)
			m.set_shader_parameter("surface_map", painted.roughness_texture)
			m.set_shader_parameter("emission_map", painted.emission_texture)
			m.set_shader_parameter("suit", suit)
			m.set_shader_parameter("skin_tone", tone)
			m.set_shader_parameter("species", look[0])
			m.set_shader_parameter("species_share", look[1])
			part.set_surface_override_material(i, m)

	person._player = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if person._player:
		person._player.add_animation_library("gait", _library())
		person.move(0.0)
		# Nobody breathes or steps in time with anybody else.
		person._player.seek(SimRng.hash01(who + "step") * 3.0, true)
	return person


## Call every frame with the ground speed in metres a second.
func move(speed: float) -> void:
	if _player == null:
		return
	var gait := "idle"
	var rate := 1.0
	if speed >= RUN_FROM:
		gait = "run"
		rate = speed / RUN_SPEED
	elif speed > 0.05:
		gait = "walk"
		rate = speed / WALK_SPEED
	if gait != _gait:
		_gait = gait
		_player.play("gait/" + gait, BLEND)
	_player.speed_scale = rate


static func _library() -> AnimationLibrary:
	if _gaits == null:
		_gaits = AnimationLibrary.new()
		var walk := _clip(MODEL)
		var run := _clip(RUN_CLIP)
		if walk:
			_gaits.add_animation("walk", walk)
			_gaits.add_animation("idle", _standing(walk))
		if run:
			_gaits.add_animation("run", run)
	return _gaits


## The one clip in a model file, set to loop.
static func _clip(path: String) -> Animation:
	var scene := load(path) as PackedScene
	if scene == null:
		return null
	var holder := scene.instantiate()
	var player := holder.find_child("AnimationPlayer", true, false) as AnimationPlayer
	var clip: Animation = null
	if player and not player.get_animation_list().is_empty():
		clip = player.get_animation(player.get_animation_list()[0]).duplicate(true)
		clip.loop_mode = Animation.LOOP_LINEAR
	holder.free()
	return clip


## A standing pose made from a walk: each bone's average over the stride, which
## cancels the swing of the arms and legs, with slow breathing in the spine.
static func _standing(walk: Animation) -> Animation:
	var stand := Animation.new()
	stand.length = 3.2
	stand.loop_mode = Animation.LOOP_LINEAR
	for t in walk.get_track_count():
		var keys := walk.track_get_key_count(t)
		if keys == 0:
			continue
		var kind := walk.track_get_type(t)
		var path := walk.track_get_path(t)
		if kind == Animation.TYPE_ROTATION_3D:
			var first: Quaternion = walk.track_get_key_value(t, 0)
			var sum := Vector4.ZERO
			for k in keys:
				var q: Quaternion = walk.track_get_key_value(t, k)
				if q.dot(first) < 0.0:
					q = -q
				sum += Vector4(q.x, q.y, q.z, q.w)
			sum = sum.normalized()
			var mean := Quaternion(sum.x, sum.y, sum.z, sum.w)
			var track := stand.add_track(Animation.TYPE_ROTATION_3D)
			stand.track_set_path(track, path)
			var breath := Quaternion(Vector3.RIGHT, 0.022) if str(path).contains("Spine") else Quaternion.IDENTITY
			stand.rotation_track_insert_key(track, 0.0, mean)
			stand.rotation_track_insert_key(track, stand.length * 0.5, mean * breath)
			stand.rotation_track_insert_key(track, stand.length, mean)
		elif kind == Animation.TYPE_POSITION_3D:
			var total := Vector3.ZERO
			for k in keys:
				total += walk.track_get_key_value(t, k)
			var track := stand.add_track(Animation.TYPE_POSITION_3D)
			stand.track_set_path(track, path)
			stand.position_track_insert_key(track, 0.0, total / keys)
	return stand
