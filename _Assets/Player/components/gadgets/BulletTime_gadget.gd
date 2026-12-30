class_name BulletTimeGadget extends GadgetBehavior
## Bullet time: a toggle gadget limited by the focus meter, not by a cooldown.
## Params: toggle_mode (true = press to start and stop, false = hold).


func activate() -> bool:
	var bullet_time: BulletTime = resolver.get_bullet_time()
	if bullet_time == null:
		push_error("The BulletTime component is missing from the player.")
		return false
	if not bool(gadget.params.get(&"toggle_mode", true)):
		bullet_time.activate()
		return _announce_if_active(bullet_time)
	if bullet_time.is_active():
		bullet_time.deactivate()
		return true
	bullet_time.activate()
	return _announce_if_active(bullet_time)


func deactivate() -> void:
	var bullet_time: BulletTime = resolver.get_bullet_time()
	if bullet_time != null:
		bullet_time.cancel_immediately()


func release() -> void:
	var bullet_time: BulletTime = resolver.get_bullet_time()
	if bullet_time != null:
		bullet_time.deactivate()


func _announce_if_active(bullet_time: BulletTime) -> bool:
	if not bullet_time.is_active():
		return false
	EventBus.on_gadget_activated.emit(resolver.player, card.card_id, gadget.get_id())
	return true