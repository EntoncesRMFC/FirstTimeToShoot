extends Control

const CameraSettings := preload("res://camera_settings.gd")
const LensCatalog := preload("res://lens_catalog.gd")
const LightMeter := preload("res://light_meter.gd")
const PhotoWorld := preload("res://photo_world.gd")
const ViewfinderGrid := preload("res://viewfinder_grid.gd")
const Develop := preload("res://develop.gdshader")
const LiveExposure := preload("res://live_exposure.gdshader")
const CameraMenu := preload("res://camera_menu.gd")
const CameraDial := preload("res://camera_dial.gd")
const Histogram := preload("res://viewfinder_histogram.gd")
const ReviewPhoto := preload("res://review_photo.gd")
const QuickSettings := preload("res://quick_settings.gd")
const FirstPersonCamera := preload("res://first_person_camera.gd")

const FRAME: Vector2i = CameraSettings.PHOTO_SIZES[0]
const INK := Color("#edf4f5")
const SUBTLE := Color("#9daeb2")
const ACCENT := Color("#a0e5ef")
const BASE := Color("#0d1518")
const PANEL := Color("#131e22")
const BORDER := Color("#2b3d42")
const LCD := Color("#0a1113")
const PARAMETERS := ["denominator", "aperture", "iso"]
const PARAMETER_NAMES := {
	"denominator": "快门",
	"aperture": "光圈",
	"iso": "ISO"
}
const MAX_PHOTOS := 18
const CAPTURE_SAMPLE_PIXELS := 96000000
const ALBUM_PIXELS := 96000000
const PHOTO_FOLDER := "照片"
const METER_INTERVAL := 0.18
const FRAME_CENTER := Vector2(0.5, 0.5)
const ZOOM_DRAG_TRAVEL := 260.0
const ZOOM_NUDGE_TRAVEL := 12.0
const ZOOM_NUDGE_DURATION := 0.14
const MENU_DIRECTIONS := {
	KEY_UP: Vector2i.UP, KEY_DOWN: Vector2i.DOWN,
	KEY_LEFT: Vector2i.LEFT, KEY_RIGHT: Vector2i.RIGHT
}
const EXPOSURE_HINTS := [
	"程序自动 · 相机设置光圈与快门",
	"光圈优先 · 相机设置快门速度",
	"快门优先 · 相机设置光圈",
	"手动曝光 · 自选光圈与快门"
]
static var menu_stops := {
	"exposure_mode": CameraSettings.Exposure.values(),
	"metering_mode": CameraSettings.Metering.values(),
	"focus_mode": CameraSettings.Focus.values(),
	"denominator": CameraSettings.SPEEDS,
	"iso": CameraSettings.SENSITIVITIES,
	"lens": LensCatalog.MODELS.keys(),
	"photo_size": CameraSettings.PHOTO_SIZES
}

var settings := CameraSettings.new()
var world := PhotoWorld.new()
var view := SubViewport.new()
var meter := LightMeter.new()
var still_view := SubViewport.new()
var still_camera := Camera3D.new()
var printer := SubViewport.new()
var darkroom := ColorRect.new()
var screen := TextureRect.new()
var first_person := FirstPersonCamera.new()
var grid := ViewfinderGrid.new()
var develop_material := ShaderMaterial.new()
var live_material := ShaderMaterial.new()

var mode_teaching := true
var photography_mode := false
var mode_switching := false
var busy := false
var turning := false
var aim := FRAME_CENTER
var focus_locked := false
var focus_too_close := false
var focus_target_distance := 0.0
var meter_frame: Image
var meter_pose := Transform3D.IDENTITY
var meter_fov := 0.0
var metered_ev := 0.0
var meter_wait := 0.0
var meter_pending := false
var meter_revision := 0
var preview_pose := Transform3D.IDENTITY
var preview_optics := Vector3.ZERO
var photos: Array[Dictionary] = []
var photo_sequence := 0
var review_index := 0
var compare_index := 0
var is_comparing := false
var is_zoomed: bool:
	get:
		return left_photo.is_zoomed() or (is_comparing and right_photo.is_zoomed())
var parameter_buttons: Dictionary[String, Button] = {}
var parameter_values: Dictionary[String, Label] = {}
var parameter_captions: Dictionary[String, Label] = {}
var exposure_buttons: Array[Button] = []
var workspace_buttons: Array[Button] = []
var live_area: Control
var status_deck: PanelContainer
var camera_controls: HBoxContainer
var camera_mode_button: Button
var capture_status: HBoxContainer
var review_status: HBoxContainer
var location_menu: OptionButton
var exposure_label: Label
var exposure_meter: Control
var exposure_offset := 0.0
var focal_value: Label
var focus_label: Label
var quick_panel: QuickSettings
var quick_button: Button
var lens_button: Button
var menu_overlay: ColorRect
var camera_menu: CameraMenu
var menu_button: Button
var set_button: Button
var nav_left: Button
var nav_right: Button
var live_button: Button
var display_button: Button
var dial_panel: PanelContainer
var dial: HBoxContainer
var dial_wheel: CameraDial
var dial_label: Label
var dial_minus: Button
var dial_plus: Button
var zoom_tween: Tween
var zoom_target := 0.0
var reset_button: Button
var hint: Label
var guide_box: PanelContainer
var guide_title: Label
var guide_text: Label
var example_buttons: Array[Button] = []
var take_button: Button
var album_button: Button
var review: ColorRect
var review_layout: MarginContainer
var empty_review: Label
var review_title: Label
var review_pick: OptionButton
var compare_pick: OptionButton
var compare_button: Button
var zoom_button: Button
var save_button: Button
var review_count: Label
var primary_frame: AspectRatioContainer
var compare_panel: AspectRatioContainer
var left_photo: ReviewPhoto
var right_photo: ReviewPhoto
var left_info: Label
var right_info: Label
var histogram := Histogram.new()
var histogram_enabled := true
var zebras_enabled := false
var zebra_threshold := 95
var hdr_capture := false

func _ready() -> void:
	theme = _theme()
	_prepare_rendering()
	_build_studio()
	_update_lcd_tools()
	_open_location(0)
	_apply_example("a")
	_set_photography_mode(false)

func _prepare_rendering() -> void:
	hdr_capture = RenderingServer.get_current_rendering_method() != "gl_compatibility"
	view.size = FRAME
	view.own_world_3d = true
	view.use_hdr_2d = hdr_capture
	view.msaa_3d = Viewport.MSAA_2X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	view.add_child(world)
	meter.world_3d = view.find_world_3d()
	meter.use_hdr_2d = hdr_capture
	add_child(meter)
	meter.camera.cull_mask = world.camera.cull_mask & ~PhotoWorld.OPTICS_MASK
	still_view.world_3d = view.find_world_3d()
	still_view.use_hdr_2d = hdr_capture
	still_view.size = Vector2i(2, 2)
	still_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(still_view)
	still_view.add_child(still_camera)
	still_camera.current = true
	printer.size = FRAME
	printer.disable_3d = true
	printer.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(printer)
	darkroom.size = Vector2(FRAME)
	develop_material.shader = Develop
	develop_material.set_shader_parameter("linear_capture", hdr_capture)
	darkroom.material = develop_material
	printer.add_child(darkroom)

func _build_studio() -> void:
	var background := ColorRect.new()
	background.color = BASE
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)
	var margin := _margin(background, 18, 10)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var layout := _vbox(margin, 6)
	_build_header(layout)
	_build_lesson(layout)

	var display := _vbox(layout, 6)
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var surround := ColorRect.new()
	surround.color = LCD
	live_area = surround
	live_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	live_area.clip_contents = true
	display.add_child(live_area)
	_build_viewfinder()
	_build_quick_settings()
	_build_camera_menu()

	status_deck = PanelContainer.new()
	var strip := StyleBoxFlat.new()
	strip.bg_color = PANEL
	strip.border_color = BORDER
	strip.border_width_top = 1
	strip.border_width_bottom = 1
	status_deck.add_theme_stylebox_override("panel", strip)
	status_deck.custom_minimum_size.y = 45
	display.add_child(status_deck)
	var status_inset := _margin(status_deck, 12, 2)
	_build_capture_status(status_inset)
	_build_review(status_inset)
	_build_camera_buttons(layout)
	hint = _label(layout, "", 12, SUBTLE)

