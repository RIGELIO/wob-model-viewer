# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends Control

signal changed
signal feedback(message: String, warning: bool)

const LIMIT := 100
const NOTE_LIMIT := 1600
const MARK := Color("#e4bd83")

var stage: Control
var marks: Array[Dictionary] = []
var _selected := -1
var _placing := false
var _dragging := false
var _start := Vector2.ZERO
var _end := Vector2.ZERO
var _dialog: ConfirmationDialog
var _name: LineEdit
var _note: TextEdit
var _pending: Dictionary
var _editing := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	_dialog = ConfirmationDialog.new()
	_dialog.exclusive = true
	add_child(_dialog)
	var fields := VBoxContainer.new()
	_dialog.add_child(fields)
	_name = LineEdit.new()
	_name.placeholder_text = "Název bodu"
	_name.max_length = 80
	_name.custom_minimum_size.x = 330
	fields.add_child(_name)
	_note = TextEdit.new()
	_note.placeholder_text = "Přidej komentář…"
	_note.custom_minimum_size.y = 100
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	fields.add_child(_note)
	_name.text_changed.connect(func(_text: String): _validate_form())
	_note.text_changed.connect(_validate_form)
	_dialog.confirmed.connect(_save_mark)


func start() -> void:
	if marks.size() >= LIMIT:
		feedback.emit(tr("Relace už obsahuje nejvyšší počet bodů (%d).") % LIMIT, true)
		return
	_placing = true
	var player: AnimationPlayer = stage.animation_player
	if player and player.is_playing():
		player.pause()
	mouse_filter = MOUSE_FILTER_PASS
	mouse_default_cursor_shape = CURSOR_CROSS
	feedback.emit(tr("Klikni na povrch nebo tažením vyznač oblast. Esc zruší označování."), false)


func cancel() -> bool:
	var was_placing := _placing
	_placing = false
	_dragging = false
	mouse_filter = MOUSE_FILTER_IGNORE
	mouse_default_cursor_shape = CURSOR_ARROW
	queue_redraw()
	return was_placing


func _gui_input(event: InputEvent) -> void:
	if not _placing:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed:
			_start = event.position
			_end = event.position
			_dragging = true
		elif _dragging:
			_end = event.position
			_dragging = false
			var rect := Rect2(_start, _end - _start).abs()
			var mark := _pick(rect)
			queue_redraw()
			if mark.is_empty():
				feedback.emit(tr("Klikni nebo vyznač oblast na viditelné síti modelu."), true)
				return
			cancel()
			_pending = mark
			_editing = -1
			_show_form(tr("Přidat vlastní bod"), tr("Bod %d") % (marks.size() + 1), "")
	elif event is InputEventMouseMotion and _dragging:
		_end = event.position
		queue_redraw()
		accept_event()


func _pick(rect: Rect2) -> Dictionary:
	if not stage.model or size.x <= 0.0 or size.y <= 0.0:
		return {}
	var scale := Vector2(stage.viewport_3d.size) / size
	var camera: Camera3D = stage.camera
	var placement: Node3D = stage._model_placement
	var area := rect.size.x >= 8.0 and rect.size.y >= 8.0
	var pixels := [rect.get_center() * scale]
	if area:
		for offset: Vector2 in [Vector2(0.2, 0.2), Vector2(0.8, 0.2), Vector2(0.2, 0.8), Vector2(0.8, 0.8)]:
			pixels.append((rect.position + rect.size * offset) * scale)
	var closest := _ray_hit(camera, pixels)
	if closest.is_empty():
		return {}
	var point: Vector3 = closest.point
	var extent: float = closest.extent
	var view: Dictionary = stage.camera_state()
	var player: AnimationPlayer = stage.animation_player
	var distance := maxf(0.02, extent * 0.52)
	var corners: Array = []
	if area:
		var depth := maxf(0.01, -camera.to_local(point).z)
		var fill := maxf(rect.size.x / size.x, rect.size.y / size.y)
		distance = clampf(depth * fill * 1.35, maxf(extent * 0.04, 0.012), maxf(extent * 2.0, 0.03))
		for corner: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y),
				rect.end, Vector2(rect.position.x, rect.end.y)]:
			corners.append(_vector(placement.to_local(camera.project_position(corner * scale, depth))))
	return {"position": _vector(placement.to_local(point)), "area": corners, "yaw": view.yaw,
		"pitch": view.pitch, "distance": distance, "transform": stage.model_transform_state(),
		"ortho": camera.projection == Camera3D.PROJECTION_ORTHOGONAL,
		"clip": str(stage.current_clip), "time": player.current_animation_position if player else 0.0}


func _ray_hit(camera: Camera3D, pixels: Array) -> Dictionary:
	var pick_meshes: Array[Dictionary] = []
	var candidates: Array[MeshInstance3D] = []
	for source: MeshInstance3D in stage.model.meshes:
		if not source.is_visible_in_tree():
			continue
		if stage._inspection_nodes.has(source):
			candidates.append_array(stage._inspection_nodes[source])
		elif stage._head_filter.is_empty():
			if stage.is_part_visible(source) and (not stage._isolated or stage._isolated == source):
				candidates.append(source)
		elif stage._head_filter.has(source):
			candidates.append(source)
	for instance in candidates:
		var mesh := instance.mesh
		if not mesh:
			continue
		if not instance.skeleton.is_empty() and instance.get_skin_reference():
			var posed := instance.bake_mesh_from_current_skeleton_pose()
			if posed:
				mesh = posed
		elif instance.get_blend_shape_count() > 0:
			var posed := instance.bake_mesh_from_current_blend_shape_mix()
			if posed:
				mesh = posed
		var triangles := mesh.generate_triangle_mesh()
		if triangles:
			pick_meshes.append({"instance": instance, "triangles": triangles})
	for pixel: Vector2 in pixels:
		var origin := camera.project_ray_origin(pixel)
		var direction := camera.project_ray_normal(pixel)
		var near := origin + direction * camera.near
		var end := origin + direction * camera.far
		var nearest := INF
		var result := {}
		for candidate in pick_meshes:
			var instance: MeshInstance3D = candidate.instance
			var triangles: TriangleMesh = candidate.triangles
			var hit := triangles.intersect_segment(instance.to_local(near), instance.to_local(end))
			if hit.is_empty():
				continue
			var world := instance.to_global(hit.position)
			var distance := origin.distance_squared_to(world)
			if distance < nearest:
				nearest = distance
				var bounds: AABB = instance.global_transform * instance.get_aabb()
				result = {"point": world, "extent": bounds.size.length()}
		if not result.is_empty():
			return result
	return {}


