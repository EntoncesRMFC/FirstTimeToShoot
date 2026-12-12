extends PanelContainer

signal adjustment_requested(property: String, direction: int)
signal close_requested

const PAGES := [
	["曝光", ["exposure_mode", "denominator", "aperture", "iso", "metering_mode"]],
	["对焦", ["focus_mode", "focus_distance", "focal_length", "lens"]],
	["显示", ["zebras", "histogram", "grid", "zebra_threshold"]],
	["拍摄", ["photo_size"]]
]
const ENTRIES := {
	"exposure_mode": ["曝光挡位", "切换 P、Av、Tv 或 M 挡。"],
	"denominator": ["快门速度", "用短快门凝固动作，用长快门保留运动拖影。"],
	"aperture": ["光圈", "f 值越小，光圈越大，景深越浅。"],
	"iso": ["感光度", "提高 ISO 可以提亮照片，也会放大噪点。"],
	"metering_mode": ["测光模式", "选择用全画面、中央区域或所选点计算曝光。"],
	"focus_mode": ["对焦模式", "选择单次锁焦、连续对焦或手动调焦。"],
	"focus_distance": ["对焦距离", "在 MF 模式下改变焦平面与相机的距离。"],
	"focal_length": ["焦距", "改变取景范围，同一机位下长焦会截取更窄的画面。"],
	"lens": ["更换镜头", "切换 EF 镜头，焦段、光圈和最近对焦距离会同步变化。"],
	"zebras": ["高光斑马纹", "标记接近溢出的亮部。"],
	"zebra_threshold": ["斑马纹阈值", "任一颜色通道达到这个预览亮度时显示条纹。"],
	"histogram": ["亮度直方图", "显示预览亮度的分布。左边是阴影，右边是高光。"],
	"grid": ["构图网格", "在取景画面上显示三分线。"],
	"photo_size": ["照片像素", "选择拍摄和保存 PNG 使用的像素尺寸。各档均为 3:2。"]
}
const SWITCHES := ["zebras", "histogram", "grid"]
const INK := Color("#eff4f6")
const MUTED := Color("#9caeba")
const BLUE := Color("#78c8ff")
const ROW_COUNT := 5

var page := 0
var row := 0
var editing := ""
var values: Callable
var available: Callable
var tabs: Array[Button]
var row_buttons: Array[Button]
var row_titles: Array[Label]
var row_values: Array[Label]
var detail: VBoxContainer
var list: VBoxContainer
var detail_title: Label
var detail_value: Label
var help: Label
var shortcuts: Label

func _ready() -> void:
	custom_minimum_size.x = 474
	size_flags_horizontal = SIZE_SHRINK_CENTER
	size_flags_vertical = SIZE_SHRINK_CENTER
	add_theme_stylebox_override("panel", _box(Color("#111b23"), Color("#476071"), 11, 14))
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	column.add_child(bar)
	for index in PAGES.size():
		var tab := _button(bar, PAGES[index][0], _select_page.bind(index))
		tab.size_flags_horizontal = SIZE_EXPAND_FILL
		tabs.append(tab)
	var exit := _button(bar, "关闭", func(): close_requested.emit(), 66)
	exit.tooltip_text = "退出相机菜单 · Esc"

	list = VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	column.add_child(list)
	for index in ROW_COUNT:
		var button := _button(list, "", _select_row.bind(index))
		button.add_theme_stylebox_override("normal", _box(Color("#1b2932"), Color("#253843"), 4))
		button.add_theme_stylebox_override("hover", _box(Color("#233946"), Color("#3d6680"), 4))
		button.add_theme_stylebox_override("pressed", _box(Color("#224e6d"), BLUE, 4))
		button.toggle_mode = true
		var labels := HBoxContainer.new()
		labels.mouse_filter = MOUSE_FILTER_IGNORE
		button.add_child(labels)
		labels.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		labels.offset_left = 12
		labels.offset_right = -12
		var name := _label(labels, 15, INK)
		name.size_flags_horizontal = SIZE_EXPAND_FILL
		var value := _label(labels, 15, BLUE)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row_buttons.append(button)
		row_titles.append(name)
		row_values.append(value)

	detail = VBoxContainer.new()
	detail.add_theme_constant_override("separation", 7)
	detail.custom_minimum_size.y = 118
	column.add_child(detail)
	detail_title = _label(detail, 17, INK)
	detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var controls := HBoxContainer.new()
	detail.add_child(controls)
	_button(controls, "−", step.bind(-1), 46)
	detail_value = _label(controls, 31, BLUE)
	detail_value.size_flags_horizontal = SIZE_EXPAND_FILL
	detail_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_button(controls, "+", step.bind(1), 46)
	_button(detail, "SET  完成", confirm)
	help = _label(column, 13, INK)
	shortcuts = _label(column, 12, MUTED)

func refresh() -> void:
	var entries: Array = PAGES[page][1]
	for index in tabs.size():
		tabs[index].modulate = BLUE if index == page else INK
	list.visible = editing.is_empty()
	detail.visible = not list.visible
	if list.visible:
		for index in ROW_COUNT:
			var button := row_buttons[index]
			button.visible = index < entries.size()
			if not button.visible:
				continue
			var property: String = entries[index]
			var value: String = values.call(property)
			row_titles[index].text = ENTRIES[property][0]
			row_values[index].text = value
			row_values[index].add_theme_color_override("font_color", BLUE if available.call(property) else MUTED)
			button.accessibility_name = "%s %s" % [ENTRIES[property][0], value]
			button.set_pressed_no_signal(index == row)
		shortcuts.text = "‹ › 切分类     ↑ ↓ / 滚轮选项     SET 确认"
	else:
		detail_title.text = ENTRIES[editing][0]
		detail_value.text = values.call(editing)
		detail_value.add_theme_font_size_override("font_size", 18 if editing in ["lens", "photo_size"] else 31)
		shortcuts.text = "‹ › 或滚轮调整     SET 完成     Esc 返回"
	var property := current_property() if editing.is_empty() else editing
	help.text = ENTRIES[property][1]
	if property in ["denominator", "aperture"] and not available.call(property):
		help.text = "当前曝光挡位会自动设置此参数。"

func current_property() -> String:
	return PAGES[page][1][row]

func lateral(direction: int) -> void:
	if editing.is_empty():
		_select_page(posmod(page + direction, PAGES.size()))
	else:
		step(direction)

func step(direction: int) -> void:
	if editing.is_empty():
		var entries: Array = PAGES[page][1]
		row = clampi(row + direction, 0, entries.size() - 1)
		refresh()
	else:
		adjustment_requested.emit(editing, direction)

func confirm() -> void:
	if not editing.is_empty():
		back()
		return
	var property := current_property()
	if not available.call(property):
		return
	if property in SWITCHES:
		adjustment_requested.emit(property, 0)
	else:
		_edit(property)

func back() -> bool:
	if editing.is_empty():
		return false
	editing = ""
	refresh()
	return true

func _edit(property: String) -> void:
	if available.call(property):
		editing = property
		refresh()

func _select_page(index: int) -> void:
	if page != index:
		page = index
		row = 0
	editing = ""
	refresh()

func _select_row(index: int) -> void:
	row = index
	refresh()

func _button(parent: Control, caption: String, action: Callable, width := 0) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(width, 31)
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _label(parent: Control, pixels: int, color: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _box(fill: Color, border: Color, radius: int, inset := 4) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, inset)
	return style
