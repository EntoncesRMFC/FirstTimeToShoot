extends Node3D

const Catalog := preload("res://lens_catalog.gd")
const Detail := preload("res://surface_detail.gd")

# Approximate display geometry. Sizes are in the same scale as the handheld camera body.
const PROFILES := {
	"ef14_28": {"length": 0.161, "radius": 0.072, "front": 1.08, "grip": Vector2(0.42, 0.26), "red": true, "petals": true},
	"ef24_14": {"length": 0.138, "radius": 0.073, "front": 0.95, "grip": Vector2(0.46, 0.37), "red": true},
	"ef35_14": {"length": 0.155, "radius": 0.071, "front": 0.97, "grip": Vector2(0.57, 0.36), "red": true},
	"ef50_14": {"length": 0.096, "radius": 0.062, "front": 0.87, "grip": Vector2(0.63, 0.34), "gold": true},
	"ef50_18_ii": {"length": 0.072, "radius": 0.059, "front": 0.82, "grip": Vector2(0.82, 0.16)},
	"ef85_12": {"length": 0.155, "radius": 0.087, "front": 0.98, "grip": Vector2(0.53, 0.40), "red": true},
	"ef85_18": {"length": 0.126, "radius": 0.065, "front": 0.87, "grip": Vector2(0.60, 0.42), "gold": true},
	"ef100_28_macro": {"length": 0.190, "radius": 0.069, "front": 0.88, "grip": Vector2(0.49, 0.46), "gold": true},
	"ef135_2": {"length": 0.198, "radius": 0.075, "front": 0.97, "grip": Vector2(0.52, 0.30), "red": true},
	"ef300_4_is": {"length": 0.407, "radius": 0.083, "front": 1.02, "grip": Vector2(0.47, 0.14), "red": true, "ivory": true, "collar": true},
	"ef17_35": {"length": 0.151, "radius": 0.076, "front": 1.01, "grip": Vector2(0.77, 0.15), "zoom": Vector2(0.40, 0.23), "red": true},
	"ef24_85": {"length": 0.126, "radius": 0.064, "front": 0.92, "grip": Vector2(0.82, 0.16), "zoom": Vector2(0.42, 0.27), "travel": 0.049, "gold": true},
	"ef28_70": {"length": 0.191, "radius": 0.078, "front": 1.03, "grip": Vector2(0.78, 0.18), "zoom": Vector2(0.37, 0.27), "travel": 0.031, "red": true},
	"ef70_200": {"length": 0.348, "radius": 0.079, "front": 1.02, "grip": Vector2(0.71, 0.23), "zoom": Vector2(0.37, 0.20), "red": true, "ivory": true, "collar": true},
	"ef100_400": {"length": 0.325, "radius": 0.083, "front": 1.03, "grip": Vector2(0.79, 0.17), "zoom": Vector2(0.41, 0.24), "travel": 0.122, "red": true, "ivory": true, "collar": true},
}

const STEPS := 48

var lens_id := ""
var radius := 0.0
var length := 0.0
var extension := 0.0
var travel := 0.0
var focal_range := Vector2i.ZERO
var front_group: Node3D
var barrel := _surface("#253037", 0.56, 0.18)
var ivory := _surface("#c9c7b8", 0.58, 0.16)
var rubber := _surface("#171e22", 0.92)
var grip_ribs := _surface("#36434a", 0.82)
var mount_metal := _surface("#586770", 0.39, 0.42)
var red := _surface("#c1392f", 0.42, 0.15)
var gold := _surface("#a78b54", 0.46, 0.25)
var glass := _surface("#113b40", 0.23, 0.32)
var inner_glass := _surface("#24535b", 0.20, 0.31)

func _init() -> void:
	Detail.tile(barrel, "metal", false, 0.2)
	Detail.tile(ivory, "metal", false, 0.2)
	Detail.tile(rubber, "rubber", false, 0.12)