func _build_header(layout: Control) -> void:
	var header := _hbox(layout, 10)
	var brand := _label(header, "取景室", 22, INK)
	brand.custom_minimum_size.x = 91
	location_menu = OptionButton.new()
	location_menu.custom_minimum_size = Vector2(184, 36)
	for location in PhotoWorld.LOCATIONS:
		location_menu.add_item(location.title)
	location_menu.item_selected.connect(_select_location)
	header.add_child(location_menu)
	var mode_group := ButtonGroup.new()
	workspace_buttons = [
		_button(header, "教学模式", func(): _set_mode(true), 100),
		_button(header, "自由模式", func(): _set_mode(false), 100)
	]
	for button in workspace_buttons:
		button.toggle_mode = true
		button.button_group = mode_group
	workspace_buttons[0].button_pressed = true
	_spacer(header)
	camera_mode_button = _button(header, "", _toggle_photography_mode, 170)
	camera_mode_button.focus_mode = Control.FOCUS_NONE

func _build_viewfinder() -> void:
	var aspect := AspectRatioContainer.new()
	aspect.ratio = float(FRAME.x) / FRAME.y
	live_area.add_child(aspect)
	aspect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	aspect.add_child(screen)
	screen.texture = view.get_texture()
	live_material.shader = LiveExposure
	live_material.set_shader_parameter("linear_capture", hdr_capture)
	screen.material = live_material
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.stretch_mode = TextureRect.STRETCH_SCALE
	screen.mouse_default_cursor_shape = Control.CURSOR_CROSS
	screen.gui_input.connect(_point_viewfinder)
	first_person.inspection_changed.connect(_update_target)
	screen.add_child(first_person)
	first_person.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(grid)
	grid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(histogram)
	histogram.mouse_filter = Control.MOUSE_FILTER_IGNORE
	histogram.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	histogram.offset_left = -166
	histogram.offset_right = -12
	histogram.offset_top = 12
	histogram.offset_bottom = 76
	histogram.hide()

func _build_quick_settings() -> void:
	quick_panel = QuickSettings.new()
	quick_panel.values = _camera_menu_value
	quick_panel.available = _camera_menu_available
	quick_panel.describe = _quick_setting_help
	quick_panel.adjustment_requested.connect(_adjust_camera_menu)
	quick_panel.lens_confirmed.connect(_change_quick_lens)
	screen.add_child(quick_panel)
	quick_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _build_camera_menu() -> void:
	menu_overlay = ColorRect.new()
	menu_overlay.color = Color("#0a12197d")
	live_area.add_child(menu_overlay)
	menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	camera_menu = CameraMenu.new()
	camera_menu.values = _camera_menu_value
	camera_menu.available = _camera_menu_available
	camera_menu.adjustment_requested.connect(_adjust_camera_menu)
	camera_menu.close_requested.connect(_close_camera_menu)
	center.add_child(camera_menu)
	menu_overlay.hide()

func _build_camera_buttons(parent: Control) -> void:
	var controls := _hbox(parent, 6)
	camera_controls = controls
	lens_button = _button(controls, "", _open_quick_settings.bind("lens"), 148)
	lens_button.add_theme_font_size_override("font_size", 12)
	lens_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	dial_panel = _panel(controls, PANEL, 5)
	var zoom_controls := _hbox(_margin(dial_panel, 5, 2), 5)
	dial = _hbox(zoom_controls, 2)
	dial_minus = _button(dial, "−", _turn_dial.bind(-1))
	dial_wheel = CameraDial.new()
	dial.add_child(dial_wheel)
	dial_wheel.stepped.connect(_turn_dial)
	dial_wheel.dragged.connect(_drag_zoom)
	dial_plus = _button(dial, "+", _turn_dial.bind(1))
	dial_minus.accessibility_name = "向左转动拨轮"
	dial_plus.accessibility_name = "向右转动拨轮"
	for button in [dial_minus, dial_plus]:
		button.custom_minimum_size.y = 31
	dial_label = _label(zoom_controls, "", 12, SUBTLE)
	dial_label.custom_minimum_size.x = 113
	_spacer(controls)

	menu_button = _button(controls, "MENU", _toggle_camera_menu)
	menu_button.toggle_mode = true
	menu_button.tooltip_text = "相机菜单 · M"
	quick_button = _button(controls, "Q", _handle_q, 38)
	quick_button.accessibility_name = "Q 快速设置"
	quick_button.toggle_mode = true
	quick_button.tooltip_text = "快速设置 · Q"
	var navigation := _hbox(controls, 2)
	nav_left = _button(navigation, "‹", _lateral_control.bind(-1), 35)
	nav_left.accessibility_name = "向左"
	set_button = _button(navigation, "SET", _set_control)
	set_button.accessibility_name = "SET 确认"
	set_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_right = _button(navigation, "›", _lateral_control.bind(1), 35)
	nav_right.accessibility_name = "向右"
	live_button = _button(controls, "LV", _show_live_view, 43)
	live_button.tooltip_text = "返回实时取景 · L"
	reset_button = _button(controls, "回位", _reset_view)
	reset_button.tooltip_text = "回到当前场景的起始机位"
	album_button = _button(controls, "回放", _toggle_review, 68)
	display_button = _button(controls, "DISP", _toggle_histogram, 56)
	display_button.toggle_mode = true
	display_button.tooltip_text = "切换亮度直方图 · I"
	take_button = _button(controls, "拍摄", _take_photo, 70)
	take_button.custom_minimum_size.y = 38
	_style_shutter(take_button)
	take_button.tooltip_text = "空格 · 拍摄"

func _build_lesson(parent: Control) -> void:
	guide_box = _panel(parent, PANEL, 4)
	var guidance := _hbox(_margin(guide_box, 9, 1), 10)
	guide_title = _label(guidance, "", 13, ACCENT)
	guide_text = _label(guidance, "", 12, SUBTLE)
	guide_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var examples := _hbox(guidance, 4)
	for key in ["a", "b"]:
		var example := _button(examples, "设为 " + key.to_upper(), _apply_example.bind(key))
		example.custom_minimum_size.y = 27
		example.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		example.tooltip_text = "安装练习镜头，切到 M 挡并应用参数"
		example_buttons.append(example)

func _build_exposure_modes(parent: Control) -> void:
	var group := ButtonGroup.new()
	var pad := _hbox(parent, 2)
	_label(pad, "挡位", 12, SUBTLE)
	for mode in CameraSettings.EXPOSURE_NAMES.size():
		var button := _button(pad, CameraSettings.EXPOSURE_NAMES[mode], _open_quick_settings.bind("exposure_mode"), 29)
		_style_readout(button)
		button.add_theme_font_size_override("font_size", 15)
		button.toggle_mode = true
		button.button_group = group
		button.tooltip_text = EXPOSURE_HINTS[mode]
		exposure_buttons.append(button)

func _build_capture_status(parent: Control) -> void:
	capture_status = _hbox(parent, 10)
	_build_exposure_modes(capture_status)
	capture_status.add_child(VSeparator.new())
	for property in PARAMETERS:
		var button := _button(capture_status, "", _open_quick_settings.bind(property), 125 if property != "iso" else 91)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_readout(button)
		var labels := _hbox(button, 8)
		labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
		labels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		labels.alignment = BoxContainer.ALIGNMENT_CENTER
		var caption := _label(labels, "", 12, SUBTLE)
		var value := _label(labels, "", 16, INK)
		for readout in [caption, value]:
			readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
			readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		parameter_buttons[property] = button
		parameter_values[property] = value
		parameter_captions[property] = caption

	capture_status.add_child(VSeparator.new())
	var focal := _hbox(capture_status, 6)
	_label(focal, "焦距", 12, SUBTLE)
	focal_value = _label(focal, "", 15, INK)
	focal_value.custom_minimum_size.x = 73
	capture_status.add_child(VSeparator.new())
	exposure_label = _label(capture_status, "", 12, ACCENT)
	exposure_label.custom_minimum_size.x = 91
	exposure_meter = Control.new()
	exposure_meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	exposure_meter.custom_minimum_size.x = 100
	exposure_meter.draw.connect(_draw_exposure_scale)
	capture_status.add_child(exposure_meter)
	capture_status.add_child(VSeparator.new())
	focus_label = _label(capture_status, "", 13, INK)
	focus_label.custom_minimum_size.x = 132
	focus_label.mouse_filter = Control.MOUSE_FILTER_PASS

