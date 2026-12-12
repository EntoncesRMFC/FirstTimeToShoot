extends Control

const LightMeter := preload("res://light_meter.gd")
const BIN_COUNT := 48
var bins := PackedInt32Array()
var peak := 0

func update_sample(image: Image, exposure: float, gain: float) -> void:
	bins.resize(BIN_COUNT)
	bins.fill(0)
	peak = 0
	var linear := LightMeter.is_linear_frame(image)
	for y in range(0, image.get_height(), 2):
		for x in range(0, image.get_width(), 2):
			var color := image.get_pixel(x, y)
			if not linear:
				color = color.srgb_to_linear()
			var levels := Vector3(color.r, color.g, color.b) * exposure
			levels = levels.clamp(Vector3.ZERO, Vector3.ONE * 1.5) * gain
			var brightest := maxf(levels.x, maxf(levels.y, levels.z))
			var shoulder := 1.0 - 0.37 * exp(-maxf(0.0, brightest - 0.63) / 0.37)
			var mapped := levels * (minf(brightest, shoulder) / maxf(brightest, 0.000001))
			var displayed := Color(mapped.x, mapped.y, mapped.z).linear_to_srgb()
			var brightness := displayed.r * 0.2126 + displayed.g * 0.7152 + displayed.b * 0.0722
			var index := mini(int(brightness * BIN_COUNT), BIN_COUNT - 1)
			bins[index] += 1
			peak = maxi(peak, bins[index])
	queue_redraw()

func _draw() -> void:
	var area := Rect2(Vector2.ZERO, size)
	draw_rect(area, Color("#0b171cc9"))
	var width := (size.x - 14.0) / BIN_COUNT
	var baseline := size.y - 9.0
	draw_line(Vector2(7, baseline), Vector2(size.x - 7, baseline), Color("#77919e"), 1.0)
	if peak == 0:
		return
	for index in bins.size():
		var height := (baseline - 7.0) * sqrt(float(bins[index]) / peak)
		var color := Color("#f3c58b") if index == BIN_COUNT - 1 else Color("#a7d3e6")
		draw_rect(Rect2(7.0 + width * index, baseline - height, width, height), color)
