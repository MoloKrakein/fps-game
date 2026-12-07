class_name HighPriestessEffect extends PerkEffect

const CARD_ID: StringName = &"DECK_02"
const GADGET_ID: StringName = &"opening_sight"
const AIM_HOLD_SECONDS: float = 1.0
const REVEAL_DURATION_MSEC: int = 3000
const PASSIVE_REVEAL_DURATION_MSEC: int = 150
const STATIONARY_SPEED: float = 0.1
const STATIONARY_SPREAD_MULTIPLIER: float = 0.7
const CHARGED_DAMAGE_MULTIPLIER: float = 0.25
const CHARGED_PENETRATION: float = 0.5

var _aim_time: float = 0.0
var _weakpoint_scan_left: float = 0.0
var _revealed_hitboxes: Dictionary[EnemyHitbox, Dictionary] = {}


func activate(context: PerkContext) -> void:
	super.activate(context)
	if slot_index == 0:
		if not EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
			EventBus.on_gadget_activated.connect(_on_gadget_activated)


func deactivate() -> void:
	if EventBus.on_gadget_activated.is_connected(_on_gadget_activated):
		EventBus.on_gadget_activated.disconnect(_on_gadget_activated)
	_clear_revealed_hitboxes()
	_reset_weapon_modifiers()
	_aim_time = 0.0
	_weakpoint_scan_left = 0.0
	super.deactivate()


func tick(delta: float) -> void:
	super.tick(delta)
	if ctx == null or not is_instance_valid(ctx.player):
		return
	var controller: WeaponController = ctx.player.weapon_controller
	if controller == null:
		return

	if slot_index == 0:
		_tick_weakpoint_aim(controller, delta)
	elif slot_index == 1:
		_tick_stationary_aim(controller)
	elif slot_index == 2:
		_tick_penetration_charge(controller, delta)
	_tick_reveals()


func _tick_weakpoint_aim(controller: WeaponController, delta: float) -> void:
	if not controller.is_aiming:
		_aim_time = 0.0
		_weakpoint_scan_left = 0.0
		return
	_aim_time += delta
	if _aim_time < AIM_HOLD_SECONDS:
		return
	_weakpoint_scan_left = maxf(_weakpoint_scan_left - delta, 0.0)
	if _weakpoint_scan_left > 0.0:
		return
	_weakpoint_scan_left = 0.2
	for enemy: BaseEnemy in ctx.enemies_in_radius(30.0):
		var hitbox: EnemyHitbox = _find_head_hitbox(enemy)
		if hitbox != null and _is_in_camera_view(hitbox.global_position):
			_show_weakpoint(hitbox, PASSIVE_REVEAL_DURATION_MSEC)


func _tick_stationary_aim(controller: WeaponController) -> void:
	var velocity: Vector3 = ctx.player.velocity
	velocity.y = 0.0
	var stationary: bool = ctx.player.is_on_floor() and velocity.length() <= STATIONARY_SPEED
	controller.high_priestess_spread_multiplier = (
		STATIONARY_SPREAD_MULTIPLIER if stationary else 1.0
	)
	controller.high_priestess_sway_multiplier = 0.0 if stationary else 1.0


func _tick_penetration_charge(controller: WeaponController, delta: float) -> void:
	if not controller.is_aiming or controller.current_weapon == null:
		_aim_time = 0.0
		return
	if not controller.current_weapon.is_hitscan or controller.high_priestess_penetration_armed:
		return
	_aim_time += delta
	if _aim_time < AIM_HOLD_SECONDS or not can_fire():
		return
	var fit: float = WeaponTraits.fit(effect_traits, controller.current_weapon)
	controller.high_priestess_penetration_bonus = CHARGED_PENETRATION * fit
	controller.high_priestess_damage_multiplier = 1.0 + CHARGED_DAMAGE_MULTIPLIER * fit
	controller.high_priestess_penetration_armed = true
	mark_fired()
	_aim_time = 0.0


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if (
		slot_index != 0
		or user != ctx.player
		or card_id != CARD_ID
		or gadget_id != GADGET_ID
		or not can_fire()
	):
		return
	mark_fired()
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else 30.0
	for enemy: BaseEnemy in ctx.enemies_in_radius(radius):
		var hitbox: EnemyHitbox = _find_head_hitbox(enemy)
		if hitbox != null:
			_show_weakpoint(hitbox, REVEAL_DURATION_MSEC, true)


func _show_weakpoint(
	hitbox: EnemyHitbox, duration_msec: int, through_walls: bool = false
) -> void:
	if not is_instance_valid(hitbox):
		return
	var entry: Dictionary = _revealed_hitboxes.get(hitbox, {})
	var label: Label3D = entry.get("label") as Label3D
	var now: int = Time.get_ticks_msec()
	var through_walls_active: bool = (
		bool(entry.get("through_walls", false))
		and int(entry.get("expires_at", 0)) > now
	)
	if not is_instance_valid(label):
		label = Label3D.new()
		label.text = "WEAKPOINT"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 24
		label.position = Vector3.UP * 0.2
		hitbox.add_child(label)
	label.no_depth_test = through_walls or through_walls_active
	_revealed_hitboxes[hitbox] = {
		"label": label,
		"expires_at": maxi(int(entry.get("expires_at", 0)), now + duration_msec),
		"through_walls": through_walls or through_walls_active,
	}


func _tick_reveals() -> void:
	var now: int = Time.get_ticks_msec()
	for hitbox: EnemyHitbox in _revealed_hitboxes.keys():
		if not is_instance_valid(hitbox):
			_revealed_hitboxes.erase(hitbox)
			continue
		var entry: Dictionary = _revealed_hitboxes[hitbox]
		if int(entry.get("expires_at", 0)) <= now:
			var label: Label3D = entry.get("label") as Label3D
			if is_instance_valid(label):
				label.queue_free()
			_revealed_hitboxes.erase(hitbox)


func _clear_revealed_hitboxes() -> void:
	for entry: Dictionary in _revealed_hitboxes.values():
		var label: Label3D = entry.get("label") as Label3D
		if is_instance_valid(label):
			label.queue_free()
	_revealed_hitboxes.clear()


func _reset_weapon_modifiers() -> void:
	if ctx == null or not is_instance_valid(ctx.player):
		return
	var controller: WeaponController = ctx.player.weapon_controller
	if controller == null:
		return
	if slot_index == 1:
		controller.high_priestess_spread_multiplier = 1.0
		controller.high_priestess_sway_multiplier = 1.0
	elif slot_index == 2:
		controller.high_priestess_penetration_armed = false
		controller.high_priestess_penetration_bonus = 0.0
		controller.high_priestess_damage_multiplier = 1.0


func _find_head_hitbox(enemy: BaseEnemy) -> EnemyHitbox:
	for node: Node in enemy.find_children("*", "EnemyHitbox", true, false):
		var hitbox: EnemyHitbox = node as EnemyHitbox
		if hitbox != null and hitbox.is_head:
			return hitbox
	return null


func _is_in_camera_view(world_position: Vector3) -> bool:
	var camera: Camera3D = ctx.player.get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(world_position):
		return false
	return camera.get_viewport().get_visible_rect().has_point(
		camera.unproject_position(world_position)
	)
