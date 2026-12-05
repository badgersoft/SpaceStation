class_name SimCharacter
extends RefCounted
## One person on the station. Pure state; the systems do the thinking.

const PRONOUNS := [["she", "her", "her"], ["he", "him", "his"], ["they", "them", "their"]]

var id: String
var name: String
var given: String
var species: String
var age: int
var pronoun: int = 2
## Deep characters run the full social simulation. The rest are background
## residents and ship visitors: they live by the same clock but keep no secrets.
var deep: bool = true
var active: bool = true
## Set for visitors; they leave when this ship does.
var ship: String = ""

var job_place: String = ""
var job_title: String = ""
var shift_start: int = 8
var shift_len: int = 8
var wage: int = 0
var social_job: bool = false
var home: String = ""

## bold, warm, honest, orderly, curious: each 0..1
var traits: Dictionary = {}
## rest, food, social, calm, purpose: each 0..1, where 1 is fully satisfied
var needs: Dictionary = {}
var money: int = 0
var goal: String = ""
var bio: String = ""

## other id -> {aff -1..1, trust 0..1, fam 0..1, rom 0..1, tags []}
var rel: Dictionary = {}
## fact id -> {t, src, how}
var know: Dictionary = {}
var secret: String = ""
var memories: Array = []
## place id -> visits, so people grow regular haunts
var haunts: Dictionary = {}
var flags: Dictionary = {}

var loc: String = ""
var from_place: String = ""
var dest: String = ""
var act: String = "idle"
var act_started: int = 0
var act_until: int = 0
var pending: Dictionary = {}


func they() -> String:
	return PRONOUNS[pronoun][0]


func them() -> String:
	return PRONOUNS[pronoun][1]


func their() -> String:
	return PRONOUNS[pronoun][2]


func awake() -> bool:
	return active and act != "sleep"


func has_tag(other: String, tag: String) -> bool:
	return rel.has(other) and tag in rel[other].tags


func tagged(tag: String) -> Array:
	var out := []
	for other in rel:
		if tag in rel[other].tags:
			out.append(other)
	return out


func single() -> bool:
	return tagged("partner").is_empty()


## 0..1 summary of how this person is doing.
func mood() -> float:
	return clampf(needs.calm * 0.4 + needs.social * 0.2 + needs.purpose * 0.2 + needs.rest * 0.1 + needs.food * 0.1, 0.0, 1.0)
