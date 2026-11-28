# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends "res://materials.gd"

const BRIDGE_PATH := "res://tools/blend_bridge.py"
const RENDER_PATH := "res://tools/blend_render.py"
const MAX_CONVERSION_MSEC := 20 * 60 * 1000
const MAX_LOG_CHARS := 10000
const EXPORT_STARTED := "WOB_BLEND_PREVIEW_EXPORT"
const INFO_SEPARATOR := " | INFO: "
enum Phase { OPEN_BLEND, EXPORT_GLB, OPEN_GLB, RENDER_BLEND }

var blender_path := ""
var file_bytes := 0
var blender_log := ""
var _state_guard := Mutex.new()
var _cancel_requested := false
var _phase := Phase.OPEN_BLEND
var _detail := ""
var _stdout_tail := ""


func cancel_conversion() -> void:
	_state_guard.lock()
	_cancel_requested = true
	_state_guard.unlock()


func conversion_cancelled() -> bool:
	_state_guard.lock()
	var cancelled := _cancel_requested
	_state_guard.unlock()
	return cancelled


func conversion_progress() -> Dictionary:
	_state_guard.lock()
	var progress := {"phase": _phase, "detail": _detail, "cancelled": _cancel_requested}
	_state_guard.unlock()
	return progress


static func find_blender(setting: String) -> String:
	var preferred := setting.strip_edges()
	if not preferred.is_empty():
		return preferred if is_blender_file(preferred) else ""
	var environment := OS.get_environment("WOB_BLENDER").strip_edges()
	if is_blender_file(environment):
		return environment
	var windows := OS.get_name() == "Windows"
	var executable := "blender.exe" if windows else "blender"
	for folder in OS.get_environment("PATH").split(";" if windows else ":", false):
		var candidate := folder.strip_edges().trim_prefix('"').trim_suffix('"').path_join(executable)
		if is_blender_file(candidate):
			return candidate
	if windows:
		var programs := OS.get_environment("ProgramFiles")
		if not programs.is_empty():
			var vendor := programs.path_join("Blender Foundation")
			var installations := DirAccess.get_directories_at(vendor)
			installations.sort()
			for index in range(installations.size() - 1, -1, -1):
				var candidate := vendor.path_join(installations[index]).path_join(executable)
				if is_blender_file(candidate):
					return candidate
	return ""


static func is_blender_file(path: String) -> bool:
	var filename := "blender.exe" if OS.get_name() == "Windows" else "blender"
	return path.is_absolute_path() and path.get_file().to_lower() == filename and FileAccess.file_exists(path)


func prepare_model(path: String, manifest: RefCounted = null) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		return tr("Soubor Blenderu nelze otevřít.")
	file_bytes = file.get_length()
	file.close()
	if blender_path.is_empty():
		return tr("Nastav místní Blender v nabídce Soubor → Umístění Blenderu…")
	var started := Time.get_ticks_msec()
	var temp := ProjectSettings.globalize_path("user://blend-previews").path_join(
		Crypto.new().generate_random_bytes(16).hex_encode())
	if DirAccess.make_dir_recursive_absolute(temp) != OK:
		return tr("Dočasnou složku pro Blender nelze vytvořit.")
	var script_path := temp.path_join("convert.py")
	var output := temp.path_join("preview.glb")
	var ready := temp.path_join("preview.ready")
	var error_message := _convert_to_glb(path, script_path, output, ready)
	if error_message.is_empty() and not conversion_cancelled():
		_set_progress(Phase.OPEN_GLB, "")
		load_timings["blender"] = Time.get_ticks_msec() - started
		error_message = super.prepare_model(output, manifest)
		if error_message.is_empty():
			_add_blender_warnings()
	for temporary in [ready, output, script_path]:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
	DirAccess.remove_absolute(temp)
	return tr("Převod Blenderu zrušen.") if conversion_cancelled() else error_message


func _convert_to_glb(source_path: String, script_path: String, output: String, ready: String) -> String:
	var code := FileAccess.get_file_as_bytes(BRIDGE_PATH)
	var script := FileAccess.open(script_path, FileAccess.WRITE)
	if code.is_empty() or not script or not script.store_buffer(code):
		return tr("Převodní skript Blenderu nelze připravit.")
	script.close()
	if conversion_cancelled():
		return tr("Převod Blenderu zrušen.")
	var path := ProjectSettings.globalize_path(source_path)
	var arguments := PackedStringArray(["--background", "--factory-startup", "--disable-autoexec",
		path, "--python-exit-code", "93", "--python", script_path, "--", path, output])
	var error := _run_blender(arguments)
	if not error.is_empty():
		return error
	if not FileAccess.file_exists(ready) or not FileAccess.file_exists(output):
		return tr("Blender nedokončil převod scény do GLB.")
	return ""


