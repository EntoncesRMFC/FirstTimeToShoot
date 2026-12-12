extends TextureRect

const HeldLens := preload("res://held_lens.gd")
const Detail := preload("res://surface_detail.gd")
const Catalog := preload("res://lens_catalog.gd")
const WALK_FOV := 60.0
const CARRY_POSITION := Vector3(0.09, -0.224, -0.63)
const RAISED_POSITION := Vector3(0.0, -0.025, -0.43)
const LENS_MOUNT := Vector3(-0.026, 0.002, -0.061)
# Barrel twist in degrees, distance from the mount, and blend toward the lowered hand.
const LENS_UNLOCKED := Vector3(48.0, 0.0, 0.0)
const LENS_DETACHED := Vector3(48.0, 0.18, 0.0)
const LENS_LOWERED := Vector3(48.0, 0.18, 1.0)
const LEFT_WRIST := Vector3(-0.157, -0.083, -0.027)
const RIGHT_WRIST := Vector3(0.174, -0.063, 0.035)
const SLEEVE_POINTS := [0.0, 0.82, 0.925, 0.95, 1.0]
# Pitch, yaw, roll, and blend from the carrying pose.
const INSPECT_UP := Vector4(120.0, 5.0, -6.0, 1.0)
const INSPECT_DOWN := Vector4(155.0, 5.0, -9.0, 1.0)
const INSPECT_LEFT := Vector4(137.0, -42.0, 9.0, 1.0)
const INSPECT_RIGHT := Vector4(137.0, 43.0, -11.0, 1.0)
const INSPECT_RETURN_TIME := 0.46

signal inspection_changed
signal lens_change_finished

enum InspectionState { IDLE, SCANNING, HOLDING, RETURNING }

var viewport := SubViewport.new()
var hands := Node3D.new()
var grip := Node3D.new()
var support_hand := Node3D.new()
var left_sleeve: Array[MeshInstance3D] = []
var right_sleeve: Array[MeshInstance3D] = []
var mounted_lens: HeldLens
var requested_lens := Catalog.DEFAULT
var requested_focal := 35.0
var lift := 0.0
var lens_change_motion: Tween
var changing_lens: bool:
	get:
		return lens_change_motion != null
var lens_change_blend := 0.0
var lens_change_pose := Vector3.ZERO
var lens_change_reach := 0.0
var inspection_state := InspectionState.IDLE
var inspecting: bool:
	get:
		return inspection_state != InspectionState.IDLE
var inspection_pose := Vector4.ZERO
var inspection_held := false
var inspection_motion: Tween
var stride := 0.0
var sway := Vector2.ZERO
var shell := _material("#273138", 0.61, 0.23)
var rubber := _material("#141b1e", 0.91)
var metal := _material("#51616a", 0.43, 0.52)
var fabric := _material("#263b3b", 0.93)
var cuff := _material("#192a2d", 0.92)
var seam := _material("#3c5655", 0.86)
var skin := _material("#bb805b", 0.72)
var nails := _material("#d19d85", 0.58)
var screen_glass := _material("#14252d", 0.26, 0.19)
var trim := _material("#7297a4", 0.54)

func _ready() -> void:
	Detail.tile(shell, "metal", false, 0.19)
	Detail.tile(rubber, "rubber", false, 0.11)
	Detail.tile(fabric, "linen", false, 0.17)
	Detail.tile(cuff, "linen", false, 0.14)
	mouse_filter = MOUSE_FILTER_IGNORE
	expand_mode = EXPAND_IGNORE_SIZE
	stretch_mode = STRETCH_SCALE
	viewport.size = Vector2i(768, 512)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = WALK_FOV
	camera.near = 0.03
	viewport.add_child(camera)
	camera.current = true
	var world_light := WorldEnvironment.new()
	var lighting := Environment.new()
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color("#c4d8e4")
	lighting.ambient_light_energy = 0.65
	world_light.environment = lighting
	viewport.add_child(world_light)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-47, -36, 0)
	key.light_color = Color("#ffe1bd")
	key.light_energy = 1.05
	viewport.add_child(key)
	viewport.add_child(hands)
	hands.add_child(grip)
	grip.add_child(support_hand)
	_build_camera()
	_build_hands()
	texture = viewport.get_texture()
	get_window().focus_exited.connect(release_inspection)
	_sync_lens()

