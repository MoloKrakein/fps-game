class_name TriggerEffect extends PerkEffect

@export var trigger: StringName
@export var target_must_be_broken: bool = false
@export var min_damage: float = 0.0
@export var weapon_trait: StringName
@export var min_fit: float = 0.5
@export var actions: Array[EffectAction] = []


func activate(context: PerkContext) -> void:
	super.activate(context)
	_connect_trigger(&"on_weapon_swapped", _on_weapon_swapped)
	_connect_trigger(&"on_weapon_fired", _on_weapon_fired)
	_connect_trigger(&"on_perfect_reload", _on_weapon_event)
	_connect_trigger(&"on_mount_changed", _on_mount_changed)
	_connect_trigger(&"on_bullet_time_ended", _on_simple_event)
	_connect_trigger(&"on_attack_dodged", _on_simple_event)
	_connect_trigger(&"on_melee_swing_started", _on_simple_event)
	_connect_trigger(&"on_melee_hit", _on_melee_hit)
	_connect_trigger(&"on_melee_kill", _on_enemy_event)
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
		&"on_bullet_time_ended": event_signal = EventBus.on_bullet_time_ended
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
	if not event_signal.is_connected(callback):
		event_signal.connect(callback)


func _disconnect_all() -> void:
	var signals: Array[Signal] = [
		EventBus.on_weapon_swapped, EventBus.on_weapon_fired, EventBus.on_perfect_reload,
		EventBus.on_mount_changed, EventBus.on_bullet_time_ended, EventBus.on_attack_dodged,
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
	if damage < min_damage or not _passes_weapon_fit():
		return
	mark_fired()
	_execute_actions(target)


func _execute_actions(primary_target: Node) -> void:
	for action: EffectAction in actions:
		if action == null:
			continue
		match action.action_type:
			EffectAction.ActionType.RESTORE_ARMOR:
				ctx.restore_armor(action.amount)
			EffectAction.ActionType.RESTORE_FOCUS:
				ctx.restore_focus(action.amount)
			EffectAction.ActionType.RESTORE_AMMO:
				if ctx.player != null and ctx.player.weapon_controller != null:
					var weapon_data: WeaponData = ctx.player.weapon_controller.active_weapon_data
					if weapon_data != null:
						weapon_data.ammo_in_magazine = mini(
							weapon_data.ammo_in_magazine + maxi(roundi(action.amount), 0),
							ctx.player.weapon_controller.current_weapon.get_calculated_magazine_capacity()
						)
						ctx.player.weapon_controller.update_weapon_ui()
			EffectAction.ActionType.SUPPRESS_RADIUS:
				for enemy: BaseEnemy in ctx.enemies_in_radius(action.radius):
					ctx.suppress_enemy(enemy, action.amount)
			EffectAction.ActionType.DAMAGE_RADIUS:
				for enemy: BaseEnemy in ctx.enemies_in_radius(action.radius):
					ctx.damage_enemy(enemy, action.amount, 1.0)
			EffectAction.ActionType.APPLY_TEMP_MODIFIER:
				if action.modifier != null:
					ctx.apply_temp_modifier(
						action.source_id, action.modifier, action.duration, action.max_stacks
					)


func _on_weapon_fired(_weapon: Weapon, _shot_info: Dictionary) -> void:
	_try_fire()

func _on_weapon_swapped(_player: Node, _from: Weapon, _to: Weapon) -> void:
	_try_fire()

func _on_weapon_event(_weapon: Weapon) -> void:
	_try_fire()

func _on_mount_changed(_mounted: bool) -> void:
	_try_fire()

func _on_simple_event(_arg0: Variant = null, _arg1: Variant = null) -> void:
	_try_fire()

func _on_melee_hit(target: Node, damage: float, _charged: bool) -> void:
	_try_fire(target, damage)

func _on_enemy_event(enemy: Node, _attacker: Node = null) -> void:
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
