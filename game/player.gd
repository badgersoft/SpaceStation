class_name Visitor
extends CharacterBody3D
## The visitor: a pair of eyes at head height. No body in the world, no part in
## the simulation. Walks, looks, and reads what is there to be read.

signal focused(target: Dictionary)
signal interacted(target: Dictionary)

const WALK := 3.6
const RUN := 7.0
const REACH := 4.5
const EYE := 1.66

var camera: Camera3D
var _yaw := 0.0
var _pitch := 0.0
var _focus: Dictionary = {}
var enabled := true


func _ready() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.75
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position.y = 0.875
	add_child(cs)
	camera = Camera3D.new()
	camera.position.y = EYE
	camera.fov = 78.0
	camera.near = 0.08
	camera.far = 900.0
	add_child(camera)
	camera.make_current()


func look(yaw: float, pitch: float = 0.0) -> void:
	_yaw = yaw
	_pitch = pitch
	rotation.y = _yaw
	camera.rotation.x = _pitch


func _unhandled_input(event: InputEvent) -> void:
	if not enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_yaw -= event.relative.x * 0.0024
		_pitch = clampf(_pitch - event.relative.y * 0.0024, -1.45, 1.45)
		rotation.y = _yaw
		camera.rotation.x = _pitch
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event.is_action_pressed("interact") and not _focus.is_empty():
		interacted.emit(_focus)


func _physics_process(delta: float) -> void:
	var move := Vector2.ZERO
	if enabled:
		move = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var speed := RUN if Input.is_action_pressed("run") else WALK
	var dir := (transform.basis * Vector3(move.x, 0, move.y)).normalized()
	velocity.x = move_toward(velocity.x, dir.x * speed, 40.0 * delta)
	velocity.z = move_toward(velocity.z, dir.z * speed, 40.0 * delta)
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	move_and_slide()
	_update_focus()


func _update_focus() -> void:
	var from := camera.global_position
	var to := from - camera.global_transform.basis.z * REACH
	var query := PhysicsRayQueryParameters3D.create(from, to, 1 | StationBuilder.INTERACT_LAYER, [get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var found: Dictionary = {}
	if not hit.is_empty():
		var node: Object = hit.collider
		for key in ["npc", "clue", "item", "home"]:
			if node.has_meta(key):
				found = {"kind": key, "id": node.get_meta(key)}
	if found != _focus:
		_focus = found
		focused.emit(_focus)
