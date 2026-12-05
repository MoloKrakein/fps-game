class_name WildcardData extends Resource

@export var wildcard_id: StringName
@export var display_name: String = ""
@export_multiline var summary: String = ""
@export var bonus_modifiers: Array[StatModifier] = []
@export var random_bonus_options: Array[StatModifier] = []
@export var penalty_modifiers: Array[StatModifier] = []
@export var effect: PerkEffect
