extends Node3D

const CameraSettings := preload("res://camera_settings.gd")
const Landscape := preload("res://landscape.gdshader")
const Detail := preload("res://surface_detail.gd")
const Optics := preload("res://optics.gdshader")
const OPTICS_MASK := 1 << 19
const GROUND_MASK := 1 << 1
const EYE_HEIGHT := 1.61
const MAX_CACHED_STAGES := 2
const FLIGHT_HORIZONTAL_SPEED := 8.0
const FLIGHT_VERTICAL_SPEED := 5.0
const FLIGHT_MARGIN := 110.0
const FLIGHT_HEIGHT := 100.0
const ImportedLocations := preload("res://imported_locations.gd")

# Meter references come from the evaluative reading at each starting view.
static var LOCATIONS := [
	{
		"title": "松岸 · 人像", "condition": "晨光 / 湖岸",
		"lesson": "光圈与景深",
		"parameter": "aperture",
		"guide": "对焦岸边人物。\n用 A、B 各拍一张，\n比较远山的清晰度。",
		"a": [1.4, 1000, 100], "b": [11.0, 15, 100],
		"ev": 11.0, "meter_reference": 0.294, "meter_reference_compat": 0.174, "initial_focus": 3.5,
		"eye": Vector3(0.0, 1.61, 3.65),
		"aim": Vector3(-0.50, 1.60, 0.15)
	},
	{
		"title": "山径 · 跑者", "condition": "日光 / 山谷",
		"lesson": "快门与运动",
		"parameter": "denominator",
		"guide": "等跑者进入画面。\n用 A、B 各拍一张，\n比较手脚的拖影。",
		"a": [5.6, 15, 100], "b": [5.6, 500, 3200],
		"ev": 9.0, "meter_reference": 0.361, "meter_reference_compat": 0.261, "initial_focus": 5.9,
		"eye": Vector3(0.0, 1.61, 2.35),
		"aim": Vector3(0.0, 1.46, -3.4)
	},
	{
		"title": "木屋 · 蓝调", "condition": "暮光 / 山间",
		"lesson": "ISO 与噪点",
		"parameter": "iso",
		"guide": "固定机位，各拍一张。\n快门更快，收到的光\n更少。放大比较暗部。",
		"a": [4.0, 4, 100], "b": [4.0, 250, 6400],
		"ev": 6.0, "meter_reference": 0.140, "meter_reference_compat": 0.069, "initial_focus": 4.85,
		"eye": Vector3(0.0, 1.61, 3.8),
		"aim": Vector3(0.15, 1.58, -1.0)
	}
] + ImportedLocations.LOCATIONS

var camera := Camera3D.new()
var stage: Node3D
var cached_stages: Dictionary[int, Dictionary] = {}
var index := 0
var playhead := 0.0
var water: ShaderMaterial
var traffic: Node3D
var walking_probe := CapsuleShape3D.new()
var optics := ShaderMaterial.new()
var runner: Node3D
var runner_limbs: Array[Node3D] = []
var orbit_yaw := 0.0
var orbit_pitch := 0.0
var flying := false
var takeoff_position := Vector3.ZERO
var environment_node := WorldEnvironment.new()
var materials := {}
var random := RandomNumberGenerator.new()

func _ready() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = 0.22
	env.ssao_enabled = RenderingServer.get_current_rendering_method() == "forward_plus"
	env.ssao_radius = 1.45
	env.ssao_intensity = 1.35
	env.ssao_power = 1.5
	env.ssao_light_affect = 0.12
	environment_node.environment = env
	add_child(environment_node)
	add_child(camera)
	camera.current = true
	camera.near = 0.08
	camera.far = 320.0
	walking_probe.height = 1.45
	walking_probe.radius = 0.22
	optics.shader = Optics
	optics.render_priority = 100
	var screen_quad := QuadMesh.new()
	screen_quad.size = Vector2(2, 2)
	var post := MeshInstance3D.new()
	post.mesh = screen_quad
	post.material_override = optics
	post.layers = OPTICS_MASK
	post.extra_cull_margin = 320.0
	post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(post)

func has_prepared_stage(location: int) -> bool:
	return (location == index and is_instance_valid(stage)) or cached_stages.has(location)

