class_name OnlineNarrator
extends Node
## Optional: asks a language model to rewrite a narrator line with more voice.
## Off by default. The game is complete without it, and every call falls back
## to the offline line on any failure, so nothing ever waits on the network.
##
## The model is given only facts the simulation has already decided (see
## Narrator.grounding) and is told to add none of its own. Results are cached
## by event, so a line is paid for once.
##
## Configure in user://narration.cfg:
##
##   [online]
##   enabled=true
##   endpoint="https://api.anthropic.com/v1/messages"
##   model="claude-opus-5-5"
##
## The key is read from the ANTHROPIC_API_KEY environment variable and is never
## written to disk. A browser build must not hold a key at all: point
## `endpoint` at your own server, which adds the key and forwards the request.

const CONFIG_PATH := "user://narration.cfg"
const CACHE_PATH := "user://narration_cache.json"
const API_VERSION := "2026-10-21"
const SYSTEM_PROMPT := "You write single lines for the public log of Vesper Anchorage, a deep-space station: " \
	+ "dry, observant, a little noir, like a local reporter who has seen everything. You are given the facts of one event as JSON. " \
	+ "Rewrite the 'plain' line in that voice, in one or two sentences. Use only the names and facts given. " \
	+ "Do not invent people, places, motives or outcomes. Reply with the line alone."

var enabled := false
var endpoint := "https://api.anthropic.com/v1/messages"
var model := "claude-opus-5-5"
var _key := ""
var _cache: Dictionary = {}
var _offline: Narrator
var _busy := false
var _queue: Array = []


func setup(offline: Narrator) -> void:
	_offline = offline
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		enabled = cfg.get_value("online", "enabled", false)
		endpoint = cfg.get_value("online", "endpoint", endpoint)
		model = cfg.get_value("online", "model", model)
	_key = OS.get_environment("ANTHROPIC_API_KEY")
	if enabled and _key == "" and endpoint.contains("api.anthropic.com"):
		push_warning("Online narration is enabled but ANTHROPIC_API_KEY is not set; staying offline.")
		enabled = false
	if FileAccess.file_exists(CACHE_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(CACHE_PATH))
		if parsed is Dictionary:
			_cache = parsed


## Returns a line immediately (cached, or the offline one). If a better line can
## be fetched, `on_ready` is called with it later.
func line(e: Dictionary, on_ready: Callable = Callable()) -> String:
	var plain := _offline.line(e)
	var key := "%d:%d" % [_offline.w.seed_value, e.n]
	if _cache.has(key):
		return _cache[key]
	if enabled and on_ready.is_valid() and e.sal >= 0.6:
		_queue.append({"key": key, "grounding": _offline.grounding(e), "on_ready": on_ready})
		_pump()
	return plain


func _pump() -> void:
	if _busy or _queue.is_empty():
		return
	_busy = true
	var job: Dictionary = _queue.pop_front()
	var http := HTTPRequest.new()
	http.timeout = 30.0
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json", "anthropic-version: %s" % API_VERSION,
		"anthropic-beta: server-side-fallback-2026-07-01"])
	if _key != "":
		headers.append("x-api-key: %s" % _key)
	var body := {
		"model": model,
		"max_tokens": 2000,
		"system": SYSTEM_PROMPT,
		"output_config": {"effort": "low"},
		"fallbacks": "default",
		"messages": [{"role": "user", "content": JSON.stringify(job.grounding)}],
	}
	http.request_completed.connect(_on_done.bind(http, job))
	if http.request(endpoint, headers, HTTPClient.METHOD_POST, JSON.stringify(body)) != OK:
		_finish(http)


func _on_done(result: int, code: int, _headers: PackedStringArray, raw: PackedByteArray, http: HTTPRequest, job: Dictionary) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		var reply = JSON.parse_string(raw.get_string_from_utf8())
		# A refusal or a cut-off reply is not a line; keep the offline one.
		if reply is Dictionary and reply.get("stop_reason", "") == "end_turn":
			var text := ""
			for block in reply.get("content", []):
				if block.get("type", "") == "text":
					text += block.text
			text = text.strip_edges()
			if text != "":
				_cache[job.key] = text
				_save_cache()
				job.on_ready.call(text)
	elif code == 401 or code == 403:
		push_warning("Online narration was refused (HTTP %d); staying offline for this session." % code)
		enabled = false
		_queue.clear()
	_finish(http)


func _finish(http: HTTPRequest) -> void:
	http.queue_free()
	_busy = false
	_pump()


func _save_cache() -> void:
	var f := FileAccess.open(CACHE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(_cache))
