class_name GadgetBehavior extends RefCounted
## Base class of every Slot I gadget. PlayerBuildResolver owns one instance, for the equipped gadget,
## created by GadgetFactory. A gadget class overrides _use(), and tick() / deactivate() when the
## gadget keeps running for a while.
##
## Tuning lives in GadgetDef.params (Dictionary, set in the card's .tres). Every gadget has defaults
## in code, so an empty params dictionary works. The cooldown and radius come from the card itself.

var resolver: PlayerBuildResolver
var card: CardData
var gadget: GadgetDef
var ctx: PerkContext


func _init(
	active_resolver: PlayerBuildResolver, active_card: CardData, active_gadget: GadgetDef
) -> void:
	resolver = active_resolver
	card = active_card
	gadget = active_gadget
	ctx = resolver.get_perk_context()


## Called when the gadget button is pressed. Returns true when the gadget was used.
func activate() -> bool:
	if resolver.signature_cooldown_left > 0.0 or not is_instance_valid(resolver.player):
		return false
	if not _use():
		return false
	resolver.start_gadget_cooldown(resolver.get_gadget_values(card, gadget).x)
	EventBus.on_gadget_activated.emit(resolver.player, card.card_id, gadget.get_id())
	return true


## Called when the gadget is unequipped or the player is freed. Clean up anything still running.
func deactivate() -> void:
	pass


## Called when the gadget button is released (hold-mode toggle gadgets only).
func release() -> void:
	pass


func tick(_delta: float) -> void:
	pass


## The gadget's effect. Return false when it could not be used (the cooldown is then not spent).
## Gadgets without their own class still run through the resolver's older effect table.
func _use() -> bool:
	return resolver._apply_signature_effect(
		gadget.get_id(),
		resolver.get_deck_tier(card.card_id),
		resolver.get_gadget_values(card, gadget).y
	)


#region Helpers for gadget classes
func _param(key: StringName, default_value: float) -> float:
	return float(gadget.params.get(key, default_value))


## Same card in slots II and III makes the gadget a little stronger: +15% per extra copy.
func _tier_scale() -> float:
	return 1.0 + 0.15 * float(maxi(resolver.get_deck_tier(card.card_id) - 1, 0))


## Gadget radius, including the standard upgrades from slots II and III.
func _radius() -> float:
	return resolver.get_gadget_values(card, gadget).y


func _flat_direction(from_position: Vector3, to_position: Vector3) -> Vector3:
	var offset: Vector3 = to_position - from_position
	offset.y = 0.0
	return offset.normalized()


func _forward_direction() -> Vector3:
	var forward: Vector3 = -resolver.player.global_transform.basis.z
	forward.y = 0.0
	return forward.normalized()
#endregion