func select(location: int, packed: PackedScene = null) -> void:
	if is_instance_valid(stage):
		remove_child(stage)
		if LOCATIONS[index].has("asset"):
			cached_stages[index] = {"stage": stage, "water": water, "traffic": traffic}
		else:
			stage.queue_free()
	index = location
	random.seed = 23255 + index * 170
	runner = null
	runner_limbs.clear()
	if cached_stages.has(location):
		var saved := cached_stages[location]
		cached_stages.erase(location)
		stage = saved.stage
		water = saved.water
		traffic = saved.traffic
		add_child(stage)
		_set_lighting(false)
	else:
		if cached_stages.size() > MAX_CACHED_STAGES:
			var oldest: int = cached_stages.keys()[0]
			cached_stages[oldest].stage.free()
			cached_stages.erase(oldest)
		_build_stage(packed)
	reset_view()
	set_time(0.0)

func _build_stage(packed: PackedScene) -> void:
	stage = Node3D.new()
	add_child(stage)
	water = null
	traffic = null
	_set_lighting()
	var place: Dictionary = LOCATIONS[index]
	if place.has("asset"):
		_load_imported_stage(place, packed)
		return
	_make_ground()
	_make_ranges()
	match index:
		0: _lake()
		1: _trail()
		2: _cabin()

func _exit_tree() -> void:
	for saved in cached_stages.values():
		saved.stage.free()
	cached_stages.clear()

func is_animated() -> bool:
	return water != null or is_instance_valid(traffic) or is_instance_valid(runner)

func reset_view() -> void:
	var location: Dictionary = LOCATIONS[index]
	flying = false
	camera.position = location.eye
	camera.look_at_from_position(location.eye, location.aim)
	orbit_yaw = camera.rotation.y
	orbit_pitch = camera.rotation.x

func rotate_view(relative: Vector2) -> void:
	orbit_yaw -= relative.x * 0.0034
	orbit_pitch = clampf(orbit_pitch - relative.y * 0.0034, -PI / 2.0, PI / 2.0)
	camera.rotation = Vector3(orbit_pitch, orbit_yaw, 0)

func toggle_flight() -> void:
	if flying:
		camera.position = _landing_position()
	else:
		takeoff_position = camera.position
	flying = not flying

func fly(direction: Vector2, height_direction: float, delta: float) -> void:
	var horizontal := Vector3(direction.x, 0.0, direction.y).rotated(Vector3.UP, orbit_yaw)
	var velocity := horizontal * FLIGHT_HORIZONTAL_SPEED + Vector3.UP * height_direction * FLIGHT_VERTICAL_SPEED
	var place: Dictionary = LOCATIONS[index]
	var bounds: Rect2 = place.get("bounds", Rect2(-8.2, -7.5, 16.4, 20.5))
	var area := bounds.grow(FLIGHT_MARGIN)
	var next := camera.position + velocity * delta
	next.x = clampf(next.x, area.position.x, area.end.x)
	next.z = clampf(next.z, area.position.y, area.end.y)
	var floor_height := EYE_HEIGHT if not place.has("asset") else -4.0
	next.y = clampf(next.y, floor_height, float(place.eye.y) + FLIGHT_HEIGHT)
	var motion := next - camera.position
	var distance := motion.length()
	if is_zero_approx(distance):
		return
	var mask := 1 | GROUND_MASK
	var allowed := _cast_player_motion(motion, mask)
	if allowed.is_empty():
		return
	var clearance := 0.10
	var safe_distance := distance * allowed[0]
	if allowed[0] < 1.0:
		safe_distance = maxf(0.0, safe_distance - 0.012)
	# Thin ceilings can meet the eye before the walking capsule reaches them.
	var probe_origin := camera.position
	if motion.y < 0.0:
		probe_origin.y -= EYE_HEIGHT - 0.08
	var ray := PhysicsRayQueryParameters3D.create(
		probe_origin, probe_origin + motion.normalized() * (safe_distance + clearance), mask)
	ray.hit_back_faces = true
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		safe_distance = minf(safe_distance, maxf(0.0, probe_origin.distance_to(hit.position) - clearance))
	camera.position += motion * (safe_distance / distance)

func _landing_position() -> Vector3:
	var place: Dictionary = LOCATIONS[index]
	var position := camera.position
	var horizontal := Vector2(position.x, position.z)
	var bounds: Rect2 = place.get("bounds", Rect2(-8.2, -7.5, 16.4, 20.5))
	if not bounds.has_point(horizontal) or (index == 0 and position.z < _shore(position.x) + 0.5):
		return takeoff_position
	var ground_eye := float(place.eye.y)
	if place.get("follow_ground", false):
		var ground := _nearby_ground(position)
		if ground.is_empty() or ground.position.y < float(place.get("minimum_ground", -INF)):
			return takeoff_position
		ground_eye = ground.position.y + EYE_HEIGHT
	if absf(ground_eye - position.y) > 0.35:
		return takeoff_position
	position.y = ground_eye
	return position

