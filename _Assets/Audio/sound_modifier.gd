class_name SoundModifier
extends Resource
## Changes HOW one play of a sound is rendered, without touching the sound file.
## Pass it as the last argument of SoundEngine.play_sound(). Used for suppressed shots, but
## nothing here is suppressor specific (indoor / muffled / distant versions work the same way).

@export_range(0.0, 2.0, 0.05) var volume_scale: float = 1.0
@export_range(0.25, 2.0, 0.01) var pitch_scale: float = 1.0
## Empty = the sound's normal bus. "SFX_Muffled" is the dull low-pass bus the engine creates.
@export var bus: StringName = &""
## Seconds skipped at the start of the sample. The sharp "crack" of most gunshots is its first
## 10 - 30 ms, so skipping it removes the crack but keeps the body.
@export_range(0.0, 0.2, 0.001) var start_offset: float = 0.0
## 0 = play to the end. Otherwise the sound fades out and is cut after this many seconds
## (a suppressor kills most of the echo).
@export_range(0.0, 3.0, 0.01) var max_length: float = 0.0
@export_range(0.01, 0.5, 0.01) var fade_out: float = 0.08


static func make(
	volume: float = 1.0,
	pitch: float = 1.0,
	bus_name: StringName = &"",
	offset: float = 0.0,
	length: float = 0.0
) -> SoundModifier:
	var modifier: SoundModifier = SoundModifier.new()
	modifier.volume_scale = volume
	modifier.pitch_scale = pitch
	modifier.bus = bus_name
	modifier.start_offset = offset
	modifier.max_length = length
	return modifier