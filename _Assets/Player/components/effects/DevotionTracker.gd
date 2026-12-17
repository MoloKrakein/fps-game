class_name DevotionTracker extends RefCounted
## The Hierophant's Devotion stacks. Kills and headshots with the SAME weapon build them;
## swapping weapons resets them. One tracker per card, shared by the slot II and slot III effects
## through ctx.card_state(), so the stacks are counted once, however many slots are equipped.

signal changed(stacks: int, weapon: Weapon)

const STATE_KEY: StringName = &"devotion"

var max_stacks: int = 5
## Minimum seconds between two stacks.
var gain_cooldown: float = 0.5
var stacks: int = 0
var weapon: Weapon

var _ctx: PerkContext
var _users: int = 0
var _last_gain_msec: int = -1000000
var _headshot_target: Node
var _headshot_frame: int = -1


## Returns the shared tracker of this card, starting it when the first effect asks for it.
static func acquire(context: PerkContext, card_id: StringName) -> DevotionTracker:
	var state: Dictionary = context.card_state(card_id)
	var tracker: DevotionTracker = state.get(STATE_KEY) as DevotionTracker
	if tracker == null:
		tracker = DevotionTracker.new()
		state[STATE_KEY] = tracker
	tracker._users += 1
	if tracker._users == 1:
		tracker._start(context)
	return tracker


## Every acquire() needs one release(). The last release stops listening.
func release(card_id: StringName) -> void:
	_users = maxi(_users - 1, 0)
	if _users > 0:
		return
	_stop()
	if _ctx != null:
		_ctx.card_state(card_id).erase(STATE_KEY)
	_ctx = null


func is_maxed() -> bool:
	return stacks >= max_stacks


func reset() -> void:
	if stacks == 0 and weapon == null:
		return
	stacks = 0
	weapon = null
	changed.emit(stacks, weapon)


func _start(context: PerkContext) -> void:
	_ctx = context
	EventBus.on_enemy_killed.connect(_on_enemy_killed)
	EventBus.on_headshot_hit.connect(_on_headshot_hit)
	EventBus.on_weapon_swapped.connect(_on_weapon_swapped)


func _stop() -> void:
	if EventBus.on_enemy_killed.is_connected(_on_enemy_killed):
		EventBus.on_enemy_killed.disconnect(_on_enemy_killed)
	if EventBus.on_headshot_hit.is_connected(_on_headshot_hit):
		EventBus.on_headshot_hit.disconnect(_on_headshot_hit)
	if EventBus.on_weapon_swapped.is_connected(_on_weapon_swapped):
		EventBus.on_weapon_swapped.disconnect(_on_weapon_swapped)
	reset()


func _on_headshot_hit(attacker: Node, target: Node, _damage: float) -> void:
	if not _ctx.is_player(attacker):
		return
	_headshot_target = target
	_headshot_frame = Engine.get_process_frames()
	_add_stack()


func _on_enemy_killed(enemy: Node, attacker: Node) -> void:
	if not _ctx.is_player(attacker):
		return
	# A headshot kill already counted through the headshot event.
	var was_headshot_kill: bool = (
		enemy == _headshot_target and Engine.get_process_frames() == _headshot_frame
	)
	_headshot_target = null
	_headshot_frame = -1
	if not was_headshot_kill:
		_add_stack()


# TODO: once melee exists, a melee quick-swap must not reset Devotion.
func _on_weapon_swapped(user: Node, from_weapon: Weapon, to_weapon: Weapon) -> void:
	if _ctx.is_player(user) and from_weapon != null and to_weapon != null and from_weapon != to_weapon:
		reset()


func _add_stack() -> void:
	var active: Weapon = _ctx.get_active_weapon()
	if active == null:
		return
	var now: int = Time.get_ticks_msec()
	if now - _last_gain_msec < int(gain_cooldown * 1000.0):
		return
	_last_gain_msec = now
	if weapon != null and weapon != active:
		stacks = 0
	weapon = active
	stacks = mini(stacks + 1, max_stacks)
	changed.emit(stacks, weapon)
