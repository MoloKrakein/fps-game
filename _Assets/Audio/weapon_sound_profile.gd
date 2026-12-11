class_name WeaponSoundProfile
extends Resource
## Every sound one weapon makes. Assign it to Weapon.sound_profile.
## Call play_fire() instead of playing the defs yourself, so suppressor logic lives in one place.
## Mechanical sounds (bolt, magazine, rack) get added here later as more SoundEventDef slots.

@export_group("Firing")
## The close "bang". Give it several takes and a little pitch / volume jitter.
@export var fire: SoundEventDef
## Optional second layer played with the shot: the tail / echo. Lets the bang stay punchy.
@export var fire_tail: SoundEventDef
## Click when the trigger is pulled on an empty weapon.
@export var dry_fire: SoundEventDef

@export_group("Mechanical")
## Bolt, magazine and rack sounds, triggered by the events on the weapon's action cards.
## Add one entry per sound: action + event name + sound.
@export var action_sounds: Array[WeaponActionSound] = []

@export_group("Suppressed")
## Optional recorded / designed suppressed shot. If set it replaces everything below.
@export var fire_suppressed: SoundEventDef
## With a fire_suppressed sound set, also play the puff and action layers on top of it.
@export var layers_on_custom: bool = false
## Layer 1: the normal shot, reshaped. Skips the first 25 ms (the crack), slightly higher pitch
## so it sounds thinner instead of heavier, muffled, and cut short.
@export var suppressed_shot: SoundModifier = SoundModifier.make(0.55, 1.12, &"SFX_Muffled", 0.025, 0.4)
## Layer 1b: the tail, reshaped. Null = no tail.
@export var suppressed_tail: SoundModifier = SoundModifier.make(0.15, 1.1, &"SFX_Muffled", 0.0, 0.25)
## Layer 2: synthesized "pfft" of escaping gas. 0 = off.
@export_range(0.0, 2.0, 0.05) var suppressed_puff_volume: float = 0.8
## Layer 3 (optional): a mechanical click played quietly, because with the bang gone you hear the action.
@export var suppressed_action: SoundEventDef
@export_range(0.0, 2.0, 0.05) var suppressed_action_volume: float = 0.6

var _puff_def: SoundEventDef


func play_fire(world_position: Vector3, spatial: bool, suppressed: bool = false) -> void:
	if not suppressed:
		SoundEngine.play_sound(fire, world_position, 1.0, 1.0, spatial)
		SoundEngine.play_sound(fire_tail, world_position, 1.0, 1.0, spatial)
		return

	if fire_suppressed != null:
		SoundEngine.play_sound(fire_suppressed, world_position, 1.0, 1.0, spatial)
		if not layers_on_custom:
			return
	else:
		SoundEngine.play_sound(fire, world_position, 1.0, 1.0, spatial, suppressed_shot)
		if suppressed_tail != null:
			SoundEngine.play_sound(fire_tail, world_position, 1.0, 1.0, spatial, suppressed_tail)
	if suppressed_puff_volume > 0.0:
		SoundEngine.play_sound(_get_puff_def(), world_position, suppressed_puff_volume, 1.0, spatial)
	if suppressed_action != null:
		SoundEngine.play_sound(suppressed_action, world_position, suppressed_action_volume, 1.0, spatial)


## Called by WeaponActions for every action event. Your own gun is non-spatial.
func play_action_event(
	action_id: StringName,
	event_name: StringName,
	world_position: Vector3 = Vector3.ZERO,
	spatial: bool = false
) -> void:
	for cue: WeaponActionSound in action_sounds:
		if cue != null and cue.matches(action_id, event_name):
			SoundEngine.play_sound(cue.sound, world_position, cue.volume_scale, 1.0, spatial)


## Built once on first use. Three different noise takes, so repeated shots are not identical.
func _get_puff_def() -> SoundEventDef:
	if _puff_def == null:
		_puff_def = SoundEventDef.new()
		_puff_def.streams.append(ProceduralSounds.noise_puff(0.14, 0.035, 2600.0, 300.0, 11))
		_puff_def.streams.append(ProceduralSounds.noise_puff(0.16, 0.045, 2200.0, 250.0, 23))
		_puff_def.streams.append(ProceduralSounds.noise_puff(0.12, 0.03, 3000.0, 350.0, 37))
		_puff_def.pitch_min = 0.9
		_puff_def.pitch_max = 1.15
		_puff_def.volume_jitter_db = 1.5
		_puff_def.max_instances = 16
	return _puff_def