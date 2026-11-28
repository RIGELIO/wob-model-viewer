extends RefCounted

const RUN_ROOT := "user://stability"
const ENGINE_LOG := "user://logs/viewer.log"
const HEALTH_TIMEOUT_SECONDS := 180
const SUPPORT_ADDRESS := "admin@rigelio.com"

var _run_dir := ""
var _next_beat := 0


func start_watch() -> void:
	if OS.has_feature("editor") or DisplayServer.get_name() == "headless":
		return
	var viewer := OS.get_executable_path()
	var helper := viewer.get_base_dir().path_join("wob-gif.exe" if OS.get_name() == "Windows" else "wob-gif")
	if not FileAccess.file_exists(helper):
		return
	var id := "%d-%s" % [OS.get_process_id(), Crypto.new().generate_random_bytes(8).hex_encode()]
	var folder := ProjectSettings.globalize_path(RUN_ROOT.path_join(id))
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return
	_run_dir = folder
	if not _write_marker("heartbeat"):
		DirAccess.remove_absolute(folder)
		_run_dir = ""
		return
	var engine_log := ProjectSettings.globalize_path(ENGINE_LOG)
	var arguments := PackedStringArray(["watch", str(OS.get_process_id()), _run_dir, engine_log,
		viewer, str(HEALTH_TIMEOUT_SECONDS)])
	if OS.create_process(helper, arguments, false) < 0:
		DirAccess.remove_absolute(folder.path_join("heartbeat"))
		DirAccess.remove_absolute(folder)
		_run_dir = ""
		push_warning("WoB Model Viewer could not start its watchdog.")


func pulse() -> void:
	if _run_dir.is_empty():
		return
	var now := Time.get_ticks_msec()
	if now >= _next_beat:
		_write_marker("heartbeat")
		_next_beat = now + 2000


func normal_exit() -> void:
	if not _run_dir.is_empty():
		_write_marker("clean-exit")
		_run_dir = ""


func _write_marker(name: String) -> bool:
	var file := FileAccess.open(_run_dir.path_join(name), FileAccess.WRITE)
	if not file:
		return false
	file.store_64(Time.get_ticks_msec())
	file.close()
	return true


static func report_argument() -> String:
	var directory := ProjectSettings.globalize_path(RUN_ROOT).replace("\\", "/").simplify_path()
	for argument: String in OS.get_cmdline_user_args():
		if not argument.begins_with("--crash-report="):
			continue
		var path := argument.trim_prefix("--crash-report=").replace("\\", "/").simplify_path()
		if path.get_file() == "crash.txt" and path.get_base_dir().get_base_dir() == directory \
				and FileAccess.file_exists(path):
			return path
	return ""


static func show_report(owner: Control, crash_path := "") -> void:
	var crash := not crash_path.is_empty()
	var dialog := AcceptDialog.new()
	dialog.title = owner.tr("WoB Model Viewer · chyba") if crash else owner.tr("Nahlásit chybu")
	dialog.ok_button_text = owner.tr("Zavřít")
	dialog.exclusive = true
	owner.add_child(dialog)
	var content := VBoxContainer.new()
	content.custom_minimum_size = Vector2(510, 120)
	dialog.add_child(content)
	var explanation := Label.new()
	explanation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explanation.text = owner.tr("Popiš, co se stalo. K e-mailu můžeš přidat místní protokol.")
	if crash:
		var file := FileAccess.open(crash_path, FileAccess.READ)
		if file:
			file.get_line()
			var reason := file.get_line()
			explanation.text = owner.tr("Viewer byl ukončen po třech minutách bez odezvy.") \
				if reason == "reason=unresponsive" else owner.tr("Viewer se neočekávaně ukončil.")
		explanation.text += "\n\n" + owner.tr("Protokol zůstal uložený. Můžeš ho přiložit k hlášení.")
	content.add_child(explanation)
	var path := crash_path if crash else ProjectSettings.globalize_path(ENGINE_LOG)
	var path_label := Label.new()
	path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	path_label.text = path
	path_label.tooltip_text = path
	content.add_child(path_label)
	var actions := HBoxContainer.new()
	content.add_child(actions)
	var open_log := Button.new()
	open_log.text = owner.tr("Otevřít soubor protokolu")
	open_log.disabled = not FileAccess.file_exists(path)
	open_log.pressed.connect(func(): OS.shell_open(path))
	actions.add_child(open_log)
	var mail := Button.new()
	mail.text = owner.tr("Připravit e-mail") + " · " + SUPPORT_ADDRESS
	actions.add_child(mail)
	var status := Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(status)
	mail.pressed.connect(func():
		var subject := "WoB Model Viewer %s" % ProjectSettings.get_setting("application/config/version", "")
		var text := owner.tr("Co se stalo?\n\nKroky k zopakování:\n\n")
		text += subject + " · " + OS.get_name() + " " + OS.get_version()
		var result := OS.shell_open("mailto:%s?subject=%s&body=%s" % [SUPPORT_ADDRESS, subject.uri_encode(), text.uri_encode()])
		if result != OK:
			DisplayServer.clipboard_set(SUPPORT_ADDRESS + "\n\n" + text)
			status.text = owner.tr("E-mailového klienta se nepodařilo otevřít. Adresa a text jsou ve schránce.")
	)
	if crash:
		dialog.confirmed.connect(owner.get_tree().quit)
		dialog.canceled.connect(owner.get_tree().quit)
	else:
		dialog.confirmed.connect(dialog.queue_free)
		dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()
