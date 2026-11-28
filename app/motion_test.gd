extends RefCounted

const ROLES := {
	"idle": "Klid", "walk": "Chůze", "run": "Běh", "jump": "Skok",
	"crouch": "Přikrčení", "crouch_walk": "Chůze v podřepu", "prone": "Leh",
	"crawl": "Plazení", "attack": "Útok",
}
const ALIASES := {
	"crouch_walk": ["crouchwalk", "crouchedwalk", "chuzevpodrepu", "chuzevprikrceni"],
	"crawl": ["crawl", "plazen"],
	"prone": ["prone", "leh", "lie"],
	"crouch": ["crouch", "squat", "prikrc", "drep"],
	"jump": ["jump", "skok", "vyskok"],
	"attack": ["attack", "utok", "uder", "slash", "strike"],
	"run": ["run", "sprint", "beh"],
	"walk": ["walk", "chuze", "krok"],
	"idle": ["idle", "klid", "stand", "stoj"],
}
const CROUCH_HOLD := 0.38
const ACCENTS := {"á":"a", "č":"c", "ď":"d", "é":"e", "ě":"e", "í":"i", "ň":"n",
	"ó":"o", "ř":"r", "š":"s", "ť":"t", "ú":"u", "ů":"u", "ý":"y", "ž":"z"}

var enabled := false
var _start := Transform3D.IDENTITY
var _height_scale := 1.0
var _offset := Vector3.ZERO
var _heading := 0.0
var _vertical := 0.0
var _stance := 0
var _c_held := false
var _c_seconds := 0.0
var _attack_remaining := 0.0
var _clip_index := -1
var _assigned: Dictionary[String, int]


static func clip_id(stage: Control, index: int) -> String:
	var item: Dictionary = stage.clips[index]
	return JSON.stringify([str(stage.model.root.get_path_to(item.player)), str(item.name)])


static func automatic_clips(clips: Array[Dictionary]) -> Dictionary[String, int]:
	var found: Dictionary[String, int]
	for index in clips.size():
		var name := str(clips[index].name).get_file().to_lower()
		for accent: String in ACCENTS:
			name = name.replace(accent, ACCENTS[accent])
		name = name.replace(" ", "").replace("_", "").replace("-", "")
		for role: String in ALIASES:
			if ALIASES[role].any(func(word: String) -> bool: return name.contains(word)):
				if not found.has(role):
					found[role] = index
				break
	return found


func start(stage: Control, assignments: Dictionary[String, int]) -> void:
	enabled = true
	_start = stage._model_placement.transform
	_height_scale = clampf(stage.bounds.size.y / 1.8, 0.25, 3.0)
	_assigned = assignments
	_offset = Vector3.ZERO
	_heading = 0.0
	_vertical = 0.0
	_stance = 0
	_c_held = false
	_c_seconds = 0.0
	_attack_remaining = 0.0
	_clip_index = -2


func crouch_press() -> void:
	_c_held = true
	_c_seconds = 0.0


func crouch_release() -> void:
	if _c_held and _c_seconds < CROUCH_HOLD:
		_stance = 0 if _stance == 1 else 1
	_c_held = false


func jump() -> void:
	if _stance == 0 and is_zero_approx(_offset.y) and is_zero_approx(_vertical):
		_vertical = 4.6 * _height_scale
		_attack_remaining = 0.0


func attack(stage: Control) -> bool:
	var index: int = _assigned.get("attack", -1)
	if index < 0:
		return false
	if is_zero_approx(_offset.y) and is_zero_approx(_vertical) and _attack_remaining <= 0.0:
		var clip: Dictionary = stage.clips[index]
		_attack_remaining = maxf(0.1, clip.player.get_animation(clip.name).length)
		_clip_index = -2
	return true


func step(delta: float, stage: Control, axes: Vector2, running: bool, play: Callable) -> void:
	delta = minf(delta, 0.05)
	if _c_held and _c_seconds < CROUCH_HOLD:
		_c_seconds += delta
		if _c_seconds >= CROUCH_HOLD:
			_stance = 0 if _stance == 2 else 2
	var forward: Vector3 = -stage.camera.basis.z
	forward.y = 0.0
	forward = forward.normalized() if not forward.is_zero_approx() else Vector3.FORWARD
	var right := forward.cross(Vector3.UP)
	var direction := (right * axes.x + forward * axes.y).limit_length()
	var moving := not direction.is_zero_approx()
	var sprint := running and _stance == 0 and moving
	var speed: float = (3.55 if sprint else [1.35, 0.78, 0.40][_stance]) * _height_scale
	var previous := _offset
	_offset += direction * speed * delta
	if not is_zero_approx(_vertical) or _offset.y > 0.0:
		_vertical -= 15.0 * _height_scale * delta
		_offset.y = maxf(0.0, _offset.y + _vertical * delta)
		if is_zero_approx(_offset.y):
			_vertical = 0.0
	if moving:
		_heading = lerp_angle(_heading, atan2(-direction.x, -direction.z), minf(delta * 13.0, 1.0))
	stage.move_motion_preview(Transform3D(Basis(Vector3.UP, _heading) * _start.basis, _start.origin + _offset),
		_offset - previous)
	var role := "idle"
	if _attack_remaining > 0.0:
		role = "attack"
		_attack_remaining = maxf(0.0, _attack_remaining - delta)
	elif _offset.y > 0.0:
		role = "jump"
	elif _stance == 2:
		role = "crawl" if moving else "prone"
	elif _stance == 1:
		role = "crouch_walk" if moving else "crouch"
	elif moving:
		role = "run" if sprint else "walk"
	var index: int = _assigned.get(role, -1)
	if index < 0:
		var alternative := {"run": "walk", "crawl": "prone", "crouch_walk": "crouch"}
		index = _assigned.get(alternative.get(role, "idle"), -1)
	if _clip_index == index:
		return
	_clip_index = index
	if index >= 0:
		play.call(index, role != "attack" and role != "jump")
	elif stage.animation_player:
		stage.animation_player.pause()


func stop(stage: Control) -> void:
	enabled = false
	_c_held = false
	stage.move_motion_preview(_start, Vector3.ZERO)
