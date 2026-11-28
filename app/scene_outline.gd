extends VBoxContainer

const UiGlyphs = preload("res://ui_glyphs.gd")

signal item_chosen(kind: String, data: Variant)
signal visibility_changed_for_mesh(mesh: MeshInstance3D, visible_mesh: bool)

signal context_action(action: int, kind: String, data: Variant)

enum Action { INFO, EDIT, FRAME, VISIBILITY, ISOLATE, SHOW_ALL, LOCK, PLAY }

var tree: Tree
var _stage: Control
var _surfaces: Array[Dictionary]
var _menu: PopupMenu
var _context_item: TreeItem


func _ready() -> void:
	var heading := HBoxContainer.new()
	add_child(heading)
	var icon := TextureRect.new()
	icon.texture = UiGlyphs.texture("scene", Color("#d7af75"), 21)
	icon.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	heading.add_child(icon)
	var caption := Label.new()
	caption.text = "Scéna"
	caption.add_theme_color_override("font_color", Color("#e7c68d"))
	caption.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(caption)
	var fold := Button.new()
	fold.text = "⌄"
	fold.tooltip_text = "Sbalit nebo rozbalit scénu"
	fold.flat = true
	fold.pressed.connect(func():
		var root_item := tree.get_root()
		if root_item:
			root_item.collapsed = not root_item.collapsed
	)
	heading.add_child(fold)
	tree = Tree.new()
	tree.columns = 2
	tree.set_column_expand(1, false)
	tree.set_column_custom_minimum_width(1, 26)
	tree.size_flags_vertical = SIZE_EXPAND_FILL
	tree.allow_reselect = true
	tree.select_mode = Tree.SELECT_ROW
	tree.item_selected.connect(_select_item)
	tree.item_edited.connect(_edit_item)
	tree.gui_input.connect(_tree_input)
	add_child(tree)
	_menu = PopupMenu.new()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#292622")
	panel.border_color = Color("#6b5944")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(5)
	panel.set_content_margin_all(5.0)
	_menu.add_theme_stylebox_override("panel", panel)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color("#4d3f32")
	hover.set_corner_radius_all(3)
	_menu.add_theme_stylebox_override("hover", hover)
	_menu.add_theme_color_override("font_color", Color("#eee4d8"))
	_menu.id_pressed.connect(_choose_action)
	add_child(_menu)


func rebuild(stage: Control, path: String, surfaces: Array[Dictionary]) -> void:
	_menu.hide()
	_context_item = null
	_stage = stage
	_surfaces = surfaces
	tree.clear()
	var root := tree.create_item()
	if not stage.model:
		root.set_text(0, tr("Bez modelu"))
		root.set_selectable(0, false)
		return
	root.set_text(0, path.get_file().get_basename())
	root.set_icon(0, UiGlyphs.texture("cube", Color("#e3c38d"), 22))
	root.set_tooltip_text(0, path)
	root.set_metadata(0, {"kind": "model"})
	var meshes := _item(root, tr("Síť"), "mesh_group")
	meshes.collapsed = true
	for instance: MeshInstance3D in stage.model.meshes:
		var row := _item(meshes, str(instance.name), "mesh", instance)
		row.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		row.set_checked(1, stage.is_part_visible(instance))
		row.set_editable(1, true)
		row.set_tooltip_text(1, tr("Viditelnost vrstvy"))
	var materials := _item(root, "%s (%d)" % [tr("Materiálové sloty"), surfaces.size()], "materials")
	materials.collapsed = true
	for index in surfaces.size():
		_item(materials, surfaces[index].label, "material", index)
	var skeleton := _item(root, tr("Kostra"), "skeleton")
	skeleton.set_selectable(0, not stage._skeletons.is_empty())
	var animations := _item(root, "%s (%d)" % [tr("Klipy animace"), stage.clips.size()], "animations")
	animations.collapsed = true
	for index in stage.clips.size():
		_item(animations, str(stage.clips[index].name), "clip", index)
	root.select(0)
	refresh_part_states()


func _item(parent: TreeItem, title: String, kind: String, data: Variant = null) -> TreeItem:
	var row := tree.create_item(parent)
	row.set_text(0, title)
	var glyph: String = {"mesh_group": "mesh", "mesh": "mesh", "materials": "layers", "material": "layers",
		"skeleton": "bone", "animations": "clip", "clip": "clip"}.get(kind, "")
	if not glyph.is_empty():
		row.set_icon(0, UiGlyphs.texture(glyph, Color("#c4b4a2"), 19))
	row.set_metadata(0, {"kind": kind, "data": data})
	return row


func _select_item() -> void:
	var data := selection()
	if not data.is_empty():
		item_chosen.emit(data.kind, data.get("data"))


func selection() -> Dictionary:
	var row := tree.get_selected()
	var data: Variant = row.get_metadata(0) if row else null
	return data if data is Dictionary else {}