func _cast_player_motion(motion: Vector3, mask: int) -> PackedFloat32Array:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = walking_probe
	query.transform = Transform3D(Basis.IDENTITY, camera.position - Vector3.UP * 0.80)
	query.motion = motion
	query.collision_mask = mask
	return get_world_3d().direct_space_state.cast_motion(query)

func _nearby_ground(position: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(
		position - Vector3.UP * (EYE_HEIGHT - 0.52),
		position - Vector3.UP * (EYE_HEIGHT + 0.58), GROUND_MASK)
	ray.hit_back_faces = false
	return get_world_3d().direct_space_state.intersect_ray(ray)

func walk(direction: Vector2, delta: float, fast: bool) -> void:
	var movement := Vector3(direction.x, 0, direction.y).rotated(Vector3.UP, orbit_yaw)
	var next := camera.position + movement * delta * (4.4 if fast else 2.25)
	var place: Dictionary = LOCATIONS[index]
	if place.has("bounds"):
		var bounds: Rect2 = place.bounds
		next.x = clampf(next.x, bounds.position.x, bounds.end.x)
		next.z = clampf(next.z, bounds.position.y, bounds.end.y)
		var motion := next - camera.position
		var allowed := _cast_player_motion(motion, 1)
		if not allowed.is_empty():
			next = camera.position + motion * allowed[0]
			if place.get("follow_ground", false):
				var ground := _nearby_ground(next)
				if ground.is_empty() or ground.position.y < float(place.get("minimum_ground", -INF)):
					return
				next.y = ground.position.y + EYE_HEIGHT
			camera.position = next
		return
	next.x = clampf(next.x, -8.2, 8.2)
	next.z = clampf(next.z, _shore(next.x) + 0.5 if index == 0 else -7.5, 13.0)
	camera.position = next

func set_time(value: float) -> void:
	playhead = value
	if water:
		water.set_shader_parameter("scene_time", playhead)
	if traffic:
		if LOCATIONS[index].has("moving_train"):
			traffic.position.x = fposmod(playhead * 7.2 + 35.0, 74.0) - 37.0
		else:
			traffic.position.x = fposmod(playhead * 5.0 + 12.0, 24.0) - 12.0
	if runner:
		var stride := playhead * 10.0
		var path := playhead * 0.78
		runner.position = Vector3(4.5 * sin(path), abs(sin(stride)) * 0.065, -3.55)
		runner.rotation.y = PI * 0.5 if cos(path) >= 0.0 else -PI * 0.5
		runner_limbs[0].rotation.x = sin(stride) * 0.83
		runner_limbs[1].rotation.x = -sin(stride) * 0.83
		runner_limbs[2].rotation.x = -sin(stride) * 0.58 + 0.16
		runner_limbs[3].rotation.x = sin(stride) * 0.58 + 0.16

func focus_at(pixel: Vector2) -> float:
	var origin := camera.project_position(pixel, camera.near)
	var direction := camera.project_ray_normal(pixel)
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * 190.0)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var point := origin + direction * (CameraSettings.MAX_FOCUS_DISTANCE + 20.0)
	if not hit.is_empty():
		point = hit.position
	elif direction.y < -0.006:
		var ground := origin - direction * (origin.y / direction.y)
		if index == 0 and ground.z < _shore(ground.x):
			ground = origin - direction * ((origin.y + 0.09) / direction.y)
		point = ground
	return clampf(-camera.to_local(point).z, camera.near, CameraSettings.MAX_FOCUS_DISTANCE)

func update_optics(settings: CameraSettings) -> void:
	camera.fov = settings.field_of_view()
	update_focus(settings.focus_distance)
	optics.set_shader_parameter("lens_m", settings.focal_length * 0.001)
	optics.set_shader_parameter("aperture", settings.aperture)

func update_focus(distance: float) -> void:
	optics.set_shader_parameter("focus_distance", distance)

