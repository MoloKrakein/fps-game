class_name PerkEffect extends Resource

signal triggered(effect_id: StringName, timestamp: float, cooldown: float)

@export var effect_id: StringName
@export var internal_cooldown: float = 0.0
@export var effect_traits: Dictionary[StringName, float] = {}
@export var fit_by_category: Dictionary[StringName, float] = {}
@export var slot_index: int = -1
@export var requires_gadget: StringName

var ctx: PerkContext
var cooldown_remaining: float = 0.0
var last_trigger_time: float = -1.0


func activate(context: PerkContext) -> void:
	ctx = context


func deactivate() -> void:
	ctx = null


func can_fire() -> bool:
	return ctx != null and cooldown_remaining <= 0.0


func mark_fired() -> void:
	if not can_fire():
		return
	last_trigger_time = Time.get_ticks_msec() / 1000.0
	cooldown_remaining = maxf(internal_cooldown, 0.0)
	triggered.emit(effect_id, last_trigger_time, cooldown_remaining)


func tick(delta: float) -> void:
	cooldown_remaining = maxf(cooldown_remaining - delta, 0.0)
