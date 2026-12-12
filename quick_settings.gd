extends Control

signal adjustment_requested(property: String, direction: int)
signal lens_confirmed(lens_id: String)

const CameraMenu := preload("res://camera_menu.gd")
const LensCatalog := preload("res://lens_catalog.gd")
const ROWS := [
	["exposure_mode", "focus_mode"],
	["denominator", "focus_distance"],
	["aperture", "lens"],
	["iso", "focal_length"],
	["metering_mode", "photo_size"],
	["grid", "histogram", "zebras", "zebra_threshold"],
]
const INK := Color("#edf4f5")
const MUTED := Color("#a6b9be")
const CYAN := Color("#98e0eb")
const AMBER := Color("#f1ba70")

var values: Callable
var available: Callable
var describe: Callable
var selected := Vector2i.ZERO
var editing := false
var current_lens := LensCatalog.DEFAULT
var lens_choice := ""
var tiles: Dictionary[String, Button] = {}
var readings: Dictionary[String, Label] = {}
var descriptions: Dictionary[String, Label] = {}
var detail_value: Label
var detail_help: Label
var shortcuts: Label
var fine_controls: HBoxContainer

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	var left := _edge_column(PRESET_TOP_LEFT, 12, 154)
	var right := _edge_column(PRESET_TOP_RIGHT, -154, -12)
	var lower := VBoxContainer.new()
	add_child(lower)
	lower.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	lower.offset_left = 12
	lower.offset_right = -12
	lower.offset_bottom = -12
	lower.grow_vertical = GROW_DIRECTION_BEGIN
	lower.add_theme_constant_override("separation", 5)
	_build_detail(lower)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 5)
	lower.add_child(bottom)
	for row in ROWS.size():
		for column in ROWS[row].size():
			var field: String = ROWS[row][column]
			var parent: Container = bottom if row == ROWS.size() - 1 else (left if column == 0 else right)
			_build_tile(parent, field, Vector2i(column, row))
	hide()

func _edge_column(preset: int, start: int, end: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(preset)
	column.offset_top = 12
	column.offset_left = start
	column.offset_right = end
	column.add_theme_constant_override("separation", 5)
	return column

func _build_tile(parent: Container, field: String, position: Vector2i) -> void:
	var button := Button.new()
	button.custom_minimum_size.y = 44
	button.size_flags_horizontal = SIZE_EXPAND_FILL
	button.focus_mode = FOCUS_NONE
	button.toggle_mode = true
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_stylebox_override("normal", _surface(Color("#101e25e6"), Color("#54717a"), 1))
	button.add_theme_stylebox_override("hover", _surface(Color("#213843f2"), CYAN, 1))
	button.add_theme_stylebox_override("pressed", _surface(Color("#20404bee"), CYAN, 2))
	button.pressed.connect(_click_tile.bind(position))
	parent.add_child(button)
	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 0)
	button.add_child(column)
	column.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	column.offset_left = 10
	column.offset_right = -10
	descriptions[field] = _label(column, CameraMenu.ENTRIES[field][0], 12, MUTED)
	readings[field] = _label(column, "", 15, INK)
	readings[field].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tiles[field] = button

func _build_detail(parent: VBoxContainer) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _surface(Color("#101d24ed"), Color("#4f7179"), 1, 8))
	parent.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	column.add_child(bar)
	detail_value = _label(bar, "", 16, INK)
	detail_value.size_flags_horizontal = SIZE_EXPAND_FILL
	detail_value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	fine_controls = HBoxContainer.new()
	bar.add_child(fine_controls)
	for direction in [-1, 1]:
		var button := Button.new()
		button.text = "−" if direction == -1 else "+"
		button.custom_minimum_size.x = 35
		button.focus_mode = FOCUS_NONE
		button.pressed.connect(adjust.bind(direction))
		fine_controls.add_child(button)
	var footer := HBoxContainer.new()
	column.add_child(footer)
	detail_help = _label(footer, "", 12, MUTED)
	detail_help.size_flags_horizontal = SIZE_EXPAND_FILL
	detail_help.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	shortcuts = _label(footer, "", 12, CYAN)

func current_property() -> String:
	return ROWS[selected.y][selected.x]

