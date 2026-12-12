extends Control

signal stepped(direction: int)
signal dragged(distance: float)

const DETENT := 14.0

var active := true
var continuous := false
var dragging := false
var hover := false
var pending := 0.0
var grooves := 0.0

func _ready() -> void:
	custom_minimum_size = Vector2(40, 31)
	size_flags_horizontal = SIZE_EXPAND_FILL
	mouse_default_cursor_shape = CURSOR_HSIZE
	tooltip_text = "左右拖动拨轮，或滚动鼠标滚轮"
	mouse_entered.connect(func():
		hover = true
		queue_redraw())
	mouse_exited.connect(func():
		hover = false
		queue_redraw())

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = active and event.pressed
		pending = 0
		queue_redraw()
		accept_event()
	elif event is InputEventMouseMotion and dragging:
		var distance: float = event.relative.x
		if not is_zero_approx(distance):
			grooves = fposmod(grooves + distance * 3.0 / DETENT, 6.0)
			if continuous:
				dragged.emit(distance)
			else:
				pending += distance
				var ticks := int(pending / DETENT)
				pending -= ticks * DETENT
				for tick in absi(ticks):
					stepped.emit(signi(ticks))
			queue_redraw()
		accept_event()

func set_active(enabled: bool) -> void:
	if active == enabled:
		return
	active = enabled
	if not enabled:
		dragging = false
	mouse_default_cursor_shape = CURSOR_HSIZE if enabled else CURSOR_ARROW
	queue_redraw()

func _draw() -> void:
	var surface := StyleBoxFlat.new()
	surface.bg_color = Color("#334049") if active and (hover or dragging) else Color("#20292d")
	surface.border_color = Color("#526268") if active else Color("#303739")
	surface.set_border_width_all(1)
	surface.set_corner_radius_all(6)
	draw_style_box(surface, Rect2(Vector2.ZERO, size))
	for offset in range(8, int(size.x) - 11, 6):
		var x := offset + grooves
		draw_line(Vector2(x, 7), Vector2(x, size.y - 7), Color("#526065") if active else Color("#31383a"), 1)
		draw_line(Vector2(x + 1, 8), Vector2(x + 1, size.y - 6), Color("#101619"), 1)
