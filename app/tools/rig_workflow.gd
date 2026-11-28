# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends VBoxContainer

const RigEditor = preload("res://tools/rig_editor.gd")
const RigClip = preload("res://tools/rig_clip.gd")
const KeyStrip = preload("res://tools/rig_key_strip.gd")
const LOCAL_API := "http://127.0.0.1:11434/api/chat"
const LOCAL_MODEL := "qwen3:4b"
const PRESETS := ["Prázdný klip", "Klid", "Chůze", "Běh / klus", "Dřep", "Skok"]
const DURATIONS := [2.0, 2.4, 1.08, 0.68, 1.6, 1.15]
const ROLES := [
	{"name": "Animátor", "summary": "Navrhne nový klip podle zadání a vybere případnou předlohu.",
		"system": "You are a character animator. Translate the user's motion brief into a new clip. Use an available base motion if it matches the request. Add only the joint rotation keys needed to express the action."},
	{"name": "Korektor klipu", "summary": "Navrhne přirozenější načasování a rotace pro vybraný klip.",
		"system": "You are a motion editor. Propose an edited copy of the supplied clip. Preserve its intent, duration and unaffected keys unless the user's brief explicitly requests a change. Correct exaggerated rotations and abrupt changes."},
	{"name": "Kontrola smyčky", "summary": "Připraví upravený klip s plynulejší návazností začátku a konce.",
		"system": "You are a loop animation editor. Propose an edited looping copy of the supplied clip. Align the beginning and end, preserve the motion between them where possible, and minimize sudden changes across the seam. Set loop to true."},
]

var editor: RigEditor
var viewer: Control
var _preset: OptionButton
var _clips: OptionButton
var _status: Label
var _strip: KeyStrip
var _key_buttons: HFlowContainer
var _remove_key: Button
var _add_key: Button
var _loop: CheckButton
var _delete_clip: Button
var _ai: CheckButton
var _prompt: Button
var _prompt_text: TextEdit
var _ai_status: Label
var _role: OptionButton
var _role_summary: Label
var _include_clip: CheckButton
var _request: HTTPRequest
var _import: FileDialog
var _approved_clip := -1
var _pending_preview := 0
var _pending_rig: PackedStringArray


func setup(target: Control, rig: RigEditor) -> void:
	viewer = target
	editor = rig
	add_theme_constant_override("separation", 7)
	var choose := HBoxContainer.new()
	add_child(choose)
	_preset = OptionButton.new()
	_preset.fit_to_longest_item = false
	_preset.size_flags_horizontal = SIZE_EXPAND_FILL
	choose.add_child(_preset)
	for index in range(PRESETS.size()):
		_preset.add_item(tr(PRESETS[index]), index)
	_button(choose, "Vytvořit", _new_clip)

	var clips_row := HBoxContainer.new()
	add_child(clips_row)
	_clips = OptionButton.new()
	_clips.fit_to_longest_item = false
	_clips.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_clips.size_flags_horizontal = SIZE_EXPAND_FILL
	_clips.item_selected.connect(func(index: int):
		editor.choose_clip(index - 1)
		refresh()
	)
	clips_row.add_child(_clips)
	_delete_clip = _button(clips_row, "Smazat klip", _confirm_delete)
	_loop = CheckButton.new()
	_loop.text = tr("Smyčka klipu")
	_loop.toggled.connect(func(enabled: bool):
		var clip: Dictionary = editor.current_authored_clip()
		if not clip.is_empty():
			clip.loop = enabled
	)
	add_child(_loop)
	_strip = KeyStrip.new()
	_strip.editor = editor
	add_child(_strip)

	_key_buttons = HFlowContainer.new()
	add_child(_key_buttons)
	_add_key = _button(_key_buttons, "Nastavit rotaci klíče", _edit_key)
	_remove_key = _button(_key_buttons, "Smazat klíč", _delete_key)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.modulate = Color("#c8b9a4")
	add_child(_status)

	_import = FileDialog.new()
	_import.use_native_dialog = true
	_import.access = FileDialog.ACCESS_FILESYSTEM
	_import.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_import.filters = PackedStringArray(["*.wobmotion"])
	_import.file_selected.connect(import_file)
	add_child(_import)
	_button(self, "Otevřít návrh pohybu…", func():
		_import.current_dir = viewer._path.get_base_dir()
		_import.popup_centered_ratio(0.60)
	)
	_button(self, "Návrh pomocí AI", viewer._show_ai_tab)
	_make_ai_controls(viewer._ai_panel)
	editor.clips_changed.connect(refresh)
	editor.preview_changed.connect(refresh)
	editor.timeline_changed.connect(_refresh_timeline)
	editor.selection_changed.connect(_refresh_timeline)
	refresh()


