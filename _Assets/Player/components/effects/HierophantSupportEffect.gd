class_name HierophantSupportEffect extends PerkEffect
## The Hierophant, slot II (Support): devotion to one weapon.
## Every kill or headshot with the same weapon adds a Devotion stack (see DevotionTracker).
## Each stack improves handling and recoil stability. Swapping weapons resets them.

const CARD_ID: StringName = &"DECK_05"
const MODIFIER_SOURCE: StringName = &"hierophant_devotion"

@export var max_devotion: int = 5
@export var gain_cooldown: float = 0.5
@export var handling_per_stack: float = 0.04
@export var recoil_stability_per_stack: float = -0.04

var _tracker: DevotionTracker


func _init() -> void:
	effect_id = &"hierophant_support"


func _on_activate() -> void:
	_tracker = DevotionTracker.acquire(ctx, CARD_ID)
	_tracker.max_stacks = max_devotion
	_tracker.gain_cooldown = gain_cooldown
	_tracker.changed.connect(_on_devotion_changed)
	_on_devotion_changed(_tracker.stacks, _tracker.weapon)


func _on_deactivate() -> void:
	ctx.remove_modifier(MODIFIER_SOURCE)
	if _tracker != null:
		if _tracker.changed.is_connected(_on_devotion_changed):
			_tracker.changed.disconnect(_on_devotion_changed)
		_tracker.release(CARD_ID)
		_tracker = null


func _on_devotion_changed(stacks: int, _weapon: Weapon) -> void:
	ctx.remove_modifier(MODIFIER_SOURCE)
	if stacks <= 0:
		return
	var modifier: StatModifier = StatModifier.new()
	modifier.flat_modifiers = {
		&"weapon_handling": handling_per_stack * float(stacks),
		&"recoil_stability": recoil_stability_per_stack * float(stacks),
	}
	ctx.apply_persistent_modifier(MODIFIER_SOURCE, modifier)
