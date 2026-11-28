extends RefCounted

const GlbData = preload("res://glb_data.gd")
const VehicleManifest = preload("res://vehicle_manifest.gd")
const GameMaterials = preload("res://game_materials.gd")
const TextureSearch = preload("res://texture_search.gd")
const GUIDE_HAIR_PALETTE := "barvy_vlasu.json"
const DEFAULT_GUIDE_HAIR_PRESET := "stredni_hneda_orisek"
const GUIDE_GAME_COLOR := Color(0.14, 0.105, 0.075)
const GUIDE_GAME_HIGHLIGHT := Color(0.28, 0.215, 0.155)
const GUIDE_GAME_BACKLIGHT := Color(0.14, 0.095, 0.055)
const GUIDE_GAME_CARDS := {
	"hair": {"alfa_prah": 0.30, "drsnost": 0.54, "normala_sila": 0.65, "odlesk": 0.16,
		"anizotropie": 0.38, "sila_pohybu": 1.0, "vitr_sila": 0.21},
	"beard": {"alfa_prah": 0.36, "drsnost": 0.58, "normala_sila": 0.65, "odlesk": 0.12,
		"anizotropie": 0.20, "sila_pohybu": 0.35, "vitr_sila": 0.105},
	"brow": {"alfa_prah": 0.44, "alfa_min": 0.14, "drsnost": 0.64, "normala_sila": 0.65,
		"odlesk": 0.08, "anizotropie": 0.12, "pouzij_strand_fade": 0.0, "sila_pohybu": 0.0},
	"lash": {"alfa_prah": 0.32, "drsnost": 0.72, "normala_sila": 0.0,
		"odlesk": 0.06, "anizotropie": 0.0, "pouzij_strand_fade": 0.0, "sila_pohybu": 0.0},
}
const GUIDE_GAME_SHELL_CUTS := [Vector2(0.0, 0.62), Vector2(0.28, 0.84), Vector2(0.54, 1.08)]
const BAKED_GUIDE_SLOTS := ["mat_vlasy_pbr", "mat_vousy_pbr", "mat_strniste_pbr"]
const VEHICLE_DIR := "res://production/vehicles/"
const SHADER_DIR := "res://production/shaders/"
const TEXTURE_DIR := "res://production/textures/"
const IMPORT_FLAGS := GLTFDocument.IMPORT_FLAG_FORCE_DISABLE_MESH_COMPRESSION \
	| GLTFDocument.IMPORT_FLAG_GENERATE_TANGENT_ARRAYS
const SHORT_HAIR_NODES := ["vlasy_mikro_caesar", "vlasy_mikro_swept", "vlasy_lod0",
	"vlasy_lod1", "vlasy_lod1_helma", "vlasy_lod2", "vlasy_lod3_opaque"]
const ALIASES := {
	"kuze": "kuze", "kůže": "kuze", "wob_skin": "kuze",
	"odev": "odev", "oděv": "odev", "wob_cloth": "odev", "vlasy_podklad": "odev",
	"oci": "oko", "oči": "oko", "oko": "oko", "wob_eye": "oko",
	"vlasy_karty": "vlasy_karty", "vousy_karty": "vlasy_karty",
	"rasy_karty": "vlasy_karty", "oboci_karty": "vlasy_karty",
	"vlasy_mikro_4k": "vlasy_mikro_4k", "vousy_mikro_v2_4k": "vlasy_mikro_4k",
	"vousy_strniste_shell": "vousy_strniste_shell", "stubble_shell": "vousy_strniste_shell",
}

enum LoadPhase { FILE, MATERIALS, GEOMETRY, TEXTURES, LODS, SCENE, VIEW }


class SourceNodes extends GLTFDocumentExtension:
	var indices: Dictionary

	func _import_post_parse(state: GLTFState) -> Error:
		var nodes := state.get_nodes()
		for index in range(nodes.size()):
			indices[nodes[index]] = index
		return OK

	func _import_node(_state: GLTFState, gltf_node: GLTFNode, _json: Dictionary, node: Node) -> Error:
		if gltf_node.mesh >= 0:
			node.set_meta(&"_wob_gltf_index", indices[gltf_node])
		return OK

var notes: PackedStringArray:
	get:
		var localized := PackedStringArray()
		for entry in _notes:
			var message := tr(entry[1])
			if not entry[2].is_empty():
				message = message % entry[2]
			localized.append("%s · %s" % [entry[0], message] if not entry[0].is_empty() else message)
		return localized
var counts: Dictionary
var texture_folders := PackedStringArray()
var meshes: Array[MeshInstance3D]
var source: GlbData
var root: Node
var vehicle: RefCounted
var vehicle_state := ""
var guide_hair_palette: Dictionary[String, Dictionary]
var guide_hair_preset := ""
var baked_guide_preview := false
var guide_game_materials := false
var _guide_hair_materials: Dictionary[ShaderMaterial, Dictionary]
var texture_directory := ""
var _pairs: Dictionary
var _resources: Dictionary
var _model_path: String
var _sidecar: Dictionary
var _notes: Array[Array]
var _catalog_hair := false
var _guide_catalog := false
var _short_catalog := false
var _texture_search: TextureSearch
var _companion_hair_shader_code := ""
var _companion_shell_shader_code := ""
var _guide_lod3_material: StandardMaterial3D
var _companion_head: Array[Material]
var _game: GameMaterials
var _used_game_slots: Dictionary[String, bool]
var _document: GLTFDocument
var _state: GLTFState
var _images: Dictionary[String, Image]
var load_timings: Dictionary[String, int]
var texture_cache: TextureCache
var _keep_immutable_tracks := false
var _load_guard := Mutex.new()
var _load_phase := LoadPhase.FILE
var _load_fraction := -1.0