func select_field(field: String) -> void:
	for row in ROWS.size():
		var column: int = ROWS[row].find(field)
		if column >= 0:
			_select(Vector2i(column, row))
			refresh()
			return

func select_relative(direction: int) -> void:
	var row := selected.y
	var column := selected.x + direction
	if column < 0:
		row = posmod(row - 1, ROWS.size())
		column = ROWS[row].size() - 1
	elif column >= ROWS[row].size():
		row = posmod(row + 1, ROWS.size())
		column = 0
	_select(Vector2i(column, row))
	refresh()

func adjust(direction: int) -> void:
	var field := current_property()
	if not available.call(field):
		return
	if field == "lens":
		var lenses := LensCatalog.MODELS.keys()
		var starting_lens := current_lens if lens_choice.is_empty() else lens_choice
		lens_choice = lenses[clampi(lenses.find(starting_lens) + direction, 0, lenses.size() - 1)]
		editing = true
		refresh()
	else:
		adjustment_requested.emit(field, direction)

func navigate(direction: Vector2i) -> void:
	if editing:
		adjust(direction.x if direction.x != 0 else -direction.y)
		return
	var column: int = selected.x
	var row := clampi(selected.y + direction.y, 0, ROWS.size() - 1)
	if row != selected.y:
		var lane: float = float(column) / (ROWS[selected.y].size() - 1)
		column = roundi(lane * (ROWS[row].size() - 1))
	selected = Vector2i(clampi(column + direction.x, 0, ROWS[row].size() - 1), row)
	refresh()

func confirm() -> void:
	if editing:
		var confirmed_lens := lens_choice
		back()
		if not confirmed_lens.is_empty() and confirmed_lens != current_lens:
			lens_confirmed.emit(confirmed_lens)
		return
	var field := current_property()
	if available.call(field):
		if field in CameraMenu.SWITCHES:
			adjustment_requested.emit(field, 0)
			return
		editing = true
		if field == "lens":
			lens_choice = current_lens
	refresh()

func back() -> bool:
	if not editing:
		return false
	editing = false
	lens_choice = ""
	refresh()
	return true

func refresh() -> void:
	var current := current_property()
	var enabled: bool = available.call(current)
	for field in tiles:
		var tile := tiles[field]
		var value := _display_value(field)
		var highlighted := field == current
		tile.set_pressed_no_signal(highlighted)
		readings[field].text = _tile_value(field, value)
		readings[field].add_theme_color_override("font_color", INK if available.call(field) else MUTED)
		descriptions[field].add_theme_color_override("font_color", (AMBER if editing else CYAN) if highlighted else MUTED)
		tile.tooltip_text = value
	var label: String = CameraMenu.ENTRIES[current][0]
	detail_value.text = "%s  ·  %s" % [label, _display_value(current)]
	if not lens_choice.is_empty():
		var model: Dictionary = LensCatalog.MODELS[lens_choice]
		detail_help.text = "f/%s–%s  ·  最近对焦 %.2f m" % [model.open.x, model.closed.x, model.focus]
	else:
		detail_help.text = describe.call(current)
	fine_controls.visible = editing
	if not lens_choice.is_empty():
		shortcuts.text = "A/D 选镜  空格确认  Esc 取消"
	elif enabled:
		shortcuts.text = "W/S 选择  A/D %s  Q 关闭" % ("选镜" if current == "lens" else "调整")
	else:
		shortcuts.text = "W/S 选择  Q 关闭"

func _display_value(field: String) -> String:
	if field == "lens" and not lens_choice.is_empty():
		return LensCatalog.MODELS[lens_choice].name
	return values.call(field)

func _tile_value(field: String, value: String) -> String:
	match field:
		"lens":
			return value.trim_prefix("EF ").get_slice(" USM", 0)
		"photo_size":
			return value.get_slice(" · ", 0)
		_:
			return value

func _click_tile(position: Vector2i) -> void:
	if selected != position:
		_select(position)
	confirm()

func _select(position: Vector2i) -> void:
	selected = position
	editing = false
	lens_choice = ""

func _label(parent: Container, caption: String, height: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", height)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _surface(fill: Color, border: Color, width: int, padding := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(5)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, padding)
	return style