func _edit_item() -> void:
	var row := tree.get_edited()
	var data: Variant = row.get_metadata(0) if row else null
	if data is Dictionary and data.kind == "mesh":
		visibility_changed_for_mesh.emit(data.data, row.is_checked(1))


func _tree_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_RIGHT or not event.pressed:
		return
	var row := tree.get_item_at_position(event.position)
	if not row or not row.get_metadata(0) is Dictionary:
		return
	var context: Dictionary = row.get_metadata(0)
	_context_item = row
	_menu.clear()
	var kind: String = context.kind
	var data: Variant = context.get("data")
	var mesh := _mesh_for(kind, data)
	_menu.add_item(tr("Informace"), Action.INFO)
	match kind:
		"model":
			_menu.add_item(tr("Upravit transformaci"), Action.EDIT)
			_menu.set_item_disabled(_menu.get_item_index(Action.EDIT), _stage.model_transform_locked)
			_menu.add_item(tr("Zarámovat"), Action.FRAME)
			_menu.add_item(tr("Odemknout transformaci") if _stage.model_transform_locked else tr("Zamknout transformaci"), Action.LOCK)
		"mesh_group", "mesh", "material":
			_menu.add_item(tr("Upravit materiál") if mesh else tr("Díly a materiály"), Action.EDIT)
			if mesh:
				var locked: bool = mesh.get_meta(&"wob_viewer_locked", false)
				_menu.set_item_disabled(_menu.get_item_index(Action.EDIT), locked)
				if kind == "mesh":
					_menu.add_item(tr("Odemknout vrstvu") if locked else tr("Zamknout vrstvu"), Action.LOCK)
				_menu.add_item(tr("Izolovat"), Action.ISOLATE)
			if kind != "material":
				var visible_mesh: bool = _stage.is_part_visible(mesh) if mesh else _any_part_visible()
				_menu.add_item(tr("Skrýt") if visible_mesh else tr("Zobrazit"), Action.VISIBILITY)
		"materials":
			_menu.add_item(tr("Upravit materiál"), Action.EDIT)
		"skeleton":
			_menu.add_item(tr("Navrhnout kostru") if _stage._skeletons.is_empty() else tr("Upravit pohyb kostry"), Action.EDIT)
			_menu.set_item_disabled(_menu.get_item_index(Action.EDIT), not _stage._skeletons.is_empty() and _stage.clips.is_empty())
			if not _stage._skeletons.is_empty():
				_menu.add_item(tr("Skrýt kostru") if _stage._skeleton_overlay.visible else tr("Zobrazit kostru"), Action.VISIBILITY)
		"animations", "clip":
			_menu.add_item(tr("Editor pohybu") if kind == "clip" else tr("Ovládání animace"), Action.EDIT)
			_menu.set_item_disabled(_menu.get_item_index(Action.EDIT), _stage.clips.is_empty())
			if kind == "clip":
				_menu.add_item(tr("Přehrát klip"), Action.PLAY)
	if not _stage.isolation_state().is_empty():
		_menu.add_separator()
		_menu.add_item(tr("Zrušit izolaci"), Action.SHOW_ALL)
	var transform := tree.get_global_transform_with_canvas() if get_window().gui_embed_subwindows else tree.get_screen_transform()
	_menu.position = Vector2i(transform * event.position)
	_menu.popup()
	tree.accept_event()


func _choose_action(action: int) -> void:
	if not is_instance_valid(_context_item):
		return
	var context: Dictionary = _context_item.get_metadata(0)
	if action in [Action.INFO, Action.EDIT, Action.PLAY] and _context_item.is_selectable(0):
		_context_item.select(0)
	context_action.emit(action, context.kind, context.get("data"))


func _mesh_for(kind: String, data: Variant) -> MeshInstance3D:
	if kind == "mesh":
		return data
	if kind == "material" and data >= 0 and data < _surfaces.size():
		return _surfaces[data].instance
	return null


func _any_part_visible() -> bool:
	for mesh: MeshInstance3D in _stage.model.meshes:
		if _stage.is_part_visible(mesh):
			return true
	return false


func refresh_part_states() -> void:
	var root := tree.get_root()
	if not root or not root.get_metadata(0) is Dictionary:
		return
	root.set_icon(0, UiGlyphs.texture("lock" if _stage.model_transform_locked else "cube", Color("#e3c38d"), 22))
	var group := root.get_first_child()
	for row in group.get_children():
		var context: Dictionary = row.get_metadata(0)
		var mesh: MeshInstance3D = context.data
		row.set_checked(1, _stage.is_part_visible(mesh))
		var glyph := "lock" if mesh.get_meta(&"wob_viewer_locked", false) else "mesh"
		row.set_icon(0, UiGlyphs.texture(glyph, Color("#c4b4a2"), 19))
