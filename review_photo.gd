extends TextureRect

signal zoom_changed

const FIT_ZOOM := 1.0
const MAX_ZOOM := 2.0
const ZOOM_STEP := 0.10
const CENTER := Vector2(0.5, 0.5)

var original: Texture2D
var crop: AtlasTexture
var dragging := false
var zoom_factor := FIT_ZOOM

func _ready() -> void:
	get_window().focus_exited.connect(_set_dragging.bind(false))

func show_photo(photo: Texture2D) -> void:
	if original == photo:
		return
	original = photo
	var center := original.get_size() * CENTER if original else Vector2.ZERO
	_update_crop(center, CENTER)

func set_zoom(value: float, anchor := CENTER) -> void:
	var next := clampf(value, FIT_ZOOM, MAX_ZOOM)
	if is_equal_approx(next, zoom_factor):
		return
	zoom_factor = FIT_ZOOM if is_equal_approx(next, FIT_ZOOM) else next
	if original:
		var region := crop.region if crop else Rect2(Vector2.ZERO, original.get_size())
		_update_crop(region.position + region.size * anchor, anchor)
	zoom_changed.emit()

func is_zoomed() -> bool:
	return zoom_factor > FIT_ZOOM

func _update_crop(source_point: Vector2, anchor: Vector2) -> void:
	if original and is_zoomed():
		var dimensions := original.get_size()
		var region_size := dimensions / zoom_factor
		var origin := (source_point - region_size * anchor).clamp(Vector2.ZERO, dimensions - region_size)
		if not crop:
			crop = AtlasTexture.new()
			crop.filter_clip = true
		crop.atlas = original
		crop.region = Rect2(origin, region_size)
	else:
		crop = null
	texture = crop if crop else original
	tooltip_text = "按住左键拖动照片" if crop else ""
	_set_dragging(false)
	queue_redraw()

func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_set_dragging(false)

func _gui_input(event: InputEvent) -> void:
	if not original:
		return
	if event is InputEventMouseButton:
		var drawn := _image_rect()
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if not drawn.has_point(event.position):
				return
			var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			var ticks: float = event.factor if event.factor > 0.0 else 1.0
			set_zoom(zoom_factor + direction * ticks * ZOOM_STEP, (event.position - drawn.position) / drawn.size)
			accept_event()
		elif crop and event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed and not drawn.has_point(event.position):
				return
			_set_dragging(event.pressed)
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			_set_dragging(false)
			return
		var drawn_size := _image_rect().size
		if drawn_size.x > 0.0 and drawn_size.y > 0.0:
			var region := crop.region
			region.position = (region.position - event.relative * region.size / drawn_size).clamp(
				Vector2.ZERO, original.get_size() - region.size)
			crop.region = region
			queue_redraw()
		accept_event()

func _image_rect() -> Rect2:
	var dimensions := texture.get_size()
	var drawn := dimensions * minf(size.x / dimensions.x, size.y / dimensions.y)
	return Rect2((size - drawn) * 0.5, drawn)

func _set_dragging(active: bool) -> void:
	dragging = active
	mouse_default_cursor_shape = CURSOR_MOVE if dragging else (CURSOR_DRAG if crop else CURSOR_ARROW)
