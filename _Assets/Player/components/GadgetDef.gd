class_name GadgetDef extends Resource

enum Kind { INSTANT_COOLDOWN, TOGGLE_RESOURCE }

@export var gadget_id: StringName
@export var gadget_name: String = ""
@export var kind: Kind = Kind.INSTANT_COOLDOWN
@export var effect_id: StringName
@export_range(0.0, 120.0, 0.1) var cooldown: float = 20.0
@export_range(0.0, 30.0, 0.1) var radius: float = 6.0
@export var params: Dictionary = {}
@export var tier_2_upgrades: Array[StatModifier] = []
@export var tier_3_upgrades: Array[StatModifier] = []
@export var scene: PackedScene


func get_id() -> StringName:
	return gadget_id if not gadget_id.is_empty() else effect_id
