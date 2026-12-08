class_name PerkEffect extends Resource
## Base class for card effects.
##
## One instance = ONE slot entry of ONE card, so an effect never has to ask "which slot am I?".
## Write a separate small effect per slot (see MagicianSupportEffect / MagicianPayoffEffect).
##
## Subclasses override the _on_* hooks. Older effects that override activate() / deactivate() /
## tick() and call super still work unchanged.
##
## Rule of thumb for where logic belongs:
##   numbers        -> StatModifier (flat_modifiers / multipliers)
##   passive rules  -> StatModifier.rule_flags, read by the system that owns the rule
##   reactive logic -> a PerkEffect (this class), only when it needs events or state

signal triggered(effect_id: StringName, timestamp: float, cooldown: float)

@export var effect_id: StringName
## Minimum seconds between two firings (see mark_fired). 0 = no limit.
## Use it only as a rate limit for triggers, not as a general-purpose timer.
@export var internal_cooldown: float = 0.0
## Weapon fit: multiplier per weapon category, 0.5 to 1.5, missing category = 1.0.
## Keys: pistol, smg, assault_rifle, sniper, shotgun, heavy.
@export var fit_by_category: Dictionary[StringName, float] = {}
## Older fit form (desired weapon traits). Only used when fit_by_category is empty.
@export var effect_traits: Dictionary[StringName, float] = {}
## Set by PlayerBuildResolver. Read-only for effects.
@export var slot_index: int = -1
## Effect stays inactive unless the slot I gadget has this id.
@export var requires_gadget: StringName

var ctx: PerkContext
var cooldown_remaining: float = 0.0
var last_trigger_time: float = -1.0

var _listeners: Array[Dictionary] = []


#region Lifecycle (called by PlayerBuildResolver)
func activate(context: PerkContext) -> void:
	ctx = context
	_on_activate()


func deactivate() -> void:
	_on_deactivate()
	for listener: Dictionary in _listeners:
		var event_signal: Signal = listener["signal"]
		var callback: Callable = listener["callback"]
		if event_signal.is_connected(callback):
			event_signal.disconnect(callback)
	_listeners.clear()
	ctx = null


func tick(delta: float) -> void:
	cooldown_remaining = maxf(cooldown_remaining - delta, 0.0)
	_on_tick(delta)
#endregion


#region Hooks for subclasses
func _on_activate() -> void:
	pass


## Runs while ctx is still valid. Signals registered with listen() are disconnected afterwards.
func _on_deactivate() -> void:
	pass


func _on_tick(_delta: float) -> void:
	pass
#endregion


#region Helpers
## Connects a signal and remembers it, so deactivate() disconnects it automatically.
func listen(event_signal: Signal, callback: Callable) -> void:
	if event_signal.is_connected(callback):
		return
	event_signal.connect(callback)
	_listeners.append({"signal": event_signal, "callback": callback})


func can_fire() -> bool:
	return ctx != null and cooldown_remaining <= 0.0


func mark_fired() -> void:
	if not can_fire():
		return
	last_trigger_time = Time.get_ticks_msec() / 1000.0
	cooldown_remaining = maxf(internal_cooldown, 0.0)
	triggered.emit(effect_id, last_trigger_time, cooldown_remaining)


## The one fit formula. 1.0 = neutral. Use it to scale an effect's strength for the equipped weapon.
func get_fit() -> float:
	var weapon: Weapon = ctx.get_active_weapon() if ctx != null else null
	if weapon == null:
		return 1.0
	if not fit_by_category.is_empty():
		return WeaponTraits.category_fit(fit_by_category, weapon)
	return WeaponTraits.fit(effect_traits, weapon)
#endregion