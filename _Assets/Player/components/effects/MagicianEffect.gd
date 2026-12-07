class_name MagicianEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_01"
const GADGET_ID: StringName = &"presto"
const MAX_CHAIN_STACKS: int = 4
const CHAIN_WINDOW: float = 3.0
const BACKGROUND_RELOAD_MULTIPLIER: float = 2.0
const BACKGROUND_RELOAD_MIN_INTERVAL: float = 0.05

var _background_reload_timers: Dictionary[WeaponData, float] = {}
var _shot_since_swap: bool = false
var _chain_stacks: int = 0
var _chain_time_left: float = 0.0
var _empowered_hit_pending: bool = false


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 0:
		if not EventBus.on_weapon_swapped.is_connected(_on_weapon_swapped):
			EventBus.on_weapon_swapped.connect(_on_weapon_swapped)
		if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
			EventBus.on_gadget_activated.connect(_on_gadget_activated)
	elif slot_index == 1:
		if not EventBus.on_weapon_swapped.is_connected(_on_support_weapon_swapped):
			EventBus.on_weapon_swapped.connect(_on_support_weapon_swapped)
		if not EventBus.on_weapon_reload_started.is_connected(_on_weapon_reload_started):
			EventBus.on_weapon_reload_started.connect(_on_weapon_reload_started)
		if not EventBus.on_weapon_reload_finished.is_connected(_on_weapon_reload_finished):
			EventBus.on_weapon_reload_finished.connect(_on_weapon_reload_finished)
	elif slot_index == 2:
		if not EventBus.on_weapon_swapped.is_connected(_on_payoff_weapon_swapped):
			EventBus.on_weapon_swapped.connect(_on_payoff_weapon_swapped)
		if not EventBus.on_weapon_fired.is_connected(_on_weapon_fired):
			EventBus.on_weapon_fired.connect(_on_weapon_fired)
		if not EventBus.on_before_damage.is_connected(_on_before_damage):
			EventBus.on_before_damage.connect(_on_before_damage)


func deactivate() -> void:
	for event_signal: Signal in [
		EventBus.on_weapon_swapped,
		EventBus.on_gadget_activated,
		EventBus.on_weapon_reload_started,
		EventBus.on_weapon_reload_finished,
		EventBus.on_weapon_fired,
		EventBus.on_before_damage,
	]:
		for connection: Dictionary in event_signal.get_connections():
			var callback: Callable = connection["callable"]
			if callback.get_object() == self:
				event_signal.disconnect(callback)
	_background_reload_timers.clear()
	_shot_since_swap = false
	_chain_stacks = 0
	_chain_time_left = 0.0
	_empowered_hit_pending = false
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index == 1:
		_tick_background_reloads(delta)
	elif slot_index == 2 and _chain_time_left > 0.0:
		_chain_time_left = maxf(_chain_time_left - delta, 0.0)
		if _chain_time_left == 0.0:
			_chain_stacks = 0
			_empowered_hit_pending = false


func _on_weapon_swapped(user: Node, from_weapon: Weapon, _to_weapon: Weapon) -> void:
	if slot_index != 0 or user != ctx.player or from_weapon == null:
		return
	var data: WeaponData = _find_weapon_data(from_weapon)
	if data != null and WeaponTraits.is_manual_cycle(from_weapon):
		_complete_cycle(data)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != CARD_ID
		or gadget_id != GADGET_ID
		or not can_fire()
	):
		return
	mark_fired()
	for data: WeaponData in ctx.player_stats.equipped_weapons:
		if data == null or data.weapon == null:
			continue
		_complete_reload(data)
		_complete_cycle(data)
	var controller: WeaponController = ctx.player.weapon_controller
	if controller != null:
		controller.update_weapon_ui()


func _on_support_weapon_swapped(user: Node, _from_weapon: Weapon, _to_weapon: Weapon) -> void:
	if slot_index != 1 or user != ctx.player:
		return
	var controller: WeaponController = ctx.player.weapon_controller
	if controller == null:
		return
	controller.fire_timer *= 0.75
	controller.dynamic_accuracy_spread = 0.0