func _set_lighting(add_sun := true) -> void:
	var place: Dictionary = LOCATIONS[index]
	var imported := place.has("asset")
	var env := environment_node.environment
	var atmosphere := env.sky.sky_material as ProceduralSkyMaterial
	atmosphere.sky_top_color = place.sky if imported else [Color("#467d9e"), Color("#558ba8"), Color("#263759")][index]
	atmosphere.sky_horizon_color = place.horizon if imported else [Color("#d1d4b2"), Color("#c8d8c3"), Color("#a38ca1")][index]
	atmosphere.sky_curve = 0.18
	atmosphere.ground_bottom_color = place.get("ground_sky", Color("#4c534b"))
	atmosphere.ground_horizon_color = atmosphere.sky_horizon_color
	atmosphere.sun_angle_max = 12.0
	atmosphere.sun_curve = 0.22
	env.ambient_light_color = place.ambient if imported else [Color("#cfdfeb"), Color("#deebe3"), Color("#a9b7e6")][index]
	var fill: float = place.fill if imported else [0.56, 0.68, 0.68][index]
	env.ambient_light_energy = fill * 0.74
	if not add_sun:
		return
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = place.sun if imported else [Vector3(-24, -38, 0), Vector3(-36, 30, 0), Vector3(-17, -65, 0)][index]
	sun.light_color = place.sun_color if imported else [Color("#ffdb9f"), Color("#fff1ce"), Color("#e8a990")][index]
	var daylight: float = place.sun_energy if imported else [0.94, 0.83, 0.31][index]
	sun.light_energy = daylight * 0.82
	sun.shadow_enabled = true
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = place.get("shadow_distance", 65.0)
	stage.add_child(sun)

func _load_imported_stage(place: Dictionary, packed: PackedScene) -> void:
	var scene := packed if packed else load(place.asset) as PackedScene
	if scene == null:
		return
	var model := scene.instantiate() as Node3D
	Detail.dress(model, str(place.asset).get_file().get_basename())
	model.scale = Vector3.ONE * float(place.get("scale", 1.0))
	stage.add_child(model)
	var collision_root := model
	if place.has("collision_asset"):
		var proxy := load(place.collision_asset) as PackedScene
		if proxy:
			collision_root = proxy.instantiate() as Node3D
			model.add_child(collision_root)
			collision_root.hide()
	var shapes: Dictionary[Mesh, ConcavePolygonShape3D] = {}
	for child in collision_root.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if not mesh.mesh or not mesh.visible or mesh.name.begins_with("Detail_"):
			continue
		if not shapes.has(mesh.mesh):
			shapes[mesh.mesh] = mesh.mesh.create_trimesh_shape()
		if shapes[mesh.mesh]:
			var collision := CollisionShape3D.new()
			collision.shape = shapes[mesh.mesh]
			var body := StaticBody3D.new()
			body.name = str(mesh.name) + "_col"
			body.collision_layer = GROUND_MASK if mesh.name.begins_with("Terrain_") else 1
			body.add_child(collision)
			mesh.add_child(body)
		if mesh.name.begins_with("Collision_"):
			mesh.hide()
	for surface: Array in place.get("water_surfaces", []):
		_make_water(surface[0], surface[1], [surface[2], surface[3]])
	var lamps: Array = place.get("lamps", [])
	for index in lamps.size():
		var lamp: Array = lamps[index]
		var light := OmniLight3D.new()
		light.position = lamp[0]
		light.light_color = lamp[1]
		light.light_energy = lamp[2] * 0.74
		light.omni_range = lamp[3]
		light.omni_attenuation = 1.45
		light.shadow_enabled = index == 0
		stage.add_child(light)
	if place.get("traffic", false):
		_build_traffic_car()
	elif place.has("moving_train"):
		var train := load(place.moving_train) as PackedScene
		if train:
			traffic = train.instantiate() as Node3D
			traffic.rotation.y = -PI * 0.5
			traffic.position.y = 0.13
			stage.add_child(traffic)

func _build_traffic_car() -> void:
	traffic = Node3D.new()
	traffic.position.z = -1.7
	stage.add_child(traffic)
	var paint := Color("#bb4f3a")
	_box(Vector3(0, 0.52, 0), Vector3(3.65, 0.60, 1.48), paint, traffic, true)
	_box(Vector3(-0.15, 1.01, 0), Vector3(1.84, 0.48, 1.27), Color("#324953"), traffic)
	_box(Vector3(-0.18, 1.28, 0), Vector3(1.64, 0.12, 1.31), paint.lightened(0.11), traffic)
	for x in [-1.10, 1.10]:
		for side in [-1.0, 1.0]:
			var wheel := CylinderMesh.new()
			wheel.height = 0.19
			wheel.top_radius = 0.34
			wheel.bottom_radius = 0.34
			wheel.radial_segments = 16
			var tire := _mesh(wheel, Vector3(x, 0.34, 0.73 * side), Color("#232830"), traffic)
			tire.rotation.x = PI * 0.5
	for side in [-1.0, 1.0]:
		_box(Vector3(1.83, 0.60, 0.49 * side), Vector3(0.08, 0.18, 0.26), Color("#f5deb3"), traffic)

