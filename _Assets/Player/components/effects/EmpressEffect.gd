class_name EmpressEffect extends PerkEffect

const ARMOR_PICKUP_CAP: int = 3
const ARMOR_PICKUP_AMOUNT: float = 5.0
const OVERFLOW_SHIELD_CAP: float = 15.0
const SHIELD_DECAY_DELAY: float = 8.0

var _overflow_shield: float = 0.0
var _shield_build_elapsed: float = 0.0
var _shield_decay_left: float = 0.0
var _armor_pickups: Array[EmpressArmorPickup] = []


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index != 1:
		return
	if not EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.connect(_on_enemy_killed)
	if not EventBus.on_before_damage.is_connected(_on_before_damage):
		EventBus.on_before_damage.connect(_on_before_damage)


func deactivate() -> void:
	if EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.on_before_damage.is_connected(_on_before_damage):
		EventBus.on_before_damage.disconnect(_on_before_damage)
	_overflow_shield = 0.0
	_shield_build_elapsed = 0.0
	_shield_decay_left = 0.0
	_armor_pickups.clear()
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index != 1 or ctx == null:
		return
	_prune_pickups()
	var health: HealthComponent = ctx.player.health_component
	if health == null:
		return
	var armor_is_full: bool = health.armor_value > 0.0 and health.current_armor >= health.armor_value
	if armor_is_full and _overflow_shield < OVERFLOW_SHIELD_CAP:
		_shield_build_elapsed += delta
		if _shield_build_elapsed >= maxf(internal_cooldown, 0.1) and can_fire():
			var elapsed: float = _shield_build_elapsed
			_shield_build_elapsed = 0.0
			var armor_rate: float = maxf(ctx.player_stats.get_stat("armor_regeneration_rate", 0.0), 0.0)
			var shield_gained: float = minf(armor_rate * elapsed, OVERFLOW_SHIELD_CAP - _overflow_shield)
			if shield_gained > 0.0:
				mark_fired()
				_overflow_shield += shield_gained
				_shield_decay_left = SHIELD_DECAY_DELAY
	else:
		_shield_build_elapsed = 0.0
		if _overflow_shield > 0.0:
			_shield_decay_left = maxf(_shield_decay_left - delta, 0.0)
			if _shield_decay_left == 0.0:
				_overflow_shield = 0.0


func _on_enemy_killed(enemy_node: Node, attacker: Node) -> void:
	if (
		slot_index != 1
		or attacker != ctx.player
		or not enemy_node is BaseEnemy
		or _armor_pickups.size() >= ARMOR_PICKUP_CAP
		or not can_fire()
	):
		return
	var enemy: BaseEnemy = enemy_node as BaseEnemy
	var pickup := EmpressArmorPickup.new()
	pickup.armor_amount = ARMOR_PICKUP_AMOUNT
	var scene_tree: SceneTree = ctx.player.get_tree()
	var scene_root: Node = scene_tree.current_scene
	if scene_root == null:
		scene_root = scene_tree.root
	scene_root.add_child(pickup)
	pickup.set_world_position(enemy.global_position + Vector3.UP * 0.35)
	_armor_pickups.append(pickup)
	mark_fired()


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		slot_index != 1
		or target != ctx.player
		or info.is_execution
		or info.raw_damage <= 0.0
		or _overflow_shield <= 0.0
	):
		return
	var absorbed: float = minf(_overflow_shield, info.raw_damage)
	info.raw_damage -= absorbed
	_overflow_shield -= absorbed
	if _overflow_shield <= 0.0:
		_shield_decay_left = 0.0


func _prune_pickups() -> void:
	for index: int in range(_armor_pickups.size() - 1, -1, -1):
		if not is_instance_valid(_armor_pickups[index]):
			_armor_pickups.remove_at(index)
