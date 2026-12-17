class_name HierophantPayoffEffect extends PerkEffect
## The Hierophant, slot III (Payoff): at max Devotion the weapon's bullets hit harder and pierce armor.
## Stacks are built by the same DevotionTracker as slot II, so this slot works on its own too.

const CARD_ID: StringName = &"DECK_05"

@export var damage_bonus: float = 0.20
@export var armor_penetration: float = 0.35

var _tracker: DevotionTracker


func _init() -> void:
	effect_id = &"hierophant_payoff"


func _on_activate() -> void:
	_tracker = DevotionTracker.acquire(ctx, CARD_ID)
	listen(EventBus.on_before_damage, _on_before_damage)


func _on_deactivate() -> void:
	if _tracker != null:
		_tracker.release(CARD_ID)
		_tracker = null


func _on_before_damage(target: Node, info: DamageInfo) -> void:
	if (
		_tracker == null
		or not _tracker.is_maxed()
		or not ctx.is_player(info.attacker)
		or info.is_melee
		or not target is BaseEnemy
		or ctx.get_active_weapon() != _tracker.weapon
	):
		return
	var fit: float = get_fit()
	info.raw_damage *= 1.0 + damage_bonus * fit
	info.armor_penetration = maxf(info.armor_penetration, armor_penetration * fit)