func _shore(x: float) -> float:
	return -3.65 + sin(x * 0.26) * 1.0 - cos(x * 0.51) * 0.36

func _surface(vertices: PackedVector3Array, colors: PackedColorArray, parent: Node3D, material: Material) -> void:
	var builder := SurfaceTool.new()
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in vertices.size():
		builder.set_color(colors[i])
		builder.add_vertex(vertices[i])
	builder.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = builder.commit()
	mesh.material_override = material
	parent.add_child(mesh)

func _make_ground() -> void:
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	for x_cell in range(-38, 38):
		for z_cell in range(0 if index == 0 else -45, 25):
			var flat: Color = [Color("#667045"), Color("#60683d"), Color("#3e4b4c")][index]
			var corners: Array[Vector3] = []
			for corner in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var x: float = (x_cell + corner.x) * 0.85
				var z: float = (z_cell + corner.y) * 0.85
				if index == 0:
					z += _shore(x)
				var y := 0.045 * sin(x * 0.64) * cos(z * 0.82)
				var tint := flat.lightened(maxf(0.0, 0.043 * cos(x * 0.88 + z * 0.31)))
				var is_path := absf(z + 3.4 + x * 0.075) < 1.65 if index == 1 else absf(x - sin(z * 0.37) * 1.5) < 1.22 and z > -2.1
				if is_path:
					tint = [Color("#9b8862"), Color("#ab9470"), Color("#777167")][index]
				if index == 0 and z_cell + corner.y <= 1:
					tint = Color("#8e8566")
				corners.append(Vector3(x, y, z))
				colors.append(tint)
			var corner_colors := colors.slice(-4)
			colors.resize(colors.size() - 4)
			for vertex in [0, 2, 1, 1, 2, 3]:
				vertices.append(corners[vertex])
				colors.append(corner_colors[vertex])
	var shader := ShaderMaterial.new()
	shader.shader = Landscape
	var trail := "sand" if index == 0 else "gravel"
	shader.set_shader_parameter("soil_color", load("res://assets/detail/soil.jpg"))
	shader.set_shader_parameter("soil_normal", load("res://assets/detail/soil_n.jpg"))
	shader.set_shader_parameter("trail_color", load("res://assets/detail/" + trail + ".jpg"))
	shader.set_shader_parameter("trail_normal", load("res://assets/detail/" + trail + "_n.jpg"))
	_surface(vertices, colors, stage, shader)

func _make_ranges() -> void:
	var colors := [
		[Color("#7893a0"), Color("#667f89"), Color("#516970"), Color("#3a5351")],
		[Color("#829da4"), Color("#738b87"), Color("#596f68"), Color("#46594a")],
		[Color("#656d8a"), Color("#535e7a"), Color("#414e68"), Color("#354353")]
	][index] as Array
	for layer in 4:
		var depth := -158.0 + layer * 31.0
		var vertices := PackedVector3Array()
		var vertex_colors := PackedColorArray()
		var ridges: Array[Vector3] = []
		for point in range(57):
			var x := -168.0 + point * 6.0
			var envelope := pow(absf(sin(point * 0.20 + layer * 1.41)), 1.65)
			var shoulder := absf(sin(point * 0.47 - layer * 0.48))
			var height := (8.0 + 24.0 * envelope + 11.0 * shoulder + random.randf_range(-3, 3)) * (1.0 - layer * 0.14)
			ridges.append(Vector3(x, height, depth + random.randf_range(-1.7, 1.7)))
		for point in range(ridges.size() - 1):
			var left := ridges[point]
			var right := ridges[point + 1]
			var slope := left.lerp(right, 0.46) + Vector3(random.randf_range(-3.5, 3), -left.y * 0.50, 9)
			var base_l := Vector3(left.x - 8, -2.0, depth + 21)
			var base_r := Vector3(right.x + 7, -2.0, depth + 22)
			for triangle in [[left, slope, right], [left, base_l, slope], [slope, base_r, right], [base_l, base_r, slope]]:
				var color: Color = colors[layer]
				var tint := random.randf_range(-0.105, 0.095)
				color = color.lightened(tint) if tint >= 0.0 else color.darkened(-tint)
				for vertex in triangle:
					vertices.append(vertex)
					vertex_colors.append(color)
		var mountain := StandardMaterial3D.new()
		mountain.albedo_texture = load("res://assets/detail/stone.jpg")
		mountain.texture_filter = Detail.FILTER
		mountain.albedo_color = Color(1.15, 1.15, 1.15)
		mountain.uv1_triplanar = true
		mountain.uv1_scale = Vector3.ONE / 32.0
		mountain.vertex_color_use_as_albedo = true
		mountain.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mountain.cull_mode = BaseMaterial3D.CULL_DISABLED
		_surface(vertices, vertex_colors, stage, mountain)