func _draw_exposure_scale() -> void:
	var left := 5.0
	var right := exposure_meter.size.x - left
	var track_y := roundf(exposure_meter.size.y * 0.5) - 3.0
	exposure_meter.draw_line(Vector2(left, track_y), Vector2(right, track_y), Color("#61777e"), 1.0, true)
	for index in range(7):
		var x := lerpf(left, right, index / 6.0)
		var height := 7.0 if index == 3 else 4.0
		exposure_meter.draw_line(Vector2(x, track_y), Vector2(x, track_y + height), SUBTLE, 1.3, true)
	var marker := lerpf(left, right, inverse_lerp(-3.0, 3.0, clampf(exposure_offset, -3.0, 3.0)))
	exposure_meter.draw_circle(Vector2(marker, track_y), 2.8, ACCENT)

func _build_review(status_deck: Control) -> void:
	review_status = _hbox(status_deck, 8)
	review_status.hide()
	review_title = _label(review_status, "照片回放", 16, INK)
	review_title.mouse_filter = Control.MOUSE_FILTER_PASS
	review_count = _label(review_status, "", 12, SUBTLE)
	_spacer(review_status)
	zoom_button = _button(review_status, "中心放大", _toggle_zoom, 96)
	compare_button = _button(review_status, "A/B 对比", _toggle_comparison, 96)
	save_button = _button(review_status, "保存 PNG", _save_current, 96)
	save_button.tooltip_text = "保存到程序目录下的「照片」文件夹。并排时保存左侧照片。"

	review = ColorRect.new()
	review.color = LCD
	live_area.add_child(review)
	review.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	review.hide()
	review_layout = _margin(review, 9, 1)
	review_layout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	empty_review = _label(review, "暂无照片", 19, SUBTLE)
	empty_review.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_review.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty_review.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var display := _hbox(review_layout, 12)
	primary_frame = _photo_frame(display)
	var main_panel := _vbox(primary_frame, 5)
	review_pick = _photo_picker(main_panel, _choose_review)
	left_photo = _photo_view(main_panel)
	left_info = _label(main_panel, "", 13, SUBTLE)
	left_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	compare_panel = _photo_frame(display)
	var comparison := _vbox(compare_panel, 5)
	compare_pick = _photo_picker(comparison, _choose_comparison)
	right_photo = _photo_view(comparison)
	right_info = _label(comparison, "", 13, SUBTLE)
	right_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _photo_frame(parent: Control) -> AspectRatioContainer:
	var frame := AspectRatioContainer.new()
	frame.ratio = 1.2
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(frame)
	return frame

func _photo_picker(parent: Control, callback: Callable) -> OptionButton:
	var menu := OptionButton.new()
	menu.custom_minimum_size = Vector2(236, 32)
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.item_selected.connect(callback)
	parent.add_child(menu)
	return menu

func _photo_view(parent: Control) -> ReviewPhoto:
	var target := ReviewPhoto.new()
	target.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	target.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	target.size_flags_vertical = Control.SIZE_EXPAND_FILL
	target.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	target.zoom_changed.connect(_update_review_zoom)
	parent.add_child(target)
	return target

func _select_location(index: int) -> void:
	if busy or review.visible:
		return
	var place: Dictionary = PhotoWorld.LOCATIONS[index]
	if not place.has("asset") or world.has_prepared_stage(index):
		_open_location(index)
		return
	var path: String = place.asset
	if ResourceLoader.load_threaded_request(path, "PackedScene", true) != OK:
		_open_location(index)
		return
	busy = true
	turning = false
	_stop_zoom()
	_sync_camera_controls()
	hint.text = "载入中 · " + str(place.title)
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var packed := ResourceLoader.load_threaded_get(path) as PackedScene
	busy = false
	if packed:
		_open_location(index, packed)
	else:
		location_menu.select(world.index)
		_sync_camera_controls()
		hint.text = "场景载入失败，请重试。"

func _open_location(index: int, packed: PackedScene = null) -> void:
	if busy or review.visible:
		return
	world.select(index, packed)
	location_menu.select(index)
	var place: Dictionary = PhotoWorld.LOCATIONS[index]
	location_menu.tooltip_text = place.condition
	guide_title.text = place.lesson
	guide_text.text = str(place.guide).replace("\n", " ")
	_reset_view()

func _set_mode(teaching: bool) -> void:
	mode_teaching = teaching
	guide_box.visible = mode_teaching and photography_mode

func _toggle_photography_mode() -> void:
	if busy or mode_switching:
		return
	if review.visible:
		_close_album()
	var raise_camera := not photography_mode
	mode_switching = true
	turning = false
	_stop_zoom()
	if raise_camera:
		first_person.cancel_inspection(0.24)
	else:
		first_person.set_lift(1.0)
		_set_photography_mode(false)
	_sync_camera_controls()
	var target_lift := 1.0 if raise_camera else 0.0
	var motion := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	motion.tween_method(first_person.set_lift, first_person.lift, target_lift, 0.24)
	motion.finished.connect(func():
		mode_switching = false
		if raise_camera:
			_set_photography_mode(true)
		else:
			_sync_camera_controls())

func _set_photography_mode(active: bool) -> void:
	photography_mode = active
	live_material.set_shader_parameter("taking_photos", active)
	_invalidate_meter_sample()
	preview_optics = Vector3.ZERO
	if active:
		aim = FRAME_CENTER
		focus_locked = false
		focus_too_close = false
		world.camera.cull_mask |= PhotoWorld.OPTICS_MASK
		screen.material = live_material
	else:
		_close_quick_settings()
		_close_camera_menu()
		world.camera.cull_mask &= ~PhotoWorld.OPTICS_MASK
		world.camera.fov = FirstPersonCamera.WALK_FOV
		screen.material = live_material if hdr_capture else null
	_sync_mode_layout()
	_update_lcd_tools()
	_apply_metering()
	_update_target()
	_restart_preview()

func _sync_mode_layout() -> void:
	var reviewing := review.visible
	guide_box.visible = mode_teaching and photography_mode
	status_deck.visible = photography_mode or reviewing
	camera_controls.visible = photography_mode or reviewing
	capture_status.visible = photography_mode and not reviewing
	grid.visible = photography_mode
	first_person.present(not photography_mode and not reviewing)
	camera_mode_button.text = "放下相机 · Caps Lock" if photography_mode else "举起相机 · Caps Lock"

func _select_exposure(mode: int) -> void:
	if busy or review.visible:
		return
	settings.exposure_mode = mode
	_apply_metering()

func _change_quick_lens(id: String) -> void:
	if busy or mode_switching or review.visible or not photography_mode or id == settings.lens:
		return
	mode_switching = true
	turning = false
	_stop_zoom()
	first_person.set_lift(1.0)
	_set_photography_mode(false)
	var span: Vector2i = LensCatalog.MODELS[id].focal
	first_person.change_lens(id, clampf(settings.focal_length, span.x, span.y))
	_update_target()
	await first_person.lens_change_finished
	mode_switching = false
	_select_option("lens", id)

func _select_option(property: String, value: Variant) -> void:
	if busy or review.visible or _is_automatic(property):
		return
	if property == "focal_length" or property == "lens":
		_stop_zoom()
	var refresh_focus := property == "lens" and (focus_locked or focus_too_close)
	settings.set(property, value)
	match property:
		"lens":
			focus_locked = false
			focus_too_close = false
			_invalidate_meter_sample()
		"focal_length":
			_invalidate_meter_sample()
		"focus_mode":
			focus_locked = false
			focus_too_close = false
			if settings.focus_mode == CameraSettings.Focus.CONTINUOUS:
				_focus_on_aim()
	_apply_metering()
	if refresh_focus:
		_focus_on_aim()
	_update_target()

