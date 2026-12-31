class_name PlayerController extends CharacterBody3D


@export var debug: bool = false
@export_category("References")
@export var camera : CameraController
@export var state_chart : StateChart
@export var weapon_controller: WeaponController
@export var standing_col: CollisionShape3D
@export var crouching_col: CollisionShape3D
@export var crouch_check: ShapeCast3D
@export var interaction_raycast: RayCast3D
@export var cam_effects: CamEffects
@export var grab_controller: GrabController
@export var step_handler: StepHandlerComponent
@export var prone_col: CollisionShape3D
@export var prone_check: ShapeCast3D
@export var prone_dive: ProneDiveComponent

@export_category("Movement")
# @export var speed: float = 0.1
@export var default_speed: float = 0.1
@export_range(0.0, 2.0, 0.01) var sprint_speed: float = 0.45
@export var crouch_speed: float = -5.0
@export var acceleration: float = 10.0
@export var deceleration: float = 10.0

@export_category("Jumping")
@export var jump_velocity: float = 4.5
@export var fall_velocity_threshold: float = -5.0
@export var fall_damage_multiplier: float = 2.0

@export_category("Sliding")
@export var base_slide_duration: float = 1.0
@export var base_slide_power: float = 10.0
@export var slide_cooldown: float = 1.0
@export var min_slide_momentum: float = 4.0
@export var max_slide_momentum: float = 12.0

@export_category("Settings")
@export var isToggleCrouch: bool = false
@export var isToggleSprint: bool = false

@onready var health_component: HealthComponent = get_node("HealthComponent")
@onready var player_stats: PlayerStats = get_node_or_null("PlayerStats")
@onready var weapon_mount: Node = get_node_or_null("Component/WeaponMount")

var _input_dir: Vector2 = Vector2.ZERO
var _movement_velocity: Vector3 = Vector3.ZERO
var sprint_modifier: float = 0.0
var speed : float = 0.0
var crouch_modifier: float = 0.0
var _slide_direction: Vector3 = Vector3.ZERO
var slide_modifier: float = 0.0
var _current_slide_cooldown: float = 0.0
var _current_max_velocity: float = 0.0
var current_fall_velocity: float = 0.0
var previous_velocity: Vector3 = Vector3.ZERO
var current_player_rotation: float = 0.0
var impact_velocity: float = 0.0
var on_airbone_time: float = 0.0

var current_slide_duration: float = 0.0
var current_slide_power: float = 0.0

# stamina system just for visual purposes
var _player_current_tiredness: float = 0
var _player_max_tiredness: float = 100

# settings
var is_crouching: bool = false
var is_sprinting: bool = false
var is_sliding: bool = false
var is_prone: bool = false
var is_diving: bool = false
var _dive_fall_grace: float = 0.0

var _is_holding_drop: bool = false
var _drop_hold_time: float = 0.0
var _hold_item_mass: float = 0.0
const THROW_HOLD_THRESHOLD: float = 0.5 # Time in seconds to hold the drop button before throwing
var _burst_velocity: Vector3 = Vector3.ZERO
var _burst_duration: float = 0.0
var _burst_time_left: float = 0.0

func _ready() -> void:
	if prone_dive == null:
		prone_dive = get_node_or_null("Component/ProneDive") as ProneDiveComponent
	if player_stats:
		player_stats.stats_changed.connect(_on_player_stats_changed)
		_on_player_stats_changed(player_stats.stats)
	health_component.damage_taken.connect(_on_damage_taken)
	health_component.damage_received.connect(_on_damage_received)
	health_component.armor_broken.connect(_on_armor_broken)
	if prone_dive:
		prone_dive.player = self
		prone_dive.stats = player_stats
		prone_dive.dive_started.connect(_on_dive_started)
	var bullet_time := get_node_or_null("Component/BulletTime") as BulletTime
	if bullet_time != null:
		bullet_time.activated.connect(_on_bullet_time_activated)
		bullet_time.deactivated.connect(_on_bullet_time_deactivated)
	_initialize_ui()

func _on_health_component_health_changed(new_health: float, max_health: float) -> void:
	print("Health changed: ", new_health, " / ", max_health)
	EventBus.player_health_changed.emit(new_health, max_health)