func render_scene(path: String) -> Dictionary:
	var temp := ProjectSettings.globalize_path("user://blend-renders").path_join(
		Crypto.new().generate_random_bytes(16).hex_encode())
	if DirAccess.make_dir_recursive_absolute(temp) != OK:
		return {"error": tr("Dočasnou složku pro Blender nelze vytvořit.")}
	var script_path := temp.path_join("render.py")
	var output := temp.path_join("render.png")
	var script := FileAccess.open(script_path, FileAccess.WRITE)
	var data := FileAccess.get_file_as_bytes(RENDER_PATH)
	var result: Dictionary
	if not script or data.is_empty() or not script.store_buffer(data):
		result.error = tr("Skript pro vykreslení Blenderu nelze připravit.")
	else:
		script.close()
		_set_progress(Phase.RENDER_BLEND, "")
		var arguments := PackedStringArray(["--background", "--factory-startup", "--disable-autoexec",
			ProjectSettings.globalize_path(path), "--python-exit-code", "93", "--python", script_path, "--", output])
		var error := _run_blender(arguments)
		if not error.is_empty():
			result.error = error
		else:
			var image := Image.new()
			if image.load(output) != OK or image.is_empty():
				result.error = tr("Blender nevytvořil snímek. Ověř, že scéna má aktivní kameru.")
			else:
				result = {"image": image, "error": ""}
	if script and script.is_open():
		script.close()
	for temporary: String in [script_path, output]:
		if FileAccess.file_exists(temporary):
			DirAccess.remove_absolute(temporary)
	DirAccess.remove_absolute(temp)
	return result


func _run_blender(arguments: PackedStringArray) -> String:
	if conversion_cancelled():
		return tr("Převod Blenderu zrušen.")
	var process := OS.execute_with_pipe(blender_path, arguments, false)
	if process.is_empty():
		return tr("Blender se nepodařilo spustit.")
	var pid: int = process.pid
	var deadline := Time.get_ticks_msec() + MAX_CONVERSION_MSEC
	var stdout: FileAccess = process.stdio
	var stderr: FileAccess = process.stderr
	while OS.is_process_running(pid):
		if conversion_cancelled():
			OS.kill(pid)
			return tr("Převod Blenderu zrušen.")
		_capture_log(stdout, true)
		_capture_log(stderr)
		if Time.get_ticks_msec() >= deadline:
			OS.kill(pid)
			return tr("Převod v Blenderu překročil časový limit 20 minut.")
		OS.delay_msec(40)
	_capture_log(stdout, true)
	_capture_log(stderr)
	return ""


func _capture_log(pipe: FileAccess, track_progress := false) -> void:
	if not pipe:
		return
	var chunk := pipe.get_buffer(8192)
	if not chunk.is_empty():
		# Blender's console may use a platform code page on Windows.
		var contents := chunk.get_string_from_ascii()
		blender_log = (blender_log + contents).right(MAX_LOG_CHARS)
		if track_progress:
			_read_progress(contents)


func _read_progress(contents: String) -> void:
	var lines := (_stdout_tail + contents).split("\n")
	_stdout_tail = lines[lines.size() - 1].right(MAX_LOG_CHARS)
	for index in lines.size() - 1:
		var line := lines[index].strip_edges()
		if line == EXPORT_STARTED:
			_set_progress(Phase.EXPORT_GLB, "")
		elif _phase == Phase.RENDER_BLEND and not line.is_empty():
			_set_progress(Phase.RENDER_BLEND, line.left(220))
		elif _phase == Phase.EXPORT_GLB:
			var info := line.find(INFO_SEPARATOR)
			if info >= 0:
				_set_progress(Phase.EXPORT_GLB, line.substr(info + INFO_SEPARATOR.length()).left(220))


func _set_progress(phase: Phase, detail: String) -> void:
	_state_guard.lock()
	_phase = phase
	_detail = detail
	_state_guard.unlock()


func _add_blender_warnings() -> void:
	var warnings := {}
	for line: String in blender_log.split("\n", false):
		var severity := line.to_lower().find("warning")
		if severity < 0:
			continue
		var warning := line.substr(severity + 7).trim_prefix(":").strip_edges()
		if warning.is_empty() or warnings.has(warning):
			continue
		warnings[warning] = true
		notes.append(tr("Blender · %s") % warning)
		if warnings.size() == 6:
			break
