# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
extends RefCounted

const RigMotion = preload("res://tools/rig_motion.gd")
const FORMAT := "wob-motion"
const MAX_BYTES := 262144
const MAX_KEYS := 1200
const MAX_CLIPS := 24
const FPS := 30
const BASES := ["blank", "idle", "walk", "run", "crouch", "jump"]


static func create(clip_name: String, base: String, seconds: float, looped: bool) -> Dictionary:
	return {"format": FORMAT, "version": 1, "name": clip_name, "base": base,
		"duration": seconds, "loop": looped, "keys": []}


static func validate(data: Variant, bones: PackedStringArray) -> Dictionary:
	if not data is Dictionary or data.get("format") != FORMAT or data.get("version") != 1:
		return {}
	var clip_name: Variant = data.get("name")
	var base: Variant = data.get("base")
	var duration: Variant = data.get("duration")
	var looped: Variant = data.get("loop")
	var keys: Variant = data.get("keys")
	if not clip_name is String or clip_name.strip_edges().is_empty() or clip_name.length() > 64 \
			or clip_name.validate_node_name() != clip_name or clip_name.contains("/") or clip_name.contains("\\") \
			or not base in BASES or not _number(duration) or duration < 1.0 / FPS or duration > 30.0 \
			or not looped is bool or not keys is Array or keys.size() > MAX_KEYS:
		return {}
	var result := create(clip_name.strip_edges(), base, duration, looped)
	var seen := {}
	for key: Variant in keys:
		if not key is Dictionary:
			return {}
		var bone: Variant = key.get("bone")
		var time: Variant = key.get("time")
		var angles: Variant = key.get("degrees")
		if not bone is String or not bones.has(bone) or not _number(time) or time < 0.0 or time > duration \
				or not angles is Array or angles.size() != 3 \
				or not angles.all(func(value: Variant): return _number(value) and absf(value) <= 180.0):
			return {}
		var frame := frame_index(time, duration)
		var identity := Vector2i(bones.find(bone), frame)
		if seen.has(identity):
			return {}
		seen[identity] = true
		result.keys.append({"bone": bone, "time": frame_time(frame, duration),
			"degrees": angles.duplicate()})
	return result


static func prepare(clip: Dictionary) -> Dictionary:
	var tracks := {}
	for key: Dictionary in clip.get("keys", []):
		if not tracks.has(key.bone):
			tracks[key.bone] = []
		var angles: Array = key.degrees
		tracks[key.bone].append({"time": key.time,
			"rotation": Quaternion.from_euler(Vector3(angles[0], angles[1], angles[2]) * PI / 180.0)})
	for track: Array in tracks.values():
		track.sort_custom(func(left: Dictionary, right: Dictionary): return left.time < right.time)
	return tracks


static func set_key(clip: Dictionary, bone: String, time: float, degrees: Vector3) -> bool:
	if not is_finite(time) or not degrees.is_finite():
		return false
	var key := {"bone": bone, "time": snap_time(time, clip.duration), "degrees": [degrees.x, degrees.y, degrees.z]}
	var index := find_key(clip, bone, time)
	if index >= 0:
		clip.keys[index] = key
	elif clip.keys.size() < MAX_KEYS:
		clip.keys.append(key)
	else:
		return false
	return true


static func find_key(clip: Dictionary, bone: String, time: float) -> int:
	var frame := frame_index(time, clip.duration)
	for index in range(clip.keys.size()):
		var key: Dictionary = clip.keys[index]
		if key.bone == bone and frame_index(key.time, clip.duration) == frame:
			return index
	return -1


static func frame_count(duration: float) -> int:
	return maxi(0, ceili(duration * FPS - 0.000001))


static func frame_time(frame: int, duration: float) -> float:
	return duration if frame >= frame_count(duration) else float(maxi(frame, 0)) / FPS


static func frame_index(time: float, duration: float) -> int:
	var bounded := clampf(time, 0.0, duration)
	var last := frame_count(duration)
	var previous := mini(floori(bounded * FPS), last)
	if previous == last:
		return last
	var gap_before := bounded - frame_time(previous, duration)
	var gap_after := frame_time(previous + 1, duration) - bounded
	return previous if gap_before < gap_after else previous + 1


static func snap_time(time: float, duration: float) -> float:
	return frame_time(frame_index(time, duration), duration)


static func apply(rig: Skeleton3D, profile: Dictionary, clip: Dictionary, tracks: Dictionary, seconds: float) -> void:
	var phase := clampf(seconds / float(clip.duration), 0.0, 1.0)
	rig.reset_bone_poses()
	if not profile.is_empty():
		match clip.base:
			"walk", "run":
				RigMotion.apply(rig, profile, clip.base == "run", phase)
			"idle", "crouch", "jump":
				RigMotion.apply_gesture(rig, profile, clip.base, phase)
	for bone: String in tracks:
		var index := rig.find_bone(bone)
		if index >= 0:
			rig.set_bone_pose_rotation(index,
				(rig.get_bone_pose_rotation(index) * _sample(tracks[bone], seconds)).normalized())
	rig.force_update_all_bone_transforms()


static func _sample(track: Array, seconds: float) -> Quaternion:
	var previous: Dictionary = track[0]
	if seconds <= previous.time:
		if previous.time <= 0.0:
			return previous.rotation
		return Quaternion.IDENTITY.slerp(previous.rotation, seconds / float(previous.time))
	for index in range(1, track.size()):
		var next: Dictionary = track[index]
		if seconds <= next.time:
			var rotation: Quaternion = previous.rotation
			return rotation.slerp(next.rotation, (seconds - previous.time) / float(next.time - previous.time))
		previous = next
	return previous.rotation


static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(value)