func _invalidate_meter_sample() -> void:
	meter_frame = null
	meter_revision += 1
	meter_wait = 0.0

func _apply_example(key: String) -> void:
	if busy or review.visible:
		return
	_stop_zoom()
	var place: Dictionary = PhotoWorld.LOCATIONS[world.index]
	var values: Array = place[key]
	var previous_lens := settings.lens
	var previous_focal := settings.focal_length
	settings.exposure_mode = CameraSettings.Exposure.MANUAL
	settings.lens = place.get("lens", LensCatalog.DEFAULT)
	settings.focal_length = values[3] if values.size() > 3 else 35
	settings.aperture = values[0]
	settings.denominator = values[1]
	settings.iso = values[2]
	if previous_lens != settings.lens or previous_focal != settings.focal_length:
		focus_locked = false
		focus_too_close = false
		_invalidate_meter_sample()
	quick_panel.select_field(place.get("parameter", "exposure_mode"))
	_apply_metering()
	_update_target()

func _reset_view() -> void:
	if busy or review.visible:
		return
	_stop_zoom()
	world.reset_view()
	if settings.focus_mode != CameraSettings.Focus.MANUAL:
		settings.focus_distance = PhotoWorld.LOCATIONS[world.index].initial_focus
	aim = FRAME_CENTER
	focus_locked = false
	focus_too_close = false
	_invalidate_meter_sample()
	_apply_metering()
	_update_target()
	_restart_preview()

func _apply_metering() -> void:
	var place: Dictionary = PhotoWorld.LOCATIONS[world.index]
	metered_ev = place.ev
	if meter_frame != null and not meter_frame.is_empty():
		var point := FRAME_CENTER if settings.focus_mode == CameraSettings.Focus.MANUAL and settings.metering_mode != CameraSettings.Metering.SPOT else aim
		var brightness := LightMeter.luminance(meter_frame, settings.metering_mode, point)
		var reference: float = place.meter_reference if hdr_capture else place.meter_reference_compat
		metered_ev += log(brightness / reference) / log(2.0)
	settings.apply_auto_exposure(metered_ev)
	_update_camera()

func _sample_live_meter() -> void:
	meter_pending = true
	var revision := meter_revision
	var pose := world.camera.global_transform
	var fov := world.camera.fov
	var sample := await meter.sample(world.camera)
	meter_pending = false
	if not busy and not review.visible and revision == meter_revision and sample != null and not sample.is_empty():
		meter_frame = sample
		meter_pose = pose
		meter_fov = fov
		_apply_metering()

func _meter_is_current() -> bool:
	return not world.is_animated() and meter_frame != null and meter_pose == world.camera.global_transform and meter_fov == world.camera.fov

func _restart_preview() -> void:
	preview_pose = world.camera.global_transform
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if world.is_animated() else SubViewport.UPDATE_ONCE

func _request_preview() -> void:
	if not busy and not review.visible and not world.is_animated():
		view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _update_view_optics() -> void:
	if not photography_mode:
		return
	var optics := Vector3(settings.focal_length, settings.aperture, settings.focus_distance)
	if optics == preview_optics:
		return
	preview_optics = optics
	world.update_optics(settings)
	_request_preview()

func _update_camera() -> void:
	_update_view_optics()
	_update_sensor(live_material)
	if histogram_enabled and meter_frame != null and not meter_frame.is_empty():
		histogram.update_sample(meter_frame, settings.photon_exposure(PhotoWorld.LOCATIONS[world.index].ev), settings.iso_gain())
	exposure_offset = settings.exposure_offset(metered_ev)
	exposure_label.text = "曝光 %+.1f EV" % snappedf(exposure_offset, 0.1)
	exposure_meter.queue_redraw()
	_update_focus_reading()
	_sync_camera_controls()

func _update_sensor(material: ShaderMaterial) -> void:
	material.set_shader_parameter("photon_exposure", settings.photon_exposure(PhotoWorld.LOCATIONS[world.index].ev))
	material.set_shader_parameter("iso_gain", settings.iso_gain())

func _update_focus_reading() -> void:
	var mode: String = CameraSettings.FOCUS_NAMES[settings.focus_mode]
	var limit := settings.minimum_focus()
	var reading := "%s %s" % [mode, settings.focus_distance_label()]
	var tooltip := "镜头最近对焦距离 %.2f m（从相机成像平面起算）" % limit
	if focus_too_close:
		reading = "%s 过近 %.2f m" % [mode, focus_target_distance]
		tooltip += "\n主体距离 %.3f m。镜头已到最近位置，后退后可重新对焦。" % focus_target_distance
	elif focus_locked:
		reading += " 锁定"
	elif settings.focus_mode == CameraSettings.Focus.MANUAL and is_equal_approx(settings.focus_distance, limit):
		reading += " 最近"
	if focus_label.text != reading:
		focus_label.text = reading
		focus_label.add_theme_color_override("font_color", ViewfinderGrid.NEAR_WARNING if focus_too_close else INK)
	if focus_label.tooltip_text != tooltip:
		focus_label.tooltip_text = tooltip

func _sync_camera_controls() -> void:
	var scene_locked := busy or review.visible or mode_switching
	var locked := scene_locked or not photography_mode
	var settings_open := menu_overlay.visible or quick_panel.visible
	var mode := settings.exposure_mode
	focal_value.text = settings.focal_length_label()
	_sync_lens_controls(locked)
	for index in exposure_buttons.size():
		exposure_buttons[index].set_pressed_no_signal(index == mode)
		exposure_buttons[index].disabled = locked
	for button in workspace_buttons + example_buttons:
		button.disabled = scene_locked or settings_open
	location_menu.disabled = scene_locked or settings_open
	camera_mode_button.disabled = busy or mode_switching
	quick_button.disabled = locked
	menu_button.disabled = locked
	reset_button.disabled = locked or settings_open
	live_button.disabled = busy
	nav_left.disabled = busy or (review.visible and photos.size() < 2)
	nav_right.disabled = nav_left.disabled
	set_button.disabled = busy or (review.visible and photos.is_empty())
	display_button.disabled = locked or settings_open
	take_button.disabled = locked or settings_open
	take_button.tooltip_text = "空格 · 拍摄\n" + CameraSettings.photo_size_label(settings.photo_size)
	album_button.disabled = busy or settings_open
	album_button.text = "返回" if review.visible else "回放 %d" % photos.size()
	album_button.tooltip_text = "R / Esc · 返回取景" if review.visible else "R · 照片回放"
	_sync_parameter_controls(locked)
	_refresh_settings_menus()

func _sync_lens_controls(locked: bool) -> void:
	first_person.set_lens(settings.lens, settings.focal_length)
	quick_panel.current_lens = settings.lens
	var span := settings.focal_range()
	lens_button.text = "EF %d mm · 定焦" % span.x if span.x == span.y else "EF %d–%d · %s" % [span.x, span.y, settings.focal_length_label()]
	lens_button.tooltip_text = "%s\n点击更换镜头" % settings.lens_name()
	lens_button.accessibility_name = "更换镜头 · " + settings.lens_name()
	lens_button.disabled = locked

func _choices_for(property: String) -> Array:
	match property:
		"aperture":
			return settings.aperture_stops()
		"focal_length":
			return settings.focal_stops()
		_:
			return menu_stops[property]

func _is_automatic(property: String) -> bool:
	return (property == "aperture" and settings.uses_auto_aperture()) or (
		property == "denominator" and settings.uses_auto_shutter()
	)

func _parameter_text(property: String) -> String:
	match property:
		"aperture":
			return "f/%s" % str(settings.aperture)
		"denominator":
			return CameraSettings.shutter_label(settings.denominator)
		_:
			return str(settings.iso)

