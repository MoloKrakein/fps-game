class_name EffectAction extends Resource

enum ActionType {
	RESTORE_ARMOR,
	RESTORE_AMMO,
	RESTORE_FOCUS,
	SUPPRESS_RADIUS,
	DAMAGE_RADIUS,
	APPLY_TEMP_MODIFIER,
}

@export var action_type: ActionType = ActionType.RESTORE_ARMOR
@export var amount: float = 0.0
@export var amount_is_fraction: bool = false
@export var radius: float = 0.0
@export var source_id: StringName
@export var duration: float = 0.0
@export var max_stacks: int = 1
@export var modifier: StatModifier