func _on_damage_taken(damage_amount: float) -> void:
	EventBus.player_damage_taken.emit(damage_amount)

func _on_damage_received(info: DamageInfo, applied_damage: float) -> void:
	if cam_effects:
		var resolver: PlayerBuildResolver = get_tree().get_first_node_in_group(
			&"player_build_resolver"
		) as PlayerBuildResolver
		if resolver != null and resolver.has_card_in_slot(0, &"DECK_08"):
			return
		if (
			resolver != null
			and resolver.has_card_in_slot(1, &"DECK_04")
			and weapon_mount is WeaponMount
			and (weapon_mount as WeaponMount).is_mounted()
		):
			return
		var attacker: Node3D = info.attacker as Node3D
		cam_effects.add_damage_impact(applied_damage, attacker)

func _on_armor_broken(info: DamageInfo) -> void:
	EventBus.on_armor_broken.emit(self, info.attacker)

func _on_dive_started(_direction: Vector3) -> void:
	EventBus.on_dive_or_slide.emit(self)

func _on_bullet_time_activated() -> void:
	EventBus.on_bullet_time_toggled.emit(self, true)

func _on_bullet_time_deactivated() -> void:
	EventBus.on_bullet_time_toggled.emit(self, false)


func _on_health_component_armor_changed(new_armor: float, max_armor: float) -> void:
	print("Armor changed: ", new_armor, " / ", max_armor)
	EventBus.player_armor_changed.emit(new_armor, max_armor)

func _on_player_stats_changed(stats: Dictionary) -> void:
	_player_max_tiredness = maxf(0.0, float(stats.get("stamina_pool", 100.0)))
	_player_current_tiredness = minf(_player_current_tiredness, _player_max_tiredness)

func _initialize_ui() -> void:
	await get_tree().process_frame
	EventBus.player_health_changed.emit(health_component.current_health, health_component.max_health)
	EventBus.player_armor_changed.emit(health_component.current_armor, health_component.armor_value)

func _physics_process(delta: float) -> void:
	delta = PlayerTime.move(delta)

