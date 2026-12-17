class_name MeleeModel extends Node3D
## Root script of a melee viewmodel scene (knife, bat, ...).
##
## The swing is a clip authored in the model's OWN AnimationPlayer. This node only
## finds that player, plays the clip and reports two things to WeaponMelee:
##   hit_frame      - the clip reached the moment of impact
##   swing_finished - the clip ended
##
## To mark the moment of impact, add a "Call Method Track" to the clip that targets
## this root node and calls `melee_hit()` on the impact frame. If the clip has no such
## key, WeaponMelee falls back to MeleeProfile.hit_frame_ratio.
##
## The clip is advanced manually by WeaponMelee with the player's real-time delta, so the
## swing follows the same clock as the rest of the weapon (bullet time included).

signal hit_frame
signal swing_finished

## Name of the method an animation Call Method track must call on this node.
const HIT_METHOD: StringName = &"melee_hit"
## Clip names are matched by these words (case-insensitive) when the profile names no clip.
const CLIP_HINTS: Array[String] = ["swing", "attack", "melee", "bash", "slash", "stab"]

## Found automatically under this node when empty.
@export var animation_player: AnimationPlayer

var _playing_clip: StringName = &""
var _clip_done: bool = true


func _ready() -> void:
	if animation_player == null:
		animation_player = _find_animation_player()
	if animation_player == null:
		push_warning("MeleeModel '%s': no AnimationPlayer found. Add one with a swing clip." % name)
		return
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	# Run method keys (melee_hit) right away, not at the end of the frame.
	animation_player.callback_mode_method = AnimationMixer.ANIMATION_CALLBACK_MODE_METHOD_IMMEDIATE
	animation_player.animation_finished.connect(_on_animation_finished)


## The clip to play: `preferred` when the model has it, otherwise the first clip whose
## name contains swing / attack / melee / bash / slash / stab, otherwise the first clip.
## Returns an empty name when the model has no usable clip.
func find_swing_clip(preferred: StringName = &"") -> StringName:
	if animation_player == null:
		return &""
	if preferred != &"":
		if animation_player.has_animation(preferred):
			return preferred
		push_warning("MeleeModel '%s': clip '%s' does not exist, auto-detecting instead." % [name, preferred])

	var clips: PackedStringArray = animation_player.get_animation_list()
	for hint: String in CLIP_HINTS:
		for clip: String in clips:
			if clip != "RESET" and clip.to_lower().contains(hint):
				return StringName(clip)
	for clip: String in clips:
		if clip != "RESET":
			return StringName(clip)
	return &""


func get_clip_length(clip: StringName) -> float:
	if animation_player == null or not animation_player.has_animation(clip):
		return 0.0
	return animation_player.get_animation(clip).length


## True when the clip has a Call Method key that calls melee_hit().
func clip_has_hit_event(clip: StringName) -> bool:
	if animation_player == null or not animation_player.has_animation(clip):
		return false
	var anim: Animation = animation_player.get_animation(clip)
	for track: int in anim.get_track_count():
		if anim.track_get_type(track) != Animation.TYPE_METHOD:
			continue
		for key: int in anim.track_get_key_count(track):
			if anim.method_track_get_name(track, key) == HIT_METHOD:
				return true
	return false


## Starts the clip at speed 1.0 and applies its first frame. Use advance_swing() to run it.
func play_swing(clip: StringName) -> bool:
	if animation_player == null or not animation_player.has_animation(clip):
		return false
	_playing_clip = clip
	_clip_done = false
	animation_player.speed_scale = 1.0
	animation_player.play(clip)
	animation_player.advance(0.0)
	return true


## Moves the clip forward by `delta` seconds of clip time (already speed-scaled).
func advance_swing(delta: float) -> void:
	if animation_player == null or _clip_done:
		return
	animation_player.advance(delta)
	if not animation_player.is_playing():
		_finish_clip()


func stop_swing() -> void:
	_clip_done = true
	if animation_player != null:
		animation_player.stop()


## Called by the clip's Call Method track on the frame of impact.
func melee_hit() -> void:
	hit_frame.emit()


func _on_animation_finished(anim_name: StringName) -> void:
	if anim_name == _playing_clip:
		_finish_clip()


func _finish_clip() -> void:
	if _clip_done:
		return
	_clip_done = true
	swing_finished.emit()


## The first AnimationPlayer under this node that has clips.
func _find_animation_player() -> AnimationPlayer:
	var first: AnimationPlayer = null
	for node: Node in find_children("*", "AnimationPlayer", true, false):
		var found: AnimationPlayer = node as AnimationPlayer
		if first == null:
			first = found
		if not found.get_animation_list().is_empty():
			return found
	return first
