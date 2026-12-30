class_name BreachRamGadget extends GadgetBehavior
## The Chariot's gadget: charge forward. Every enemy you run into once takes damage and is thrown aside.
##
## Params (GadgetDef.params), with defaults:
##   ram_speed 22.0, ram_duration 0.4, hit_radius 1.4, ram_damage 35.0, ram_impact 1.5, knockback 9.0

var _time_left: float = 0.0
var _direction: Vector3 = Vector3.ZERO
var _already_hit: Dictionary[BaseEnemy, bool] = {}


func _use() -> bool:
	var player: PlayerController = resolver.player
	if player.is_prone and not player.is_diving:
		return false
	_direction = _forward_direction()
	_time_left = _param(&"ram_duration", 0.4)
	_already_hit.clear()
	player.add_burst(_direction, _param(&"ram_speed", 22.0) * _tier_scale(), _time_left)
	return true


func deactivate() -> void:
	_time_left = 0.0
	_already_hit.clear()


func tick(delta: float) -> void:
	if _time_left <= 0.0:
		return
	_time_left -= delta
	var player: PlayerController = resolver.player
	if not is_instance_valid(player):
		deactivate()
		return
	var hit_radius: float = _param(&"hit_radius", 1.4)
	var scale: float = _tier_scale()
	for enemy: BaseEnemy in ctx.enemies_in_radius(hit_radius + 0.5):
		if _already_hit.has(enemy):
			continue
		var offset: Vector3 = enemy.global_position - player.global_position
		offset.y = 0.0
		# only what is in front of the charge, not what you already passed
		if offset.length() > hit_radius or offset.normalized().dot(_direction) < 0.3:
			continue
		_already_hit[enemy] = true
		ctx.damage_enemy(enemy, _param(&"ram_damage", 35.0) * scale, _param(&"ram_impact", 1.5))
		enemy.apply_explosion_knockback(
			_direction * _param(&"knockback", 9.0), player.global_position
		)
	if _time_left <= 0.0:
		_already_hit.clear()