#region Physics Process
	previous_velocity = velocity
	# var acceleration = 
	# var deceleration = speed * delta
	
	# player dirrection

	if _is_holding_drop and grab_controller.held_object:
		_drop_hold_time += delta
		if _drop_hold_time >= THROW_HOLD_THRESHOLD:
			grab_controller.try_throw()
			_is_holding_drop = false

	if _current_slide_cooldown > 0.0:
		_current_slide_cooldown -= delta

	if is_diving and prone_dive:
		_dive_fall_grace = prone_dive.fall_damage_grace
	elif _dive_fall_grace > 0.0:
		_dive_fall_grace -= delta
	
	if not is_on_floor():
		var gravity_scale: float = 1.0
		if is_diving and prone_dive:
			gravity_scale = prone_dive.dive_gravity_scale
		velocity += get_gravity() * delta * gravity_scale
		on_airbone_time += delta
		# Sprinting is grounded movement only. Clear the modifier immediately
		# so jumping or walking off a ledge cannot preserve sprint speed.
		if is_sprinting:
			sprint_modifier = 0.0
			is_sprinting = false
	else:
		on_airbone_time = 0.0
	
	if grab_controller:
		if grab_controller.held_object:
			_hold_item_mass = grab_controller.object_weight * -1.0
		else:
			_hold_item_mass = 0.0


	var carry_penalty_scale: float = 0.25 if player_stats and player_stats.has_flag("carry_swiftness") else 0.5
	var speed_modifier: float = sprint_modifier + crouch_modifier + (_hold_item_mass * carry_penalty_scale)
	var movement_multiplier: float = player_stats.get_stat("movement_speed", 1.0) if player_stats else 1.0
	var raw_speed: float = (default_speed + speed_modifier + slide_modifier) * movement_multiplier
	speed = maxf(0.5, raw_speed)
	# prone crawls slower than the crouch floor above, so it gets its own value
	if is_prone and prone_dive:
		speed = prone_dive.get_prone_speed() * movement_multiplier

	_input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var current_velocity = Vector2(_movement_velocity.x, _movement_velocity.z)
	var direction: Vector3
	var diving: bool = is_diving and prone_dive != null
	if is_sliding:
		direction = _slide_direction
	elif diving:
		# the dive owns horizontal movement, WASD only steers it (see ProneDiveComponent)
		direction = Vector3.ZERO
	else:
		direction = (transform.basis * Vector3(_input_dir.x, 0, _input_dir.y)).normalized()

	current_player_rotation = _input_dir.angle()

	if diving:
		current_velocity = Vector2.ZERO
	elif direction != Vector3.ZERO:
		current_velocity = lerp(current_velocity, Vector2(direction.x, direction.z)* speed, acceleration * delta)

	else:
		current_velocity = current_velocity.move_toward(Vector2.ZERO, deceleration * delta)

	var is_moving:bool = direction != Vector3.ZERO
	if player_stats:
		player_stats.set_action_state(is_sprinting, is_sliding, is_diving and not is_on_floor())
		var bullet_time := get_node_or_null("Component/BulletTime") as BulletTime
		var is_weapon_mounted: bool = (
			bool(weapon_mount.call("is_mounted"))
			if weapon_mount != null and weapon_mount.has_method("is_mounted")
			else false
		)
		player_stats.set_combat_state(
			weapon_controller != null and weapon_controller.is_aiming,
			is_weapon_mounted,
			bullet_time != null and bullet_time.is_active()
		)
	_handle_tiredness(delta, is_moving)

	_movement_velocity = Vector3(current_velocity.x, velocity.y, current_velocity.y)

	velocity = _movement_velocity
	if prone_dive:
		# dive / landing-slide momentum is added on top, never fed back into _movement_velocity
		var extra: Vector3 = prone_dive.get_extra_velocity(delta)
		velocity.x += extra.x
		velocity.z += extra.z
	var burst: Vector3 = _consume_burst(delta)
	velocity.x += burst.x
	velocity.z += burst.z
	var y_velocity_before_on_floor = velocity.y
	

	# get max velocity for debugging purposes
	if _movement_velocity.length() > _current_max_velocity:
		_current_max_velocity = _movement_velocity.length()


	var was_on_floor: bool = is_on_floor()
	var move_factor: float = PlayerTime.move_factor()
	velocity *= move_factor
	move_and_slide()
	velocity /= move_factor

	if is_on_floor() and y_velocity_before_on_floor < 0.0:
		impact_velocity = y_velocity_before_on_floor
		if not was_on_floor and cam_effects:
			cam_effects.add_landing_kick(absf(y_velocity_before_on_floor))

	for i in get_slide_collision_count():
		var collision = get_slide_collision(i)
		var collider = collision.get_collider()
		if is_on_floor() and (not is_sliding or on_airbone_time >= 0.0) and collider is not RigidBody3D:
			if step_handler != null:
				step_handler.handle_step_climbing()




func _handle_tiredness(delta: float, is_moving: bool) -> void:
	var rate: float = 0.0

	if is_moving:
		if is_sprinting:
			rate = 25.0 * _stamina_drain_multiplier() # Tires out very fast while sprinting
		elif is_crouching:
			rate = -5.0 * _stamina_recovery_multiplier() # Slowly recovers while crouch-walking (tactical!)
		else:
			rate = 5.0 * _stamina_drain_multiplier() # Normal walking slowly increases tiredness
	else:
		if is_crouching and not is_sprinting and not is_sliding:
			rate = -20.0 * _stamina_recovery_multiplier() # Rapid recovery while idle and crouched
		else:
			rate = -10.0 * _stamina_recovery_multiplier() # Normal recovery while idle and standing
	# Apply the rate and clamp it between 0 and Max
	_player_current_tiredness += rate * delta
	_player_current_tiredness = clamp(_player_current_tiredness, 0.0, _player_max_tiredness)

func _stamina_drain_multiplier() -> float:
	var multiplier: float = player_stats.get_stat("stamina_drain_multiplier", 1.0) if player_stats else 1.0
	return multiplier

func _stamina_recovery_multiplier() -> float:
	return player_stats.get_stat("stamina_recovery_multiplier", 1.0) if player_stats else 1.0

