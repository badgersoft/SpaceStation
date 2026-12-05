class_name SimPlace
extends RefCounted
## A room, shop, bar, corridor or home on the station.

var id: String
var name: String
var kind: String
var district: String
var owner: String = ""
## What a visitor can do here: drink, eat, shop, socialise, reflect, wander
var aff: Array = []
var open_from: float = 0.0
var open_to: float = 0.0
var needs_staff: bool = false
var good: String = ""
var price: int = 0
var cap: int = 0
var stock: int = 0
var till: int = 0
## What is written on the door today. Empty means business as usual.
var sign_text: String = ""
## Fact ids a careful visitor can discover here.
var clues: Array = []
var flags: Dictionary = {}


func is_home() -> bool:
	return kind == "home"
