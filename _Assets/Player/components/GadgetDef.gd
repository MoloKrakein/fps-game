class_name GadgetDef extends Resource

@export var gadget_name: String = ""
@export var effect_id: StringName
@export_range(0.0, 120.0, 0.1) var cooldown: float = 20.0
@export_range(0.0, 30.0, 0.1) var radius: float = 6.0
@export var scene: PackedScene