class TextureCache extends RefCounted:
	const LIMIT := 256 * 1024 * 1024

	var _entries: Dictionary[String, Array]
	var _used := 0

	func clear() -> void:
		_entries.clear()
		_used = 0

	func read(path: String) -> Image:
		return read_all(PackedStringArray([path])).get(path)


	func read_all(paths: PackedStringArray) -> Dictionary[String, Image]:
		var images: Dictionary[String, Image]
		var pending: Dictionary[String, int]
		for path: String in paths:
			if path.is_empty() or images.has(path) or pending.has(path):
				continue
			var stamp := FileAccess.get_modified_time(path)
			if stamp == 0:
				continue
			if _entries.has(path):
				var cached: Array = _entries[path]
				_entries.erase(path)
				if cached[0] == stamp:
					_entries[path] = cached
					images[path] = cached[1]
					continue
				_used -= cached[2]
			pending[path] = stamp

		# Bound concurrent decoding and keep the cache on the calling thread.
		var filenames := pending.keys()
		for offset in range(0, filenames.size(), 3):
			var workers: Dictionary[String, Thread]
			for index in range(offset, mini(offset + 3, filenames.size())):
				var path: String = filenames[index]
				var worker := Thread.new()
				if worker.start(_decode_texture.bind(path)) == OK:
					workers[path] = worker
				else:
					images[path] = _decode_texture(path)
					_remember(path, pending[path], images[path])
			for path: String in workers:
				images[path] = workers[path].wait_to_finish() as Image
				_remember(path, pending[path], images[path])
		return images


	func _remember(path: String, stamp: int, image: Image) -> void:
		if not image:
			return
		var bytes := image.get_data_size()
		if bytes > LIMIT:
			return
		while _used + bytes > LIMIT:
			var oldest: String = _entries.keys()[0]
			_used -= _entries[oldest][2]
			_entries.erase(oldest)
		_entries[path] = [stamp, image, bytes]
		_used += bytes


	static func _decode_texture(path: String) -> Image:
		var image := Image.new()
		if image.load(path) != OK:
			return null
		if not image.has_mipmaps():
			image.generate_mipmaps()
		return image

func report_load(phase: LoadPhase, fraction := -1.0) -> void:
	_load_guard.lock()
	_load_phase = phase
	_load_fraction = fraction
	_load_guard.unlock()


func load_progress() -> Dictionary:
	_load_guard.lock()
	var progress := {"phase": _load_phase, "fraction": _load_fraction}
	_load_guard.unlock()
	return progress


func import_model(path: String, manifest: RefCounted = null) -> String:
	var error := prepare_model(path, manifest)
	return finish_model() if error.is_empty() else error


