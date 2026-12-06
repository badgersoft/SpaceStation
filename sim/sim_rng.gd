class_name SimRng
extends RefCounted
## The one source of randomness for the simulation. Seeded and saved with the
## world so a run can be replayed exactly. Presentation code must never draw
## from it; use hash01() there instead.

var _r := RandomNumberGenerator.new()


func _init(seed_value: int = 0) -> void:
	_r.seed = seed_value


func f() -> float:
	return _r.randf()


func range_f(a: float, b: float) -> float:
	return _r.randf_range(a, b)


## Inclusive at both ends.
func range_i(a: int, b: int) -> int:
	return _r.randi_range(a, b)


func chance(p: float) -> bool:
	return _r.randf() < p


func pick(arr: Array) -> Variant:
	if arr.is_empty():
		return null
	return arr[_r.randi_range(0, arr.size() - 1)]


## Index chosen in proportion to `weights`; -1 when nothing has weight.
func weighted(weights: Array) -> int:
	var total := 0.0
	for x in weights:
		total += maxf(0.0, x)
	if total <= 0.0:
		return -1
	var roll := _r.randf() * total
	for i in weights.size():
		roll -= maxf(0.0, weights[i])
		if roll < 0.0:
			return i
	return weights.size() - 1


func shuffled(arr: Array) -> Array:
	var out := arr.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j := _r.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out


func get_state() -> String:
	return str(_r.state)


func set_state(s: String) -> void:
	_r.state = s.to_int()


## Stable 0..1 value from text. Does not touch the simulation stream.
static func hash01(text: String) -> float:
	# String.hash() barely moves when only the last characters change, so the
	# bits are stirred before use. Without this, "pod 1" and "pod 2" land on
	# almost the same value.
	var h := text.hash()
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = ((h ^ (h >> 16)) * 0x45d9f3b) & 0xFFFFFFFF
	h = h ^ (h >> 16)
	return float(h) / 4294967296.0
