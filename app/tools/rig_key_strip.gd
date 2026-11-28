# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends Control

const RigEditor = preload("res://tools/rig_editor.gd")
const RigClip = preload("res://tools/rig_clip.gd")
const GOLD := Color("#edbf80")
const MUTED := Color("#857769")

var editor: RigEditor
var _drag_index := -1
var _drag_time := 0.0
var _drag_clip := -1


func _ready() -> void:
	custom_minimum_size.y = 29.0
	mouse_filter = MOUSE_FILTER_STOP
	tooltip_text = tr("Tažením přesuň klíč vybraného kloubu. Kliknutím nastav čas.")


func _gui_input(event: InputEvent) -> void:
	var clip: Dictionary = editor.current_authored_clip()
	if _drag_clip != editor.active_clip:
		_drag_index = -1
	if clip.is_empty():
		return
	if event is InputEventMouseMotion and _drag_index >= 0:
		_drag_time = _time(event.position.x, clip.duration)
		queue_redraw()
		accept_event()
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var time := _time(event.position.x, clip.duration)
	if event.pressed:
		_drag_index = -1
		_drag_clip = editor.active_clip
		editor.motion_playing = false
		var nearest := 6.0
		for index in range(clip.keys.size()):
			var key: Dictionary = clip.keys[index]
			if key.bone != editor.selection_label():
				continue
			var distance := absf(_x(key.time, clip.duration) - event.position.x)
			if distance <= nearest:
				_drag_index = index
				nearest = distance
		_drag_time = time
		if _drag_index < 0:
			editor.seek_motion(time / clip.duration)
	elif _drag_index >= 0:
		if _drag_index < clip.keys.size():
			var key: Dictionary = clip.keys[_drag_index]
			var collision := RigClip.find_key(clip, key.bone, time)
			if collision < 0 or collision == _drag_index:
				key.time = time
				editor.seek_motion(time / clip.duration)
				editor.refresh_keys()
		_drag_index = -1
	queue_redraw()
	accept_event()


func _draw() -> void:
	var clip: Dictionary = editor.current_authored_clip()
	if clip.is_empty():
		_drag_index = -1
		return
	var middle := size.y * 0.5
	draw_line(Vector2(7.0, middle), Vector2(size.x - 7.0, middle), MUTED, 1.0, true)
	for tick in range(9):
		var x := lerpf(7.0, size.x - 7.0, float(tick) / 8.0)
		draw_line(Vector2(x, middle), Vector2(x, middle + 5.0), MUTED, 1.0)
	for index in range(clip.keys.size()):
		var key: Dictionary = clip.keys[index]
		if key.bone != editor.selection_label():
			continue
		var time: float = _drag_time if _drag_index == index else key.time
		var center := Vector2(_x(time, clip.duration), middle)
		draw_colored_polygon(PackedVector2Array([center + Vector2.UP * 5.0, center + Vector2.RIGHT * 5.0,
			center + Vector2.DOWN * 5.0, center + Vector2.LEFT * 5.0]), GOLD)
	var cursor := _x(editor.motion_phase * clip.duration, clip.duration)
	draw_line(Vector2(cursor, 2.0), Vector2(cursor, size.y - 2.0), Color("#f5e6d2"), 1.0, true)


func _time(x: float, duration: float) -> float:
	var seconds := clampf((x - 7.0) / maxf(1.0, size.x - 14.0), 0.0, 1.0) * duration
	return RigClip.snap_time(seconds, duration)


func _x(seconds: float, duration: float) -> float:
	return lerpf(7.0, size.x - 7.0, seconds / duration)