func present(show_model: bool) -> void:
	visible = show_model
	if show_model:
		_sync_lens()
	else:
		if inspection_motion:
			inspection_motion.kill()
			inspection_motion = null
		inspection_held = false
		inspection_pose = Vector4.ZERO
		_set_inspection_state(InspectionState.IDLE)
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

func set_lens(id: String, focal: float) -> void:
	if requested_lens == id and requested_focal == focal:
		return
	requested_lens = id
	requested_focal = focal
	if visible:
		_sync_lens()

func _sync_lens() -> void:
	if changing_lens:
		return
	if not mounted_lens or mounted_lens.lens_id != requested_lens:
		if mounted_lens:
			mounted_lens.free()
		mounted_lens = _make_lens(requested_lens)
	mounted_lens.set_focal_length(requested_focal)
	support_hand.position = _support_offset()
	_pose()

func _make_lens(id: String) -> HeldLens:
	var lens := HeldLens.new()
	lens.position = LENS_MOUNT
	grip.add_child(lens)
	lens.mount(id)
	return lens

func _support_offset() -> Vector3:
	var extra_radius := maxf(0.0, mounted_lens.radius - 0.062)
	var reach := clampf((mounted_lens.effective_length() - 0.133) * 0.40, -0.018, 0.14)
	return Vector3(-extra_radius * 0.55, -extra_radius * 0.75, -reach)

func change_lens(id: String, focal: float) -> void:
	var replacement := _make_lens(id)
	replacement.set_focal_length(focal)
	replacement.hide()
	lens_change_reach = maxf(mounted_lens.effective_length(), replacement.effective_length())
	lens_change_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var motion := lens_change_motion
	motion.tween_method(_blend_lens_change, 0.0, 1.0, 0.43)
	motion.parallel().tween_method(set_lift, lift, 0.0, 0.43)
	motion.tween_method(_pose_lens_change, Vector3.ZERO, LENS_UNLOCKED, 0.38)
	motion.tween_method(_pose_lens_change, LENS_UNLOCKED, LENS_DETACHED, 0.28)
	motion.tween_method(_pose_lens_change, LENS_DETACHED, LENS_LOWERED, 0.48)
	motion.tween_callback(_exchange_lowered_lens.bind(replacement))
	motion.tween_interval(0.20)
	motion.tween_method(_pose_lens_change, LENS_LOWERED, LENS_DETACHED, 0.49)
	motion.tween_method(_pose_lens_change, LENS_DETACHED, LENS_UNLOCKED, 0.29)
	motion.tween_method(_pose_lens_change, LENS_UNLOCKED, Vector3.ZERO, 0.38)
	motion.tween_method(_blend_lens_change, 1.0, 0.0, 0.43)
	motion.finished.connect(func():
		lens_change_motion = null
		support_hand.transform = Transform3D(Basis.IDENTITY, _support_offset())
		_pose()
		lens_change_finished.emit())

func _exchange_lowered_lens(replacement: HeldLens) -> void:
	mounted_lens.free()
	mounted_lens = replacement
	_pose()
	mounted_lens.show()

func _blend_lens_change(blend: float) -> void:
	lens_change_blend = blend
	_pose()

func _pose_lens_change(pose: Vector3) -> void:
	lens_change_pose = pose
	_pose()

func press_inspection() -> void:
	inspection_held = true
	if inspection_state == InspectionState.SCANNING or inspection_state == InspectionState.HOLDING:
		return
	_set_inspection_state(InspectionState.SCANNING)
	var motion := _inspection_tween()
	motion.tween_method(_set_inspection_pose, inspection_pose, INSPECT_UP, 0.60)
	motion.tween_method(_set_inspection_pose, INSPECT_UP, INSPECT_DOWN, 0.49)
	motion.tween_method(_set_inspection_pose, INSPECT_DOWN, INSPECT_LEFT, 0.54)
	motion.finished.connect(_reach_side.bind(false))

func release_inspection() -> void:
	inspection_held = false
	if inspection_state == InspectionState.HOLDING:
		_return_from_inspection(INSPECT_RETURN_TIME)

func cancel_inspection(duration := INSPECT_RETURN_TIME) -> void:
	inspection_held = false
	if inspecting:
		_return_from_inspection(duration)

