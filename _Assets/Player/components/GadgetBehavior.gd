class_name GadgetBehavior extends RefCounted

var resolver: PlayerBuildResolver
var card: CardData
var gadget: GadgetDef


func _init(
	active_resolver: PlayerBuildResolver,
	active_card: CardData,
	active_gadget: GadgetDef
) -> void:
	resolver = active_resolver
	card = active_card
	gadget = active_gadget


func activate() -> bool:
	if gadget.kind == GadgetDef.Kind.TOGGLE_RESOURCE:
		if gadget.get_id() != &"bullet_time":
			push_error("No toggle-resource backend is registered for gadget %s." % gadget.get_id())
			return false
		var bullet_time: BulletTime = resolver.get_bullet_time()
		if bullet_time == null:
			push_error("The BulletTime component is missing from the player.")
			return false
		if not bool(gadget.params.get(&"toggle_mode", true)):
			bullet_time.activate()
			if bullet_time.is_active():
				EventBus.on_gadget_activated.emit(resolver.player, card.card_id, gadget.get_id())
				return true
			return false
		if bullet_time.is_active():
			bullet_time.deactivate()
			return true
		bullet_time.activate()
		if bullet_time.is_active():
			EventBus.on_gadget_activated.emit(resolver.player, card.card_id, gadget.get_id())
			return true
		return false

	var gadget_values: Vector2 = resolver._get_gadget_values(card, gadget)
	if resolver.signature_cooldown_left > 0.0:
		return false
	if not resolver._apply_signature_effect(
		gadget.get_id(), resolver.get_deck_tier(card.card_id), gadget_values.y
	):
		return false
	resolver.signature_cooldown_left = maxf(gadget_values.x, 1.0)
	resolver._signature_cooldown_max = resolver.signature_cooldown_left
	resolver._signature_cooldown_displayed = ceili(resolver.signature_cooldown_left)
	resolver.signature_cooldown_changed.emit(
		resolver.signature_cooldown_left, resolver._signature_cooldown_max
	)
	EventBus.on_gadget_activated.emit(resolver.player, card.card_id, gadget.get_id())
	return true


func deactivate() -> void:
	if gadget.kind != GadgetDef.Kind.TOGGLE_RESOURCE or gadget.get_id() != &"bullet_time":
		return
	var bullet_time: BulletTime = resolver.get_bullet_time()
	if bullet_time != null:
		bullet_time.cancel_immediately()


func release() -> void:
	if gadget.kind != GadgetDef.Kind.TOGGLE_RESOURCE or gadget.get_id() != &"bullet_time":
		return
	var bullet_time: BulletTime = resolver.get_bullet_time()
	if bullet_time != null:
		bullet_time.deactivate()


func tick(_delta: float) -> void:
	pass
