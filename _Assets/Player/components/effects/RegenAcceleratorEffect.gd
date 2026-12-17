class_name RegenAcceleratorEffect extends PerkEffect


func activate(context: PerkContext) -> void:
	super.activate(context)
	if not EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.connect(_on_crit_hit)
	if not EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.connect(_on_enemy_stumbled)
	if not EventBus.on_armor_regen_started.is_connected(_on_armor_regen_started):
		EventBus.on_armor_regen_started.connect(_on_armor_regen_started)


func deactivate() -> void:
	if EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.disconnect(_on_crit_hit)
	if EventBus.on_enemy_stumbled.is_connected(_on_enemy_stumbled):
		EventBus.on_enemy_stumbled.disconnect(_on_enemy_stumbled)
	if EventBus.on_armor_regen_started.is_connected(_on_armor_regen_started):
		EventBus.on_armor_regen_started.disconnect(_on_armor_regen_started)
	super.deactivate()


func _on_crit_hit(attacker: Node, _target: Node, _damage: float) -> void:
	if not can_fire() or attacker != ctx.player:
		return
	var tier: int = slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_03")
	if tier <= 0:
		return
	mark_fired()
	ctx.restore_armor(2.0 + tier)


func _on_enemy_stumbled(_enemy: Node, attacker: Node) -> void:
	var tier: int = slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_03")
	if not can_fire() or attacker != ctx.player or tier <= 0:
		return
	mark_fired()
	ctx.restore_armor(3.0)


func _on_armor_regen_started(target: Node) -> void:
	if (
		not can_fire()
		or target != ctx.player
		or (slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_03")) < 3
	):
		return
	mark_fired()
	ctx.apply_temp_modifier(
		&"regen_accelerator_damage", ctx.resolver._make_modifier({"damage_modifier": 0.08}), 3.0
	)
