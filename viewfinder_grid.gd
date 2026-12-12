extends Control

const NEAR_WARNING := Color("#ffa593")

var visible_grid := true
var visible_focus := true
var focus_locked := false
var focus_too_close := false
var focus_point := Vector2(0.5, 0.5)
var spot_radius := 0.0

func _draw() -> void:
	for x in [0, 1]:
		for y in [0, 1]:
			var corner := Vector2(13 if x == 0 else size.x - 13, 13 if y == 0 else size.y - 13)
			var axis := Vector2(1 - 2 * x, 1 - 2 * y)
			var bracket := Color(0.9, 0.97, 1.0, 0.60)
			draw_line(corner, corner + Vector2(axis.x * 18.0, 0), bracket, 1.0, true)
			draw_line(corner, corner + Vector2(0, axis.y * 18.0), bracket, 1.0, true)
	var guide := Color(1, 1, 1, 0.25)
	if visible_grid:
		for interval in [1.0 / 3.0, 2.0 / 3.0]:
			var x: float = size.x * interval
			var y: float = size.y * interval
			draw_line(Vector2(x, 0), Vector2(x, size.y), guide, 1.0)
			draw_line(Vector2(0, y), Vector2(size.x, y), guide, 1.0)
	var p := focus_point * size
	if spot_radius > 0.0:
		draw_arc(p, spot_radius * size.y, 0.0, TAU, 64, Color(1, 1, 1, 0.66), 1.2, true)
	if not visible_focus:
		return
	var focus_color := Color("#b4e0a8") if focus_locked else Color("#a0e5ef")
	if focus_too_close:
		focus_color = NEAR_WARNING
	for x in [-1, 1]:
		for y in [-1, 1]:
			var corner := p + Vector2(x, y) * 14.0
			draw_line(corner, corner - Vector2(x, 0) * 7.0, focus_color, 2.0)
			draw_line(corner, corner - Vector2(0, y) * 7.0, focus_color, 2.0)
