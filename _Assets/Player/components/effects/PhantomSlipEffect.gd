class_name PhantomSlipEffect extends PerkEffect


func activate(context: PerkContext) -> void:
	super.activate(context)
	if not EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.connect(_on_crit_hit)


func deactivate() -> void:
	if EventBus.on_crit_hit.is_connected(_on_crit_hit):
		EventBus.on_crit_hit.disconnect(_on_crit_hit)
	super.deactivate()


func _on_crit_hit(attacker: Node, _target: Node, _damage: float) -> void:
	var tier: int = slot_index + 1 if slot_index >= 0 else ctx.resolver.get_deck_tier(&"DECK_09")
	if not can_fire() or attacker != ctx.player or tier <= 0:
		return
	mark_fired()
	ctx.restore_focus(1.0)