func _show_form(title: String, label: String, note: String) -> void:
	_dialog.title = title
	_name.text = label
	_note.text = note
	_validate_form()
	_dialog.popup_centered()
	_name.grab_focus()
	_name.select_all()


func _validate_form() -> void:
	_dialog.get_ok_button().disabled = _name.text.strip_edges().is_empty() or _note.text.length() > NOTE_LIMIT
	_note.tooltip_text = tr("Nejvýše %d znaků.") % NOTE_LIMIT


func _save_mark() -> void:
	if _dialog.get_ok_button().disabled:
		return
	var mark := _pending
	mark.name = _name.text.strip_edges()
	mark.note = _note.text.strip_edges()
	if _editing >= 0 and _editing < marks.size():
		marks[_editing] = mark
	else:
		marks.append(mark)
	_pending = {}
	_editing = -1
	changed.emit()
	feedback.emit(tr("Bod uložen v relaci. Ulož relaci pro zachování komentáře."), false)


func edit(index: int) -> void:
	if index < 0 or index >= marks.size():
		return
	_editing = index
	_pending = marks[index].duplicate(true)
	_show_form(tr("Upravit bod"), _pending.name, _pending.note)


func remove(index: int) -> void:
	if index < 0 or index >= marks.size():
		return
	marks.remove_at(index)
	_selected = -1
	queue_redraw()
	changed.emit()


func focus(index: int) -> void:
	if not stage.model or index < 0 or index >= marks.size():
		return
	_selected = index
	var mark := marks[index]
	stage.restore_model_transform(mark.transform)
	var position := _point(mark.position)
	var placement: Node3D = stage._model_placement
	stage.restore_camera({"target": _vector(placement.to_global(position)), "yaw": mark.yaw,
		"pitch": mark.pitch, "distance": mark.distance}, false)
	queue_redraw()


func replace(value: Variant) -> void:
	cancel()
	_dialog.hide()
	_pending = {}
	_editing = -1
	_marks_from(value)
	_selected = -1
	queue_redraw()
	changed.emit()


func _marks_from(value: Variant) -> void:
	marks.clear()
	if not value is Array:
		return
	for mark: Variant in value.slice(0, LIMIT):
		if not mark is Dictionary or not mark.get("name") is String or not mark.get("note") is String \
				or not _coordinates(mark.get("position")) or not mark.get("transform") is Dictionary \
				or not _number(mark.get("yaw")) or not _number(mark.get("pitch")) or not _number(mark.get("distance")) \
				or mark.distance <= 0.0 or not mark.get("area") is Array:
			continue
		if not mark.area.is_empty() and (mark.area.size() != 4 or not mark.area.all(_coordinates)):
			continue
		var item: Dictionary = mark.duplicate(true)
		item.name = item.name.left(80)
		item.note = item.note.left(NOTE_LIMIT)
		if not item.get("clip") is String or not _number(item.get("time")):
			item.clip = ""
			item.time = 0.0
		marks.append(item)


func _process(_delta: float) -> void:
	if _selected >= 0:
		queue_redraw()


func _draw() -> void:
	if _dragging:
		var rect := Rect2(_start, _end - _start).abs()
		draw_rect(rect, Color(0.48, 0.65, 0.87, 0.20))
		draw_rect(rect, Color("#8eb2e1"), false, 1.5)
	if _selected < 0 or _selected >= marks.size() or not stage.model:
		return
	var mark := marks[_selected]
	var player: AnimationPlayer = stage.animation_player
	if player and not str(mark.get("clip", "")).is_empty():
		if str(stage.current_clip) != mark.clip or absf(player.current_animation_position - float(mark.time)) > 0.05:
			return
	var camera: Camera3D = stage.camera
	var placement: Node3D = stage._model_placement
	var scale := size / Vector2(stage.viewport_3d.size)
	var target := placement.to_global(_point(mark.position))
	if camera.is_position_behind(target):
		return
	var pixel := camera.unproject_position(target) * scale
	draw_circle(pixel, 7.0, MARK, false, 2.0, true)
	draw_circle(pixel, 2.0, MARK)
	var outline := PackedVector2Array()
	for corner: Array in mark.area:
		var world := placement.to_global(_point(corner))
		if camera.is_position_behind(world):
			return
		outline.append(camera.unproject_position(world) * scale)
	if outline.size() == 4:
		draw_colored_polygon(outline, Color(0.48, 0.65, 0.87, 0.16))
		outline.append(outline[0])
		draw_polyline(outline, Color("#8eb2e1"), 1.5, true)


static func _point(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


static func _vector(point: Vector3) -> Array:
	return [point.x, point.y, point.z]


static func _coordinates(value: Variant) -> bool:
	return value is Array and value.size() == 3 and value.all(_number)


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
