extends RefCounted

# Tile width in metres, microsurface roughness, normal strength, metallic fraction.
const FINISHES := {
	"wood": [1.30, 0.59, 0.78, 0.0],
	"bark": [0.82, 0.96, 0.86, 0.0],
	"stone": [2.10, 0.90, 0.78, 0.0],
	"paving": [3.2, 0.72, 0.93, 0.0],
	"plaster": [1.12, 0.85, 0.82, 0.0],
	"metal": [0.70, 0.48, 0.68, 0.56],
	"rubber": [0.17, 0.86, 0.60, 0.0],
	"linen": [0.27, 0.93, 0.70, 0.0],
	"glaze": [0.24, 0.26, 0.72, 0.0],
	"gravel": [2.7, 0.96, 0.70, 0.0],
	"soil": [2.8, 0.98, 0.64, 0.0],
}
const GROUND_MAPS := ["forest_ground_04", "rocky_trail", "coast_sand_01", "moon_02"]
const ROUND_WALLS := ["castle rt", "castle.001 rt", "castle.002 rt", "castle.004 rt", "castle.005 rt"]
const FILTER := BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func tile(mat: BaseMaterial3D, kind: String, world_space := true, width := 0.0) -> void:
	var finish: Array = FINISHES[kind]
	var path := "res://assets/detail/" + kind
	mat.texture_filter = FILTER
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = world_space
	mat.uv1_triplanar_sharpness = 5.0
	mat.uv1_scale = Vector3.ONE / (width if width > 0.0 else float(finish[0]))
	mat.albedo_texture = load(path + ".jpg")
	# The monochrome tiles average 0.86 sRGB. Keep the original tint and exposure.
	var tint := mat.albedo_color
	mat.albedo_color = Color(tint.r / 0.87, tint.g / 0.87, tint.b / 0.87, tint.a)
	mat.normal_enabled = true
	mat.normal_texture = load(path + "_n.jpg")
	mat.normal_scale = finish[2]
	mat.roughness = finish[1]
	if kind != "soil" and kind != "gravel":
		mat.roughness_texture = load(path + "_r.jpg")
		mat.roughness = minf(1.0, mat.roughness / 0.87)
	mat.metallic = finish[3]

static func _plain_finish(label: String) -> String:
	if "floor_01" in label or "stones_01_tile" in label or label in ["platform concrete", "pavement"]:
		return "paving"
	if label in ["dark walnut", "bench wood"] or "wood" in label or "timber" in label:
		return "wood"
	if label in ["oxblood bookcloth", "carpet", "sofa under.001 rt"] or "fabric" in label:
		return "linen"
	if label in ["warm porcelain", "indigo ceramic", "white ceramic.001 rt"]:
		return "glaze"
	if "grass" in label or label in ["planting strip", "forest ground"]:
		return "soil"
	if label in ["track ballast", "pale gravel", "trail clay"]:
		return "gravel"
	if "rubber" in label:
		return "rubber"
	if "steel" in label or "metal" in label or "alloy" in label or "chrome" in label:
		return "metal"
	if "bark" in label:
		return "bark"
	if "plaster" in label or label in ["muted green wall", "white_mat rt", "kitchen cabinets rt"]:
		return "plaster"
	for token in ["stone", "column", "asphalt", "concrete", "brick", "pavement", "ornament"]:
		if token in label:
			return "stone"
	return ""

static func _finish(mat: BaseMaterial3D, scene: String) -> void:
	mat.texture_filter = FILTER
	var label := mat.resource_name.to_lower()
	# Cutouts belong in the depth buffer before the photographic lens pass.
	if mat.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA, BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS] and mat.albedo_color.a > 0.99 and mat.albedo_texture:
		if "plantpots" in label or "_pot" in label or "planter_box" in label or "trunk" in label:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
		else:
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = 0.38
	if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
		return
	# The island's curved retaining walls collapse to one UV on the reduced mesh.
	if scene == "scanlands" and label in ROUND_WALLS:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3.ONE / 8.0
		mat.albedo_texture = load("res://assets/scenes/stone_fort_modular_fort_01_wall_diff_1k.jpg")
		mat.albedo_color = Color(1.22, 1.23, 1.26)
		mat.normal_texture = load("res://assets/scenes/stone_fort_modular_fort_01_wall_nor_gl_1k.jpg")
		mat.normal_enabled = true
		mat.normal_scale = 0.75
		return
	if scene == "scanlands" and label in ["material.052 rt", "material.055 rt"]:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = true
		mat.uv1_scale = Vector3(1.0, 1.6, 1.0) / 13.0
	if label in GROUND_MAPS:
		mat.roughness_texture = load("res://assets/detail/" + label + "_r.jpg")
		mat.roughness = 1.0
		return
	if mat.normal_texture or mat.roughness_texture:
		if label == "white wall rt":
			mat.normal_scale = 0.4
		return
	if not mat.albedo_texture:
		var kind := _plain_finish(label)
		if scene == "scanlands" and label.begins_with("material."):
			kind = "stone"
		if not kind.is_empty():
			tile(mat, kind)
		return
	# Retain the source UVs on painted surfaces, illustrations, and texture atlases.
	var relief := "res://assets/detail/" + mat.albedo_texture.resource_path.get_file().get_basename() + "_n.jpg"
	if ResourceLoader.exists(relief):
		mat.normal_texture = load(relief)
		mat.normal_enabled = true
		mat.normal_scale = 0.65
	if "wood" in label or "timber" in label:
		mat.roughness = 0.56
	elif "metal" in label or "steel" in label:
		mat.metallic = 0.48
		mat.roughness = 0.44
	elif "marble" in label or "marmol" in label or "wet" in label:
		mat.roughness = 0.34
	elif "fabric" in label or "sofa" in label:
		mat.roughness = 0.95
	elif "plastic" in label:
		mat.roughness = 0.5

static func dress(model: Node3D, scene: String) -> void:
	# Share variants within this stage, without mutating the imported PackedScene.
	var variants := {}
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var part := child as MeshInstance3D
		if not part.mesh or part.name.begins_with("Collision_"):
			continue
		for i in part.mesh.get_surface_count():
			var original := part.get_active_material(i) as BaseMaterial3D
			if not original:
				continue
			if not variants.has(original):
				var mat := original.duplicate() as BaseMaterial3D
				_finish(mat, scene)
				variants[original] = mat
			part.set_surface_override_material(i, variants[original])
