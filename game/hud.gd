class_name Hud
extends CanvasLayer
## Everything the visitor reads: the clock, the room's running commentary, the
## inspector for whatever they are looking at, and the journal.

var _clock: Label
var _ticker: RichTextLabel
var _prompt: Label
var _inspector: PanelContainer
var _inspector_text: RichTextLabel
var _journal: PanelContainer
var _journal_text: RichTextLabel
var _help: Label
var _lines: Array[String] = []


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_clock = _label(root, 22, Color(0.75, 0.95, 1.0))
	_clock.position = Vector2(24, 18)

	_ticker = RichTextLabel.new()
	_ticker.bbcode_enabled = true
	_ticker.scroll_active = false
	_ticker.fit_content = true
	_ticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ticker.add_theme_font_size_override("normal_font_size", 17)
	_ticker.add_theme_constant_override("outline_size", 6)
	_ticker.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_ticker.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_ticker.position = Vector2(24, -210)
	_ticker.size = Vector2(760, 190)
	_ticker.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(_ticker)

	var dot := ColorRect.new()
	dot.color = Color(1, 1, 1, 0.7)
	dot.size = Vector2(4, 4)
	dot.set_anchors_preset(Control.PRESET_CENTER)
	dot.position = Vector2(-2, -2)
	root.add_child(dot)

	_prompt = _label(root, 20, Color(1.0, 0.9, 0.5))
	_prompt.set_anchors_preset(Control.PRESET_CENTER)
	_prompt.position = Vector2(-300, 36)
	_prompt.size = Vector2(600, 30)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_help = _label(root, 15, Color(1, 1, 1, 0.55))
	_help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_help.position = Vector2(-520, -34)
	_help.size = Vector2(500, 24)
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_help.text = "WASD walk · Shift run · E read · Tab journal · Esc free the mouse"

	_inspector = _panel(root, Color(0.03, 0.04, 0.07, 0.9), Color(0.3, 0.9, 1.0, 0.7))
	_inspector.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_inspector.offset_left = -470
	_inspector.offset_right = -20
	_inspector.offset_top = 70
	_inspector.offset_bottom = -70
	_inspector_text = _rich(_inspector, 16)
	_inspector.visible = false

	_journal = _panel(root, Color(0.02, 0.03, 0.05, 0.94), Color(1.0, 0.25, 0.65, 0.7))
	_journal.set_anchors_preset(Control.PRESET_FULL_RECT)
	_journal.offset_left = 120
	_journal.offset_right = -120
	_journal.offset_top = 60
	_journal.offset_bottom = -60
	_journal_text = _rich(_journal, 17)
	_journal.visible = false


func _label(parent: Control, size: int, colour: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _panel(parent: Control, fill: Color, edge: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", style)
	parent.add_child(p)
	return p


func _rich(parent: Control, size: int) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_font_size_override("bold_font_size", size)
	parent.add_child(r)
	return r


func set_clock(text: String) -> void:
	_clock.text = text


func set_prompt(text: String) -> void:
	_prompt.text = text


func say(text: String, colour: String = "#d8e6f0") -> void:
	_lines.append("[color=%s]%s[/color]" % [colour, text])
	while _lines.size() > 7:
		_lines.pop_front()
	_ticker.text = "\n".join(PackedStringArray(_lines))


func show_inspector(bbcode: String) -> void:
	_inspector_text.text = bbcode
	_inspector.visible = true


func hide_inspector() -> void:
	_inspector.visible = false


func inspector_open() -> bool:
	return _inspector.visible


func toggle_journal(bbcode: String) -> bool:
	_journal.visible = not _journal.visible
	if _journal.visible:
		_journal_text.text = bbcode
	return _journal.visible


func journal_open() -> bool:
	return _journal.visible
