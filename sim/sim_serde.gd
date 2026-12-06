class_name SimSerde
## Copies an object's script variables to and from a plain Dictionary.
## Variables whose names start with an underscore are treated as transient.


static func to_dict(o: Object) -> Dictionary:
	var d := {}
	for p in o.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var key: String = p.name
		if key.begins_with("_"):
			continue
		var v = o.get(key)
		if v is Array or v is Dictionary:
			v = v.duplicate(true)
		d[key] = v
	return d


static func from_dict(o: Object, d: Dictionary) -> void:
	for key in d:
		if not (key in o):
			continue
		var cur = o.get(key)
		if cur is Array:
			(cur as Array).assign(d[key])
		else:
			o.set(key, d[key])