func _on_weapon_reload_started(
	user: Node, _weapon: Weapon, weapon_data: WeaponData
) -> void:
	if slot_index != 1 or user != ctx.player or weapon_data == null:
		return
	_background_reload_timers[weapon_data] = 0.0


func _on_weapon_reload_finished(
	user: Node, _weapon: Weapon, weapon_data: WeaponData
) -> void:
	if slot_index == 1 and user == ctx.player and weapon_data != null:
		_background_reload_timers.erase(weapon_data)


func _tick_background_reloads(delta: float) -> void:
	if ctx == null or ctx.player_stats == null:
		return
	var controller: WeaponController = ctx.player.weapon_controller
	for data: WeaponData in _background_reload_timers.keys():
		if data == null or data.weapon == null:
			_background_reload_timers.erase(data)
			continue
		if data == controller.active_weapon_data:
			continue
		var capacity: int = data.weapon.get_calculated_magazine_capacity()
		if data.ammo_in_magazine >= capacity or data.reserve_ammo <= 0:
			_background_reload_timers.erase(data)
			continue
		var timer: float = float(_background_reload_timers[data]) + delta
		var interval: float = maxf(
			data.weapon.reload_time / maxf(float(capacity), 1.0) * BACKGROUND_RELOAD_MULTIPLIER,
			BACKGROUND_RELOAD_MIN_INTERVAL
		)
		while timer >= interval and data.ammo_in_magazine < capacity and data.reserve_ammo > 0:
			if not can_fire():
				break
			data.ammo_in_magazine += 1
			data.reserve_ammo -= 1
			mark_fired()
			timer -= interval
		_background_reload_timers[data] = timer


func _on_payoff_weapon_swapped(
	user: Node, _from_weapon: Weapon, _to_weapon: Weapon
) -> void:
	if slot_index != 2 or user != ctx.player:
		return
	if _shot_since_swap and can_fire():
		mark_fired()
		_chain_stacks = mini(_chain_stacks + 1, MAX_CHAIN_STACKS)
		_chain_time_left = CHAIN_WINDOW
		_empowered_hit_pending = true
	_shot_since_swap = false


func _on_weapon_fired(weapon: Weapon, _shot_info: Dictionary) -> void:
	if slot_index != 2 or ctx.get_active_weapon() != weapon:
		return
	_shot_since_swap = true


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		slot_index != 2
		or not _empowered_hit_pending
		or info.attacker != ctx.player
		or not target is BaseEnemy
	):
		return
	var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
	var damage_bonus: float = 1.0 + 0.1 * float(_chain_stacks) * fit
	info.raw_damage *= damage_bonus
	if _chain_stacks >= MAX_CHAIN_STACKS:
		if not info.is_critical:
			info.raw_damage *= maxf(ctx.player_stats.get_stat("crit_multiplier", 2.0), 1.0)
		info.is_critical = true
	_empowered_hit_pending = false


func _find_weapon_data(weapon: Weapon) -> WeaponData:
	if ctx == null or ctx.player_stats == null:
		return null
	for data: WeaponData in ctx.player_stats.equipped_weapons:
		if data != null and data.weapon == weapon:
			return data
	return null


func _complete_cycle(data: WeaponData) -> void:
	if data.weapon == null:
		return
	if data.weapon.is_open_bolt:
		data.bolt_open = true
		data.is_loaded = data.ammo_in_magazine > 0
		return
	if (data.chamber_spent or not data.is_loaded) and data.ammo_in_magazine > 0:
		data.ammo_in_magazine -= 1
		data.chamber_spent = false
		data.is_loaded = true


func _complete_reload(data: WeaponData) -> void:
	var capacity: int = data.weapon.get_calculated_magazine_capacity()
	var amount: int = mini(maxi(capacity - data.ammo_in_magazine, 0), data.reserve_ammo)
	data.ammo_in_magazine += amount
	data.reserve_ammo -= amount
