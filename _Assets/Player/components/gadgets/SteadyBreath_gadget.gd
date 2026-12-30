class_name ReapGadget extends GadgetBehavior
## Death's gadget: lunge at the nearest enemy in range and strike.
## A stumbling or broken enemy is executed. Any other enemy takes a heavy hit and is knocked back.
## Without an enemy in range nothing happens and the cooldown is not spent.
##
## Params (GadgetDef.params), with defaults:
##   lunge_time 0.2, strike_distance 1.5, strike_damage 40.0, strike_impact 3.0, knockback 8.0

var _target: BaseEnemy
var _strike_in: float = 0.0


func _use() -> bool:
	var player: PlayerController = resolver.player
	var enemy: BaseEnemy = _nearest_enemy(_radius())
	if enemy == null:
		return false
	var lunge_time: float = clampf(_param(&"lunge_time", 0.2), 0.05, 1.0)
	var offset: Vector3 = enemy.global_position - player.global_position
	offset.y = 0.0
	var travel: float = maxf(offset.length() - _param(&"strike_distance", 1.5), 0.0)
	if travel > 0.01:
		# the burst fades out linearly, so it covers speed * duration / 2
		player.add_burst(offset.normalized(), travel * 2.0 / lunge_time, lunge_time)
	_target = enemy
	_strike_in = lunge_time
	return true


func deactivate() -> void:
	_target = null
	_strike_in = 0.0


func tick(delta: float) -> void:
	if _target == null:
		return
	_strike_in -= delta
	if _strike_in <= 0.0:
		_strike()


func _strike() -> void:
	var enemy: BaseEnemy = _target
	_target = null
	var player: PlayerController = resolver.player
	if not is_instance_valid(enemy) or enemy.is_dead or not is_instance_valid(player):
		return
	var direction: Vector3 = _flat_direction(player.global_position, enemy.global_position)
	if enemy.is_stumbling or enemy.is_broken():
		_execute(enemy, direction)
		return
	ctx.damage_enemy(
		enemy,
		_param(&"strike_damage", 40.0) * _tier_scale(),
		_param(&"strike_impact", 3.0)
	)
	enemy.apply_explosion_knockback(
		direction * _param(&"knockback", 8.0), player.global_position
	)


func _execute(enemy: BaseEnemy, direction: Vector3) -> void:
	var health: HealthComponent = enemy.health_component
	if health == null or not health.is_alive:
		return
	var info: DamageInfo = DamageInfo.new(9999.0, resolver.player, "reap")
	info.is_execution = true
	info.is_melee = true
	info.armor_penetration = 1.0
	info.impact_multiplier = 1.0
	info.impact_position = enemy.global_position + Vector3.UP
	info.impact_direction = direction
	health.take_damage_with_info(info)


func _nearest_enemy(radius: float) -> BaseEnemy:
	var origin: Vector3 = resolver.player.global_position
	var best: BaseEnemy = null
	var best_distance: float = INF
	for enemy: BaseEnemy in ctx.enemies_in_radius(radius):
		var distance: float = origin.distance_squared_to(enemy.global_position)
		if distance < best_distance:
			best_distance = distance
			best = enemy
	return best