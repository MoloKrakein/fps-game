class_name StrengthEffect extends PerkEffect

const RESOLVE_MODIFIER_SOURCE: StringName = &"strength_resolve"
const GADGET_MODIFIER_SOURCE: StringName = &"strength_gadget"
const RESOLVE_CAP: float = 100.0
const RESOLVE_MODIFIER_REFRESH: float = 30.0
const SHOCKWAVE_RADIUS: float = 6.0
const GADGET_DURATION: float = 6.0

var _gadget_time_left: float = 0.0
var _resolve_refresh_left: float = 0.0


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 1 or slot_index == 2:
		if not EventBus.on_damage_taken.is_connected(_on_damage_taken):
			EventBus.on_damage_taken.connect(_on_damage_taken)
	if slot_index == 0:
		if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
			EventBus.on_gadget_activated.connect(_on_gadget_activated)


func deactivate() -> void:
	if EventBus.on_damage_taken.is_connected(_on_damage_taken):
		EventBus.on_damage_taken.disconnect(_on_damage_taken)
	if EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
		EventBus.on_gadget_activated.disconnect(_on_gadget_activated)
	if ctx != null:
		if slot_index == 1:
			ctx.resolver.clear_strength_resolve()
		if slot_index == 0:
			ctx.resolver.remove_temp_modifier(GADGET_MODIFIER_SOURCE)
			if is_instance_valid(ctx.player) and ctx.player.weapon_controller != null:
				ctx.player.weapon_controller.strength_sway_multiplier = 1.0
	_gadget_time_left = 0.0
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if slot_index != 0 or _gadget_time_left <= 0.0:
		if slot_index == 1 and ctx != null and ctx.resolver.get_strength_resolve() > 0.0:
			_resolve_refresh_left = maxf(_resolve_refresh_left - delta, 0.0)
			if _resolve_refresh_left == 0.0:
				_apply_resolve_modifier(ctx.resolver.get_strength_resolve())
		return
	_gadget_time_left = maxf(_gadget_time_left - delta, 0.0)
	if _gadget_time_left == 0.0 and ctx != null:
		ctx.resolver.remove_temp_modifier(GADGET_MODIFIER_SOURCE)
		if is_instance_valid(ctx.player) and ctx.player.weapon_controller != null:
			ctx.player.weapon_controller.strength_sway_multiplier = 1.0


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != &"DECK_08"
		or gadget_id != &"damage_inversion"
	):
		return
	if ctx.player.weapon_controller == null:
		return
	mark_fired()
	_gadget_time_left = GADGET_DURATION
	ctx.player.weapon_controller.strength_sway_multiplier = 0.0
	var modifier := StatModifier.new()
	modifier.multipliers = {&"recoil_multiplier": 0.5}
	ctx.apply_temp_modifier(GADGET_MODIFIER_SOURCE, modifier, GADGET_DURATION, 1)


func _on_damage_taken(target: Node, damage: float, _armor_damage: float) -> void:
	if target != ctx.player or damage <= 0.0:
		return
	if slot_index == 1:
		if not can_fire():
			return
		mark_fired()
		var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
		var resolve: float = ctx.resolver.add_strength_resolve(damage * fit, RESOLVE_CAP)
		_apply_resolve_modifier(resolve)
	elif slot_index == 2:
		if not can_fire() or ctx.resolver.get_strength_resolve() < RESOLVE_CAP:
			return
		mark_fired()
		_release_resolve_shockwave()


func _apply_resolve_modifier(resolve: float) -> void:
	var recoil_multiplier: float = 1.0 - 0.4 * (resolve / RESOLVE_CAP)
	var modifier := StatModifier.new()
	modifier.multipliers = {&"recoil_stability": recoil_multiplier}
	ctx.apply_temp_modifier(RESOLVE_MODIFIER_SOURCE, modifier, 60.0, 1)
	_resolve_refresh_left = RESOLVE_MODIFIER_REFRESH


func _release_resolve_shockwave() -> void:
	ctx.resolver.clear_strength_resolve()
	var fit: float = WeaponTraits.fit(effect_traits, ctx.get_active_weapon())
	for enemy: BaseEnemy in ctx.enemies_in_radius(SHOCKWAVE_RADIUS):
		ctx.suppress_enemy(enemy, 0.35 * fit)
		var direction: Vector3 = enemy.global_position - ctx.player.global_position
		direction.y = 0.0
		if direction.length_squared() > 0.0:
			enemy.velocity += direction.normalized() * 8.0 * fit
