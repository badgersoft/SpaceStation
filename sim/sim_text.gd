class_name SimText
## Tiny template filler: replaces {key} with vars[key].


static func fill(template: String, vars: Dictionary) -> String:
	var out := template
	for key in vars:
		out = out.replace("{%s}" % key, str(vars[key]))
	return out


## Picks a variant deterministically from `salt`, without using the sim RNG.
static func variant(options: Array, salt: String) -> String:
	if options.is_empty():
		return ""
	return options[int(SimRng.hash01(salt) * options.size()) % options.size()]


## Upper-cases the first letter only. (String.capitalize() title-cases every word.)
static func cap(text: String) -> String:
	return text.left(1).to_upper() + text.substr(1)
