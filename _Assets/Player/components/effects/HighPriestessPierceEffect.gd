class_name HighPriestessPierceEffect extends PerkEffect
## The High Priestess, slot III (Payoff): the held shot.
## Hold aim long enough and the next shot of a hitscan weapon pierces cover and up to two enemies.
## Releasing aim or swapping weapons loses the charge.

const BUFF_SOURCE: StringName = &"high_priestess_pierce"

@export var aim_hold_seconds: float = 1.0
@export var damage_bonus: float = 0.25
@export var armor_penetration_bonus: float = 0.5

var _aim_time: float = 0.0


func _init() -> void:
	effect_id = &"high_priestess_pierce"


func _on_activate() -> void:
	listen(EventBus.on_weapon_swapped, _on_weapon_swapped)


func _on_deactivate() -> void:
	_aim_time = 0.0
	_disarm()


func _on_tick(delta: float) -> void:
	var controller: WeaponController = ctx.weapon_controller()
	if controller == null:
		return
	var weapon: Weapon = controller.current_weapon
	if not controller.is_aiming or weapon == null or not weapon.is_hitscan:
		_aim_time = 0.0
		_disarm()
		return
	if _is_armed(controller):
		return
	_aim_time += delta
	if _aim_time < aim_hold_seconds or not can_fire():
		return
	var fit: float = get_fit()
	var buff: WeaponShotBuff = WeaponShotBuff.new()
	buff.source = BUFF_SOURCE
	buff.penetrating = true
	buff.armor_penetration_bonus = armor_penetration_bonus * fit
	buff.damage_multiplier = 1.0 + damage_bonus * fit
	controller.next_shot_buff = buff
	mark_fired()
	_aim_time = 0.0


func _on_weapon_swapped(user: Node, _from_weapon: Weapon, _to_weapon: Weapon) -> void:
	if ctx.is_player(user):
		_aim_time = 0.0
		_disarm()


func _is_armed(controller: WeaponController) -> bool:
	return controller.next_shot_buff != null and controller.next_shot_buff.source == BUFF_SOURCE


## Only removes this card's own buff.
func _disarm() -> void:
	var controller: WeaponController = ctx.weapon_controller() if ctx != null else null
	if controller != null and _is_armed(controller):
		controller.next_shot_buff = null
