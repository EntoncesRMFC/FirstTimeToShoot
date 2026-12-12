extends RefCounted

const LensCatalog := preload("res://lens_catalog.gd")

enum Exposure { PROGRAM, APERTURE_PRIORITY, SHUTTER_PRIORITY, MANUAL }
enum Metering { EVALUATIVE, CENTER_WEIGHTED, SPOT }
enum Focus { SINGLE, CONTINUOUS, MANUAL }

const EXPOSURE_NAMES := ["P", "Av", "Tv", "M"]
const METERING_NAMES := ["评价测光", "中央重点", "点测光"]
const FOCUS_NAMES := ["AF-S", "AF-C", "MF"]
const MIN_FOCUS_DISTANCE := 0.25
const MAX_FOCUS_DISTANCE := 170.0

const APERTURES := [1.4, 2.0, 2.8, 4.0, 5.6, 8.0, 11.0, 16.0, 22.0, 32.0]
const ZOOM_APERTURE_MARKS := [3.5, 4.0, 4.5, 5.0, 5.6, 22.0, 25.0, 27.0, 29.0, 32.0, 36.0, 38.0]
const SPEEDS := [2000, 1000, 500, 250, 125, 60, 30, 15, 8, 4, 2, 1]
const SENSITIVITIES := [100, 200, 400, 800, 1600, 3200, 6400]
const FOCAL_MARKS := [20, 24, 28, 35, 50, 70, 85, 100, 105, 135, 180, 200, 250, 300]
const PHOTO_SIZES := [Vector2i(1152, 768), Vector2i(3000, 2000), Vector2i(4248, 2832), Vector2i(6000, 4000)]

var lens := LensCatalog.DEFAULT:
	set(value):
		if value == lens or not LensCatalog.MODELS.has(value):
			return
		lens = value
		focal_length = focal_length
		focus_distance = focus_distance
var focal_length := 35.0:
	set(value):
		var span := focal_range()
		focal_length = clampf(value, span.x, span.y)
		aperture = aperture
var aperture := 4.0:
	set(value):
		var stops := aperture_stops()
		aperture = stops[_nearest_stop(stops, maxf(value, 0.1))]
var denominator := 125
var iso := 100
var focus_distance := 3.0:
	set(value):
		focus_distance = clampf(value, minimum_focus(), MAX_FOCUS_DISTANCE)
var exposure_mode := Exposure.MANUAL
var metering_mode := Metering.EVALUATIVE
var focus_mode := Focus.SINGLE
var photo_size: Vector2i = PHOTO_SIZES[0]:
	set(value):
		if value in PHOTO_SIZES:
			photo_size = value

func lens_name() -> String:
	return LensCatalog.MODELS[lens].name

func focal_range() -> Vector2i:
	return LensCatalog.MODELS[lens].focal

func focal_length_label() -> String:
	return "%s mm" % String.num(focal_length, 1).trim_suffix(".0")

func focal_stops() -> Array:
	var span := focal_range()
	if span.x == span.y:
		return [span.x]
	var stops := [span.x]
	for mark in FOCAL_MARKS:
		if mark > span.x and mark < span.y:
			stops.append(mark)
	stops.append(span.y)
	return stops

func aperture_limits() -> Vector2:
	var model: Dictionary = LensCatalog.MODELS[lens]
	var span: Vector2i = model.focal
	if span.x == span.y or focal_length == span.x:
		return Vector2(model.open.x, model.closed.x)
	if focal_length == span.y:
		return Vector2(model.open.y, model.closed.y)
	# Approximate intermediate zoom apertures using the published end points.
	var weight := log(float(focal_length) / span.x) / log(float(span.y) / span.x)
	return Vector2(_zoom_aperture(model.open, weight), _zoom_aperture(model.closed, weight))