func refresh() -> void:
	var ready: bool = editor.has_skin_preview()
	visible = ready and not editor.weight_mode
	if not ready or editor.weight_mode:
		_cancel_request()
	for index in range(PRESETS.size()):
		_preset.set_item_disabled(index, not editor.supports_clip_base(RigClip.BASES[index]))
	if _preset.is_item_disabled(_preset.selected):
		_preset.select(0)
	_clips.clear()
	_clips.add_item(tr("Zkušební póza"))
	for clip: Dictionary in editor.draft_clips():
		_clips.add_item(clip.name)
	_clips.select(editor.active_clip + 1)
	_refresh_ai_controls()
	_refresh_timeline()


func _refresh_timeline() -> void:
	var clip: Dictionary = editor.current_authored_clip()
	var active := not clip.is_empty()
	_strip.visible = active
	_key_buttons.visible = active
	_loop.visible = active
	_delete_clip.visible = active
	if not active:
		_status.text = tr("Vyber předlohu nebo založ prázdný klip.")
		return
	_loop.set_pressed_no_signal(clip.loop)
	var bone: String = editor.selection_label()
	_add_key.disabled = bone.is_empty()
	_remove_key.disabled = bone.is_empty() or RigClip.find_key(clip, bone, editor.motion_time()) < 0
	_status.text = tr("Vyber kloub v náhledu. Čas nastav na ose a klíč po ní přesuň tažením.") if bone.is_empty() \
		else tr("Kloub: %s · klíče v klipu: %d") % [bone, clip.keys.size()]
	_strip.queue_redraw()