func _reach_side(last_side: bool) -> void:
	inspection_motion = null
	if inspection_held:
		_set_inspection_state(InspectionState.HOLDING)
	elif last_side:
		_return_from_inspection(INSPECT_RETURN_TIME)
	else:
		var motion := _inspection_tween()
		motion.tween_method(_set_inspection_pose, inspection_pose, INSPECT_RIGHT, 0.75)
		motion.finished.connect(_reach_side.bind(true))

func _return_from_inspection(duration: float) -> void:
	_set_inspection_state(InspectionState.RETURNING)
	var motion := _inspection_tween()
	motion.tween_method(_set_inspection_pose, inspection_pose, Vector4.ZERO, duration)
	motion.finished.connect(func():
		inspection_motion = null
		_set_inspection_state(InspectionState.IDLE))

func _inspection_tween() -> Tween:
	if inspection_motion:
		inspection_motion.kill()
	inspection_motion = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	return inspection_motion

func _set_inspection_state(state: InspectionState) -> void:
	if inspection_state != state:
		inspection_state = state
		inspection_changed.emit()

func _set_inspection_pose(pose: Vector4) -> void:
	inspection_pose = pose
	_pose()

func set_lift(amount: float) -> void:
	lift = amount
	_pose()

func advance(delta: float, walking: bool) -> void:
	if walking:
		stride += delta * 12.0
	var target := Vector2(sin(stride * 0.5) * 0.007, cos(stride) * 0.006) if walking else Vector2.ZERO
	var next := sway.move_toward(target, delta * 0.16)
	if next != sway:
		sway = next
		if inspection_pose.w < 1.0:
			_pose()

func _pose() -> void:
	var inspection := inspection_pose.w
	var length := mounted_lens.effective_length()
	var inspect_position := Vector3(-0.055 - 0.0007 * inspection_pose.y, -0.154 - length * 0.35, -0.69 - length * 0.60)
	hands.position = CARRY_POSITION.lerp(RAISED_POSITION, lift).lerp(inspect_position, inspection)
	hands.position += (1.0 - inspection) * Vector3(sway.x, sway.y, 0.0)
	var carry_rotation := Vector3(lerpf(-13.0, 0.0, lift), lerpf(9.0, 0.0, lift), lerpf(-5.0, 0.0, lift) + sway.x * 150.0)
	hands.rotation_degrees = carry_rotation.lerp(Vector3.ZERO, inspection)
	grip.rotation_degrees = Vector3(inspection_pose.x, inspection_pose.y, inspection_pose.z)
	if changing_lens:
		_pose_lens_exchange()
	var reach := (CARRY_POSITION.z - hands.position.z) * maxf(inspection, lens_change_blend)
	_fit_sleeve(left_sleeve, Vector3(-0.40, -0.30 - inspection * 0.17, 0.25 + reach),
		grip.transform * (support_hand.transform * LEFT_WRIST))
	_fit_sleeve(right_sleeve, Vector3(0.38, -0.31 - inspection * 0.17, 0.23 + reach),
		grip.transform * RIGHT_WRIST)
	if visible:
		viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _pose_lens_exchange() -> void:
	# The right hand braces the body while the left follows the lens around its mount axis.
	var twist := (lens_change_pose.x / LENS_UNLOCKED.x) * (1.0 - lens_change_pose.z)
	var working_position := Vector3(0.15, -0.245, -0.77 - lens_change_reach * 0.50)
	hands.position = hands.position.lerp(working_position, lens_change_blend)
	hands.rotation_degrees *= 1.0 - lens_change_blend
	grip.rotation_degrees = Vector3(145.0, -42.0 + twist * 5.0, 8.0 - twist * 6.0) * lens_change_blend
	var lowered := Vector3(-0.24, -0.78, -0.03) * lens_change_pose.z
	mounted_lens.position = LENS_MOUNT + Vector3(0.0, 0.0, -lens_change_pose.y) + grip.basis.inverse() * lowered
	mounted_lens.rotation_degrees.z = lens_change_pose.x
	support_hand.transform = mounted_lens.transform * Transform3D(Basis.IDENTITY, _support_offset() - LENS_MOUNT)