func aperture_stops() -> Array:
	var limits := aperture_limits()
	var first := roundf(limits.x * 10.0) / 10.0
	var last := roundf(limits.y * 10.0) / 10.0
	var stops := [first]
	for stop in APERTURES:
		if stop > first and stop < last:
			stops.append(stop)
	var model: Dictionary = LensCatalog.MODELS[lens]
	if model.open.x != model.open.y or model.closed.x != model.closed.y:
		for mark in ZOOM_APERTURE_MARKS:
			if mark > first and mark < last and not stops.has(mark):
				stops.append(mark)
		stops.sort()
	stops.append(last)
	return stops

func minimum_focus() -> float:
	return LensCatalog.MODELS[lens].focus

static func _zoom_aperture(endpoints: Vector2, weight: float) -> float:
	if endpoints.x == endpoints.y:
		return endpoints.x
	var estimate := endpoints.x * pow(endpoints.y / endpoints.x, weight)
	return clampf(ZOOM_APERTURE_MARKS[_nearest_stop(ZOOM_APERTURE_MARKS, estimate)], endpoints.x, endpoints.y)

func duration() -> float:
	return 1.0 / denominator

func iso_gain() -> float:
	return iso / 100.0

func photon_exposure(scene_ev: float) -> float:
	return pow(2.0, scene_ev) * duration() / (aperture * aperture)

func exposure_value() -> float:
	return log(aperture * aperture * denominator / iso_gain()) / log(2.0)

func exposure_offset(reference_ev: float) -> float:
	return reference_ev - exposure_value()

func apply_auto_exposure(metered_ev: float) -> void:
	if exposure_mode == Exposure.MANUAL:
		return
	var stops := aperture_stops()
	var exposure_factor := pow(2.0, metered_ev) * iso_gain()
	if exposure_mode == Exposure.SHUTTER_PRIORITY:
		aperture = stops[_nearest_stop(stops, sqrt(exposure_factor / denominator))]
		return
	if exposure_mode == Exposure.PROGRAM:
		# Start near f/5.6 and a hand-held shutter speed, then share the EV change.
		var base_factor := 5.6 * 5.6 * maxf(60.0, 2.0 * focal_length)
		var preferred := 5.6 * pow(exposure_factor / base_factor, 0.22)
		var lower := maxf(stops.front(), sqrt(exposure_factor / SPEEDS.front()))
		var upper := minf(stops.back(), sqrt(exposure_factor / SPEEDS.back()))
		preferred = clampf(preferred, lower, upper) if lower <= upper else preferred
		aperture = stops[_nearest_stop(stops, preferred)]
	denominator = SPEEDS[_nearest_stop(SPEEDS, exposure_factor / (aperture * aperture))]

func uses_auto_aperture() -> bool:
	return exposure_mode in [Exposure.PROGRAM, Exposure.SHUTTER_PRIORITY]

func uses_auto_shutter() -> bool:
	return exposure_mode in [Exposure.PROGRAM, Exposure.APERTURE_PRIORITY]

func field_of_view() -> float:
	return rad_to_deg(2.0 * atan(24.0 / (2.0 * focal_length)))

func photo_info() -> String:
	return "%s   ·   f/%s   ·   %s   ·   ISO %d   ·   %s\n%s" % [
		EXPOSURE_NAMES[exposure_mode], str(aperture), shutter_label(denominator), iso, focal_length_label(), lens_name()
	]

func focus_distance_label() -> String:
	return "∞" if focus_distance > 100.0 else "%.2f m" % focus_distance

static func photo_size_label(size: Vector2i) -> String:
	var megapixels := String.num(size.x * size.y / 1000000.0, 1).trim_suffix(".0")
	return "%s MP · %d × %d" % [megapixels, size.x, size.y]

static func _nearest_stop(values: Array, target: float) -> int:
	var closest := 0
	var best_error := INF
	for index in values.size():
		var error := absf(log(float(values[index]) / target))
		if error < best_error:
			closest = index
			best_error = error
	return closest

static func shutter_label(value: int) -> String:
	if value == 1:
		return "1 秒"
	return "1/%d 秒" % value
