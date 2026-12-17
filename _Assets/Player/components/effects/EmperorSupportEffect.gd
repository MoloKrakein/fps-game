class_name EmperorSupportEffect extends PerkEffect
## The Emperor, slot II (Support): holding ground. While your weapon is mounted you take less damage.

const MODIFIER_SOURCE: StringName = &"emperor_mounted_guard"

@export var damage_mitigation: float = 0.12

var _active: bool = false


func _init() -> void:
	effect_id = &"emperor_support"


func _on_deactivate() -> void:
	_set_active(false)


func _on_tick(_delta: float) -> void:
	var mount: WeaponMount = ctx.weapon_mount()
	_set_active(mount != null and mount.is_mounted())


func _set_active(active: bool) -> void:
	if active == _active or ctx == null:
		return
	_active = active
	if active:
		var modifier: StatModifier = StatModifier.new()
		modifier.flat_modifiers = {&"damage_mitigation": damage_mitigation}
		ctx.apply_persistent_modifier(MODIFIER_SOURCE, modifier)
	else:
		ctx.remove_modifier(MODIFIER_SOURCE)
