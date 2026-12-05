class_name SimShip
extends RefCounted
## A visiting ship: a sim entity that carries cargo, strangers and news, plus
## the design spec the renderer assembles a hull from.

var id: String
var name: String
var faction: String
var faction_name: String
var cls: String
## hull, length, engines, pods, palette, modules, wear: read by the hull builder
var spec: Dictionary = {}
var cargo: Dictionary = {}
var arrive: int = 0
var depart: int = 0
## inbound, holding, docked, departed
var state: String = "inbound"
var bay: int = -1
var visitors: Array = []
var news: String = ""
