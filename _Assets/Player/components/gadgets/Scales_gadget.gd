class_name ScalesGadget extends GadgetBehavior
## Justice's gadget: the scales. For a few seconds the damage you take is recorded.
## When the time is up it is returned as a burst to every enemy around you.
##
## Params (GadgetDef.params), with defaults:
##   record_seconds 6.0, return_ratio 1.0, max_return_damage 300.0, impact 2.0, knockback 6.0

var _time_left: float = 0.0
var _stored_damage: float = 0.0
var _health: HealthComponent


func _use() -> bool:
	if _time_left > 0.0:
		return false
	_health = resolver.player.health_component
	if _health == null:
		return false
	_stored_damage = 0.0
	_time_left = _param(&"record_seconds", 6.0)
	_health.damage_received.connect(_on_damage_received)
	return true


func deactivate() -> void:
	_time_left = 0.0
	_stored_damage = 0.0
	_stop_recording()


func tick(delta: float) -> void:
	if _time_left <= 0.0:
		return
	_time_left -= delta
	if _time_left <= 0.0:
		_stop_recording()
		_release()


func _on_damage_received(_info: DamageInfo, applied_damage: float) -> void:
	_stored_damage += maxf(applied_damage, 0.0)


func _stop_recording() -> void:
	if _health != null and _health.damage_received.is_connected(_on_damage_received):
		_health.damage_received.disconnect(_on_damage_received)
	_health = null


func _release() -> void:
	var damage: float = minf(
		_stored_damage * _param(&"return_ratio", 1.0) * _tier_scale(),
		_param(&"max_return_damage", 300.0)
	)
	_stored_damage = 0.0
	if damage < 1.0 or not is_instance_valid(resolver.player):
		return
	var origin: Vector3 = resolver.player.global_position
	for enemy: BaseEnemy in ctx.enemies_in_radius(_radius()):
		ctx.damage_enemy(enemy, damage, _param(&"impact", 2.0))
		enemy.apply_explosion_knockback(
			_flat_direction(origin, enemy.global_position) * _param(&"knockback", 6.0), origin
		)