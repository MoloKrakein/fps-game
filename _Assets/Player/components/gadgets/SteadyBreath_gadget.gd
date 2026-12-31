class_name SteadyBreathGadget extends GadgetBehavior
## Strength's gadget: a deep breath. For a few seconds your weapon barely sways, spread is tighter,
## and you recover some stamina.
##
## Params (GadgetDef.params), with defaults:
##   duration 6.0, spread_multiplier 0.5, sway_multiplier 0.0, stamina_recovery 25.0

const HANDLING_SOURCE: StringName = &"gadget_steady_breath"

var _time_left: float = 0.0


func _use() -> bool:
	var controller: WeaponController = ctx.weapon_controller()
	if controller == null:
		return false
	controller.set_handling_modifier(
		HANDLING_SOURCE, _param(&"spread_multiplier", 0.5), _param(&"sway_multiplier", 0.0)
	)
	resolver.player.increase_tiredness(-_param(&"stamina_recovery", 25.0))
	_time_left = _param(&"duration", 6.0) * _tier_scale()
	return true


func deactivate() -> void:
	_time_left = 0.0
	_clear()


func tick(delta: float) -> void:
	if _time_left <= 0.0:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_clear()


func _clear() -> void:
	var controller: WeaponController = ctx.weapon_controller()
	if controller != null:
		controller.clear_handling_modifier(HANDLING_SOURCE)