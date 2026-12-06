class_name LegacyDeckEffect extends PerkEffect

const LINK_META: StringName = &"perk_link_until"

@export var deck_id: StringName
@export var slot_index: int = -1

var _temporary_modifier_sequence: int = 0


func activate(context: PerkContext) -> void:
	super.activate(context)
	if not EventBus.on_hit_dealt.is_connected(_on_hit_dealt):
		EventBus.on_hit_dealt.connect(_on_hit_dealt)
	if not EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.connect(_on_crit_hit)
	if not EventBus.on_armor_broken.is_connected(_on_armor_broken):
		EventBus.on_armor_broken.connect(_on_armor_broken)
	if not EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.connect(_on_enemy_stumbled)
	if not EventBus.on_enemy_fallen.is_connected(_on_enemy_fallen):
		EventBus.on_enemy_fallen.connect(_on_enemy_fallen)
	if not EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.connect(_on_enemy_killed)
	if not EventBus.on_damage_taken.is_connected(_on_damage_taken):
		EventBus.on_damage_taken.connect(_on_damage_taken)
	if not EventBus.on_bullet_time_toggled.is_connected(_on_bullet_time_toggled):
		EventBus.on_bullet_time_toggled.connect(_on_bullet_time_toggled)
	if not EventBus.on_dive_or_slide.is_connected(_on_dive_or_slide):
		EventBus.on_dive_or_slide.connect(_on_dive_or_slide)
	if not EventBus.on_vault.is_connected(_on_vault):
		EventBus.on_vault.connect(_on_vault)
	if not EventBus.on_prop_thrown.is_connected(_on_prop_thrown):
		EventBus.on_prop_thrown.connect(_on_prop_thrown)


func deactivate() -> void:
	if EventBus.on_hit_dealt.is_connected(_on_hit_dealt):
		EventBus.on_hit_dealt.disconnect(_on_hit_dealt)
	if EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.disconnect(_on_crit_hit)
	if EventBus.on_armor_broken.is_connected(_on_armor_broken):
		EventBus.on_armor_broken.disconnect(_on_armor_broken)
	if EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.disconnect(_on_enemy_stumbled)
	if EventBus.on_enemy_fallen.is_connected(_on_enemy_fallen):
		EventBus.on_enemy_fallen.disconnect(_on_enemy_fallen)
	if EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.on_damage_taken.is_connected(_on_damage_taken):
		EventBus.on_damage_taken.disconnect(_on_damage_taken)
	if EventBus.on_bullet_time_toggled.is_connected(_on_bullet_time_toggled):
		EventBus.on_bullet_time_toggled.disconnect(_on_bullet_time_toggled)
	if EventBus.on_dive_or_slide.is_connected(_on_dive_or_slide):
		EventBus.on_dive_or_slide.disconnect(_on_dive_or_slide)
	if EventBus.on_vault.is_connected(_on_vault):
		EventBus.on_vault.disconnect(_on_vault)
	if EventBus.on_prop_thrown.is_connected(_on_prop_thrown):
		EventBus.on_prop_thrown.disconnect(_on_prop_thrown)
	super.deactivate()


func _on_hit_dealt(attacker: Node, target: Node, _damage: float) -> void:
	var tier: int = _get_tier()
	if (
		not can_fire()
		or deck_id != &"DECK_06"
		or attacker != ctx.player
		or target == null
		or tier <= 0
	):
		return
	if target is BaseEnemy:
		mark_fired()
		target.set_meta(LINK_META, Time.get_ticks_msec() + 8000)
	if target.has_meta(LINK_META) and int(target.get_meta(LINK_META)) >= Time.get_ticks_msec():
		if cooldown_remaining <= 0.0:
			mark_fired()
		var target_health: HealthComponent = _find_health(target)
		if target_health != null:
			target_health.take_damage_with_info(DamageInfo.new(3.0, ctx.player, "linked"))
		if deck_id == &"DECK_06" and tier >= 2:
			ctx.restore_focus(1.0)


func _on_crit_hit(attacker: Node, target: Node, _damage: float) -> void:
	var tier: int = _get_tier()
	if (
		not can_fire()
		or attacker != ctx.player
		or target == null
		or tier <= 0
		or deck_id != &"DECK_02"
	):
		return
	mark_fired()
	if tier >= 3 and target is BaseEnemy:
		ctx.restore_focus(2.0)
		var enemy: BaseEnemy = target as BaseEnemy
		if enemy is NormalEnemy:
			(enemy as NormalEnemy).stumble_cooldown_left = maxf(
				(enemy as NormalEnemy).stumble_cooldown_left - 0.25, 0.0
			)
		if enemy.morale != null:
			enemy.morale.shock = clampf(enemy.morale.shock + 0.1, 0.0, 1.0)
	if target is BaseEnemy and (target as BaseEnemy).is_broken():
		ctx.restore_focus(2.0)


