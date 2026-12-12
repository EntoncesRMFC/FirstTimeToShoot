extends SubViewport

const CameraSettings := preload("res://camera_settings.gd")
const SAMPLE_SIZE := Vector2i(72, 48)
const SPOT_RADIUS := 0.105
const MIN_LUMINANCE := 0.003

var camera := Camera3D.new()

func _ready() -> void:
	size = SAMPLE_SIZE
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(camera)
	camera.current = true

func sample(source: Camera3D) -> Image:
	if DisplayServer.get_name() == "headless":
		return null
	camera.global_transform = source.global_transform
	camera.keep_aspect = source.keep_aspect
	camera.set_perspective(source.fov, source.near, source.far)
	render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return get_texture().get_image()

static func luminance(image: Image, mode: int, aim: Vector2) -> float:
	var width := image.get_width()
	var height := image.get_height()
	var aspect := Vector2(float(width) / height, 1.0)
	var total := 0.0
	var weight_sum := 0.0
	var linear := is_linear_frame(image)
	for y in height:
		for x in width:
			var point := Vector2((x + 0.5) / width, (y + 0.5) / height)
			var weight := _weight(point, aspect, mode, aim)
			if weight > 0.0:
				var color := image.get_pixel(x, y)
				if not linear:
					color = color.srgb_to_linear()
				total += weight * Vector3(0.2126, 0.7152, 0.0722).dot(Vector3(color.r, color.g, color.b))
				weight_sum += weight
	return maxf(MIN_LUMINANCE, total / maxf(weight_sum, 1.0))

static func is_linear_frame(image: Image) -> bool:
	return image.get_format() in [Image.FORMAT_RGBH, Image.FORMAT_RGBAH, Image.FORMAT_RGBF, Image.FORMAT_RGBAF]

static func _weight(point: Vector2, aspect: Vector2, mode: int, aim: Vector2) -> float:
	match mode:
		CameraSettings.Metering.SPOT:
			return 1.0 if ((point - aim) * aspect).length_squared() <= SPOT_RADIUS * SPOT_RADIUS else 0.0
		CameraSettings.Metering.CENTER_WEIGHTED:
			return 9.0 if ((point - Vector2(0.5, 0.5)) * aspect).length_squared() < 0.26 * 0.26 else 1.0
		_:
			var zone_count := Vector2(6, 4)
			var zone := ((point * zone_count).floor() + Vector2(0.5, 0.5)) / zone_count
			var distance := ((zone - aim) * aspect).length()
			return 1.0 + 0.8 * (1.0 - smoothstep(0.05, 0.56, distance))