func _lake() -> void:
	_make_water(Vector2(180, 90), Vector3(0, -0.09, -47))
	var subject := _person(Vector3(-0.65, 0.08, 0.13), Color("#bb7449"), false)
	subject.rotation.y = 0.20
	for i in 16:
		var x := random.randf_range(-16, 16)
		if absf(x) < 2.3:
			x = signf(x) * 2.5
		_rock(Vector3(x, 0.02, _shore(x) + random.randf_range(0.15, 0.95)), random.randf_range(0.25, 0.94))
	_pine(Vector3(-4.5, 0, 0.5), 4.7)
	_pine(Vector3(5.6, 0, -0.8), 5.9)
	_rock(Vector3(1.38, 0.05, 1.15), 0.58)
	_reeds()
	var bank := BoxMesh.new()
	bank.size = Vector3(138, 0.42, 14)
	_mesh(bank, Vector3(0, -0.13, -46), Color("#4f6051"), stage)

func _make_water(size: Vector2, center: Vector3, colors: Array = []) -> void:
	var lake := PlaneMesh.new()
	lake.size = size
	var instance := _mesh(lake, center, Color.WHITE, stage)
	water = ShaderMaterial.new()
	water.shader = Landscape
	water.set_shader_parameter("water", true)
	if not colors.is_empty():
		water.set_shader_parameter("water_dark", colors[0])
		water.set_shader_parameter("water_light", colors[1])
	instance.material_override = water
	_woods(42, -52.0, -39.0, 62.0)

func _trail() -> void:
	_woods(46, -36.0, -13.0, 34.0)
	for i in 18:
		var x := random.randf_range(-18, 18)
		_rock(Vector3(x, 0.03, random.randf_range(-11, 2)), random.randf_range(0.22, 0.64))
	for x in [-3.2, -2.4, 2.6, 3.4]:
		_box(Vector3(x, 0.29, -5.5), Vector3(0.12, 0.58, 0.12), Color("#685747"), stage, false, "wood")
	_box(Vector3(-2.8, 0.41, -5.5), Vector3(0.95, 0.08, 0.08), Color("#967859"), stage, false, "wood")
	_box(Vector3(3.0, 0.41, -5.5), Vector3(0.95, 0.08, 0.08), Color("#967859"), stage, false, "wood")
	runner = _person(Vector3(0, 0, -3.55), Color("#df8154"), true)
	_pine(Vector3(-5.9, 0, -2.0), 6.3)
	_pine(Vector3(6.5, 0, -1.1), 7.4)