func _sync_parameter_controls(locked: bool) -> void:
	for property in PARAMETERS:
		var automatic := _is_automatic(property)
		var caption: String = PARAMETER_NAMES[property]
		var button := parameter_buttons[property]
		button.disabled = locked or automatic
		button.tooltip_text = caption + ("由相机自动设置" if automatic else " · 打开 Q 设置")
		parameter_captions[property].text = caption + " · 自动" if automatic else caption
		parameter_values[property].text = _parameter_text(property)
		button.accessibility_name = parameter_captions[property].text + " " + parameter_values[property].text
		parameter_values[property].add_theme_color_override("font_color", SUBTLE if automatic else INK)

	dial_panel.visible = _camera_menu_available("focal_length")
	var dial_locked := locked or not dial_panel.visible
	var menu_visible := menu_overlay.visible or quick_panel.visible
	var span := settings.focal_range()
	dial_label.text = "选择 / 调整" if menu_visible else "焦距 " + settings.focal_length_label()
	dial_minus.disabled = dial_locked or (not menu_visible and settings.focal_length == span.x)
	dial_plus.disabled = dial_locked or (not menu_visible and settings.focal_length == span.y)
	dial_wheel.set_active(not dial_locked)
	dial_wheel.continuous = not menu_visible
	dial_wheel.tooltip_text = "左右拖动拨轮，或滚动鼠标滚轮" if menu_visible else "向右拖动拉近，向左拖动拉远"
	dial_minus.tooltip_text = "向左转动拨轮" if menu_visible else "微调至更短焦距"
	dial_plus.tooltip_text = "向右转动拨轮" if menu_visible else "微调至更长焦距"

func _turn_dial(direction: int) -> void:
	if busy or review.visible:
		return
	if quick_panel.visible:
		quick_panel.navigate(Vector2i(direction, 0))
	elif menu_overlay.visible:
		camera_menu.step(direction)
	elif dial_panel.visible:
		_nudge_zoom(direction)

func _step_camera_setting(property: String, direction: int) -> void:
	if property == "focal_length":
		var stops := settings.focal_stops()
		if direction < 0:
			stops.reverse()
		for focal in stops:
			if (focal - settings.focal_length) * direction > 0.0001:
				_select_option(property, focal)
				break
		return
	var stops := _choices_for(property)
	var current := stops.find(settings.get(property))
	var step := -direction if property == "denominator" else direction
	var next := clampi(current + step, 0, stops.size() - 1)
	if next != current:
		if property == "exposure_mode":
			_select_exposure(stops[next])
		else:
			_select_option(property, stops[next])

func _drag_zoom(distance: float) -> void:
	if busy or review.visible or menu_overlay.visible or quick_panel.visible or not dial_panel.visible:
		return
	_stop_zoom()
	_apply_zoom_focal(_focal_after_travel(settings.focal_length, distance))

func _nudge_zoom(direction: int) -> void:
	var origin := zoom_target if zoom_tween and zoom_tween.is_running() else settings.focal_length
	var target := _focal_after_travel(origin, direction * ZOOM_NUDGE_TRAVEL)
	if target == origin:
		return
	_stop_zoom()
	zoom_target = target
	zoom_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	zoom_tween.tween_method(_apply_zoom_focal, settings.focal_length, target, ZOOM_NUDGE_DURATION)

func _focal_after_travel(start: float, distance: float) -> float:
	var span := settings.focal_range()
	if span.x == span.y:
		return span.x
	# Equal travel changes magnification by an equal proportion across the zoom range.
	var ratio := float(span.y) / span.x
	var position := log(start / span.x) / log(ratio)
	var next := clampf(position + distance / ZOOM_DRAG_TRAVEL, 0.0, 1.0)
	if next == 0.0:
		return span.x
	if next == 1.0:
		return span.y
	return span.x * pow(ratio, next)

func _apply_zoom_focal(value: float) -> void:
	if value == settings.focal_length:
		return
	settings.focal_length = value
	# Keep the most recent reading while discarding samples from earlier focal lengths.
	meter_revision += 1
	_apply_metering()

func _stop_zoom() -> void:
	if zoom_tween:
		zoom_tween.kill()
		zoom_tween = null

func _open_quick_settings(property := "") -> void:
	if busy or review.visible or not photography_mode:
		return
	_close_camera_menu()
	_stop_zoom()
	turning = false
	if not property.is_empty():
		quick_panel.select_field(property)
	quick_panel.show()
	quick_button.set_pressed_no_signal(true)
	_update_lcd_tools()
	_sync_camera_controls()
	_update_target()

func _handle_q() -> void:
	if quick_panel.visible:
		_close_quick_settings()
	else:
		_open_quick_settings()

func _close_quick_settings() -> void:
	if not quick_panel.visible:
		return
	quick_panel.hide()
	quick_panel.back()
	quick_button.set_pressed_no_signal(false)
	_update_lcd_tools()
	_sync_camera_controls()
	_update_target()

func _toggle_camera_menu() -> void:
	if busy or review.visible or not photography_mode:
		return
	if menu_overlay.visible:
		_close_camera_menu()
	else:
		turning = false
		_stop_zoom()
		_close_quick_settings()
		menu_overlay.show()
		menu_button.set_pressed_no_signal(true)
		_sync_camera_controls()

func _close_camera_menu() -> void:
	if menu_overlay.visible:
		camera_menu.back()
		menu_overlay.hide()
		menu_button.set_pressed_no_signal(false)
		_sync_camera_controls()

func _show_live_view() -> void:
	if review.visible:
		_close_album()
	_close_quick_settings()
	_close_camera_menu()

func _set_control() -> void:
	if quick_panel.visible:
		quick_panel.confirm()
	elif menu_overlay.visible:
		camera_menu.confirm()
	elif review.visible:
		_toggle_zoom()
	else:
		_set_aim(FRAME_CENTER)

func _lateral_control(direction: int) -> void:
	if quick_panel.visible:
		quick_panel.navigate(Vector2i(direction, 0))
	elif menu_overlay.visible:
		camera_menu.lateral(direction)
	elif review.visible and not photos.is_empty():
		_choose_review(clampi(review_index + direction, 0, photos.size() - 1))

func _camera_menu_available(property: String) -> bool:
	match property:
		"focus_distance":
			return settings.focus_mode == CameraSettings.Focus.MANUAL
		"focal_length":
			var span := settings.focal_range()
			return span.x < span.y
		_:
			return not _is_automatic(property)

func _camera_menu_value(property: String) -> String:
	if PARAMETERS.has(property):
		return "%s · 自动" % _parameter_text(property) if _is_automatic(property) else _parameter_text(property)
	match property:
		"exposure_mode":
			return CameraSettings.EXPOSURE_NAMES[settings.exposure_mode]
		"metering_mode":
			return CameraSettings.METERING_NAMES[settings.metering_mode]
		"focus_mode":
			return CameraSettings.FOCUS_NAMES[settings.focus_mode]
		"focus_distance":
			return settings.focus_distance_label() if _camera_menu_available(property) else settings.focus_distance_label() + " · 自动"
		"lens":
			return settings.lens_name()
		"focal_length":
			return settings.focal_length_label() if _camera_menu_available(property) else settings.focal_length_label() + " · 定焦"
		"photo_size":
			return CameraSettings.photo_size_label(settings.photo_size)
		"zebra_threshold":
			return "%d%%" % zebra_threshold
		"zebras":
			return "开" if zebras_enabled else "关"
		"histogram":
			return "开" if histogram_enabled else "关"
		_:
			return "开" if grid.visible_grid else "关"

func _quick_setting_help(property: String) -> String:
	match property:
		"lens":
			var stops := settings.aperture_stops()
			return "f/%s–%s  ·  最近对焦 %.2f m" % [stops.front(), stops.back(), settings.minimum_focus()]
		"focus_distance":
			var limit := "最近对焦 %.2f m" % settings.minimum_focus()
			if settings.focus_mode != CameraSettings.Focus.MANUAL:
				return "切换到 MF 后可调  ·  " + limit
			return limit
		"denominator", "aperture":
			if _is_automatic(property):
				return "当前曝光挡位由相机自动设置此项"
		"focal_length":
			if not _camera_menu_available(property):
				return "当前使用定焦镜头"
	return CameraMenu.ENTRIES[property][1]