func increase_tiredness(amount: float) -> void:
	_player_current_tiredness += amount
	_player_current_tiredness = clamp(_player_current_tiredness, 0.0, _player_max_tiredness)
#endregion


#region Movement Functions
func get_input_dir() -> Vector2:
	return _input_dir


func update_rotation(rotation_input) -> void:
	global_transform.basis = Basis.from_euler(rotation_input)

func sprint() -> void:
	if not is_on_floor() or is_prone or is_diving:
		walk()
		return
	sprint_modifier = default_speed * sprint_speed
	is_sprinting = true
	if debug:
		print("Changed sprint modifier to: ", sprint_modifier)

func walk() -> void:
	sprint_modifier = 0.0
	is_sprinting = false
	if debug:
		print("Changed sprint modifier to: ", sprint_modifier)

func stand() -> void:
	crouch_modifier = 0.0
	if standing_col:
		standing_col.disabled = false
	if crouching_col:
		crouching_col.disabled = true
	if prone_col:
		prone_col.disabled = true
	is_prone = false
	if debug:
		print("Changed crouch modifier to: ", crouch_modifier)
	is_crouching = false

func crouch() -> void:
	crouch_modifier = crouch_speed
	is_sprinting = false
	if crouching_col:
		crouching_col.disabled = false
	if standing_col:
		standing_col.disabled = true
	if prone_col:
		prone_col.disabled = true
	is_prone = false
	
	if debug:
		print("Changed crouch modifier to: ", crouch_modifier)
	is_crouching = true

func can_jump() -> bool:
	return is_on_floor() and not is_prone and not is_diving

func jump() -> void:
	if not can_jump():
		return
	walk()
	velocity.y = jump_velocity

func add_burst(direction: Vector3, speed: float, duration: float) -> void:
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.0001 or speed <= 0.0 or duration <= 0.0:
		return
	_burst_velocity = flat.normalized() * speed
	_burst_duration = duration
	_burst_time_left = duration


func is_bursting() -> bool:
	return _burst_time_left > 0.0


func _consume_burst(delta: float) -> Vector3:
	if _burst_time_left <= 0.0:
		return Vector3.ZERO
	_burst_time_left = maxf(_burst_time_left - delta, 0.0)
	return _burst_velocity * (_burst_time_left / maxf(_burst_duration, 0.001))
#endregion

#region Prone / Dive
## Single entry point for the prone key. Dives when the dive rules allow it, otherwise goes prone.
func request_prone() -> void:
	if is_prone or is_diving or state_chart == null:
		return
	if prone_dive and prone_dive.can_dive():
		state_chart.send_event("onDiving")
	elif is_on_floor():
		state_chart.send_event("onProne")

func prone() -> void:
	crouch_modifier = 0.0
	slide_modifier = 0.0
	sprint_modifier = 0.0
	is_sprinting = false
	if standing_col:
		standing_col.disabled = true
	if crouching_col:
		crouching_col.disabled = true
	if prone_col:
		prone_col.disabled = false
	is_prone = true
	# is_crouching stays true on purpose: the weapon animator and tiredness already key off it
	is_crouching = true

func start_dive() -> void:
	prone()
	is_diving = true
	if prone_dive:
		prone_dive.begin_dive()

func end_dive() -> void:
	is_diving = false
	if prone_dive:
		prone_dive.end_dive()

func can_leave_prone_to_crouch() -> bool:
	return prone_check == null or not prone_check.is_colliding()

func can_stand_from_prone() -> bool:
	return (
		can_leave_prone_to_crouch()
		and (crouch_check == null or not crouch_check.is_colliding())
	)
#endregion

#region Slide

func start_slide() -> void:
	is_sliding = true
	EventBus.on_dive_or_slide.emit(self)
	is_sprinting = false
	_slide_direction = Vector3(velocity.x, 0, velocity.z).normalized()
	if standing_col:
		standing_col.disabled = true
	if crouching_col:
		crouching_col.disabled = false
	if prone_col:
		prone_col.disabled = true
	is_prone = false
	disable_movement() # Ensure WASD is locked as previously discussed
	
	# Calculate the momentum multiplier
	var horizontal_speed = Vector2(velocity.x, velocity.z).length()
	horizontal_speed = clampf(horizontal_speed, min_slide_momentum, max_slide_momentum)
	
	var momentum_multiplier = horizontal_speed / min_slide_momentum
	
	# Generate this specific slide's stats based on the multiplier
	current_slide_duration = base_slide_duration * momentum_multiplier
	current_slide_power = base_slide_power * momentum_multiplier
	
	slide_modifier = current_slide_power

	
