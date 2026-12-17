class_name TriggerEffect extends PerkEffect

@export var trigger: StringName
@export var target_must_be_broken: bool = false
@export var player_armor_full: bool = false
@export var min_damage: float = 0.0
@export var weapon_trait: StringName
@export var min_fit: float = 0.5
@export var gadget_card_id: StringName
@export var gadget_id: StringName
@export var actions: Array[EffectAction] = []


func activate(context: PerkContext) -> void:
	super.activate(context)
	_connect_trigger(&"on_weapon_swapped", _on_weapon_swapped)
	_connect_trigger(&"on_weapon_fired", _on_weapon_fired)
	_connect_trigger(&"on_perfect_reload", _on_weapon_event)
	_connect_trigger(&"on_mount_changed", _on_mount_changed)
	_connect_trigger(&"on_gadget_activated", _on_gadget_activated)
	_connect_trigger(&"on_attack_dodged", _on_simple_event)
	_connect_trigger(&"on_melee_swing_started", _on_simple_event)
	_connect_trigger(&"on_melee_hit", _on_melee_hit)
	_connect_trigger(&"on_melee_kill", _on_melee_kill)
	_connect_trigger(&"on_hit_dealt", _on_hit_event)
	_connect_trigger(&"on_crit_hit", _on_hit_event)
	_connect_trigger(&"on_enemy_killed", _on_enemy_event)
	_connect_trigger(&"on_enemy_stumbled", _on_enemy_event)
	_connect_trigger(&"on_armor_broken", _on_armor_broken)
	_connect_trigger(&"on_damage_taken", _on_damage_taken)
	_connect_trigger(&"on_bullet_time_toggled", _on_bullet_time)
	_connect_trigger(&"on_dive_or_slide", _on_player_event)
	_connect_trigger(&"on_vault", _on_player_event)


func deactivate() -> void:
	_disconnect_all()
	super.deactivate()


func _connect_trigger(signal_name: StringName, callback: Callable) -> void:
	if trigger != signal_name:
		return
	var event_signal: Signal
	match signal_name:
		&"on_weapon_swapped": event_signal = EventBus.on_weapon_swapped
		&"on_weapon_fired": event_signal = EventBus.on_weapon_fired
		&"on_perfect_reload": event_signal = EventBus.on_perfect_reload
		&"on_mount_changed": event_signal = EventBus.on_mount_changed
		&"on_gadget_activated": event_signal = EventBus.on_gadget_activated
		&"on_attack_dodged": event_signal = EventBus.on_attack_dodged
		&"on_melee_swing_started": event_signal = EventBus.on_melee_swing_started
		&"on_melee_hit": event_signal = EventBus.on_melee_hit
		&"on_melee_kill": event_signal = EventBus.on_melee_kill
		&"on_hit_dealt": event_signal = EventBus.on_hit_dealt
		&"on_crit_hit": event_signal = EventBus.on_crit_hit
		&"on_enemy_killed": event_signal = EventBus.on_enemy_killed
		&"on_enemy_stumbled": event_signal = EventBus.on_enemy_stumbled
		&"on_armor_broken": event_signal = EventBus.on_armor_broken
		&"on_damage_taken": event_signal = EventBus.on_damage_taken
		&"on_bullet_time_toggled": event_signal = EventBus.on_bullet_time_toggled
		&"on_dive_or_slide": event_signal = EventBus.on_dive_or_slide
		&"on_vault": event_signal = EventBus.on_vault
	if event_signal.is_null():
		push_warning("Unsupported perk trigger: %s" % signal_name)
		return
	if not event_signal.is_connected(callback):
		event_signal.connect(callback)


func _disconnect_all() -> void:
	var signals: Array[Signal] = [
		EventBus.on_weapon_swapped, EventBus.on_weapon_fired, EventBus.on_perfect_reload,
		EventBus.on_mount_changed, EventBus.on_gadget_activated, EventBus.on_attack_dodged,
		EventBus.on_melee_swing_started, EventBus.on_melee_hit, EventBus.on_melee_kill,
		EventBus.on_hit_dealt, EventBus.on_crit_hit, EventBus.on_enemy_killed,
		EventBus.on_enemy_stumbled, EventBus.on_armor_broken, EventBus.on_damage_taken,
		EventBus.on_bullet_time_toggled, EventBus.on_dive_or_slide, EventBus.on_vault,
	]
	for event_signal: Signal in signals:
		for connection: Dictionary in event_signal.get_connections():
			var callable: Callable = connection["callable"]
			if callable.get_object() == self:
				event_signal.disconnect(callable)


func _passes_target(target: Node) -> bool:
	if target_must_be_broken and target is BaseEnemy:
		return (target as BaseEnemy).can_be_executed()
	return true


func _passes_weapon_fit() -> bool:
	if weapon_trait.is_empty():
		return true
	var weapon: Weapon = ctx.get_active_weapon()
	if weapon == null:
		return false
	var traits: Dictionary[StringName, float] = {weapon_trait: 1.0}
	return ctx.get_weapon_fit(traits) >= min_fit


