class_name MagicianPayoffEffect extends PerkEffect
## The Magician, slot III (Payoff): fire, swap, fire builds stacks. The first shot after a chained
## swap deals bonus damage, and a full chain makes it critical.

@export var max_stacks: int = 4
@export var chain_window: float = 3.0
@export var damage_per_stack: float = 0.10
@export var crit_at_max_stacks: bool = true

var _stacks: int = 0
var _time_left: float = 0.0
var _shot_since_swap: bool = false
var _boost_active: bool = false


func _on_activate() -> void:
	listen(EventBus.on_weapon_swapped, _on_weapon_swapped)
	listen(EventBus.on_weapon_fired, _on_weapon_fired)
	listen(EventBus.on_before_damage, _on_before_damage)


func _on_deactivate() -> void:
	_reset()


func _on_tick(delta: float) -> void:
	if _time_left <= 0.0:
		return
	_time_left = maxf(_time_left - delta, 0.0)
	if _time_left == 0.0:
		_reset()


func _on_weapon_swapped(user: Node, _from_weapon: Weapon, _to_weapon: Weapon) -> void:
	if not ctx.is_player(user):
		return
	if _shot_since_swap and can_fire():
		mark_fired()
		_stacks = mini(_stacks + 1, max_stacks)
		_time_left = chain_window
		_boost_active = true
	_shot_since_swap = false


func _on_weapon_fired(weapon: Weapon, _shot_info: Dictionary) -> void:
	if ctx.get_active_weapon() != weapon:
		return
	_shot_since_swap = true
	_boost_active = false


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if not _boost_active or not ctx.is_player(info.attacker) or not target is BaseEnemy:
		return
	info.raw_damage *= 1.0 + damage_per_stack * float(_stacks) * get_fit()
	if crit_at_max_stacks and _stacks >= max_stacks and not info.is_critical:
		info.raw_damage *= maxf(ctx.player_stats.get_stat("crit_multiplier", 2.0), 1.0)
		info.is_critical = true


func _reset() -> void:
	_stacks = 0
	_time_left = 0.0
	_shot_since_swap = false
	_boost_active = false
