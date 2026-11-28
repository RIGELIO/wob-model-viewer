# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends "res://materials.gd"

const BRIDGE_PATH := "res://tools/blend_bridge.py"
const MAX_CONVERSION_MSEC := 20 * 60 * 1000
const MAX_LOG_CHARS := 10000

var blender_path := ""
var file_bytes := 0
var blender_log := ""
var _cancel_guard := Mutex.new()
var _cancel_requested := false


func cancel_conversion() -> void:
	_cancel_guard.lock()
	_cancel_requested = true
	_cancel_guard.unlock()


func conversion_cancelled() -> bool:
	_cancel_guard.lock()
	var cancelled := _cancel_requested
	_cancel_guard.unlock()
	return cancelled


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
		_capture_log(stdout)
		_capture_log(stderr)
		if Time.get_ticks_msec() >= deadline:
			OS.kill(pid)
			return tr("Převod v Blenderu překročil časový limit 20 minut.")
		OS.delay_msec(40)
	_capture_log(stdout)
	_capture_log(stderr)
	if not FileAccess.file_exists(ready) or not FileAccess.file_exists(output):
		return tr("Blender nedokončil převod scény do GLB.")
	return ""


func _capture_log(pipe: FileAccess) -> void:
	if not pipe:
		return
	var chunk := pipe.get_buffer(8192)
	if not chunk.is_empty():
		# Blender's console may use a platform code page on Windows.
		blender_log = (blender_log + chunk.get_string_from_ascii()).right(MAX_LOG_CHARS)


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