func _try_fire(target: Node = null, damage: float = 0.0) -> void:
	if not can_fire() or target_must_be_broken and not _passes_target(target):
		return
	if player_armor_full and not _is_player_armor_full():
		return
	if damage < min_damage or not _passes_weapon_fit():
		return
	mark_fired()
	_execute_actions(target)


func _execute_actions(primary_target: Node) -> void:
	var active_weapon: Weapon = ctx.get_active_weapon()
	var fit_multiplier: float = (
		ctx.get_weapon_fit(effect_traits) if not effect_traits.is_empty() else 1.0
	)
	var category_multiplier: float = WeaponTraits.category_fit(fit_by_category, active_weapon)
	var output_multiplier: float = clampf(fit_multiplier * category_multiplier, 0.5, 1.5)
	for action: EffectAction in actions:
		if action == null:
			continue
		match action.action_type:
			EffectAction.ActionType.RESTORE_ARMOR:
				ctx.restore_armor(action.amount * output_multiplier)
			EffectAction.ActionType.RESTORE_FOCUS:
				ctx.restore_focus(action.amount * output_multiplier)
			EffectAction.ActionType.RESTORE_AMMO:
				if ctx.player != null and ctx.player.weapon_controller != null:
					var weapon_data: WeaponData = ctx.player.weapon_controller.active_weapon_data
					var weapon: Weapon = ctx.player.weapon_controller.current_weapon
					if weapon_data != null and weapon != null:
						var amount: int = roundi(action.amount * output_multiplier)
						if action.amount_is_fraction:
							amount = roundi(
								weapon.get_calculated_magazine_capacity()
								* action.amount
								* output_multiplier
							)
						weapon_data.ammo_in_magazine = mini(
							weapon_data.ammo_in_magazine
							+ maxi(amount, 0),
							weapon.get_calculated_magazine_capacity()
						)
						ctx.player.weapon_controller.update_weapon_ui()
			EffectAction.ActionType.SUPPRESS_RADIUS:
				for enemy: BaseEnemy in ctx.enemies_in_radius(action.radius):
					ctx.suppress_enemy(enemy, action.amount * output_multiplier)
			EffectAction.ActionType.DAMAGE_RADIUS:
				for enemy: BaseEnemy in ctx.enemies_in_radius(action.radius):
					ctx.damage_enemy(enemy, action.amount * output_multiplier, 1.0)
			EffectAction.ActionType.APPLY_TEMP_MODIFIER:
				if action.modifier != null:
					var scaled_modifier: StatModifier = action.modifier.duplicate() as StatModifier
					for stat_name: StringName in scaled_modifier.flat_modifiers:
						scaled_modifier.flat_modifiers[stat_name] *= output_multiplier
					for stat_name: StringName in scaled_modifier.multipliers:
						var multiplier: float = scaled_modifier.multipliers[stat_name]
						scaled_modifier.multipliers[stat_name] = (
							1.0 + (multiplier - 1.0) * output_multiplier
						)
					ctx.apply_temp_modifier(
						action.source_id,
						scaled_modifier,
						action.duration * output_multiplier,
						action.max_stacks
					)


func _on_weapon_fired(_weapon: Weapon, _shot_info: Dictionary) -> void:
	_try_fire()

func _on_weapon_swapped(_player: Node, _from: Weapon, _to: Weapon) -> void:
	_try_fire()

func _on_weapon_event(_weapon: Weapon) -> void:
	_try_fire()

func _on_mount_changed(_mounted: bool) -> void:
	_try_fire()


func _on_gadget_activated(_player: Node, card_id: StringName, active_gadget_id: StringName) -> void:
	if not gadget_card_id.is_empty() and card_id != gadget_card_id:
		return
	if not gadget_id.is_empty() and active_gadget_id != gadget_id:
		return
	_try_fire()


func _on_simple_event(_arg0: Variant = null, _arg1: Variant = null) -> void:
	_try_fire()

func _on_melee_hit(target: Node, damage: float, _charged: bool) -> void:
	_try_fire(target, damage)

func _on_enemy_event(enemy: Node, _attacker: Node = null) -> void:
	if _attacker == ctx.player:
		_try_fire(enemy)


func _on_melee_kill(enemy: Node) -> void:
	_try_fire(enemy)

func _on_hit_event(attacker: Node, target: Node, damage: float) -> void:
	if attacker == ctx.player:
		_try_fire(target, damage)

func _on_armor_broken(target: Node, attacker: Node) -> void:
	if attacker == ctx.player:
		_try_fire(target)

func _on_damage_taken(target: Node, damage: float, _armor_damage: float) -> void:
	_try_fire(target, damage)

func _on_bullet_time(_player: Node, active: bool) -> void:
	if not active:
		_try_fire()

func _on_player_event(player: Node) -> void:
	if player == ctx.player:
		_try_fire()


func _is_player_armor_full() -> bool:
	if not is_instance_valid(ctx.player) or ctx.player.health_component == null:
		return false
	var health: HealthComponent = ctx.player.health_component
	return health.armor_value > 0.0 and health.current_armor >= health.armor_value
