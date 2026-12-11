class_name WeaponActionSound
extends Resource
## One mechanical sound: "when THIS event happens in THIS action, play THIS sound".
## Lives in WeaponSoundProfile.action_sounds. Event names come from the weapon's ActionDef cards
## (the events you placed on the timeline), so they can be anything your cards define.
##
## Built-in cards use:  rack: pull, peak, release, closed   rack_hold: pull, peak, closed
## rack_release: release, closed.   Reload cards use whatever you authored (mag_out, mag_in, shell_in ...).

## Action id: rack, rack_hold, rack_release, empty_reload, loaded_reload, quick_reload, equip.
## Empty = any action that has this event.
@export var action: StringName = &""
@export var event_name: StringName = &""
@export var sound: SoundEventDef
@export_range(0.0, 2.0, 0.05) var volume_scale: float = 1.0


func matches(action_id: StringName, event: StringName) -> bool:
	return event == event_name and (action == &"" or action == action_id)