func _build_camera() -> void:
	_box(Vector3.ZERO, Vector3(0.285, 0.166, 0.118), 0.012, shell)
	_cylinder(LENS_MOUNT + Vector3(0.0, 0.0, -0.003), 0.053, 0.011, rubber, true)
	var rim := TorusMesh.new()
	rim.inner_radius = 0.050
	rim.outer_radius = 0.065
	rim.rings = 32
	rim.ring_segments = 12
	var mount_ring := _part(rim, LENS_MOUNT + Vector3(0.0, 0.0, -0.009), metal)
	mount_ring.rotation.x = PI * 0.5
	mount_ring.scale.y = 0.53
	_box(LENS_MOUNT + Vector3(0.0, 0.0, -0.009), Vector3(0.065, 0.043, 0.003), 0.001, screen_glass)
	_cylinder(LENS_MOUNT + Vector3(0.071, 0.024, -0.005), 0.008, 0.008, metal, true)
	_box(Vector3(0.12, -0.008, -0.009), Vector3(0.076, 0.161, 0.148), 0.018, rubber)
	_box(Vector3(-0.019, -0.008, 0.061), Vector3(0.201, 0.121, 0.015), 0.005, rubber)
	_box(Vector3(-0.024, -0.009, 0.069), Vector3(0.172, 0.097, 0.006), 0.003, screen_glass)
	_box(Vector3(-0.024, 0.034, 0.073), Vector3(0.158, 0.002, 0.001), 0.0004, trim)
	for x: float in [-0.097, 0.049]:
		for y: float in [-0.045, 0.018]:
			_box(Vector3(x, y, 0.073), Vector3(0.011, 0.0025, 0.001), 0.0004, trim)
	_box(Vector3(-0.031, 0.085, -0.009), Vector3(0.090, 0.060, 0.091), 0.014, shell)
	_box(Vector3(-0.031, 0.085, 0.046), Vector3(0.065, 0.037, 0.019), 0.006, rubber)
	_box(Vector3(-0.031, 0.084, 0.057), Vector3(0.042, 0.021, 0.005), 0.003, screen_glass)
	_box(Vector3(-0.031, 0.116, -0.024), Vector3(0.040, 0.005, 0.037), 0.002, metal)
	_box(Vector3(-0.100, 0.084, -0.003), Vector3(0.053, 0.010, 0.041), 0.005, shell)
	_cylinder(Vector3(0.084, 0.091, 0.019), 0.025, 0.013, rubber)
	_cylinder(Vector3(0.084, 0.099, 0.019), 0.021, 0.004, metal)
	_cylinder(Vector3(0.134, 0.082, -0.044), 0.015, 0.010, metal)
	for y: float in [-0.058, -0.032, 0.024, 0.049]:
		_cylinder(Vector3(0.089, y, 0.063), 0.0065, 0.005, metal, true)
	_cylinder(Vector3(0.087, -0.005, 0.065), 0.016, 0.005, rubber, true)
	_cylinder(Vector3(0.087, -0.005, 0.069), 0.008, 0.004, metal, true)
	_cylinder(Vector3(0.114, -0.056, 0.064), 0.003, 0.003, trim, true)

func _build_hands() -> void:
	left_sleeve = _make_sleeve()
	right_sleeve = _make_sleeve()
	var left := _ellipsoid(Vector3(-0.147, -0.081, -0.041), Vector3(0.039, 0.026, 0.046), skin, support_hand)
	left.rotation.z = 0.37
	var right := _ellipsoid(Vector3(0.155, -0.024, 0.037), Vector3(0.034, 0.054, 0.029), skin)
	right.rotation.z = -0.19
	# Fingers of the left hand cradle the barrel from underneath.
	for i in 4:
		var z := -0.036 - i * 0.018
		_digit(Vector3(-0.149, -0.079, z), Vector3(-0.113, -0.088, z),
			Vector3(-0.072, -0.073 + i * 0.003, z - 0.008), 0.0095, support_hand)
	_digit(Vector3(-0.161, -0.062, -0.039), Vector3(-0.152, -0.027, -0.069),
		Vector3(-0.123, -0.009, -0.092), 0.012, support_hand)
	# The index finger rests on the shutter and the other fingers wrap the grip.
	_digit(Vector3(0.161, 0.020, 0.048), Vector3(0.151, 0.077, 0.013),
		Vector3(0.137, 0.084, -0.039), 0.010)
	for i in 3:
		var y := -0.010 - i * 0.019
		_digit(Vector3(0.171, y, 0.024), Vector3(0.161, y - 0.002, -0.040),
			Vector3(0.130, y + 0.001, -0.072), 0.009)
	_digit(Vector3(0.161, -0.027, 0.046), Vector3(0.129, 0.007, 0.079),
		Vector3(0.102, 0.015, 0.078), 0.011)
	_ellipsoid(Vector3(0.106, 0.015, 0.087), Vector3(0.010, 0.005, 0.0016), nails)