func can_slide() -> bool:
	if is_prone or is_diving:
		return false
	if _current_slide_cooldown > 0.0:
		return false
	if not is_on_floor():
		return false
	# check momentum
	var horizontal_velocity = Vector2(velocity.x, velocity.z)
	if horizontal_velocity.length() < min_slide_momentum:
		return false
	return true

func end_slide() -> void:
	is_sliding = false
	if player_stats:
		player_stats.notify_slide_or_vault()
	if standing_col:
		standing_col.disabled = false
	if crouching_col:
		crouching_col.disabled = true
	_slide_direction = Vector3.ZERO
	_current_slide_cooldown = 0.0 if player_stats and player_stats.has_flag("slide_no_cooldown") else slide_cooldown
	slide_modifier = 0.0
#endregion

#region Fall logic
func check_fall_speed() -> bool:
	if current_fall_velocity < fall_velocity_threshold:
		current_fall_velocity = 0.0
		return true
	else:
		current_fall_velocity = velocity.y
		return false

# fall damage calculation based on the current fall velocity
func calculate_fall_damage() -> float:
	var damage: float = 0.0
	if player_stats and player_stats.has_flag("fool_no_fall_damage"):
		return damage
	if impact_velocity < fall_velocity_threshold:
		damage = abs(impact_velocity) * fall_damage_multiplier
		if player_stats:
			damage *= player_stats.get_stat("fall_damage_scale", 1.0)
		if prone_dive and _dive_fall_grace > 0.0:
			damage *= prone_dive.get_fall_damage_scale()
	return damage

func apply_fall_damage() -> void:
	var damage_amount = calculate_fall_damage()

	if damage_amount > 0.0:
		# var health_component = get_node_or_null("HealthComponent")
		if health_component:
			health_component.take_damage(damage_amount)

func take_damage(amount: float, source: Node3D = null, is_headshot: bool = false, is_crit: bool = false, penetration: float = 0.0) -> void:
	if health_component:
		health_component.take_damage(amount, source, is_headshot, is_crit, penetration)

#endregion

func disable_movement() -> void:
	_input_dir = Vector2.ZERO

func enable_movement() -> void:
	_input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")

func _on_aiming_state_state_entered() -> void:
	pass # Replace with function body.

#func _on_player_dead() -> void:
	## Disable player input and movement
	#disable_movement()
	#if weapon_controller != null and weapon_controller.melee != null:
		#weapon_controller.melee.cancel()
	#var bullet_time: BulletTime = get_node_or_null("Component/BulletTime") as BulletTime
	#if bullet_time != null:
		#bullet_time.cancel_immediately()


#region Debugging
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
		var build_resolver := get_tree().get_first_node_in_group(
			&"player_build_resolver"
		) as PlayerBuildResolver
		if build_resolver != null:
			build_resolver.activate_signature(self)
			get_viewport().set_input_as_handled()
		return

	var _enable_input = true
	# shoot ur self debug
	# var health_component = get_node_or_null("HealthComponent")
	if _enable_input and event.is_action_pressed("test1"):
		# disable player input and movement and free the mouse cursor
		_enable_input = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif not _enable_input and event.is_action_pressed("test1"):
		_enable_input = true
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)

	if event.is_action_pressed("action_use"):
		if interaction_raycast:
			interaction_raycast.force_raycast_update()
			interaction_raycast.interact()
		if grab_controller:
			grab_controller.try_grab()

	if event.is_action_pressed("action_drop"):
		_is_holding_drop = true
		_drop_hold_time = 0.0

	if event.is_action_released("action_drop"):
		if grab_controller:
			if _is_holding_drop and grab_controller.held_object:
				grab_controller.try_drop()
		_is_holding_drop = false