func import_file(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > RigClip.MAX_BYTES or not _import_json(file.get_as_text()):
		viewer._feedback(tr("Návrh pohybu nelze načíst. Ověř formát a názvy kloubů."), true)


func _import_json(text: String) -> bool:
	if text.to_utf8_buffer().size() > RigClip.MAX_BYTES:
		return false
	var candidate: Variant = JSON.parse_string(text)
	if not editor.add_clip(candidate):
		return false
	viewer._feedback(tr("Klip přidán do návrhu."))
	return true


func _new_clip() -> void:
	var index := _preset.selected
	var dialog := _dialog("Nový klip")
	var fields := VBoxContainer.new()
	dialog.add_child(fields)
	var name_field := LineEdit.new()
	name_field.max_length = 64
	name_field.placeholder_text = tr("Název klipu")
	name_field.text = tr(PRESETS[index]).replace("/", "–")
	fields.add_child(name_field)
	var duration := _spin(1.0 / RigClip.FPS, 30.0, DURATIONS[index], " s")
	duration.tooltip_text = tr("Délka klipu")
	fields.add_child(duration)
	var preview_id := _preview_id()
	dialog.confirmed.connect(func():
		if _preview_id() == preview_id and not editor.add_clip(RigClip.create(name_field.text, RigClip.BASES[index],
				duration.value, index != 4 and index != 5)):
			viewer._feedback(tr("Klip nelze přidat. Ověř název a limit počtu klipů."), true)
	)
	dialog.popup_centered(Vector2i(340, 120))
	name_field.select_all()
	name_field.grab_focus()


func _edit_key() -> void:
	var clip: Dictionary = editor.current_authored_clip()
	var bone: String = editor.selection_label()
	var time: float = editor.motion_time()
	var key := RigClip.find_key(clip, bone, time)
	var current: Array = clip.keys[key].degrees if key >= 0 else [0.0, 0.0, 0.0]
	editor.motion_playing = false
	var dialog := _dialog("Rotace kloubu v aktuálním snímku")
	var fields := VBoxContainer.new()
	dialog.add_child(fields)
	var angles: Array[SpinBox] = []
	for axis in range(3):
		var row := HBoxContainer.new()
		fields.add_child(row)
		var label := Label.new()
		label.text = ["X", "Y", "Z"][axis]
		row.add_child(label)
		var input := _spin(-180.0, 180.0, current[axis], "°")
		input.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(input)
		angles.append(input)
	var preview_id := _preview_id()
	dialog.confirmed.connect(func():
		if _preview_id() != preview_id or editor.current_authored_clip() != clip:
			return
		var degrees := Vector3(angles[0].value, angles[1].value, angles[2].value)
		if not editor.edit_key(bone, time, degrees):
			viewer._feedback(tr("Klip už dosáhl limitu klíčů."), true)
	)
	dialog.popup_centered(Vector2i(360, 165))


func _delete_key() -> void:
	var clip: Dictionary = editor.current_authored_clip()
	var index := RigClip.find_key(clip, editor.selection_label(), editor.motion_time())
	if index >= 0:
		clip.keys.remove_at(index)
		editor.refresh_keys()


func _confirm_delete() -> void:
	var selected: int = editor.active_clip
	var preview_id := _preview_id()
	var dialog := _dialog("Smazat klip")
	dialog.dialog_text = tr("Smazat tento klip a jeho klíče z návrhu?")
	dialog.confirmed.connect(func():
		if _preview_id() == preview_id and editor.active_clip == selected:
			editor.remove_clip()
	)
	dialog.popup_centered()


func _make_ai_controls(panel: VBoxContainer) -> void:
	_ai = CheckButton.new()
	_ai.text = "Lokální AI · Qwen3 4B"
	_ai.tooltip_text = "Vyžaduje místní Ollamu a stažený model qwen3:4b."
	_ai.toggled.connect(func(enabled: bool):
		if not enabled:
			_cancel_request()
		_refresh_ai_controls()
	)
	panel.add_child(_ai)
	_role = OptionButton.new()
	for role: Dictionary in ROLES:
		_role.add_item(tr(role.name))
	_role.item_selected.connect(func(_index: int):
		_cancel_request()
		_refresh_ai_controls()
	)
	panel.add_child(_role)
	_role_summary = _ai_label(panel, "")
	_prompt_text = TextEdit.new()
	_prompt_text.custom_minimum_size.y = 150
	_prompt_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_prompt_text.placeholder_text = "Například: Pokrč kolena, zvedni pravou ruku a vrať se do klidu."
	_prompt_text.text_changed.connect(_refresh_ai_controls)
	panel.add_child(_prompt_text)
	_include_clip = CheckButton.new()
	_include_clip.text = "Povolit použití vybraného klipu"
	_include_clip.toggled.connect(func(enabled: bool):
		_approved_clip = editor.active_clip if enabled else -1
		_cancel_request()
		_refresh_ai_controls()
	)
	panel.add_child(_include_clip)
	_ai_label(panel, "Přístup: zadání, názvy kloubů a povolené předlohy. Vybraný klip se připojí jen s tvým souhlasem.")
	_ai_label(panel, "Nástroje: návrh předlohy, délky, smyčky a rotačních klíčů. Výstup Viewer ověří a otevře jako samostatný klip.")
	_ai_label(panel, "Přístup k souborům a spouštění příkazů: žádný.")
	_prompt = _button(panel, "Vytvořit návrh pohybu", func(): _generate(_prompt_text.text.strip_edges()))
	_button(panel, "Kostra a animace…", func():
		viewer._animation_tools._dispatch(viewer._animation_tools.Action.RIG)
	)
	_ai_status = _ai_label(panel, "")


func _ai_label(panel: VBoxContainer, message: String) -> Label:
	var label := Label.new()
	label.text = message
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.modulate = Color("#c8b9a4")
	panel.add_child(label)
	return label


func _refresh_ai_controls() -> void:
	var clip_selected := not editor.current_authored_clip().is_empty()
	var requires_clip := _role.selected != 0
	_role_summary.text = tr(ROLES[_role.selected].summary)
	_include_clip.visible = requires_clip or clip_selected
	_include_clip.disabled = not clip_selected
	if not clip_selected or _approved_clip != editor.active_clip:
		if _include_clip.button_pressed:
			_cancel_request()
		_include_clip.set_pressed_no_signal(false)
		_approved_clip = -1
	var prompt := _prompt_text.text.strip_edges()
	_prompt.disabled = not _ai.button_pressed or not editor.has_skin_preview() or editor.weight_mode \
		or _pending_preview != 0 or prompt.is_empty() or prompt.length() > 1500 \
		or (requires_clip and not _include_clip.button_pressed)
	if _pending_preview != 0:
		_ai_status.text = "Ollama připravuje návrh pohybu…"
	elif not editor.has_skin_preview():
		_ai_status.text = "Otevři model bez kostry a zapni zkušební pózu v nástrojích kostry."
	elif editor.weight_mode:
		_ai_status.text = "Pro návrh pohybu nejprve ukonči úpravu vah."
	elif not _ai.button_pressed:
		_ai_status.text = "Zapni lokální AI. V Ollamě musí být stažený model qwen3:4b."
	elif requires_clip and not _include_clip.button_pressed:
		_ai_status.text = "Vyber klip a povol jeho použití pro tuto úlohu."
	elif prompt.length() > 1500:
		_ai_status.text = "Zadání musí obsahovat 1 až 1500 znaků."
	else:
		_ai_status.text = ""


func _generate(prompt: String) -> void:
	if not _ai.button_pressed or _pending_preview != 0 or _preview_id() == 0 or editor.weight_mode:
		return
	if prompt.is_empty() or prompt.length() > 1500:
		viewer._feedback(tr("Zadání musí obsahovat 1 až 1500 znaků."), true)
		return
	var context := editor.current_authored_clip() if _include_clip.button_pressed and _approved_clip == editor.active_clip else {}
	if _role.selected != 0 and context.is_empty():
		return
	if JSON.stringify(context).to_utf8_buffer().size() > 12000:
		viewer._feedback(tr("Vybraný klip má příliš mnoho klíčů pro místní AI."), true)
		return
	var bones := editor.joint_names()
	var bases := []
	for base: String in RigClip.BASES:
		if editor.supports_clip_base(base):
			bases.append(base)
	var schema := _schema(bones, bases)
	var instructions: String = ROLES[_role.selected].system
	instructions += " Your only available operation is to return one JSON animation proposal. The host validates it and opens it for human review. Use local rotation offsets in X/Y/Z degrees and times in seconds at 30 fps. Use at most one key per joint per frame and finish a loop at its initial pose. Choose a short name without path characters. Schema: " + JSON.stringify(schema)
	var brief := {"request": prompt}
	if not context.is_empty():
		brief["selected_clip"] = context
	var data := {"model": LOCAL_MODEL, "stream": false, "think": false, "format": schema,
		"options": {"temperature": 0.15, "num_predict": 2400, "num_ctx": 8192},
		"messages": [{"role": "system", "content": instructions}, {"role": "user", "content": JSON.stringify(brief)}]}
	var request := HTTPRequest.new()
	request.max_redirects = 0
	request.timeout = 120.0
	request.body_size_limit = RigClip.MAX_BYTES
	request.request_completed.connect(_receive_motion.bind(request), CONNECT_ONE_SHOT)
	_request = request
	_pending_preview = _preview_id()
	_pending_rig = bones
	add_child(request)
	if request.request(LOCAL_API, ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(data)) != OK:
		_cancel_request()
		_refresh_ai_controls()
		viewer._feedback(tr("Nelze se spojit s místní Ollamou."), true)
		return
	_refresh_ai_controls()


func _receive_motion(result: int, code: int, _headers: PackedStringArray, bytes: PackedByteArray,
		request: HTTPRequest) -> void:
	if request != _request:
		return
	var applicable: bool = _pending_preview != 0 and _pending_preview == _preview_id() \
		and _ai.button_pressed and not editor.weight_mode and _pending_rig == editor.joint_names()
	_cancel_request()
	_refresh_ai_controls()
	if not applicable:
		return
	if code == 404:
		viewer._feedback(tr("Model qwen3:4b chybí. V Ollamě spusť příkaz: ollama pull qwen3:4b"), true)
		return
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		viewer._feedback(tr("Místní Ollama neodpověděla. Zkontroluj, zda běží."), true)
		return
	var data: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	var message: Variant = data.get("message") if data is Dictionary else null
	var content: Variant = message.get("content") if message is Dictionary else null
	if not content is String or not _import_json(content):
		viewer._feedback(tr("AI vrátila neplatný klip. Zkus kratší zadání nebo konkrétní klouby."), true)
	else:
		_ai_status.text = "Návrh přidán. Klip si můžeš přehrát na časové ose dole."


func _cancel_request() -> void:
	var request := _request
	_request = null
	_pending_preview = 0
	_pending_rig = PackedStringArray()
	if is_instance_valid(request):
		request.cancel_request()
		request.queue_free()


func _preview_id() -> int:
	return editor._preview.get_instance_id() if editor.has_skin_preview() else 0


static func _schema(bones: PackedStringArray, bases: Array) -> Dictionary:
	var key := {"type": "object", "additionalProperties": false, "required": ["bone", "time", "degrees"],
		"properties": {"bone": {"enum": Array(bones)}, "time": {"type": "number", "minimum": 0, "maximum": 30},
			"degrees": {"type": "array", "minItems": 3, "maxItems": 3,
				"items": {"type": "number", "minimum": -180, "maximum": 180}}}}
	return {"type": "object", "additionalProperties": false, "required": ["format", "version", "name", "base", "duration", "loop", "keys"],
		"properties": {"format": {"enum": [RigClip.FORMAT]}, "version": {"enum": [1]},
			"name": {"type": "string", "minLength": 1, "maxLength": 64}, "base": {"enum": bases},
			"duration": {"type": "number", "minimum": 0.034, "maximum": 30}, "loop": {"type": "boolean"},
			"keys": {"type": "array", "maxItems": 110, "items": key}}}


func _button(parent: Container, label: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = tr(label)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _dialog(title: String) -> ConfirmationDialog:
	var dialog := ConfirmationDialog.new()
	dialog.title = tr(title)
	add_child(dialog)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			dialog.queue_free()
	)
	return dialog


func _spin(low: float, high: float, value: float, suffix: String) -> SpinBox:
	var result := SpinBox.new()
	result.min_value = low
	result.max_value = high
	result.step = 0.01
	result.value = value
	result.suffix = suffix
	return result
