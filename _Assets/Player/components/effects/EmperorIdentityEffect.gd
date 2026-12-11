class_name EmperorIdentityEffect extends PerkEffect
## The Emperor, slot I (Identity): authority.
##  - Mounting is instant and the mounted weapon barely kicks.
##  - Gadget "aegis_bastion": for a few seconds, enemies around you build shock and fear.

const CARD_ID: StringName = &"DECK_04"
const GADGET_ID: StringName = &"aegis_bastion"

@export var mount_blend_speed: float = 100.0
@export var mounted_recoil: float = 0.05
@export var bastion_duration: float = 6.0
@export var bastion_pulse_interval: float = 0.5
@export var bastion_shock: float = 0.16
@export var bastion_fear: float = 0.04

var _original_blend_speed: float = 0.0
var _original_mounted_recoil: float = 0.0
var _tuned: bool = false
var _bastion_left: float = 0.0
var _pulse_left: float = 0.0


func _init() -> void:
	effect_id = &"emperor_identity"


func _on_activate() -> void:
	_apply_mount_tuning()
	listen(EventBus.on_gadget_activated, _on_gadget_activated)


func _on_deactivate() -> void:
	_restore_mount_tuning()
	_bastion_left = 0.0


func _on_tick(delta: float) -> void:
	if _bastion_left <= 0.0:
		return
	_bastion_left = maxf(_bastion_left - delta, 0.0)
	_pulse_left -= delta
	if _pulse_left > 0.0:
		return
	_pulse_left = bastion_pulse_interval
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else 6.0
	for enemy: BaseEnemy in ctx.enemies_in_radius(radius):
		if enemy.morale != null:
			enemy.morale.shock = clampf(enemy.morale.shock + bastion_shock, 0.0, 1.0)
			enemy.morale.fear = clampf(enemy.morale.fear + bastion_fear, 0.0, 1.0)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if not ctx.is_player(user) or card_id != CARD_ID or gadget_id != GADGET_ID:
		return
	_bastion_left = bastion_duration
	_pulse_left = 0.0


func _apply_mount_tuning() -> void:
	var mount: WeaponMount = ctx.weapon_mount()
	if mount == null or _tuned:
		return
	_original_blend_speed = mount.blend_speed
	_original_mounted_recoil = mount.mounted_recoil
	mount.blend_speed = mount_blend_speed
	mount.mounted_recoil = mounted_recoil
	_tuned = true


func _restore_mount_tuning() -> void:
	var mount: WeaponMount = ctx.weapon_mount() if ctx != null else null
	if mount != null and _tuned:
		mount.blend_speed = _original_blend_speed
		mount.mounted_recoil = _original_mounted_recoil
	_tuned = false
