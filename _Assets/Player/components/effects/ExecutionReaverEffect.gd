class_name ExecutionReaverEffect extends PerkEffect


func activate(context: PerkContext) -> void:
	super.activate(context)
	if not EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.connect(_on_enemy_stumbled)
	if not EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.connect(_on_enemy_killed)


func deactivate() -> void:
	if EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.disconnect(_on_enemy_stumbled)
	if EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.disconnect(_on_enemy_killed)
	super.deactivate()


func _on_enemy_stumbled(enemy: Node, attacker: Node) -> void:
	var tier: int = slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_13")
	if (
		not can_fire()
		or attacker != ctx.player
		or tier <= 0
		or not enemy is BaseEnemy
		or not (enemy as BaseEnemy).is_broken()
	):
		return
	mark_fired()
	ctx.apply_temp_modifier(
		&"execution_reaver_damage",
		ctx.resolver._make_modifier({"damage_modifier": 0.08 * tier}),
		2.0,
		3
	)


func _on_enemy_killed(enemy: Node, attacker: Node) -> void:
	var tier: int = slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_13")
	if not can_fire() or attacker != ctx.player or tier <= 0:
		return
	mark_fired()
	ctx.restore_focus(5.0 + float(tier) * 2.0)
	ctx.restore_armor(3.0)
	if tier >= 2:
		for nearby: BaseEnemy in ctx.enemies_in_radius(6.0):
			if nearby != enemy:
				ctx.suppress_enemy(nearby, 0.2)
