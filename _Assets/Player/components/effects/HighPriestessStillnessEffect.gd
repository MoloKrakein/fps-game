class_name HighPriestessStillnessEffect extends PerkEffect
## The High Priestess, slot II (Support): stillness. Standing still tightens spread and removes sway.

const HANDLING_SOURCE: StringName = &"high_priestess_stillness"

## Horizontal speed (m/s) under which you count as standing still.
@export var stationary_speed: float = 0.1
@export_range(0.1, 1.0, 0.05) var still_spread_multiplier: float = 0.7
@export var remove_sway_when_still: bool = true

var _is_still: bool = false


func _init() -> void:
	effect_id = &"high_priestess_stillness"


func _on_deactivate() -> void:
	_is_still = false
	var controller: WeaponController = ctx.weapon_controller()
	if controller != null:
		controller.clear_handling_modifier(HANDLING_SOURCE)


func _on_tick(_delta: float) -> void:
	var controller: WeaponController = ctx.weapon_controller()
	if controller == null or not is_instance_valid(ctx.player):
		return
	var velocity: Vector3 = ctx.player.velocity
	velocity.y = 0.0
	var still: bool = ctx.player.is_on_floor() and velocity.length() <= stationary_speed
	if still == _is_still:
		return
	_is_still = still
	if still:
		controller.set_handling_modifier(
			HANDLING_SOURCE, still_spread_multiplier, 0.0 if remove_sway_when_still else 1.0
		)
	else:
		controller.clear_handling_modifier(HANDLING_SOURCE)