func _on_armor_broken(target: Node, attacker: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or attacker != ctx.player or tier <= 0:
		return
	if deck_id == &"DECK_11":
		if target is BaseEnemy:
			mark_fired()
			ctx.suppress_enemy(target as BaseEnemy, 0.25)
			if tier >= 3:
				ctx.damage_enemy(target as BaseEnemy, 10.0, 4.0)
		if tier >= 3:
			if cooldown_remaining <= 0.0:
				mark_fired()
			ctx.restore_armor(4.0)
	elif deck_id == &"DECK_04":
		mark_fired()
		ctx.restore_armor(4.0)


func _on_enemy_stumbled(enemy: Node, attacker: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or attacker != ctx.player or tier <= 0:
		return
	var restores_focus: bool = (
		deck_id == &"DECK_07"
		or deck_id == &"DECK_10"
		or (deck_id == &"DECK_12" and tier >= 2)
	)
	var suppresses_nearby: bool = deck_id == &"DECK_06" and tier >= 2
	if not restores_focus and not suppresses_nearby:
		return
	mark_fired()
	if restores_focus and ctx.resolver.claim_legacy_stumble_focus(enemy):
		ctx.restore_focus(2.0)
	if suppresses_nearby:
		for nearby: BaseEnemy in ctx.enemies_in_radius(6.0):
			if nearby != enemy:
				ctx.suppress_enemy(nearby, 0.12)


func _on_enemy_fallen(enemy: Node, attacker: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or attacker != ctx.player or not enemy is BaseEnemy or tier < 3:
		return
	if deck_id != &"DECK_07" and deck_id != &"DECK_10":
		return
	mark_fired()
	var fallen_enemy: BaseEnemy = enemy as BaseEnemy
	var radius: float = 6.0 if deck_id == &"DECK_10" else 5.0
	for nearby: BaseEnemy in ctx.enemies_in_radius(radius):
		if nearby == fallen_enemy:
			continue
		if deck_id == &"DECK_10":
			ctx.suppress_enemy(nearby, 0.2)
		ctx.damage_enemy(nearby, 10.0, 0.75)


func _on_enemy_killed(enemy: Node, attacker: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or attacker != ctx.player or tier < 3 or deck_id != &"DECK_06":
		return
	mark_fired()
	ctx.restore_focus(4.0)
	if enemy == null:
		return
	for nearby: BaseEnemy in ctx.enemies_in_radius(6.0):
		if nearby != enemy:
			ctx.suppress_enemy(nearby, 0.2)


func _on_damage_taken(target: Node, damage: float, _armor_damage: float) -> void:
	var tier: int = _get_tier()
	if not can_fire() or target != ctx.player or tier <= 0 or deck_id != &"DECK_08":
		return
	mark_fired()
	for enemy: BaseEnemy in ctx.enemies_in_radius(3.0):
		ctx.suppress_enemy(enemy, 0.08)
	if tier >= 2 and damage >= 20.0:
		ctx.player.increase_tiredness(-3.0 * float(tier))
	if tier >= 3 and damage >= 35.0:
		_apply_temporary_modifier(ctx.resolver._make_modifier({"crit_chance": 0.05}), 2.0)


func _on_bullet_time_toggled(user: Node, active: bool) -> void:
	var tier: int = _get_tier()
	if not can_fire() or user != ctx.player or active or tier <= 0 or deck_id != &"DECK_12":
		return
	mark_fired()
	for enemy: BaseEnemy in ctx.enemies_in_radius(8.0):
		ctx.suppress_enemy(enemy, 0.25)
	ctx.restore_focus(3.0 * float(tier))


func _on_dive_or_slide(user: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or user != ctx.player or tier <= 0:
		return
	if deck_id != &"DECK_00" and deck_id != &"DECK_07":
		return
	mark_fired()
	if deck_id == &"DECK_00":
		ctx.restore_focus(2.0)
		if tier >= 2:
			ctx.player.increase_tiredness(-5.0)
		EventBus.on_objective_tick.emit(ctx.player, null)
		if tier >= 3:
			_apply_temporary_modifier(
				ctx.resolver._make_modifier({"crit_chance": 0.05, "movement_speed": 0.05}), 2.0
			)
	elif deck_id == &"DECK_07":
		for enemy: BaseEnemy in ctx.enemies_in_radius(2.5):
			ctx.damage_enemy(enemy, 10.0 + 5.0 * float(tier), 1.5)


func _on_vault(user: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or user != ctx.player or tier <= 0 or deck_id != &"DECK_00":
		return
	mark_fired()
	ctx.restore_focus(2.0)


func _on_prop_thrown(user: Node, _prop: Node) -> void:
	var tier: int = _get_tier()
	if not can_fire() or user != ctx.player or tier <= 0 or deck_id != &"DECK_06":
		return
	mark_fired()
	for enemy: BaseEnemy in ctx.enemies_in_radius(6.0):
		ctx.suppress_enemy(enemy, 0.15)


func _get_tier() -> int:
	if ctx == null:
		return 0
	if slot_index >= 0:
		return slot_index + 1
	return ctx.resolver.get_deck_tier(deck_id)


func _apply_temporary_modifier(modifier: StatModifier, duration: float) -> void:
	_temporary_modifier_sequence += 1
	ctx.apply_temp_modifier(
		StringName("%s_temp_%d" % [effect_id, _temporary_modifier_sequence]), modifier, duration
	)


func _find_health(target: Node) -> HealthComponent:
	var current: Node = target
	while current != null:
		if current is HealthComponent:
			return current as HealthComponent
		var health: HealthComponent = current.get_node_or_null("HealthComponent") as HealthComponent
		if health != null:
			return health
		current = current.get_parent()
	return null