func _adjust_camera_menu(property: String, direction: int) -> void:
	if not _camera_menu_available(property):
		return
	match property:
		"zebras":
			zebras_enabled = not zebras_enabled if direction == 0 else direction > 0
		"histogram":
			histogram_enabled = not histogram_enabled if direction == 0 else direction > 0
		"grid":
			grid.visible_grid = not grid.visible_grid if direction == 0 else direction > 0
		"zebra_threshold":
			zebra_threshold = clampi(zebra_threshold + direction * 5, 70, 100)
		"focus_distance":
			var distance := settings.focus_distance * pow(1.15, direction)
			_set_manual_focus(distance)
			_refresh_settings_menus()
			return
		_:
			_step_camera_setting(property, direction)
			return
	_update_lcd_tools()

func _toggle_histogram() -> void:
	histogram_enabled = not histogram_enabled
	_update_lcd_tools()

func _update_lcd_tools() -> void:
	grid.queue_redraw()
	display_button.set_pressed_no_signal(histogram_enabled)
	histogram.visible = photography_mode and histogram_enabled and not quick_panel.visible
	live_material.set_shader_parameter("zebras_enabled", zebras_enabled)
	live_material.set_shader_parameter("zebra_threshold", zebra_threshold * 0.01)
	if histogram_enabled and meter_frame != null and not meter_frame.is_empty():
		histogram.update_sample(meter_frame, settings.photon_exposure(PhotoWorld.LOCATIONS[world.index].ev), settings.iso_gain())
	_refresh_settings_menus()

func _refresh_settings_menus() -> void:
	if quick_panel.visible:
		quick_panel.refresh()
	if menu_overlay.visible:
		camera_menu.refresh()

func _set_manual_focus(distance: float) -> void:
	if busy or review.visible or settings.focus_mode != CameraSettings.Focus.MANUAL:
		return
	settings.focus_distance = distance
	_update_view_optics()
	_update_focus_reading()

func _focus_on_aim() -> void:
	var distance := world.focus_at(aim * Vector2(FRAME))
	focus_target_distance = distance
	var minimum := settings.minimum_focus()
	var too_close := distance < minimum and not is_equal_approx(distance, minimum)
	if too_close != focus_too_close:
		focus_too_close = too_close
		if too_close:
			focus_locked = false
		_update_target()
	settings.focus_distance = distance
	_update_view_optics()
	_update_focus_reading()

func _set_aim(point: Vector2) -> void:
	aim = point
	if settings.focus_mode != CameraSettings.Focus.MANUAL:
		_focus_on_aim()
		focus_locked = settings.focus_mode == CameraSettings.Focus.SINGLE and not focus_too_close
	_apply_metering()
	_update_target()

func _update_target() -> void:
	grid.focus_point = aim
	grid.visible_focus = settings.focus_mode != CameraSettings.Focus.MANUAL
	grid.focus_locked = focus_locked
	grid.focus_too_close = focus_too_close
	var spot := settings.metering_mode == CameraSettings.Metering.SPOT
	grid.spot_radius = LightMeter.SPOT_RADIUS if spot else 0.0
	grid.queue_redraw()

	var movement_hint := "WASD 移动  ·  Alt 飞行"
	if world.flying:
		movement_hint = "飞行中  ·  WASD 平移  ·  Shift 上升  ·  Ctrl 下降  ·  Alt 退出"
	if not photography_mode:
		if first_person.changing_lens:
			hint.text = "正在更换镜头"
		elif first_person.inspecting:
			var action := "按住 F 停在侧面  ·  Esc 回位"
			if first_person.inspection_state == FirstPersonCamera.InspectionState.HOLDING:
				action = "松开 F 回位"
			elif first_person.inspection_state == FirstPersonCamera.InspectionState.RETURNING:
				action = "正在回位"
			hint.text = "%s  ·  %s  ·  %s" % [settings.lens_name(), settings.focal_length_label(), action]
		else:
			hint.text = movement_hint + "  ·  右键拖动转向  ·  F 检视  ·  Caps Lock 举起相机"
		return
	var click_action := "左键选择对焦点" if grid.visible_focus else "Q 菜单调焦"
	if spot:
		click_action = "左键对焦并选测光点" if grid.visible_focus else "左键选测光点 · Q 菜单调焦"
	hint.text = "" if quick_panel.visible else (
		movement_hint + "  ·  空格拍摄  ·  Q 设置  ·  Caps Lock 放下相机  ·  " + click_action)

func _point_viewfinder(event: InputEvent) -> void:
	if busy or first_person.changing_lens or review.visible or menu_overlay.visible or quick_panel.visible:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			turning = event.pressed
			screen.accept_event()
		elif photography_mode and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if settings.focus_mode != CameraSettings.Focus.MANUAL or settings.metering_mode == CameraSettings.Metering.SPOT:
				var ratio: Vector2 = (event.position / screen.size).clamp(Vector2.ZERO, Vector2.ONE)
				_set_aim(ratio)
			screen.accept_event()
	elif event is InputEventMouseMotion and turning:
		world.rotate_view(event.relative)
		screen.accept_event()

func _process(delta: float) -> void:
	if busy or review.visible:
		return
	world.set_time(world.playhead + delta)
	_move_with_keyboard(delta)
	var pose := world.camera.global_transform
	var walking := pose.origin != preview_pose.origin
	if pose != preview_pose:
		preview_pose = pose
		_request_preview()
	if not photography_mode:
		if not mode_switching:
			first_person.advance(delta, walking and not world.flying)
		return
	var needs_meter := not _meter_is_current()
	if needs_meter and settings.focus_mode == CameraSettings.Focus.CONTINUOUS:
		_focus_on_aim()
	meter_wait -= delta
	if needs_meter and meter_wait <= 0.0 and not meter_pending:
		meter_wait = METER_INTERVAL
		_sample_live_meter()

func _move_with_keyboard(delta: float) -> void:
	if not get_window().has_focus():
		turning = false
		return
	if first_person.changing_lens or menu_overlay.visible or quick_panel.visible or _menu_is_open():
		return
	var movement := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	)
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	if world.flying:
		var height_direction := float(shift) - float(Input.is_physical_key_pressed(KEY_CTRL))
		if movement != Vector2.ZERO or height_direction != 0.0:
			world.fly(movement.normalized(), height_direction, delta)
	elif movement != Vector2.ZERO:
		world.walk(movement.normalized(), delta, shift)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		_input_wheel(event)
		return
	if not event is InputEventKey:
		return
	if not event.pressed:
		if event.physical_keycode == KEY_F:
			first_person.release_inspection()
		return
	if busy or mode_switching or _menu_is_open():
		return
	if event.physical_keycode == KEY_CAPSLOCK:
		if not event.echo:
			_toggle_photography_mode()
		get_viewport().set_input_as_handled()
		return
	if quick_panel.visible:
		_input_quick_settings(event)
		return
	if event.echo:
		return
	match event.physical_keycode:
		KEY_ALT:
			if not review.visible and not menu_overlay.visible:
				world.toggle_flight()
				_update_target()
				get_viewport().set_input_as_handled()
		KEY_SPACE:
			if menu_overlay.visible:
				_set_control()
				get_viewport().set_input_as_handled()
			elif not review.visible:
				_take_photo()
				get_viewport().set_input_as_handled()
		KEY_Q:
			if not review.visible:
				_handle_q()
				get_viewport().set_input_as_handled()
		KEY_F:
			if not photography_mode and not review.visible:
				first_person.press_inspection()
				get_viewport().set_input_as_handled()
		KEY_R:
			_toggle_review()
			get_viewport().set_input_as_handled()
		KEY_M:
			_toggle_camera_menu()
			get_viewport().set_input_as_handled()
		KEY_L:
			_show_live_view()
			get_viewport().set_input_as_handled()
		KEY_I:
			if photography_mode and not review.visible:
				_toggle_histogram()
				get_viewport().set_input_as_handled()
		KEY_LEFT, KEY_RIGHT:
			if menu_overlay.visible or review.visible:
				_lateral_control(-1 if event.physical_keycode == KEY_LEFT else 1)
				get_viewport().set_input_as_handled()
		KEY_UP, KEY_DOWN:
			if menu_overlay.visible:
				var down: bool = event.physical_keycode == KEY_DOWN
				_turn_dial(1 if down == camera_menu.editing.is_empty() else -1)
				get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER:
			if menu_overlay.visible:
				_set_control()
				get_viewport().set_input_as_handled()
		KEY_ESCAPE:
			if review.visible:
				_close_album()
				get_viewport().set_input_as_handled()
			elif menu_overlay.visible:
				if not camera_menu.back():
					_close_camera_menu()
				get_viewport().set_input_as_handled()
			elif first_person.inspecting:
				first_person.cancel_inspection()
				get_viewport().set_input_as_handled()