func _make_sleeve() -> Array[MeshInstance3D]:
	return [
		_segment(Vector3.ZERO, Vector3.UP, 0.057, 0.033, fabric, hands),
		_segment(Vector3.ZERO, Vector3.UP, 0.0345, 0.028, cuff, hands),
		_segment(Vector3.ZERO, Vector3.UP, 0.029, 0.028, seam, hands),
		_segment(Vector3.ZERO, Vector3.UP, 0.025, 0.022, skin, hands),
	]

func _fit_sleeve(segments: Array[MeshInstance3D], elbow: Vector3, wrist: Vector3) -> void:
	for i in segments.size():
		var start := elbow.lerp(wrist, SLEEVE_POINTS[i])
		var end := elbow.lerp(wrist, SLEEVE_POINTS[i + 1])
		var piece := segments[i]
		piece.position = (start + end) * 0.5
		piece.quaternion = Quaternion(Vector3.UP, start.direction_to(end))
		piece.scale.y = start.distance_to(end)

func _digit(start: Vector3, knuckle: Vector3, tip: Vector3, radius: float, parent: Node3D = null) -> void:
	_segment(start, knuckle, radius, radius * 0.88, skin, parent)
	_segment(knuckle, tip, radius * 0.88, radius * 0.73, skin, parent)
	_ellipsoid(knuckle, Vector3.ONE * radius * 0.88, skin, parent)
	_ellipsoid(tip, Vector3.ONE * radius * 0.73, skin, parent)

func _segment(start: Vector3, end: Vector3, start_radius: float, end_radius: float, surface: Material, parent: Node3D = null) -> MeshInstance3D:
	var shape := CylinderMesh.new()
	shape.height = start.distance_to(end)
	shape.bottom_radius = start_radius
	shape.top_radius = end_radius
	shape.radial_segments = 12
	shape.rings = 1
	var piece := _part(shape, (start + end) * 0.5, surface, parent)
	piece.quaternion = Quaternion(Vector3.UP, (end - start).normalized())
	return piece

func _ellipsoid(center: Vector3, radii: Vector3, surface: Material, parent: Node3D = null) -> MeshInstance3D:
	var shape := SphereMesh.new()
	shape.radius = 1.0
	shape.height = 2.0
	shape.radial_segments = 16
	shape.rings = 8
	var piece := _part(shape, center, surface, parent)
	piece.scale = radii
	return piece

func _cylinder(center: Vector3, radius: float, height: float, surface: Material, along_z := false) -> void:
	var shape := CylinderMesh.new()
	shape.top_radius = radius
	shape.bottom_radius = radius
	shape.height = height
	shape.radial_segments = 32
	shape.rings = 1
	var piece := _part(shape, center, surface)
	if along_z:
		piece.rotation.x = PI * 0.5

func _box(center: Vector3, dimensions: Vector3, bevel: float, surface: Material) -> MeshInstance3D:
	var shell_mesh := SurfaceTool.new()
	shell_mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := dimensions * 0.5
	var core := half - Vector3.ONE * bevel
	var start := 0
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var width := [-half[u], -core[u], core[u], half[u]]
		var height := [-half[v], -core[v], core[v], half[v]]
		for direction in [-1.0, 1.0]:
			for j in 4:
				for i in 4:
					var p := Vector3.ZERO
					p[axis] = half[axis] * direction
					p[u] = width[i]
					p[v] = height[j]
					var nearest := p.clamp(-core, core)
					var normal := (p - nearest).normalized()
					shell_mesh.set_normal(normal)
					shell_mesh.add_vertex(nearest + normal * bevel)
			for j in 3:
				for i in 3:
					var p := start + j * 4 + i
					var indices := [p, p + 4, p + 1, p + 1, p + 4, p + 5] if direction > 0.0 else [p, p + 1, p + 4, p + 1, p + 5, p + 4]
					for index in indices:
						shell_mesh.add_index(index)
			start += 16
	return _part(shell_mesh.commit(), center, surface)

func _part(shape: Mesh, center: Vector3, surface: Material, parent: Node3D = null) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = shape
	piece.position = center
	piece.material_override = surface
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else grip).add_child(piece)
	return piece

static func _material(color: String, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = Color(color)
	surface.roughness = roughness
	surface.metallic = metallic
	return surface