func mount(id: String) -> void:
	lens_id = id
	var profile: Dictionary = PROFILES[id]
	length = profile.length
	radius = profile.radius
	travel = profile.get("travel", 0.0)
	focal_range = Catalog.MODELS[id].focal
	var exterior := ivory if profile.get("ivory", false) else barrel
	var front_radius: float = radius * profile.front
	var join := length * (0.65 if travel > 0.0 else 0.89)
	_tube(self, [Vector2(0.057, 0.002), Vector2(0.057, 0.010)], mount_metal)
	_block(self, Vector3(0.0, radius * 0.94, -length * 0.20), Vector3(0.007, 0.004, 0.008), red)
	_tube(self, [
		Vector2(0.054, 0.010), Vector2(radius * 0.91, length * 0.17),
		Vector2(radius, length * 0.32), Vector2(radius, join - 0.003),
		Vector2(radius * 0.97, join)
	], exterior)

	front_group = Node3D.new()
	add_child(front_group)
	_tube(front_group, [
		Vector2(radius * 0.87, join - travel - 0.012), Vector2(radius * 0.87, join - 0.002),
		Vector2(front_radius * 0.96, length - 0.016), Vector2(front_radius, length - 0.005),
		Vector2(front_radius, length + 0.002), Vector2(front_radius * 0.84, length + 0.002),
		Vector2(front_radius * 0.79, length - 0.010)
	], barrel if travel > 0.0 else exterior)
	if profile.get("red", false) or profile.get("gold", false):
		var stripe_depth := length - 0.010
		_tube(front_group, [Vector2(front_radius * 0.994, stripe_depth - 0.002),
			Vector2(front_radius * 0.994, stripe_depth + 0.0015)], red if profile.get("red", false) else gold)
	_glass(front_radius, profile.get("petals", false))

	var main_grip: Vector2 = profile.grip
	_grip(front_group if travel > 0.0 else self, length * main_grip.x, length * main_grip.y,
		front_radius * 1.017 if main_grip.x > 0.68 else radius * 1.02)
	if profile.has("zoom"):
		var zoom: Vector2 = profile.zoom
		_grip(self, length * zoom.x, length * zoom.y, radius * 1.018)
	if profile.get("collar", false):
		_tube(self, [Vector2(radius * 1.07, length * 0.18), Vector2(radius * 1.07, length * 0.25)], exterior)
		_block(self, Vector3(0.0, -radius * 1.04, -length * 0.216), Vector3(0.045, 0.033, 0.044), exterior)
		_block(self, Vector3(0.0, -radius * 1.22, -length * 0.216), Vector3(0.058, 0.012, 0.052), mount_metal)
	_block(self, Vector3(0.0, radius * 0.974, -length * 0.27), Vector3(0.039, 0.005, 0.018), rubber)
	_block(self, Vector3(0.0, radius * 1.01, -length * 0.27), Vector3(0.023, 0.001, 0.006), mount_metal)

func set_focal_length(value: float) -> void:
	if travel == 0.0:
		return
	extension = travel * clampf(inverse_lerp(focal_range.x, focal_range.y, value), 0.0, 1.0)
	front_group.position.z = -extension

func effective_length() -> float:
	return length + extension

func _glass(front_radius: float, petal_hood: bool) -> void:
	var element := SphereMesh.new()
	element.radius = 1.0
	element.height = 2.0
	element.radial_segments = 40
	element.rings = 10
	var front := _mesh(front_group, element, Vector3(0.0, 0.0, -length + 0.012), glass)
	front.scale = Vector3(front_radius * 0.77, front_radius * 0.77, 0.007 if not petal_hood else 0.017)
	_tube(front_group, [
		Vector2(front_radius * 0.81, length - 0.009),
		Vector2(front_radius * 0.84, length - 0.004),
		Vector2(front_radius * 0.86, length - 0.003)
	], inner_glass)
	if petal_hood:
		_tube(front_group, [Vector2(front_radius * 1.03, length - 0.003),
			Vector2(front_radius * 1.04, length + 0.006), Vector2(front_radius * 0.95, length + 0.006),
			Vector2(front_radius * 0.95, length - 0.003)], rubber, true)

func _grip(parent: Node3D, depth: float, width: float, ring_radius: float) -> void:
	_tube(parent, [Vector2(ring_radius * 0.986, depth - width * 0.5),
		Vector2(ring_radius, depth - width * 0.39), Vector2(ring_radius, depth + width * 0.39),
		Vector2(ring_radius * 0.986, depth + width * 0.5)], rubber)
	var rib := BoxMesh.new()
	rib.size = Vector3(0.002, 0.003, width * 0.75)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = rib
	batch.instance_count = STEPS
	for i in STEPS:
		var angle := float(i) * TAU / STEPS
		var position := Vector3(cos(angle) * ring_radius, sin(angle) * ring_radius, -depth)
		batch.set_instance_transform(i, Transform3D(Basis(Vector3.BACK, angle), position))
	var instanced := MultiMeshInstance3D.new()
	instanced.multimesh = batch
	instanced.material_override = grip_ribs
	parent.add_child(instanced)

func _tube(parent: Node3D, rings: Array[Vector2], surface: Material, petal_hood := false) -> void:
	var mesh := SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in rings.size():
		var ring := rings[row]
		for i in STEPS:
			var angle := float(i) * TAU / STEPS
			var petal := 0.027 * pow(absf(sin(angle)), 4.0) if petal_hood and (row == 1 or row == 2) else 0.0
			mesh.add_vertex(Vector3(ring.x * cos(angle), ring.x * sin(angle), -ring.y - petal))
	for row in rings.size() - 1:
		for i in STEPS:
			var p := row * STEPS + i
			var q := row * STEPS + (i + 1) % STEPS
			for index in [p, q, p + STEPS, q, q + STEPS, p + STEPS]:
				mesh.add_index(index)
	mesh.generate_normals()
	_mesh(parent, mesh.commit(), Vector3.ZERO, surface)

func _block(parent: Node3D, center: Vector3, dimensions: Vector3, surface: Material) -> void:
	var box := BoxMesh.new()
	box.size = dimensions
	_mesh(parent, box, center, surface)

func _mesh(parent: Node3D, shape: Mesh, center: Vector3, surface: Material) -> MeshInstance3D:
	var piece := MeshInstance3D.new()
	piece.mesh = shape
	piece.position = center
	piece.material_override = surface
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(piece)
	return piece

static func _surface(color: String, roughness: float, metallic := 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(color)
	material.roughness = roughness
	material.metallic = metallic
	return material