func _cabin() -> void:
	_woods(48, -35.0, -13.0, 32.0)
	var center := Vector3(1.2, 0, -5.4)
	_box(center + Vector3(0, 1.19, 0), Vector3(5.1, 2.38, 3.6), Color("#574e49"), stage, true, "wood")
	var gable := StandardMaterial3D.new()
	gable.cull_mode = BaseMaterial3D.CULL_DISABLED
	gable.albedo_color = Color("#705e55")
	Detail.tile(gable, "wood")
	for z in [-1.81, 1.81]:
		_surface(PackedVector3Array([
			center + Vector3(-2.55, 2.37, z),
			center + Vector3(0, 3.40, z),
			center + Vector3(2.55, 2.37, z)
		]), PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE]), stage, gable)
	for row in 9:
		_box(center + Vector3(0, 0.13 + row * 0.26, 1.82), Vector3(5.14, 0.21, 0.095), Color("#7e6856").darkened((row % 3) * 0.05), stage, false, "wood")
	for side in [-1, 1]:
		var roof := _box(center + Vector3(side * 1.31, 2.91, 0), Vector3(3.17, 0.19, 4.17), Color("#383b46"), stage, false, "metal")
		roof.rotation.z = -side * 0.38
		for z in range(-4, 5):
			var rib := _box(center + Vector3(side * 1.31, 3.00, z * 0.46), Vector3(3.15, 0.045, 0.04), Color("#545464"), stage, false, "metal")
			rib.rotation.z = roof.rotation.z
	var door := center + Vector3(1.04, 0.96, 1.9)
	_box(door, Vector3(0.88, 1.9, 0.09), Color("#403c3a"), stage, false, "wood")
	_sphere(door + Vector3(-0.29, 0.06, 0.09), Vector3.ONE * 0.036, Color("#ddae6d"), stage)
	var window := center + Vector3(-1.12, 1.42, 1.91)
	_box(window, Vector3(1.43, 1.01, 0.12), Color("#332e31"), stage, false, "wood")
	_glow(window + Vector3(0, 0, 0.072), Vector3(1.24, 0.82, 0.03), Color("#ffbf71"))
	_box(window + Vector3(0, 0, 0.1), Vector3(0.06, 0.91, 0.06), Color("#775e54"), stage, false, "wood")
	_box(window + Vector3(0, 0, 0.1), Vector3(1.36, 0.065, 0.06), Color("#775e54"), stage, false, "wood")
	var bench := Vector3(-1.24, 0.66, 0.55)
	_box(bench, Vector3(0.93, 0.12, 0.69), Color("#735f55"), stage, true, "wood")
	for x in [-0.34, 0.34]:
		for z in [-0.24, 0.24]:
			_box(bench + Vector3(x, -0.33, z), Vector3(0.11, 0.63, 0.11), Color("#4a4447"), stage, false, "wood")
	_glow(bench + Vector3(0, 0.24, 0), Vector3(0.19, 0.28, 0.18), Color("#ffc574"))
	for y in [0.095, 0.40]:
		_box(bench + Vector3(0, y, 0), Vector3(0.25, 0.05, 0.25), Color("#433a39"), stage, true, "metal")
	var lantern := OmniLight3D.new()
	lantern.position = bench + Vector3(0, 0.38, 0.15)
	lantern.light_color = Color("#ffac59")
	lantern.light_energy = 0.85
	lantern.omni_range = 4.0
	stage.add_child(lantern)
	_pine(Vector3(-4.3, 0, -1.4), 6.4)
	_pine(Vector3(5.4, 0, -2.7), 7.2)
	_reeds()

func _woods(count: int, low_z: float, high_z: float, spread: float) -> void:
	for i in count:
		var x := random.randf_range(-spread, spread)
		_pine(Vector3(x, 0, random.randf_range(low_z, high_z)), random.randf_range(2.0, 6.0))

func _reeds() -> void:
	for i in 23:
		var x := random.randf_range(-7, 7)
		if absf(x) < 1.7:
			continue
		var z := _shore(x) + 0.45 if index == 0 else random.randf_range(-1.6, 2.2)
		for blade in 4:
			var height := random.randf_range(0.24, 0.62)
			var grass := _box(Vector3(x + blade * 0.064, height * 0.46, z), Vector3(0.022, height, 0.018), Color("#9b9058"), stage)
			grass.rotation.z = random.randf_range(-0.32, 0.32)

func _pine(position: Vector3, height: float) -> void:
	var muted := index == 2
	var bark := Color("#5b5343") if not muted else Color("#45434a")
	_column(position + Vector3(0, height * 0.29, 0), height * 0.028, height * 0.58, bark, stage, "bark")
	for layer in 4:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.03
		cone.bottom_radius = height * (0.205 - layer * 0.033)
		cone.height = height * 0.41
		cone.radial_segments = 8
		var tint := Color("#455a42") if not muted else Color("#37434b")
		var foliage := _mesh(cone, position + Vector3(0, height * (0.39 + layer * 0.145), 0), tint.lightened(layer * 0.042), stage)
		foliage.rotation.y = layer * 0.51 + position.x * 2.0
	if absf(position.z) < 8.0:
		var trunk := _box(position + Vector3(0, height * 0.46, 0), Vector3(height * 0.10, height * 0.91, height * 0.10), bark, stage, true)
		trunk.visible = false

func _rock(position: Vector3, radius: float) -> void:
	var rock := _sphere(position, Vector3(radius, radius * 0.52, radius * 0.73), Color("#878577"), stage, "stone")
	rock.rotation.y = random.randf_range(-PI, PI)