# Prepare glTF resources and decode external maps before building the live scene.
func prepare_model(path: String, manifest: RefCounted = null) -> String:
	_model_path = path
	_texture_search = TextureSearch.new(path, texture_directory)
	var started := Time.get_ticks_msec()
	source = GlbData.new(path)
	load_timings["read"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	if not source.error.is_empty():
		return source.error
	var original: Dictionary = source.json
	var mesh_defs: Variant = original.get("meshes", [])
	var nodes: Variant = original.get("nodes", [])
	var mat_defs: Variant = original.get("materials", [])
	if not mesh_defs is Array or not nodes is Array or not mat_defs is Array:
		return tr("GLB má neplatnou strukturu uzlů, sítí nebo materiálů.")
	report_load(LoadPhase.MATERIALS)
	vehicle = manifest if manifest else VehicleManifest.for_model(path)
	if vehicle:
		vehicle_state = vehicle.state_for(path)
	else:
		_game = GameMaterials.find(path, _file_texture)
	_read_sidecar()
	var rewritten := original.duplicate(true)
	var remapped := _restore_missing_images(rewritten)
	var node_groups := {}
	var has_catalog_head := false
	var has_short_hair := false
	for node_index: int in range(nodes.size()):
		if not nodes[node_index] is Dictionary:
			return tr("GLB má neplatný uzel.")
		var node_tag := str(nodes[node_index].get("name", "")).to_lower()
		_catalog_hair = _catalog_hair or node_tag == "vlasy_mikro_swept"
		_guide_catalog = _guide_catalog or node_tag.begins_with("vlasy_guideclump_")
		var mesh_index := int(nodes[node_index].get("mesh", -1))
		if mesh_index >= 0:
			if mesh_index >= mesh_defs.size():
				return tr("GLB odkazuje na chybějící síť.")
			has_catalog_head = has_catalog_head or node_tag == "head_shorthair"
			has_short_hair = has_short_hair or node_tag in SHORT_HAIR_NODES
			if not node_groups.has(mesh_index):
				node_groups[mesh_index] = []
			node_groups[mesh_index].append(node_index)
	_short_catalog = has_catalog_head and has_short_hair
	baked_guide_preview = _guide_catalog and _has_baked_guide_materials(original, mat_defs)
	var needs_guide_companions := false
	for mesh_index: int in node_groups:
		var mesh_def: Variant = mesh_defs[mesh_index]
		if not mesh_def is Dictionary or not mesh_def.get("primitives", []) is Array:
			return tr("GLB má neplatnou síť.")
		var primitives: Array = mesh_def.get("primitives", [])
		for surface: int in range(primitives.size()):
			var primitive: Variant = primitives[surface]
			if not primitive is Dictionary or not primitive.get("attributes", {}) is Dictionary:
				return tr("GLB má neplatný povrch sítě.")
			var attrs: Dictionary = primitive.get("attributes", {})
			var mat_index := int(primitive.get("material", -1))
			var material_name := ""
			if mat_index >= 0 and mat_index < mat_defs.size() and mat_defs[mat_index] is Dictionary:
				material_name = str(mat_defs[mat_index].get("name", ""))
			var tag := material_name.to_lower()
			var semantics := {}
			for node_index: int in node_groups[mesh_index]:
				var node_name := str(nodes[node_index].get("name", mesh_def.get("name", "Síť")))
				var use_embedded: bool = baked_guide_preview and mat_index >= 0 and mat_index < mat_defs.size() \
					and mat_defs[mat_index] is Dictionary and not _sidecar.has("%s:%d" % [node_name, surface])
				var profile: Dictionary
				if use_embedded:
					profile = {"embedded": true, "color": "COLOR_0", "shader": "", "atlas": "", "textures": {}}
				else:
					profile = _profile(node_name, tag, surface)
					needs_guide_companions = needs_guide_companions or _guide_catalog
				if vehicle and tag == vehicle.object_id:
					profile["shader"] = "vuz"
				profile["attributes"] = attrs
				profile["material_name"] = material_name
				_pairs[Vector2i(node_index, surface)] = profile
				var semantic := str(profile.get("color", "COLOR_0"))
				semantics[semantic if attrs.has(semantic) else "COLOR_0"] = true
			if semantics.size() > 1:
				for node_index: int in node_groups[mesh_index]:
					var profile: Dictionary = _pairs[Vector2i(node_index, surface)]
					if profile.get("color", "COLOR_0") != "COLOR_0":
						profile["blocked"] = true
			elif not semantics.is_empty():
				var semantic: String = semantics.keys()[0]
				if semantic != "COLOR_0":
					rewritten["meshes"][mesh_index]["primitives"][surface]["attributes"]["COLOR_0"] = attrs[semantic]
					remapped = true

	_keep_immutable_tracks = _has_zero_scale(nodes)
	load_timings["lookup"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	report_load(LoadPhase.GEOMETRY)
	var source_nodes := SourceNodes.new()
	_document = GLTFDocument.new()
	_state = GLTFState.new()
	_state.filename = path.get_file().get_basename()
	var payload: PackedByteArray = source.with_json(rewritten) \
		if remapped or path.get_extension().to_lower() == "gltf" else source.bytes
	GLTFDocument.register_gltf_document_extension(source_nodes)
	var result := _document.append_from_buffer(payload, path, _state, IMPORT_FLAGS)
	GLTFDocument.unregister_gltf_document_extension(source_nodes)
	if result != OK:
		return tr("Godot model nenačetl (%s).") % error_string(result)
	if baked_guide_preview:
		_apply_baked_guide_materials(mat_defs)
	load_timings["gltf"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	report_load(LoadPhase.TEXTURES)
	if needs_guide_companions or _short_catalog:
		_prepare_catalog_companions()
	load_timings["companion"] = Time.get_ticks_msec() - started
	started = Time.get_ticks_msec()
	_prepare_external_images()
	load_timings["textures"] = Time.get_ticks_msec() - started
	return ""


func _apply_baked_guide_materials(definitions: Array) -> void:
	var materials := _state.get_materials()
	for index in mini(materials.size(), definitions.size()):
		var material := materials[index] as BaseMaterial3D
		if not material or not definitions[index] is Dictionary:
			continue
		var definition: Dictionary = definitions[index]
		if str(definition.get("name", "")).to_lower() == "mat_strniste_pbr" and definition.get("alphaMode") == "BLEND":
			# Continuous blending preserves the vertex alpha of the stubble shell.
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var extensions: Variant = definition.get("extensions", {})
		var specular: Variant = extensions.get("KHR_materials_specular") if extensions is Dictionary else null
		if specular is Dictionary and _unit_number(specular.get("specularFactor")):
			# A dielectric in Godot uses F0 = 0.16 * specular².
			material.metallic_specular = 0.5 * sqrt(float(specular.specularFactor))


static func _has_baked_guide_materials(document: Dictionary, materials: Array) -> bool:
	var textures: Variant = document.get("textures", [])
	var images: Variant = document.get("images", [])
	if not textures is Array or not images is Array:
		return false
	var found := {}
	for material: Variant in materials:
		if not material is Dictionary:
			continue
		var name := str(material.get("name", "")).to_lower()
		var pbr: Variant = material.get("pbrMetallicRoughness")
		if not name in BAKED_GUIDE_SLOTS or not pbr is Dictionary:
			continue
		var base: Variant = pbr.get("baseColorTexture")
		var index := int(base.get("index", -1)) if base is Dictionary else -1
		if index < 0 or index >= textures.size() or not textures[index] is Dictionary:
			continue
		var image := int(textures[index].get("source", -1))
		if image < 0 or image >= images.size() or not images[image] is Dictionary:
			continue
		var uri := str(images[image].get("uri", ""))
		if images[image].has("bufferView") or uri.begins_with("data:") or GlbData.relative_file(uri):
			found[name] = true
	return found.size() == BAKED_GUIDE_SLOTS.size()


static func _has_zero_scale(nodes: Array) -> bool:
	for node: Dictionary in nodes:
		var scale: Variant = node.get("scale")
		if scale is Array and scale.size() == 3 \
				and (float(scale[0]) == 0.0 or float(scale[1]) == 0.0 or float(scale[2]) == 0.0):
			return true
	return false


func finish_model() -> String:
	# Immutable-track comparison decomposes node rotations, which fails for zero-scale rest poses.
	root = _document.generate_scene(_state, 30.0, false, not _keep_immutable_tracks)
	_document = null
	_state = null
	if root == null:
		return tr("Z GLB se nepodařilo vytvořit scénu.")
	_bind_scene(root)
	if _guide_hair_materials.is_empty() and not _guide_lod3_material:
		guide_hair_palette.clear()
		guide_hair_preset = ""
	else:
		select_guide_hair_preset(guide_hair_preset)
	_images.clear()
	if _game:
		for issue in _game.notes:
			_note("", issue[0], issue[1] if issue.size() > 1 else [])
		if _used_game_slots.is_empty() and _game.notes.is_empty():
			_note("", "Balík neobsahuje herní materiál pro názvy povrchů v tomto modelu.")
	if meshes.is_empty():
		root.free()
		root = null
		return tr("Soubor neobsahuje zobrazitelnou síť.")
	return ""


func _prepare_external_images() -> void:
	var paths := PackedStringArray()
	if vehicle:
		for key in ["albedo", "normal", "orm"]:
			paths.append(vehicle.local_path(vehicle.textures.get(key)))
	var slots := {}
	for profile: Dictionary in _pairs.values():
		slots[profile.material_name] = true
		if profile.textures is Dictionary:
			for uri: Variant in profile.textures.values():
				paths.append(_local_texture_path(str(uri)))
		if not str(profile.atlas).is_empty():
			paths.append_array(_texture_search.find_atlas(str(profile.atlas)))
		elif profile.shader == "vlasy_karty":
			paths.append(_texture_search.find("vlasy_atlas.png"))
	if _game:
		paths.append_array(_game.texture_files(slots))
	if texture_cache:
		_images = texture_cache.read_all(paths)
		return
	for path: String in paths:
		if not path.is_empty() and not _images.has(path):
			_images[path] = TextureCache._decode_texture(path)


func _restore_missing_images(json: Dictionary) -> bool:
	var changed := false
	var mime_types := {"png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp"}
	for image: Dictionary in json.get("images", []):
		var uri := str(image.get("uri", ""))
		if uri.is_empty() or uri.begins_with("data:") or not GlbData.relative_file(uri):
			continue
		var relative := GlbData.decode_file_uri(uri)
		var original := _model_path.get_base_dir().path_join(relative)
		if relative == uri.uri_decode().replace("\\", "/") and FileAccess.file_exists(original):
			continue
		var found := _texture_search.find(uri)
		var mime: String = mime_types.get(found.get_extension().to_lower(), "")
		if found.is_empty() or mime.is_empty():
			_note("", "Chybí odkazovaná textura %s. Zvol Načíst textury…", [relative])
			continue
		var file := FileAccess.open(found, FileAccess.READ)
		if not file or file.get_length() > 32 * 1024 * 1024:
			continue
		var data := file.get_buffer(file.get_length())
		if data.is_empty():
			continue
		image["uri"] = "data:" + mime + ";base64," + Marshalls.raw_to_base64(data)
		_record_texture_folder(found)
		changed = true
	return changed


func _read_companion_shader(relative: String) -> String:
	var path := _texture_search.find_relative(relative)
	var file := FileAccess.open(path, FileAccess.READ) if not path.is_empty() else null
	return file.get_as_text() if file and file.get_length() <= 64 * 1024 else ""


func _prepare_catalog_companions() -> void:
	if _guide_catalog:
		for folder: String in ["shadery", "shadery_godot4"]:
			var hair := _read_companion_shader(folder.path_join("vlasy_mikro_4k.gdshader"))
			var shell := _read_companion_shader(folder.path_join("vousy_strniste_shell.gdshader"))
			if hair.contains("uniform float pouzij_strand_fade") and shell.contains("uniform float rez_max"):
				guide_game_materials = true
				_companion_hair_shader_code = hair
				_companion_shell_shader_code = shell
				break
	if not guide_game_materials:
		_companion_hair_shader_code = _read_companion_shader("shadery_godot4/vlasy_mikro_4k.gdshader")
	if _guide_catalog:
		_read_guide_hair_palette()
	var head_path := _texture_search.find_relative("rozpracovane/podklad_hlavy/keenface_hlava2.glb")
	if head_path.is_empty():
		return
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var companion := GlbData.new(head_path)
	if not companion.error.is_empty():
		return
	var material_source := companion.json
	# Only these resources are needed to transfer the original head materials.
	for key in material_source.keys():
		if key not in ["asset", "materials", "textures", "images", "samplers",
				"bufferViews", "buffers", "extensionsUsed", "extensionsRequired", "extensions"]:
			material_source.erase(key)
	if document.append_from_buffer(companion.with_json(material_source), head_path, state, IMPORT_FLAGS) != OK:
		return
	var materials := state.get_materials()
	var expected := ["Head_Skin", "Eye_L", "Eye_R", "Teeth", "Cornea_L", "Cornea_R"]
	if materials.size() != expected.size():
		return
	for index in range(materials.size()):
		if not materials[index] or materials[index].resource_name != expected[index]:
			return
	if _guide_catalog and materials[0] is StandardMaterial3D:
		var skin := materials[0].duplicate() as StandardMaterial3D
		skin.subsurf_scatter_enabled = true
		skin.subsurf_scatter_strength = 0.24
		skin.subsurf_scatter_skin_mode = true
		skin.roughness = 1.0
		skin.metallic = 0.0
		skin.metallic_specular = 0.16
		skin.normal_scale = 0.68
		materials[0] = skin
	_companion_head = materials
	_record_texture_folder(head_path)


func _read_guide_hair_palette() -> void:
	var path := _texture_search.find(GUIDE_HAIR_PALETTE)
	var file := FileAccess.open(path, FileAccess.READ) if not path.is_empty() else null
	if not file or file.get_length() > 64 * 1024:
		_note("", "Barevná paleta vlasů %s chybí. Vyber složku textur katalogu.", [GUIDE_HAIR_PALETTE])
		return
	var document: Variant = JSON.parse_string(file.get_as_text())
	if document is Dictionary and document.get("barvy") is Dictionary:
		for id: String in document.barvy:
			var preset: Variant = document.barvy[id]
			if not id.is_valid_identifier() or not preset is Dictionary:
				continue
			var root_color: Variant = _palette_color(preset.get("koren"))
			var tip_color: Variant = _palette_color(preset.get("konec"))
			var gray: Variant = preset.get("sediveni", 0.0)
			if root_color != null and tip_color != null and _unit_number(gray):
				guide_hair_palette[id] = {"barva_zaklad": root_color, "barva_svetla": tip_color, "sediveni": float(gray)}
	if guide_hair_palette.is_empty():
		_note("", "Barevná paleta vlasů %s neobsahuje platné předvolby.", [GUIDE_HAIR_PALETTE])
		return
	_record_texture_folder(path)
	if not guide_game_materials and guide_hair_palette.has(DEFAULT_GUIDE_HAIR_PRESET):
		guide_hair_preset = DEFAULT_GUIDE_HAIR_PRESET


static func _palette_color(value: Variant) -> Variant:
	if not value is Array or value.size() != 3 or not value.all(_unit_number):
		return null
	# The catalog stores linear RGB. ShaderMaterial passes source_color inputs as sRGB.
	return Color(value[0], value[1], value[2]).linear_to_srgb()


static func _unit_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= 0.0 and value <= 1.0


func select_guide_hair_preset(id: String) -> void:
	if not id.is_empty() and not guide_hair_palette.has(id):
		return
	guide_hair_preset = id
	var preset: Dictionary = guide_hair_palette.get(id, {})
	if guide_game_materials:
		var root_color: Color = preset.get("barva_zaklad", GUIDE_GAME_COLOR)
		var tip_color: Color = preset.get("barva_svetla", GUIDE_GAME_HIGHLIGHT)
		var gray: float = preset.get("sediveni", 0.0)
		for material: ShaderMaterial in _guide_hair_materials:
			var overrides := _guide_hair_materials[material]
			var values := _guide_game_colors(str(material.get_meta(&"wob_head_group", "")), root_color, tip_color, gray)
			for parameter: String in values:
				if not overrides.has(parameter):
					material.set_shader_parameter(parameter, values[parameter])
		if _guide_lod3_material:
			_guide_lod3_material.albedo_color = root_color.lerp(Color(0.68, 0.66, 0.62), float(preset.get("sediveni", 0.0)) * 0.8)
		return
	for material: ShaderMaterial in _guide_hair_materials:
		var overrides := _guide_hair_materials[material]
		for parameter: String in ["barva_zaklad", "barva_svetla", "sediveni"]:
			if not overrides.has(parameter):
				material.set_shader_parameter(parameter, preset.get(parameter))


static func _guide_game_colors(group: String, root_color: Color, tip_color: Color, gray: float) -> Dictionary:
	match group:
		"beard":
			return {"barva_zaklad": root_color * 0.88, "barva_svetla": tip_color * 0.85,
				"sediveni": gray, "prosvit": GUIDE_GAME_BACKLIGHT * 0.55}
		"brow":
			return {"barva_zaklad": root_color * 0.80, "barva_svetla": tip_color * 0.72,
				"sediveni": gray * 0.50, "prosvit": Color(0.025, 0.018, 0.012)}
		"lash":
			return {"barva_zaklad": Color(0.035, 0.026, 0.019), "barva_svetla": Color(0.065, 0.048, 0.034),
				"sediveni": 0.0, "prosvit": Color.BLACK}
		"stubble":
			return {"barva_zaklad": root_color * 0.85, "barva_svetla": tip_color * 0.80, "sediveni": gray}
	return {"barva_zaklad": root_color, "barva_svetla": tip_color, "sediveni": gray, "prosvit": GUIDE_GAME_BACKLIGHT}


func _bind_scene(node: Node) -> void:
	if node is MeshInstance3D and node.mesh:
		meshes.append(node)
		var node_index := _node_index(node)
		for surface: int in range(node.mesh.get_surface_count()):
			var profile: Dictionary = _pairs.get(Vector2i(node_index, surface), {})
			if profile.get("embedded", false):
				var material := node.mesh.surface_get_material(surface) as BaseMaterial3D
				if material and profile.attributes.has("COLOR_0"):
					material.vertex_color_use_as_albedo = true
				var material_name: String = profile.material_name
				counts[material_name] = int(counts.get(material_name, 0)) + 1
				continue
			if not _bind_game(node, surface, str(profile.get("material_name", ""))) and not profile.is_empty():
				_bind(node, surface, profile)
		if node_index < 0:
			_note(str(node.name), "Godot nepřiřadil síti původní uzel GLB.")
	for child in node.get_children():
		_bind_scene(child)


func _bind_game(instance: MeshInstance3D, surface: int, slot: String) -> bool:
	if not _game:
		return false
	if not _game.has_slot(slot):
		var imported := instance.mesh.surface_get_material(surface)
		slot = imported.resource_name if imported else ""
	if slot.is_empty() and instance.mesh is ArrayMesh:
		slot = instance.mesh.surface_get_name(surface)
	if not _game.has_slot(slot):
		return false
	var material := _game.material(slot)
	if material:
		instance.set_surface_override_material(surface, material)
		_used_game_slots[slot] = true
		var name := material.resource_name if not material.resource_name.is_empty() else slot
		counts[name] = int(counts.get(name, 0)) + 1
	return true


func color_layers() -> PackedStringArray:
	var layers := PackedStringArray()
	for profile: Dictionary in _pairs.values():
		for attribute: String in profile.attributes:
			if attribute.begins_with("COLOR_") and not layers.has(attribute):
				layers.append(attribute)
	layers.sort()
	return layers


func surface_material_name(instance: MeshInstance3D, surface: int) -> String:
	var material := instance.mesh.surface_get_material(surface)
	if not material or material.resource_name.is_empty():
		material = instance.get_active_material(surface)
	return material.resource_name if material else ""


func has_color_alpha(instance: MeshInstance3D, surface: int, layer: String) -> bool:
	var attrs: Dictionary = _pairs.get(Vector2i(_node_index(instance), surface), {}).get("attributes", {})
	var index := int(attrs.get(layer, -1))
	var accessors: Array = source.json.get("accessors", [])
	return index >= 0 and index < accessors.size() and accessors[index].get("type") == "VEC4"


func source_attributes(instance: MeshInstance3D, surface: int) -> PackedStringArray:
	var attributes: Dictionary = _pairs.get(Vector2i(_node_index(instance), surface), {}).get("attributes", {})
	return PackedStringArray(attributes.keys())


# Import a geometry-only copy with the requested source attribute as COLOR_0.
# The production mesh and its material remapping stay intact.
func inspection_meshes(color_layer: String) -> Dictionary[MeshInstance3D, ArrayMesh]:
	var json := source.json.duplicate(true)
	for property in ["materials", "textures", "images", "samplers"]:
		json.erase(property)
	for definition: Dictionary in json.get("meshes", []):
		for primitive: Dictionary in definition.get("primitives", []):
			primitive.erase("material")
			var attributes: Dictionary = primitive.get("attributes", {})
			var accessor: Variant = attributes.get(color_layer)
			attributes.erase("COLOR_0")
			if accessor != null:
				attributes["COLOR_0"] = accessor
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	state.filename = _model_path.get_file().get_basename()
	var result: Dictionary[MeshInstance3D, ArrayMesh]
	if document.append_from_buffer(source.with_json(json), _model_path, state, IMPORT_FLAGS) != OK:
		return result
	var nodes := state.get_nodes()
	var imported := state.get_meshes()
	var converted: Dictionary[int, ArrayMesh]
	for instance in meshes:
		var index := _node_index(instance)
		if index < 0 or index >= nodes.size():
			continue
		var mesh_index := nodes[index].mesh
		if mesh_index < 0 or mesh_index >= imported.size():
			continue
		if not converted.has(mesh_index):
			converted[mesh_index] = imported[mesh_index].mesh.get_mesh()
		result[instance] = converted[mesh_index]
	return result


func _node_index(instance: MeshInstance3D) -> int:
	return int(instance.get_meta(&"_wob_gltf_index", -1))


func _read_sidecar() -> void:
	var path := _model_path.get_basename() + ".wob.json"
	if not FileAccess.file_exists(path):
		return
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if value is Dictionary and value.get("surfaces", {}) is Dictionary:
		_sidecar = value.get("surfaces", {})
	else:
		_note("", "Neplatné mapování v %s.", [path.get_file()])


func _profile(node_name: String, tag: String, surface: int) -> Dictionary:
	var name := node_name.to_lower()
	var role: String = ALIASES.get(tag, "")
	var atlas := ""
	var color := "COLOR_0"
	var parameters := {}
	var detail := ""
	if name.begins_with("stubbleshell") or role == "vousy_strniste_shell":
		role = "vousy_strniste_shell"
		var legacy := name.begins_with("stubbleshell_")
		atlas = "strniste_shell_2k" if legacy else "strniste_shell_4k"
		# The catalog LOD generators append BeardDensity after the inherited head masks.
		var catalog_shell := (_catalog_hair or _guide_catalog or _short_catalog) and name.begins_with("stubbleshell4k_")
		color = "COLOR_2" if legacy or catalog_shell else "COLOR_0"
		parameters = _shell_parameters(name, legacy)
	elif _guide_catalog and name.ends_with("_lod3_opaque") and (
			(name.begins_with("vlasy_guideclump_") or name.begins_with("vousy_hrube_v3_"))):
		detail = "Neprůhledná silueta LOD3 nemá v exportu produkční materiál."
	elif name.begins_with("vlasy_lod3_opaque"):
		detail = "HairShade v COLOR_0. Pro neprůhlednou čepici LOD3 chybí odpovídající produkční shader nebo vložený materiál."
	elif _guide_catalog and (name.begins_with("vlasy_guideclump_") or name.begins_with("vousy_hrube_v3_")
			or name == "vousy_stredni_1419_huste_v5" or name.begins_with("oboci_3d_") or name.begins_with("rasy_3d_")):
		role = "vlasy_mikro_4k"
		if name.begins_with("vlasy_guideclump_"):
			atlas = "vlasy_mikro_4k"
		elif name.begins_with("oboci_3d_") or name.begins_with("rasy_3d_"):
			atlas = "oboci_rasy_mikro_4k"
		else:
			atlas = "vousy_hrube_v3_4k"
			parameters = {"normala_sila": 0.85, "drsnost": 0.48, "anizotropie": 0.36}
		if name.contains("_lod1") and name.begins_with("vlasy_guideclump_"):
			parameters["alfa_boost"] = 1.32
		if name.ends_with("_lod2"):
			parameters.merge({"alfa_boost": 1.8, "normala_sila": 0.0, "anizotropie": 0.0}, true)
	elif name.begins_with("vlasy_mikro") or name.begins_with("vlasy_lod") \
			or name.begins_with("vousy_wiry") or role == "vlasy_mikro_4k":
		role = "vlasy_mikro_4k"
		atlas = "vlasy_mikro_4k"
		if name.begins_with("vousy_wiry") or tag == "vousy_mikro_v2_4k":
			atlas = "vousy_mikro_v2_4k" if "v2" in name or "v2" in tag else "vousy_mikro_4k"
		if name.begins_with("vlasy_lod1"):
			parameters["alfa_boost"] = 1.32
		elif name.begins_with("vlasy_lod2"):
			parameters.merge({"alfa_boost": 1.8, "normala_sila": 0.0, "anizotropie": 0.0})
	elif name == "head_shorthair" and role.is_empty():
		if _guide_catalog or _short_catalog:
			detail = "Chybí kompatibilní podklad KeenFace s materiály kůže, očí a zubů. Zachovej strukturu katalogu nebo vyber jeho složku textur."
		else:
			detail = "KeenFace export bez materiálu kůže. ScalpMask a případná BeardTintMask mají jiný význam než vstupy shaderu kuze."
	elif role.is_empty() and tag != "usta_vnitrek":
		detail = "Pro tento povrch není známé mapování produkčního shaderu. Zobrazení podle GLB."

	var override: Variant = _sidecar.get("%s:%d" % [node_name, surface], {})
	if override is Dictionary:
		if override.has("shader"):
			role = str(override["shader"])
			detail = ""
		color = str(override.get("color", color))
		atlas = str(override.get("atlas", atlas))
		if override.get("parameters", {}) is Dictionary:
			parameters.merge(override.get("parameters", {}), true)
	return {
		"shader": role, "tag": tag, "label": node_name, "atlas": atlas,
		"color": color, "parameters": parameters, "detail": detail,
		"custom_parameters": override.get("parameters", {}) if override is Dictionary else {},
		"textures": override.get("textures", {}) if override is Dictionary else {},
	}


func _shell_parameters(name: String, legacy: bool) -> Dictionary:
	if name.ends_with("_lod2"):
		return {"rez_min": 0.0, "rez_max": 1.1, "alfa_boost": 1.8}
	var suffix := name.get_slice("_", name.get_slice_count("_") - 1)
	if not suffix.is_valid_int():
		return {}
	var index := suffix.to_int()
	var cuts := [Vector3(0.0, 0.62, 1.0), Vector3(0.28, 0.84, 0.95), Vector3(0.54, 1.08, 0.88)]
	var is_lod1 := "_lod1" in _model_path.get_file().to_lower()
	# The catalog also uses the two-shell recipe for its first three presets.
	var nodes: Array = source.json.get("nodes", [])
	var two_shells := is_lod1 or not nodes.any(
		func(node: Variant) -> bool:
			return node is Dictionary and str(node.get("name", "")).to_lower() == "stubbleshell4k_2"
	)
	if legacy:
		cuts = [Vector3(0.0, 0.75, 1.0), Vector3(0.22, 0.92, 0.92), Vector3(0.48, 1.1, 0.80)]
	elif two_shells:
		cuts = [Vector3(0.0, 0.72, 1.0), Vector3(0.34, 1.06, 0.94)]
	if index < 0 or index >= cuts.size():
		return {}
	var cut: Vector3 = cuts[index]
	return {
		"rez_min": cut.x, "rez_max": cut.y, "hustota_skala": cut.z,
		"alfa_boost": 1.32 if is_lod1 else 1.0,
	}


func _bind(instance: MeshInstance3D, surface: int, profile: Dictionary) -> void:
	var label := str(profile.label)
	var role := str(profile.shader)
	if role == "vuz":
		_bind_vehicle(instance, surface, profile.attributes)
		return
	var original := instance.mesh.surface_get_material(surface) as BaseMaterial3D
	if role.is_empty():
		if guide_game_materials and label.to_lower().ends_with("_lod3_opaque"):
			if not _guide_lod3_material:
				_guide_lod3_material = StandardMaterial3D.new()
				_guide_lod3_material.resource_name = "Guide Clump LOD3"
				_guide_lod3_material.albedo_color = GUIDE_GAME_COLOR
				_guide_lod3_material.roughness = 0.62
			instance.set_surface_override_material(surface, _guide_lod3_material)
			counts["Guide Clump LOD3"] = int(counts.get("Guide Clump LOD3", 0)) + 1
			return
		if (label.to_lower() == "head_shorthair" and str(profile.material_name).is_empty()
				and profile.attributes.has("TEXCOORD_0") and not _companion_head.is_empty()
				and instance.mesh.get_surface_count() == _companion_head.size()):
			var companion := _companion_head[surface]
			instance.set_surface_override_material(surface, companion)
			counts[companion.resource_name] = int(counts.get(companion.resource_name, 0)) + 1
			return
		if not str(profile.detail).is_empty():
			_note(label, profile.detail)
		if (label.to_lower() == "head_shorthair" or label.to_lower().begins_with("vlasy_lod3_opaque")
				or (_guide_catalog and label.to_lower().ends_with("_lod3_opaque"))):
			_neutral_placeholder(instance, surface, original)
		return
	var attrs: Dictionary = profile.attributes
	var missing := PackedStringArray()
	for key in ["NORMAL", "TEXCOORD_0", profile.color]:
		if not attrs.has(key):
			missing.append(key)
	var color_index: int = int(attrs.get(profile.color, -1))
	var accessors: Array = source.json.get("accessors", [])
	if color_index >= 0 and color_index < accessors.size():
		var component_type := str(accessors[color_index].get("type", ""))
		if component_type != "VEC3" and component_type != "VEC4":
			missing.append("%s (VEC3 / VEC4)" % profile.color)
		elif (role == "kuze" or role == "odev" or role == "vlasy_karty") and component_type != "VEC4":
			missing.append("%s (A)" % profile.color)
	if profile.has("blocked"):
		_note(label, "%s · sdílená síť používá odlišné barevné vstupy v jednotlivých instancích.", [role])
		return
	if not missing.is_empty():
		_note(label, "%s · chybí nebo nesouhlasí atributy %s.", [role, ", ".join(missing)])
		return
	if not role in ALIASES.values():
		_note(label, "Produkční shader %s není součástí balíčku.", [role])
		return
	var shader := _resource(SHADER_DIR + role + ".gdshader") as Shader
	var local_code := ""
	if role == "vlasy_mikro_4k":
		local_code = _companion_hair_shader_code
	elif role == "vousy_strniste_shell":
		local_code = _companion_shell_shader_code
	if not local_code.is_empty():
		var key := "local:" + role
		if not _resources.has(key):
			var project_shader := Shader.new()
			project_shader.code = local_code
			_resources[key] = project_shader
		shader = _resources[key]
	if shader == null:
		_note(label, "Chybí produkční shader %s.", [role])
		return
	var material := ShaderMaterial.new()
	material.shader = shader
	material.resource_name = role
	var textures := {}
	match role:
		"kuze", "odev", "oko":
			textures["albedo_tex"] = original.albedo_texture if original else null
			if role != "oko":
				textures["normal_tex"] = original.normal_texture if original else null
			if role == "kuze":
				textures["pory_tex"] = _resource(TEXTURE_DIR + "kuze_pory_n.png")
			if role == "odev":
				var orm: Texture2D
				if original:
					orm = original.roughness_texture
					if orm == null:
						orm = original.metallic_texture if original.metallic_texture else original.ao_texture
				textures["orm_tex"] = orm
		"vlasy_karty":
			textures["atlas_tex"] = _file_texture(_texture_search.find("vlasy_atlas.png"))
			if textures["atlas_tex"] == null:
				textures["atlas_tex"] = _resource(TEXTURE_DIR + "vlasy_atlas.png")
		"vlasy_mikro_4k", "vousy_strniste_shell":
			var atlas := str(profile.atlas)
			if atlas == atlas.get_file():
				var pair := _texture_search.find_atlas(atlas)
				if pair.size() == 2:
					textures["atlas_tex"] = _file_texture(pair[0])
					textures["normal_tex"] = _file_texture(pair[1])
				else:
					textures["atlas_tex"] = _resource(TEXTURE_DIR + atlas + "_atlas.png")
					textures["normal_tex"] = _resource(TEXTURE_DIR + atlas + "_normal.png")
	var game_card := guide_game_materials and role == "vlasy_mikro_4k"
	var game_shell := guide_game_materials and role == "vousy_strniste_shell"
	var lash := label.to_lower().begins_with("rasy_")
	if game_card and lash:
		textures.erase("normal_tex")
	var overrides: Variant = profile.textures
	if overrides is Dictionary:
		for uniform: String in overrides:
			if textures.has(uniform):
				textures[uniform] = _local_texture(str(overrides[uniform]))
	for uniform: String in textures:
		if textures[uniform] == null:
			missing.append(uniform)
		else:
			material.set_shader_parameter(uniform, textures[uniform])
	if not missing.is_empty():
		_note(label, "%s · chybí textury %s.", [role, ", ".join(missing)])
		return
	var parameters: Dictionary = profile.parameters
	if game_card or game_shell:
		var group := "stubble"
		if game_card:
			var name := label.to_lower()
			group = "hair" if name.begins_with("vlasy_") else "beard"
			if lash:
				group = "lash"
			elif name.begins_with("oboci_"):
				group = "brow"
			parameters = GUIDE_GAME_CARDS[group].duplicate()
		else:
			var layer := 1 if label.ends_with("_1") else (2 if label.ends_with("_2") else 0)
			var cut: Vector2 = GUIDE_GAME_SHELL_CUTS[layer]
			parameters = {"rez_min": cut.x, "rez_max": cut.y, "drsnost": 0.58, "odlesk": 0.12}
		var custom_parameters: Variant = profile.custom_parameters
		if custom_parameters is Dictionary:
			parameters.merge(custom_parameters, true)
		material.set_meta(&"wob_head_group", group)
	if profile.tag == "vlasy_podklad":
		parameters.merge({"jas": 0.7, "drsnost_min": 0.85, "odlesk": 0.25, "kov_sila": 0.0})
	elif profile.tag == "rasy_karty":
		parameters.merge({
			"barva_koren": Color(0.08, 0.062, 0.048), "barva_konec": Color(0.17, 0.14, 0.115),
			"alfa_prah": 0.55, "vrstva_stin": 0.0, "drsnost": 0.5, "anizotropie": 0.3,
		})
	for parameter: String in parameters:
		var value: Variant = parameters[parameter]
		if value is Array and value.size() == 4:
			value = Color(float(value[0]), float(value[1]), float(value[2]), float(value[3]))
		if value is float or value is int or value is bool or value is Color:
			material.set_shader_parameter(parameter, value)
	if _guide_catalog and (guide_game_materials or not guide_hair_palette.is_empty()) \
			and role in ["vlasy_mikro_4k", "vousy_strniste_shell"]:
		_guide_hair_materials[material] = parameters
	instance.set_surface_override_material(surface, material)
	counts[role] = int(counts.get(role, 0)) + 1


func _bind_vehicle(instance: MeshInstance3D, surface: int, attrs: Dictionary) -> void:
	if not attrs.has("NORMAL") or not attrs.has("TEXCOORD_0"):
		_note(vehicle.object_id, "vuz · chybí nebo nesouhlasí atributy %s.", ["NORMAL / TEXCOORD_0"])
		return
	var preset := _resource(VEHICLE_DIR + vehicle.object_id + "_material.tres") as ShaderMaterial
	if preset == null or preset.shader == null:
		_note(vehicle.object_id, "Chybí produkční shader %s.", ["vuz"])
		return
	var material := preset.duplicate() as ShaderMaterial
	var missing := PackedStringArray()
	for key: String in ["albedo", "normal", "orm"]:
		var texture := _file_texture(vehicle.local_path(vehicle.textures.get(key)))
		if texture:
			material.set_shader_parameter(key + "_tex", texture)
		else:
			missing.append(str(vehicle.textures.get(key, key)))
	if not missing.is_empty():
		_note(vehicle.object_id, "vuz · chybí textury %s.", [", ".join(missing)])
		return
	if not vehicle.tiled or (not attrs.has("COLOR_0") or not attrs.has("TEXCOORD_1")):
		if vehicle.tiled:
			_note(vehicle.object_id, "Vůz používá atlas, protože chybí UV2 nebo COLOR_0 pro dlaždice.")
		material.set_shader_parameter("pouzit_dlazdice", false)
	instance.set_surface_override_material(surface, material)
	counts["vuz"] = int(counts.get("vuz", 0)) + 1


func _neutral_placeholder(instance: MeshInstance3D, surface: int, original: BaseMaterial3D) -> void:
	if original and original.albedo_texture:
		return
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("#8b8582")
	material.roughness = 0.8
	instance.set_surface_override_material(surface, material)


func _note(label: String, message: String, arguments := []) -> void:
	var entry := [label, message, arguments]
	if not entry in _notes:
		_notes.append(entry)


func _resource(path: String) -> Resource:
	if not _resources.has(path):
		_resources[path] = ResourceLoader.load(path) if ResourceLoader.exists(path) else null
	return _resources[path]


func _local_texture(uri: String) -> Texture2D:
	return _file_texture(_local_texture_path(uri))


func _local_texture_path(uri: String) -> String:
	return _texture_search.find(uri)


func _file_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _resources.has(path):
		return _resources[path] as Texture2D
	var image: Image
	if _images.has(path):
		image = _images[path]
	else:
		image = texture_cache.read(path) if texture_cache else TextureCache._decode_texture(path)
	if not image:
		return null
	var texture := ImageTexture.create_from_image(image)
	_resources[path] = texture
	_record_texture_folder(path)
	return texture


func _record_texture_folder(path: String) -> void:
	var folder := path.get_base_dir()
	if not folder in texture_folders:
		texture_folders.append(folder)
