class_name EmpressSupportEffect extends PerkEffect
## The Empress, slot II (Support): abundance.
##  - Armor regeneration beyond full becomes an overflow shield that soaks damage.
##  - Kills drop small armor pickups.
##
## The current shield is published as ctx.card_state(CARD_ID)["overflow_shield"] for a HUD or the debug menu.

const CARD_ID: StringName = &"DECK_03"

@export var shield_cap: float = 15.0
## Seconds the shield survives while your armor is not full.
@export var shield_decay_delay: float = 8.0
## How often overflow regeneration is converted into shield.
@export var shield_tick: float = 0.25
@export var pickup_cap: int = 3
@export var pickup_armor: float = 5.0

var _shield: float = 0.0
var _shield_build_elapsed: float = 0.0
var _shield_decay_left: float = 0.0
var _pickups: Array[EmpressArmorPickup] = []


func _init() -> void:
	effect_id = &"empress_support"


func _on_activate() -> void:
	listen(EventBus.on_enemy_killed, _on_enemy_killed)
	listen(EventBus.on_before_damage, _on_before_damage)


func _on_deactivate() -> void:
	_set_shield(0.0)
	_shield_build_elapsed = 0.0
	_shield_decay_left = 0.0
	for pickup: EmpressArmorPickup in _pickups:
		if is_instance_valid(pickup):
			pickup.queue_free()
	_pickups.clear()


func _on_tick(delta: float) -> void:
	if not is_instance_valid(ctx.player):
		return
	_prune_pickups()
	var health: HealthComponent = ctx.player.health_component
	if health == null:
		return
	var armor_is_full: bool = health.armor_value > 0.0 and health.current_armor >= health.armor_value
	if armor_is_full and _shield < shield_cap:
		_build_shield(delta)
	else:
		_shield_build_elapsed = 0.0
		_decay_shield(delta)


func _build_shield(delta: float) -> void:
	_shield_build_elapsed += delta
	if _shield_build_elapsed < maxf(shield_tick, 0.05):
		return
	var elapsed: float = _shield_build_elapsed
	_shield_build_elapsed = 0.0
	var armor_rate: float = maxf(ctx.player_stats.get_stat("armor_regeneration_rate", 0.0), 0.0)
	var gained: float = minf(armor_rate * elapsed, shield_cap - _shield)
	if gained > 0.0:
		_set_shield(_shield + gained)
		_shield_decay_left = shield_decay_delay


func _decay_shield(delta: float) -> void:
	if _shield <= 0.0:
		return
	_shield_decay_left = maxf(_shield_decay_left - delta, 0.0)
	if _shield_decay_left == 0.0:
		_set_shield(0.0)


func _on_enemy_killed(enemy_node: Node, attacker: Node) -> void:
	if (
		not ctx.is_player(attacker)
		or not enemy_node is BaseEnemy
		or _pickups.size() >= pickup_cap
		or not can_fire()
	):
		return
	var enemy: BaseEnemy = enemy_node as BaseEnemy
	var pickup: EmpressArmorPickup = EmpressArmorPickup.new()
	pickup.armor_amount = pickup_armor
	var scene_tree: SceneTree = ctx.player.get_tree()
	var scene_root: Node = scene_tree.current_scene
	if scene_root == null:
		scene_root = scene_tree.root
	scene_root.add_child(pickup)
	pickup.set_world_position(enemy.global_position + Vector3.UP * 0.35)
	_pickups.append(pickup)
	mark_fired()


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		not ctx.is_player(target)
		or info.is_execution
		or info.raw_damage <= 0.0
		or _shield <= 0.0
	):
		return
	var absorbed: float = minf(_shield, info.raw_damage)
	info.raw_damage -= absorbed
	_set_shield(_shield - absorbed)
	if _shield <= 0.0:
		_shield_decay_left = 0.0


func _set_shield(value: float) -> void:
	_shield = value
	if ctx != null:
		ctx.card_state(CARD_ID)["overflow_shield"] = value


func _prune_pickups() -> void:
	for index: int in range(_pickups.size() - 1, -1, -1):
		if not is_instance_valid(_pickups[index]):
			_pickups.remove_at(index)
