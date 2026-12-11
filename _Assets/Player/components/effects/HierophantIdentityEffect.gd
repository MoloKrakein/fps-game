class_name HierophantIdentityEffect extends PerkEffect
## The Hierophant, slot I (Identity): doctrine.
##  - A perfect reload or rack gives a short handling boost.
##  - Gadget "weapon_blessing": refills the magazine of the weapon in your hands and boosts its damage for a few seconds.

const CARD_ID: StringName = &"DECK_05"
const GADGET_ID: StringName = &"weapon_blessing"
const REWARD_SOURCE: StringName = &"hierophant_reload_reward"

@export var reward_reload_speed: float = 0.10
@export var reward_handling: float = 0.10
@export var reward_seconds: float = 4.0
@export var blessing_seconds: float = 6.0
@export var blessing_damage_bonus: float = 0.15

var _blessed_weapon: Weapon
var _blessing_left: float = 0.0


func _init() -> void:
	effect_id = &"hierophant_identity"


func _on_activate() -> void:
	listen(EventBus.on_perfect_reload, _on_weapon_reward)
	listen(EventBus.on_weapon_racked, _on_weapon_reward)
	listen(EventBus.on_gadget_activated, _on_gadget_activated)
	listen(EventBus.on_weapon_swapped, _on_weapon_swapped)
	listen(EventBus.on_before_damage, _on_before_damage)


func _on_deactivate() -> void:
	ctx.remove_modifier(REWARD_SOURCE)
	_end_blessing()


func _on_tick(delta: float) -> void:
	if _blessing_left <= 0.0:
		return
	_blessing_left = maxf(_blessing_left - delta, 0.0)
	if _blessing_left == 0.0 or ctx.get_active_weapon() != _blessed_weapon:
		_end_blessing()


func _on_weapon_reward(weapon: Weapon) -> void:
	if weapon == null or ctx.get_active_weapon() != weapon or not can_fire():
		return
	mark_fired()
	var fit: float = get_fit()
	var modifier: StatModifier = StatModifier.new()
	modifier.flat_modifiers = {
		&"reload_speed": reward_reload_speed * fit,
		&"weapon_handling": reward_handling * fit,
	}
	ctx.apply_temp_modifier(REWARD_SOURCE, modifier, reward_seconds)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if not ctx.is_player(user) or card_id != CARD_ID or gadget_id != GADGET_ID:
		return
	var controller: WeaponController = ctx.weapon_controller()
	var data: WeaponData = controller.active_weapon_data if controller != null else null
	var weapon: Weapon = controller.current_weapon if controller != null else null
	if data == null or weapon == null:
		return
	var missing: int = maxi(weapon.get_calculated_magazine_capacity() - data.ammo_in_magazine, 0)
	var refill: int = mini(missing, data.reserve_ammo)
	data.ammo_in_magazine += refill
	data.reserve_ammo -= refill
	controller.update_weapon_ui()
	_blessed_weapon = weapon
	_blessing_left = blessing_seconds


func _on_weapon_swapped(user: Node, from_weapon: Weapon, to_weapon: Weapon) -> void:
	if ctx.is_player(user) and from_weapon != to_weapon:
		_end_blessing()


func _on_before_damage(_target: Node, info: DamageInfo) -> void:
	if (
		_blessing_left <= 0.0
		or not ctx.is_player(info.attacker)
		or info.is_melee
		or ctx.get_active_weapon() != _blessed_weapon
	):
		return
	info.raw_damage *= 1.0 + blessing_damage_bonus * get_fit()


func _end_blessing() -> void:
	_blessed_weapon = null
	_blessing_left = 0.0
