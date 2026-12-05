class_name SlotEntry extends Resource

enum Role { IDENTITY, SUPPORT, PAYOFF }

@export var role: Role = Role.IDENTITY
@export_multiline var summary: String = ""
@export var modifiers: Array[StatModifier] = []
@export var effect: PerkEffect
@export var gadget: GadgetDef
@export var gadget_modifiers: Array[StatModifier] = []
