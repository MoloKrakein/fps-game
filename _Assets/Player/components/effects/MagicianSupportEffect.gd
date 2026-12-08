class_name MagicianSupportEffect extends PerkEffect
## The Magician, slot II (Support): sleight of hand.
## A weapon you put away keeps reloading in your hands at a slower pace. The weapon you draw is ready
## sooner and fires without spread bloom.

@export var background_reload_slowdown: float = 2.0
@export var min_round_interval: float = 0.05
@export_range(0.0, 1.0, 0.05) var equip_lockout_multiplier: float = 0.75

var _stash_timers: Dictionary[WeaponData, float] = {}


func _on_activate() -> void:
	listen(EventBus.on_weapon_swapped, _on_weapon_swapped)
	listen(EventBus.on_weapon_reload_started, _on_reload_started)
	listen(EventBus.on_weapon_reload_finished, _on_reload_finished)


func _on_deactivate() -> void:
	_stash_timers.clear()


func _on_tick(delta: float) -> void:
	if _stash_timers.is_empty():
		return
	var controller: WeaponController = ctx.weapon_controller()
	var active: WeaponData = controller.active_weapon_data if controller != null else null
	for data: WeaponData in _stash_timers.keys():
		if data == null or data.weapon == null:
			_stash_timers.erase(data)
			continue
		if data == active:
			continue
		var capacity: int = data.weapon.get_calculated_magazine_capacity()
		if data.ammo_in_magazine >= capacity or data.reserve_ammo <= 0:
			_stash_timers.erase(data)
			continue
		var interval: float = maxf(
			data.weapon.reload_time / maxf(float(capacity), 1.0) * background_reload_slowdown,
			min_round_interval
		)
		var timer: float = _stash_timers[data] + delta
		while timer >= interval and data.ammo_in_magazine < capacity and data.reserve_ammo > 0:
			data.ammo_in_magazine += 1
			data.reserve_ammo -= 1
			timer -= interval
		_stash_timers[data] = timer


func _on_weapon_swapped(user: Node, _from_weapon: Weapon, _to_weapon: Weapon) -> void:
	if not ctx.is_player(user):
		return
	var controller: WeaponController = ctx.weapon_controller()
	if controller != null:
		controller.apply_swap_grace(equip_lockout_multiplier)


func _on_reload_started(user: Node, _weapon: Weapon, weapon_data: WeaponData) -> void:
	if ctx.is_player(user) and weapon_data != null:
		_stash_timers[weapon_data] = 0.0


func _on_reload_finished(user: Node, _weapon: Weapon, weapon_data: WeaponData) -> void:
	if ctx.is_player(user) and weapon_data != null:
		_stash_timers.erase(weapon_data)