func _input_quick_settings(event: InputEventKey) -> void:
	get_viewport().set_input_as_handled()
	var key := event.physical_keycode
	if key == KEY_W or key == KEY_S:
		quick_panel.select_relative(-1 if key == KEY_W else 1)
		return
	if key == KEY_A or key == KEY_D:
		quick_panel.adjust(-1 if key == KEY_A else 1)
		return
	if MENU_DIRECTIONS.has(key):
		quick_panel.navigate(MENU_DIRECTIONS[key])
		return
	if event.echo:
		return
	match key:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			quick_panel.confirm()
		KEY_ESCAPE:
			if not quick_panel.back():
				_close_quick_settings()
		KEY_Q, KEY_L:
			_close_quick_settings()
		KEY_M:
			_toggle_camera_menu()

func _menu_is_open() -> bool:
	for menu in [location_menu, review_pick, compare_pick]:
		if menu.get_popup().visible:
			return true
	return false

func _input_wheel(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_RIGHT and not event.pressed:
		turning = false
	if busy or review.visible or not event.pressed:
		return
	if event.button_index not in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		return
	if _menu_is_open():
		return
	var over_dial := dial.is_visible_in_tree() and dial.get_global_rect().has_point(event.position)
	var over_camera_menu := menu_overlay.visible and live_area.get_global_rect().has_point(event.position)
	if not over_dial and not over_camera_menu:
		return
	var up := event.button_index == MOUSE_BUTTON_WHEEL_UP
	var menu_list := menu_overlay.visible and camera_menu.editing.is_empty()
	var direction := 1 if up != menu_list else -1
	_turn_dial(direction)
	get_viewport().set_input_as_handled()

func _take_photo() -> void:
	if busy or mode_switching or not photography_mode or review.visible or quick_panel.visible or menu_overlay.visible:
		return
	_stop_zoom()
	busy = true
	turning = false
	_close_quick_settings()
	_close_camera_menu()
	_sync_camera_controls()
	take_button.text = "拍摄中"
	if settings.focus_mode == CameraSettings.Focus.CONTINUOUS or (settings.focus_mode == CameraSettings.Focus.SINGLE and not focus_locked):
		_focus_on_aim()
	if not _meter_is_current():
		var measured := await meter.sample(world.camera)
		if measured != null and not measured.is_empty():
			meter_frame = measured
			meter_pose = world.camera.global_transform
			meter_fov = world.camera.fov
	_apply_metering()
	var output_size := settings.photo_size
	var developed := await _capture_exposure(output_size, settings.duration())
	if developed and developed.get_size() != output_size:
		developed = null
	if developed and not developed.is_empty():
		var focus_info := settings.focus_distance_label()
		if focus_too_close:
			focus_info += "（过近）"
		var info := settings.photo_info() + "\n%s   ·   %s %s   ·   %+.1f EV" % [
			CameraSettings.METERING_NAMES[settings.metering_mode], CameraSettings.FOCUS_NAMES[settings.focus_mode],
			focus_info, snappedf(settings.exposure_offset(metered_ev), 0.1)
		]
		info += "\n" + CameraSettings.photo_size_label(developed.get_size())
		var place: Dictionary = PhotoWorld.LOCATIONS[world.index]
		photo_sequence += 1
		photos.push_front({
			"image": developed, "texture": ImageTexture.create_from_image(developed),
			"scene": world.index, "name": place.title, "info": info,
			"time": Time.get_datetime_string_from_system().substr(11), "sequence": photo_sequence
		})
		_trim_album()
	busy = false
	take_button.text = "拍摄"
	if developed and not developed.is_empty():
		_open_album()
	else:
		_restart_preview()
		_sync_camera_controls()
		hint.text = "拍摄失败，请重试或降低照片像素。"

func _capture_exposure(output_size: Vector2i, duration: float) -> Image:
	var start := world.playhead
	var capture_view := view
	if output_size != FRAME:
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		still_view.size = output_size
		still_camera.global_transform = world.camera.global_transform
		still_camera.keep_aspect = world.camera.keep_aspect
		still_camera.set_perspective(world.camera.fov, world.camera.near, world.camera.far)
		still_camera.cull_mask = world.camera.cull_mask
		capture_view = still_view
	var samples := 1
	if world.is_animated():
		# Keep the temporal samples within the photo buffer budget.
		var sample_pixels := CAPTURE_SAMPLE_PIXELS / (2.0 if hdr_capture else 1.0)
		var limit := mini(17, floori(sample_pixels / (output_size.x * output_size.y)))
		samples = clampi(ceili(duration * 720.0), 1, limit)
	var image: Image
	if samples == 1:
		world.set_time(start + duration * 0.5)
		capture_view.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		image = await _develop_single_frame(capture_view.get_texture(), output_size)
	else:
		var frames: Array[Image] = []
		for sample in samples:
			world.set_time(start + duration * (sample + 0.5) / samples)
			capture_view.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var frame := capture_view.get_texture().get_image()
			if frame == null or frame.get_size() != output_size:
				break
			frame.convert(Image.FORMAT_RGBAH if hdr_capture else Image.FORMAT_RGBA8)
			frames.append(frame)
		if frames.size() == samples:
			image = await _develop(frames, output_size)
	world.set_time(start + duration)
	if capture_view == still_view:
		still_view.size = Vector2i(2, 2)
	return image

func _trim_album() -> void:
	var keep := mini(photos.size(), MAX_PHOTOS)
	var pixels := 0
	for index in keep:
		var image: Image = photos[index].image
		pixels += image.get_width() * image.get_height()
		if pixels > ALBUM_PIXELS:
			keep = index
			break
	if photos.size() > keep:
		photos.resize(keep)

func _develop(frames: Array[Image], output_size: Vector2i = FRAME) -> Image:
	var layers := Texture2DArray.new()
	if layers.create_from_images(frames) != OK:
		return null
	develop_material.set_shader_parameter("frames", layers)
	develop_material.set_shader_parameter("frame_count", frames.size())
	develop_material.set_shader_parameter("use_single_frame", false)
	var result := await _read_developed_image(output_size)
	develop_material.set_shader_parameter("frames", null)
	return result

func _develop_single_frame(frame: Texture2D, output_size: Vector2i) -> Image:
	develop_material.set_shader_parameter("single_frame", frame)
	develop_material.set_shader_parameter("use_single_frame", true)
	var result := await _read_developed_image(output_size)
	develop_material.set_shader_parameter("single_frame", null)
	return result

func _read_developed_image(output_size: Vector2i) -> Image:
	_update_sensor(develop_material)
	develop_material.set_shader_parameter("noise_seed", randi_range(1, 1 << 30))
	printer.size = output_size
	darkroom.size = Vector2(output_size)
	printer.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var result := printer.get_texture().get_image()
	if output_size != FRAME:
		printer.size = FRAME
	return result

func _toggle_review() -> void:
	if review.visible:
		_close_album()
	else:
		_open_album()

func _open_album() -> void:
	if busy or first_person.changing_lens:
		return
	_stop_zoom()
	turning = false
	_close_quick_settings()
	_close_camera_menu()
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	screen.hide()
	review_index = 0
	compare_index = 1 if photos.size() > 1 else 0
	for i in range(1, photos.size()):
		if photos[i].scene == photos[0].scene:
			compare_index = i
			break
	is_comparing = false
	left_photo.set_zoom(ReviewPhoto.FIT_ZOOM)
	right_photo.set_zoom(ReviewPhoto.FIT_ZOOM)
	review_pick.clear()
	compare_pick.clear()
	for photo in photos:
		var caption := "%02d   %s   ·   %s" % [photo.sequence, photo.name, photo.time]
		review_pick.add_item(caption)
		compare_pick.add_item(caption)
	review.show()
	review_status.show()
	_sync_mode_layout()
	_update_review()
	_sync_camera_controls()

func _close_album() -> void:
	review.hide()
	review_status.hide()
	screen.show()
	_sync_mode_layout()
	_restart_preview()
	meter_wait = 0.0
	_sync_camera_controls()
	_update_target()

func _toggle_comparison() -> void:
	if photos.size() < 2:
		return
	is_comparing = not is_comparing
	if is_comparing:
		right_photo.set_zoom(left_photo.zoom_factor)
	_update_review()

func _toggle_zoom() -> void:
	if photos.is_empty():
		return
	var target := ReviewPhoto.FIT_ZOOM if is_zoomed else ReviewPhoto.MAX_ZOOM
	left_photo.set_zoom(target)
	right_photo.set_zoom(target)

func _choose_review(index: int) -> void:
	review_index = index
	_update_review()

func _choose_comparison(index: int) -> void:
	compare_index = index
	_update_review()

func _update_review() -> void:
	var has_photos := not photos.is_empty()
	review_layout.visible = has_photos
	empty_review.visible = not has_photos
	review_title.text = "照片对比" if is_comparing else "照片回放"
	review_title.tooltip_text = ""
	review_count.text = "%d 张" % photos.size()
	compare_button.text = "单张回放" if is_comparing else "A/B 对比"
	save_button.text = "保存左图" if is_comparing else "保存 PNG"
	_update_review_zoom()
	compare_button.disabled = photos.size() < 2
	save_button.disabled = not has_photos
	zoom_button.disabled = not has_photos
	if not has_photos:
		return
	var primary := photos[review_index]
	var secondary := photos[compare_index]
	primary_frame.ratio = 1.2 if is_comparing else 1.5
	compare_panel.visible = is_comparing
	review_pick.select(review_index)
	compare_pick.select(compare_index)
	left_photo.show_photo(primary.texture)
	left_info.text = primary.info
	right_photo.show_photo(secondary.texture)
	right_info.text = secondary.info

func _update_review_zoom() -> void:
	zoom_button.text = "适应窗口" if is_zoomed else "中心放大"
	if photos.is_empty():
		hint.text = "R / Esc 返回取景"
		return
	var left_percent := roundi(left_photo.zoom_factor * 100.0)
	var zoom_label := "%d%%" % left_percent
	if is_comparing:
		zoom_label = "左 %d%% / 右 %d%%" % [left_percent, roundi(right_photo.zoom_factor * 100.0)]
	var drag_hint := "  ·  左键拖动照片" if is_zoomed else ""
	hint.text = "%s  ·  滚轮缩放%s  ·  R / Esc 返回取景" % [zoom_label, drag_hint]

func _save_current() -> void:
	if not review.visible or photos.is_empty():
		return
	var program_folder := OS.get_executable_path().get_base_dir()
	if OS.has_feature("editor"):
		program_folder = ProjectSettings.globalize_path("res://")
	var folder := program_folder.path_join(PHOTO_FOLDER)
	var path := _write_photo(photos[review_index].image, folder)
	review_title.text = "已保存到「照片」" if not path.is_empty() else "保存失败，无法写入「照片」"
	review_title.tooltip_text = folder if path.is_empty() else path

func _write_photo(image: Image, folder: String) -> String:
	var result := DirAccess.make_dir_recursive_absolute(folder)
	if result != OK and not DirAccess.dir_exists_absolute(folder):
		return ""
	var timestamp := Time.get_datetime_string_from_system().replace("T", "_").replace(":", "-")
	var random := Crypto.new()
	var path := ""
	while path.is_empty() or FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
		var suffix := random.generate_random_bytes(8).hex_encode()
		if suffix.is_empty():
			return ""
		path = folder.path_join("取景室-%s-%s.png" % [timestamp, suffix])
	var temporary := path + ".tmp"
	result = image.save_png(temporary)
	if result == OK:
		result = DirAccess.rename_absolute(temporary, path)
	if result != OK:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
		return ""
	return path

func _label(parent: Control, caption: String, pixels: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, callback: Callable, width := 0) -> Button:
	var button := Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(width, 34)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _style_readout(button: Button) -> void:
	var bare := StyleBoxEmpty.new()
	for state in ["normal", "hover", "disabled"]:
		button.add_theme_stylebox_override(state, bare)
	var underline := StyleBoxFlat.new()
	underline.draw_center = false
	underline.border_color = ACCENT
	underline.border_width_bottom = 2
	button.add_theme_stylebox_override("pressed", underline)
	button.add_theme_stylebox_override("hover_pressed", underline)
	var focus := underline.duplicate() as StyleBoxFlat
	focus.border_color = SUBTLE
	focus.border_width_bottom = 1
	button.add_theme_stylebox_override("focus", focus)

func _style_shutter(button: Button) -> void:
	var face := _style(ACCENT, 19, Color("#76bbc5"))
	var hover := face.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#b9edf4")
	var pressed := face.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#7dc8d4")
	var inactive := face.duplicate() as StyleBoxFlat
	inactive.bg_color = Color("#28393e")
	inactive.border_color = BORDER
	var outline := _style(Color.TRANSPARENT, 19, ACCENT)
	outline.draw_center = false
	button.add_theme_stylebox_override("normal", face)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", inactive)
	button.add_theme_stylebox_override("focus", outline)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(state, Color("#10272c"))

func _panel(parent: Control, fill: Color, radius: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := _style(fill, radius, BORDER)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_content_margin(side, 1.0)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel

func _margin(parent: Control, horizontal: int, vertical: int) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", horizontal)
	margin.add_theme_constant_override("margin_right", horizontal)
	margin.add_theme_constant_override("margin_top", vertical)
	margin.add_theme_constant_override("margin_bottom", vertical)
	parent.add_child(margin)
	return margin

func _hbox(parent: Control, spacing: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", spacing)
	parent.add_child(box)
	return box

func _vbox(parent: Control, spacing: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", spacing)
	parent.add_child(box)
	return box

func _spacer(parent: Control) -> void:
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(space)

func _style(fill: Color, radius: int, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.set_border_width_all(1)
	style.border_color = border
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style

func _theme() -> Theme:
	var result := Theme.new()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Noto Sans CJK SC", "sans-serif"])
	result.default_font = font
	result.default_font_size = 14
	for type in ["Button", "OptionButton"]:
		result.set_stylebox("normal", type, _style(Color("#18262b"), 5, BORDER))
		result.set_stylebox("hover", type, _style(Color("#253b42"), 5, Color("#577680")))
		result.set_stylebox("pressed", type, _style(Color("#243b43"), 5, Color("#709da6")))
		result.set_stylebox("disabled", type, _style(Color("#151f22"), 5, BORDER))
		var focus_outline := _style(Color.TRANSPARENT, 5, Color("#719fa8"))
		focus_outline.draw_center = false
		result.set_stylebox("focus", type, focus_outline)
		result.set_color("font_color", type, INK)
		result.set_color("font_hover_color", type, INK)
		result.set_color("font_pressed_color", type, ACCENT)
		result.set_color("font_disabled_color", type, Color("#718589"))
	result.set_stylebox("panel", "PopupMenu", _style(Color("#17282d"), 5, BORDER))
	result.set_stylebox("hover", "PopupMenu", _style(Color("#284048"), 4))
	result.set_color("font_color", "PopupMenu", INK)
	result.set_color("font_hover_color", "PopupMenu", ACCENT)
	var divider := StyleBoxLine.new()
	divider.color = BORDER
	divider.vertical = true
	divider.grow_begin = -9
	divider.grow_end = -9
	result.set_stylebox("separator", "VSeparator", divider)
	return result
