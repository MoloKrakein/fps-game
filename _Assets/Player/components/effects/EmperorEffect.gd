class_name EmperorEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_04"
const GADGET_ID: StringName = &"aegis_bastion"
const MOUNT_MODIFIER_SOURCE: StringName = &"emperor_mounted_guard"
const MOUNT_DAMAGE_MITIGATION: float = 0.12
const BASTION_DURATION: float = 6.0
const BASTION_PULSE_INTERVAL: float = 0.5
const BASTION_SHOCK: float = 0.16
const BASTION_FEAR: float = 0.04
const SHOCK_BUILD_RATE: float = 0.2
const SHOCK_TOKEN_LOCKOUT: float = 3.0

var _mount_original_settings: Dictionary = {}
var _mounted_bonus_active: bool = false
var _bastion_time_left: float = 0.0
var _bastion_pulse_left: float = 0.0
var _shock_pulse_left: float = 0.0
var _shock_levels: Dictionary[BaseEnemy, float] = {}


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 0:
		_apply_identity_mount_tuning()
		if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
			EventBus.on_gadget_activated.connect(_on_gadget_activated)


func deactivate() -> void:
	if EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
		EventBus.on_gadget_activated.disconnect(_on_gadget_activated)
	_restore_identity_mount_tuning()
	_set_mounted_bonus(false)
	_bastion_time_left = 0.0
	_shock_levels.clear()
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if ctx == null or not is_instance_valid(ctx.player):
		return
	if slot_index == 1:
		_sync_mounted_bonus()
	elif slot_index == 2:
		_tick_shock(delta)
	elif slot_index == 0 and _bastion_time_left > 0.0:
		_tick_bastion(delta)


func _apply_identity_mount_tuning() -> void:
	var mount: WeaponMount = _get_weapon_mount()
	if mount == null:
		return
	_mount_original_settings = {
		"blend_speed": mount.blend_speed,
		"mounted_recoil": mount.mounted_recoil,
	}
	mount.blend_speed = 100.0
	mount.mounted_recoil = 0.05


func _restore_identity_mount_tuning() -> void:
	var mount: WeaponMount = _get_weapon_mount()
	if mount == null or _mount_original_settings.is_empty():
		return
	mount.blend_speed = float(_mount_original_settings.get("blend_speed", mount.blend_speed))
	mount.mounted_recoil = float(
		_mount_original_settings.get("mounted_recoil", mount.mounted_recoil)
	)
	_mount_original_settings.clear()


func _get_weapon_mount() -> WeaponMount:
	if ctx == null or not is_instance_valid(ctx.player):
		return null
	return ctx.player.get_node_or_null("Component/WeaponMount") as WeaponMount


func _is_mounted() -> bool:
	var mount: WeaponMount = _get_weapon_mount()
	return mount != null and mount.is_mounted()


func _sync_mounted_bonus() -> void:
	var mounted: bool = _is_mounted()
	if mounted == _mounted_bonus_active:
		return
	_set_mounted_bonus(mounted)


func _set_mounted_bonus(active: bool) -> void:
	if _mounted_bonus_active == active or ctx == null:
		return
	_mounted_bonus_active = active
	if active:
		var modifier := StatModifier.new()
		modifier.flat_modifiers = {&"damage_mitigation": MOUNT_DAMAGE_MITIGATION}
		ctx.apply_temp_modifier(MOUNT_MODIFIER_SOURCE, modifier, 86400.0, 1)
	else:
		ctx.resolver.remove_temp_modifier(MOUNT_MODIFIER_SOURCE)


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
	_bastion_time_left = BASTION_DURATION
	_bastion_pulse_left = 0.0


func _tick_bastion(delta: float) -> void:
	_bastion_time_left = maxf(_bastion_time_left - delta, 0.0)
	_bastion_pulse_left -= delta
	if _bastion_pulse_left > 0.0:
		return
	_bastion_pulse_left = BASTION_PULSE_INTERVAL
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else 6.0
	for enemy: BaseEnemy in ctx.enemies_in_radius(radius):
		if enemy.morale == null:
			continue
		enemy.morale.shock = clampf(enemy.morale.shock + BASTION_SHOCK, 0.0, 1.0)
		enemy.morale.fear = clampf(enemy.morale.fear + BASTION_FEAR, 0.0, 1.0)


func _tick_shock(delta: float) -> void:
	if not _is_mounted():
		_shock_levels.clear()
		_shock_pulse_left = 0.0
		return
	var pulse_interval: float = maxf(internal_cooldown, 0.05)
	_shock_pulse_left += delta
	if _shock_pulse_left < pulse_interval:
		return
	var elapsed: float = _shock_pulse_left
	_shock_pulse_left = 0.0
	var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
	var gain: float = SHOCK_BUILD_RATE * fit * elapsed
	for enemy: BaseEnemy in ctx.enemies_in_radius(30.0):
		if not enemy.target_visible:
			continue
		var shock: float = minf(float(_shock_levels.get(enemy, 0.0)) + gain, 1.0)
		if shock >= 1.0:
			if enemy.morale != null:
				enemy.morale.shock = 1.0
			enemy.interrupt_attack_token(SHOCK_TOKEN_LOCKOUT)
			shock = 0.0
		_shock_levels[enemy] = shock
	for enemy: BaseEnemy in _shock_levels.keys():
		if not is_instance_valid(enemy) or enemy.is_dead:
			_shock_levels.erase(enemy)
