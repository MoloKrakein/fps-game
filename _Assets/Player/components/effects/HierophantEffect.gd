class_name HierophantEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_05"
const GADGET_ID: StringName = &"weapon_blessing"
const DEVOTION_MODIFIER_SOURCE: StringName = &"hierophant_devotion"
const RELOAD_REWARD_SOURCE: StringName = &"hierophant_reload_reward"
const MAX_DEVOTION: int = 5
const DEVOTION_DURATION: float = 86400.0
const BLESSING_DURATION: float = 6.0
const BLESSING_DAMAGE_BONUS: float = 0.15
const PAYOFF_DAMAGE_BONUS: float = 0.20
const PAYOFF_ARMOR_PENETRATION: float = 0.35

var _devotion_stacks: int = 0
var _devoted_weapon: Weapon
var _blessed_weapon: Weapon
var _blessing_time_left: float = 0.0
var _last_headshot_target: Node
var _last_headshot_frame: int = -1


func activate(context: PerkContext) -> void:
	super.activate(context)
	match slot_index:
		0:
			if not EventBus.on_perfect_reload.is_connected(_on_weapon_reward):
				EventBus.on_perfect_reload.connect(_on_weapon_reward)
			if not EventBus.on_weapon_racked.is_connected(_on_weapon_reward):
				EventBus.on_weapon_racked.connect(_on_weapon_reward)
			if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
				EventBus.on_gadget_activated.connect(_on_gadget_activated)
			if not EventBus.on_weapon_swapped.is_connected(_on_weapon_swapped):
				EventBus.on_weapon_swapped.connect(_on_weapon_swapped)
			if not EventBus.on_before_damage.is_connected(_on_before_damage):
				EventBus.on_before_damage.connect(_on_before_damage)
		1, 2:
			if not EventBus.on_weapon_swapped.is_connected(_on_weapon_swapped):
				EventBus.on_weapon_swapped.connect(_on_weapon_swapped)
			if not EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
				EventBus.on_enemy_killed.connect(_on_enemy_killed)
			if not EventBus.on_headshot_hit.is_connected(_on_headshot_hit):
				EventBus.on_headshot_hit.connect(_on_headshot_hit)
			if slot_index == 2 and not EventBus.on_before_damage.is_connected(_on_before_damage):
				EventBus.on_before_damage.connect(_on_before_damage)


func deactivate() -> void:
	for event_signal: Signal in [
		EventBus.on_perfect_reload,
		EventBus.on_weapon_racked,
		EventBus.on_gadget_activated,
		EventBus.on_weapon_swapped,
		EventBus.on_enemy_killed,
		EventBus.on_headshot_hit,
		EventBus.on_before_damage,
	]:
		for connection: Dictionary in event_signal.get_connections():
			var callback: Callable = connection["callable"]
			if callback.get_object() == self:
				event_signal.disconnect(callback)
	if slot_index == 1 and ctx != null:
		ctx.resolver.remove_temp_modifier(DEVOTION_MODIFIER_SOURCE)
	if slot_index == 0 and ctx != null:
		ctx.resolver.remove_temp_modifier(RELOAD_REWARD_SOURCE)
	_devotion_stacks = 0
	_devoted_weapon = null
	_blessed_weapon = null
	_blessing_time_left = 0.0
	_last_headshot_target = null
	_last_headshot_frame = -1
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index != 0 or _blessing_time_left <= 0.0:
		return
	_blessing_time_left = maxf(_blessing_time_left - delta, 0.0)
	if (
		_blessing_time_left == 0.0
		or ctx == null
		or ctx.get_active_weapon() != _blessed_weapon
	):
		_blessed_weapon = null
		_blessing_time_left = 0.0