func _person(position: Vector3, coat: Color, moving: bool) -> Node3D:
	var person := Node3D.new()
	person.position = position
	stage.add_child(person)
	var skin := Color("#ca946e")
	var pants := Color("#303d41")
	var hair := Color("#4c372d")
	_sphere(Vector3(0, 1.28, 0), Vector3(0.23, 0.34, 0.127), coat, person, "linen")
	_sphere(Vector3(0, 0.97, 0), Vector3(0.171, 0.15, 0.109), pants, person, "linen")
	_column(Vector3(0, 1.57, 0), 0.059, 0.16, skin, person)
	_sphere(Vector3(0, 1.71, 0), Vector3(0.111, 0.142, 0.107), skin, person)
	_sphere(Vector3(0, 1.79, -0.018), Vector3(0.114, 0.084, 0.110), hair, person)
	_sphere(Vector3(0, 1.699, 0.101), Vector3(0.025, 0.033, 0.026), skin, person)
	for side in [-1, 1]:
		_sphere(Vector3(side * 0.045, 1.74, 0.091), Vector3(0.015, 0.009, 0.012), hair, person)
		var leg := _joint(person, Vector3(side * 0.094, 0.97, 0), 0.017 * side)
		_column(Vector3(0, -0.245, 0), 0.077, 0.48, pants, leg, "linen")
		_column(Vector3(0, -0.68, 0), 0.065, 0.44, pants, leg, "linen")
		_sphere(Vector3(0, -0.899, 0.064), Vector3(0.081, 0.065, 0.145), Color("#443b36"), leg)
		if moving:
			runner_limbs.append(leg)
	for side in [-1, 1]:
		var arm := _joint(person, Vector3(side * 0.206, 1.49, 0), side * 0.14)
		_column(Vector3(0, -0.14, 0), 0.059, 0.30, coat, arm, "linen")
		var forearm := _joint(arm, Vector3(0, -0.27, 0), 0.0)
		forearm.rotation.x = -0.98 if moving else -0.12
		_column(Vector3(0, -0.113, 0), 0.049, 0.27, coat, forearm, "linen")
		_sphere(Vector3(0, -0.259, 0), Vector3(0.046, 0.065, 0.045), skin, forearm)
		if moving:
			runner_limbs.append(arm)
	if moving:
		_box(Vector3(0, 1.30, 0.137), Vector3(0.20, 0.18, 0.024), Color("#e4d4b8"), person)
	else:
		_sphere(Vector3(0, 1.50, 0.02), Vector3(0.147, 0.055, 0.133), Color("#6c4f3c"), person)
	var collider := _box(Vector3(0, 0.95, 0), Vector3(0.47, 1.86, 0.32), coat, person, true)
	collider.visible = false
	return person

func _joint(parent: Node3D, position: Vector3, tilt: float) -> Node3D:
	var joint := Node3D.new()
	joint.position = position
	joint.rotation.z = tilt
	parent.add_child(joint)
	return joint

func _mesh(shape: Mesh, position: Vector3, color: Color, parent: Node3D, kind := "") -> MeshInstance3D:
	var local := kind == "linen"
	var width := 1.25 if local and shape is SphereMesh else 0.0
	var key := [color, kind, width]
	if not materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.92
		if not kind.is_empty():
			Detail.tile(material, kind, not local, width)
		materials[key] = material
	var part := MeshInstance3D.new()
	part.mesh = shape
	part.material_override = materials[key]
	part.position = position
	parent.add_child(part)
	return part

func _box(position: Vector3, size: Vector3, color: Color, parent: Node3D, collider := false, kind := "") -> MeshInstance3D:
	var shape := BoxMesh.new()
	shape.size = size
	var part := _mesh(shape, position, color, parent, kind)
	if collider:
		var body := StaticBody3D.new()
		body.position = position
		parent.add_child(body)
		var hit := CollisionShape3D.new()
		var bounds := BoxShape3D.new()
		bounds.size = size
		hit.shape = bounds
		body.add_child(hit)
	return part

func _sphere(position: Vector3, scale_by: Vector3, color: Color, parent: Node3D, kind := "") -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = 1
	shape.height = 2
	shape.rings = 7
	shape.radial_segments = 12
	var part := _mesh(shape, position, color, parent, kind)
	part.scale = scale_by
	return part

func _column(position: Vector3, radius: float, height: float, color: Color, parent: Node3D, kind := "") -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius * 0.87
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = 10
	_mesh(shape, position, color, parent, kind)

func _glow(position: Vector3, size: Vector3, color: Color) -> void:
	var part := _box(position, size, color, stage)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 0.65
	part.material_override = material