func _on_weapon_reward(weapon: Weapon) -> void:
	if (
		slot_index != 0
		or weapon == null
		or ctx.get_active_weapon() != weapon
		or not can_fire()
	):
		return
	mark_fired()
	var fit: float = _get_weapon_fit(weapon)
	var modifier := StatModifier.new()
	modifier.flat_modifiers = {
		&"reload_speed": 0.10 * fit,
		&"weapon_handling": 0.10 * fit,
	}
	ctx.apply_temp_modifier(RELOAD_REWARD_SOURCE, modifier, 4.0)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != CARD_ID
		or gadget_id != GADGET_ID
		or not can_fire()
	):
		return
	var controller: WeaponController = ctx.player.weapon_controller
	var weapon_data: WeaponData = controller.active_weapon_data if controller != null else null
	var weapon: Weapon = controller.current_weapon if controller != null else null
	if weapon_data == null or weapon == null:
		return
	mark_fired()
	var capacity: int = weapon.get_calculated_magazine_capacity()
	var refill: int = mini(maxi(capacity - weapon_data.ammo_in_magazine, 0), weapon_data.reserve_ammo)
	weapon_data.ammo_in_magazine += refill
	weapon_data.reserve_ammo -= refill
	controller.update_weapon_ui()
	_blessed_weapon = weapon
	_blessing_time_left = BLESSING_DURATION


func _on_weapon_swapped(user: Node, from_weapon: Weapon, to_weapon: Weapon) -> void:
	if user != ctx.player or from_weapon == to_weapon:
		return
	if slot_index == 0:
		_blessed_weapon = null
		_blessing_time_left = 0.0
	elif slot_index in [1, 2] and from_weapon != null and to_weapon != null:
		_reset_devotion()


func _on_enemy_killed(enemy: Node, attacker: Node) -> void:
	if attacker != ctx.player:
		return
	var headshot_kill: bool = (
		enemy == _last_headshot_target
		and Engine.get_process_frames() == _last_headshot_frame
	)
	_last_headshot_target = null
	_last_headshot_frame = -1
	if not headshot_kill:
		_add_devotion()


func _on_headshot_hit(attacker: Node, target: Node, _damage: float) -> void:
	if attacker == ctx.player:
		_last_headshot_target = target
		_last_headshot_frame = Engine.get_process_frames()
		_add_devotion()


func _add_devotion() -> void:
	if slot_index not in [1, 2] or not can_fire():
		return
	var weapon: Weapon = ctx.get_active_weapon()
	if weapon == null:
		return
	if _devoted_weapon != null and _devoted_weapon != weapon:
		_reset_devotion()
	mark_fired()
	_devoted_weapon = weapon
	_devotion_stacks = mini(_devotion_stacks + 1, MAX_DEVOTION)
	if slot_index == 1:
		var modifier := StatModifier.new()
		modifier.flat_modifiers = {
			&"weapon_handling": 0.04,
			&"recoil_stability": -0.04,
		}
		ctx.apply_temp_modifier(
			DEVOTION_MODIFIER_SOURCE, modifier, DEVOTION_DURATION, MAX_DEVOTION
		)


func _reset_devotion() -> void:
	_devotion_stacks = 0
	_devoted_weapon = null
	if slot_index == 1 and ctx != null:
		ctx.resolver.remove_temp_modifier(DEVOTION_MODIFIER_SOURCE)


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		slot_index == 0
		and _blessing_time_left > 0.0
		and info.attacker == ctx.player
		and not info.is_melee
		and ctx.get_active_weapon() == _blessed_weapon
	):
		var blessing_fit: float = _get_weapon_fit(_blessed_weapon)
		info.raw_damage *= 1.0 + BLESSING_DAMAGE_BONUS * blessing_fit
		return
	if (
		slot_index != 2
		or _devotion_stacks < MAX_DEVOTION
		or info.attacker != ctx.player
		or info.is_melee
		or not target is BaseEnemy
		or ctx.get_active_weapon() != _devoted_weapon
	):
		return
	var fit: float = _get_weapon_fit(_devoted_weapon)
	info.raw_damage *= 1.0 + PAYOFF_DAMAGE_BONUS * fit
	info.armor_penetration = maxf(
		info.armor_penetration, PAYOFF_ARMOR_PENETRATION * fit
	)


func _get_weapon_fit(weapon: Weapon) -> float:
	var trait_fit: float = WeaponTraits.fit(effect_traits, weapon)
	var category_fit: float = WeaponTraits.category_fit(fit_by_category, weapon)
	return clampf((trait_fit + category_fit) * 0.5, 0.5, 1.5)
