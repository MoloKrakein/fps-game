class_name BaseEnemy
extends CharacterBody3D
## Shared enemy brain: perception, squad-driven movement, cover / flank / shoot behaviour,
## traversal (stairs, vaulting, nav-link jumps) and death handling.
##
## The squad coordinator (EnemySquadCoordinator) decides WHAT each enemy should do through a
## SquadOrder: shoot (holds an attack token), wait in cover, or flank. This script decides HOW:
## path following, arriving, facing, aiming with inaccuracy, bursts, giving up.
##
## Derived enemies only add presentation (animation, ragdoll, hit reactions) by overriding the
## virtual hooks in the "Hooks" region. Expected child nodes: HealthComponent, StateChart,
## NavigationAgent3D, EnemyShootComponent. Optional: TriggerableComponent, BodyKicker.
##
## State chart events used: toIdle, toFollow, toAttack, toAirborne, toDead.
## Follow = move to / hold the squad slot, Attack = stand and shoot.

enum TraversalState {
	GROUND,
	AIRBORNE,
	VAULTING,
}

@export var enemy_groups: Array[String] = ["normal_enemies"]

@export_group("Faction")
@export var faction: Factions.Id = Factions.Id.ENEMY_A
## Every Nth enemy keeps favouring the player while rivals are around.
@export var player_hunter_every: int = 4

@export_group("Movement")
@export var follow_speed: float = 6.0
@export var acceleration: float = 12.0
@export var deceleration: float = 10.0
@export var turn_speed_moving: float = 8.0
@export var turn_speed_aiming: float = 14.0
## Horizontal distance at which a slot counts as reached.
@export var arrive_tolerance: float = 1.0
## Slow down inside this distance of the slot.
@export var arrive_slow_radius: float = 2.5
## Seconds of not moving while wanting to move before the slot is considered unreachable.
@export var stuck_time: float = 1.0
@export var gravity: float = 20.0
@export var max_step_up: float = 1.0
@export var max_step_down: float = 1.0
@export var gap_jump_speed: float = 8.0
@export var vault_height: float = 1.5
@export var vault_distance: float = 1.5
@export var vault_duration: float = 0.45
@export var vault_obstacle_check_distance: float = 0.75

@export_group("Perception")
@export var vision_origin: Node3D
@export_range(1.0, 180.0, 1.0) var vision_angle: float = 110.0
@export var vision_range: float = 24.0
## Inside this radius the target is noticed even from behind (still needs a clear line).
@export var awareness_radius: float = 6.0
@export var target_aim_height: float = 1.0
## Seconds without sight before an attacking enemy stops shooting and moves.
@export var lost_target_memory: float = 1.5
## Seconds without sight before an engaged enemy gives up and goes back to idle.
@export var give_up_time: float = 20.0
@export var perception_interval: float = 0.15
@export_flags_3d_physics var vision_collision_mask: int = 3

@export_group("Combat")
@export var attack_range: float = 10.0
## Shooting positions are never closer to the target than this.
@export var min_attack_range: float = 4.0
@export var attack_reach_tolerance: float = 1.5
@export var burst_min_shots: int = 3
@export var burst_max_shots: int = 5
@export var burst_pause_min: float = 0.25
@export var burst_pause_max: float = 0.7
## Weapon spread is multiplied by this when the enemy starts aiming, easing to 1.0 over `aim_settle_time`.
## (Applied through BaseShootingComponent.external_accuracy_multiplier.)
@export var aim_start_multiplier: float = 2.0
@export var aim_settle_time: float = 0.8
## Extra spread against a target moving at 8 m/s or more (scales with its speed).
@export var target_movement_penalty: float = 0.5
## Allies this close are alerted when this enemy first engages.
@export var alert_share_radius: float = 30.0

@export_group("Explosion reaction")
## Velocity change (m/s) per unit of explosion impulse.
@export var knockback_scale: float = 0.3
@export var max_knockback_speed: float = 14.0
## Seconds of stagger per m/s of launch speed.
@export var stagger_per_speed: float = 0.12
@export var max_stagger_time: float = 1.6
@export var knockback_friction: float = 9.0

@export_group("Morale")
## Morale / eagerness driven by health, shock, nearby allies and personality. See EnemyMoraleComponent.
@export var morale_enabled: bool = true
## Optional: add an EnemyMoraleComponent to the scene to tune one enemy. Created at runtime if empty.
@export var morale: EnemyMoraleComponent

@export_group("Hitboxes")
## Layers the enemy's hitbox bones are on. Shots that land on the capsule are re-cast against these.
@export_flags_3d_physics var hitbox_collision_mask: int = 8

@export_group("Debug")
## Shows a floating label with the enemy's role, sight, ammo and firing permission.
@export var debug_ai: bool = false

@onready var health_component: HealthComponent = $HealthComponent
@onready var state_chart: StateChart = $StateChart
@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
@onready var enemy_shoot_component: EnemyShootingComponent = $EnemyShootComponent
@onready var triggerable_component: TriggerableComponent = get_node_or_null("TriggerableComponent") as TriggerableComponent
@onready var body_kicker: Area3D = get_node_or_null("BodyKicker") as Area3D

var target: Node3D
static var _spawn_count: int = 0
var _is_player_hunter: bool = false
var _target_timer: float = 0.0
var _last_attacker: Node3D
var _last_attacked_at: float = -100.0
var squad_coordinator: EnemySquadCoordinator
var order: SquadOrder = SquadOrder.new()
var _debug_label: Label3D
var _last_damage_attacker: Node

var is_dead: bool = false
var _bullet_time_pinned: bool = false
var _process_mode_before_bullet_time_pin: Node.ProcessMode = Node.PROCESS_MODE_INHERIT
## True once the enemy noticed the player (or was alerted) and until it gives up.
var is_engaged: bool = false
var traversal_state: TraversalState = TraversalState.GROUND
var _stagger_timer: float = 0.0

# Perception
var target_visible: bool = false
var time_since_seen: float = INF
var last_known_target_position: Vector3 = Vector3.ZERO
var _perception_timer: float = 0.0
var _target_search_timer: float = 0.0

# Shooting
var burst_shots_remaining: int = 0
var burst_pause_timer: float = 0.0
var aim_time: float = 0.0
var _ally_in_line_of_fire: bool = false
var _blocked_shot_timer: float = 0.0

# Movement
var previous_velocity: Vector3
var _stuck_timer: float = 0.0
var _backoff_point: Vector3 = Vector3.INF
var _backoff_timer: float = 0.0
var _last_nav_target: Vector3 = Vector3.INF

# Vaulting
var vault_tween: Tween
var vault_start_position: Vector3
var vault_end_position: Vector3


#region Lifecycle

func _ready() -> void:
	for group in enemy_groups:
		add_to_group(group)

	add_to_group(&"combatants")
	_is_player_hunter = _spawn_count % maxi(player_hunter_every, 1) == 0
	_spawn_count += 1
	_target_timer = randf() * 0.5
	target = get_tree().get_first_node_in_group("player")
	squad_coordinator = _get_or_create_squad_coordinator()
	squad_coordinator.register_enemy(self)

	health_component.died.connect(_on_died)
	health_component.damage_received.connect(_on_damage_received)
	health_component.armor_broken.connect(_on_armor_broken)
	navigation_agent.velocity_computed.connect(_on_velocity_computed)
	navigation_agent.target_desired_distance = arrive_tolerance * 0.8
	_setup_morale()

	burst_shots_remaining = randi_range(burst_min_shots, burst_max_shots)
	# Spread the work of different enemies over different frames.
	_perception_timer = randf() * perception_interval


func _physics_process(delta: float) -> void:
	_update_perception(delta)
	_reload_if_empty()
	_update_debug_label()

	if _stagger_timer > 0.0:
		_stagger_timer = maxf(_stagger_timer - delta, 0.0)
		if is_on_floor():
			var slide: Vector2 = Vector2(velocity.x, velocity.z).move_toward(Vector2.ZERO, knockback_friction * delta)
			velocity.x = slide.x
			velocity.z = slide.y

	if traversal_state == TraversalState.VAULTING:
		velocity = Vector3.ZERO
		_update_animation()
		return

	if not is_on_floor():
		velocity.y -= gravity * delta

	# If stair stepping handled the movement, we don't need to move_and_slide
	var handled_stairs: bool = _try_stair_stepping(Vector3(velocity.x, 0.0, velocity.z) * delta)
	if not handled_stairs:
		if not _try_begin_vault():
			move_and_slide()

	_update_animation()


func _exit_tree() -> void:
	if is_instance_valid(squad_coordinator):
		squad_coordinator.unregister_enemy(self)

#endregion


#region Hooks (override in derived enemies)

## True while the enemy cannot act (hit reaction, dead). The squad skips such enemies.
func is_incapacitated() -> bool:
	return is_dead or _stagger_timer > 0.0

func _on_idle(_delta: float) -> void:
	pass

## Called every frame in the Follow and Attack states.
func _on_combat_state(_delta: float) -> void:
	pass

func _update_animation() -> void:
	pass

func _on_death_started() -> void:
	pass

## Turn the body into a ragdoll here.
func _on_death_ragdoll() -> void:
	pass

#endregion


#region Perception and alerting

func _update_perception(delta: float) -> void:
	time_since_seen += delta
	if is_dead:
		return

	_target_timer -= delta
	if _target_timer <= 0.0 or (target is BaseEnemy and (target as BaseEnemy).is_dead):
		_target_timer = 0.5 + randf() * 0.1
		_select_target()

	if not is_instance_valid(target):
		_target_search_timer -= delta
		if _target_search_timer <= 0.0:
			_target_search_timer = 1.0
			target = get_tree().get_first_node_in_group("player")
		target_visible = false
		return

	_perception_timer -= delta
	if _perception_timer > 0.0:
		return
	_perception_timer = perception_interval + randf() * 0.05

	target_visible = _can_see_target()
	_ally_in_line_of_fire = target_visible and _is_ally_in_line_of_fire()
	if target_visible:
		time_since_seen = 0.0
		last_known_target_position = target.global_position
		engage()
		if _ensure_squad_coordinator():
			squad_coordinator.request_attack_token(self)


## Threat hierarchy: whoever is hurting me, then the player, then a visible rival.
## Only the best candidates get a raycast.
func _select_target() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var player: Node3D = get_tree().get_first_node_in_group(&"player") as Node3D
	var current: Node3D = target if is_instance_valid(target) else null
	if current is BaseEnemy and (current as BaseEnemy).is_dead:
		current = null

	var ranked: Array = []
	var has_rivals: bool = false
	for node: Node in get_tree().get_nodes_in_group(&"combatants"):
		var rival: BaseEnemy = node as BaseEnemy
		if rival == null or rival.is_dead or not Factions.are_hostile(faction, rival.faction):
			continue
		if global_position.distance_to(rival.global_position) > maxf(vision_range, 40.0):
			continue
		has_rivals = true
		ranked.append([_threat_score(rival, current, now), rival])
	if player != null and Factions.are_hostile(faction, Factions.Id.PLAYER):
		var score: float = _threat_score(player, current, now) + 10.0
		if _is_player_hunter and has_rivals:
			score += 30.0
		ranked.append([score, player])
	# No rivals around: nothing to choose between, so skip the raycasts.
	if not has_rivals and current == player and player != null:
		return
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])

	var checks: int = 3
	for entry: Array in ranked:
		var candidate: Node3D = entry[1]
		var attacking_me: bool = candidate == _last_attacker and now - _last_attacked_at < 3.0
		if attacking_me or _can_see(candidate):
			if candidate != current:
				_switch_target(candidate)
			return
		checks -= 1
		if checks <= 0:
			break

	# Nothing better in sight. Drop a dead or no longer hostile target.
	if current == null or not Factions.are_hostile(faction, Factions.of(current)):
		target = player if Factions.are_hostile(faction, Factions.Id.PLAYER) else null
		target_visible = false
		time_since_seen = 4.0
		last_known_target_position = global_position


func _threat_score(candidate: Node3D, current: Node3D, now: float) -> float:
	var score: float = 40.0 - global_position.distance_to(candidate.global_position)
	if candidate == _last_attacker and now - _last_attacked_at < 3.0:
		score += 25.0
	if candidate == current:
		score += 8.0 # Stickiness, so targets do not flip back and forth.
	return score


func _switch_target(new_target: Node3D) -> void:
	target = new_target
	target_visible = false
	time_since_seen = 1.0
	last_known_target_position = new_target.global_position
	aim_time = 0.0
	_backoff_point = Vector3.INF
	_perception_timer = 0.0


## Starts fighting and wakes up nearby allies.
func engage() -> void:
	if is_dead or is_engaged:
		return
	is_engaged = true
	_emit_sound_event(&"enemy_alert", global_position)
	reset_navigation()
	state_chart.send_event("toFollow")
	if _ensure_squad_coordinator() and is_instance_valid(target):
		squad_coordinator.alert_nearby(self, target.global_position, alert_share_radius)


## An ally spotted the target: start fighting without having seen it ourselves.
func receive_alert(alert_position: Vector3, new_target: Node3D) -> void:
	if is_dead or is_engaged:
		return
	if is_instance_valid(new_target):
		target = new_target
	last_known_target_position = alert_position
	time_since_seen = 2.0
	is_engaged = true
	_emit_sound_event(&"enemy_alert_received", global_position)
	reset_navigation()
	_ensure_squad_coordinator()
	state_chart.send_event("toFollow")


## Something else (a trigger, a level script) may have pushed us into Follow/Attack directly.
## Make sure the squad knows about us in that case.
func _ensure_engaged() -> void:
	if not is_engaged:
		is_engaged = true


func disengage() -> void:
	is_engaged = false
	target_visible = false
	order.clear()
	burst_pause_timer = 0.0
	aim_time = 0.0
	reset_navigation()
	state_chart.send_event("toIdle")


func _can_see_target() -> bool:
	return _can_see(target)


func _can_see(who: Node3D) -> bool:
	if not is_instance_valid(who):
		return false

	var origin: Node3D = _get_vision_origin()
	var target_position: Vector3 = _get_aim_position_of(who)
	var to_target: Vector3 = target_position - origin.global_position
	var distance_to_target: float = to_target.length()
	if distance_to_target <= 0.001 or distance_to_target > vision_range:
		return false

	# Vision cone uses the body's facing (the model looks along +Z), not the origin's basis, so it
	# also works when the origin is a bone.
	if distance_to_target > awareness_radius:
		var flat_to_target: Vector3 = Vector3(to_target.x, 0.0, to_target.z)
		if flat_to_target.length_squared() > 0.0001:
			var facing: Vector3 = global_basis.z
			facing.y = 0.0
			var direction_dot: float = clampf(facing.normalized().dot(flat_to_target.normalized()), -1.0, 1.0)
			if rad_to_deg(acos(direction_dot)) > vision_angle * 0.5:
				return false

	var perception_mask: int = vision_collision_mask
	if who is CollisionObject3D:
		perception_mask |= (who as CollisionObject3D).collision_layer
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin.global_position,
		target_position,
		perception_mask
	)
	if enemy_shoot_component != null:
		query.exclude = enemy_shoot_component._get_ray_exclusions()
	else:
		query.exclude = [get_rid()]
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return false

	var collider: Object = result.get("collider") as Object
	return collider == who or (collider is Node3D and who.is_ancestor_of(collider as Node3D))


func _get_vision_origin() -> Node3D:
	if is_instance_valid(vision_origin):
		return vision_origin
	if is_instance_valid(enemy_shoot_component.shoot_position):
		return enemy_shoot_component.shoot_position
	return self


func _get_target_aim_position() -> Vector3:
	return _get_aim_position_of(target) if target != null else Vector3.ZERO


func _get_aim_position_of(who: Node3D) -> Vector3:
	var crouching_variant: Variant = who.get(&"is_crouching")
	if crouching_variant is bool and crouching_variant:
		var crouching_shape_variant: Variant = who.get(&"crouching_col")
		if crouching_shape_variant is CollisionShape3D:
			var crouching_shape: CollisionShape3D = crouching_shape_variant as CollisionShape3D
			return crouching_shape.global_position
		return who.global_position + Vector3.UP * 0.1
	return who.global_position + Vector3.UP * target_aim_height


func _on_detection_range_body_entered(body: Node3D) -> void:
	if body.is_in_group("player") and not is_dead and not is_engaged and Factions.are_hostile(faction, Factions.Id.PLAYER):
		target = body
		if _can_see_target():
			time_since_seen = 0.0
			last_known_target_position = target.global_position
			engage()


func on_triggered() -> void:
	if is_dead or not is_instance_valid(target):
		return
	time_since_seen = 0.0
	last_known_target_position = target.global_position
	engage()


## Called by trigger volumes / scripted events.
func on_trigger(player: Node3D) -> void:
	if is_dead:
		return
	target = player
	time_since_seen = 0.0
	last_known_target_position = player.global_position
	if is_engaged:
		state_chart.send_event("toFollow")
	else:
		engage()


func get_targetname() -> String:
	return triggerable_component.targetname if triggerable_component else ""

#endregion


#region Squad queries (used by the coordinator)

## True while the target is visible, or was a moment ago (avoids flickering on partial cover).
func has_recent_sight(max_age: float = 0.5) -> bool:
	return target_visible or time_since_seen <= max_age


func is_reloading() -> bool:
	return enemy_shoot_component != null and enemy_shoot_component.reload_timer > 0.0


func has_ammo() -> bool:
	return enemy_shoot_component == null or enemy_shoot_component.current_ammo > 0

#endregion


#region Follow state: move to / hold the squad slot

func _on_idle_state_state_physics_processing(delta: float) -> void:
	_on_idle(delta)


func _on_follow_state_physics_processing(delta: float) -> void:
	if not _can_act() or not is_instance_valid(target):
		return
	_ensure_engaged()

	_on_combat_state(delta)
	_update_backoff(delta)

	if not target_visible and time_since_seen >= give_up_time:
		disengage()
		return

	if _should_start_firing():
		state_chart.send_event("toAttack")
		return

	var destination: Vector3 = _get_destination()
	if _at_position(destination):
		_stuck_timer = 0.0
		_stop_moving(delta)
		_turn_towards(_get_look_position() - global_position, turn_speed_aiming, delta)
	else:
		_move_to(destination, delta, (order.speed_scale if order.is_fresh() else 1.0) * get_speed_scale())
		_update_stuck(delta)


func _should_start_firing() -> bool:
	if not order.may_fire or not has_recent_sight(0.4):
		return false
	if is_reloading() or not has_ammo():
		return false
	var distance: float = global_position.distance_to(target.global_position)
	# Too close with room to retreat: move first. Cornered enemies fire at any range.
	if distance > attack_range or _backoff_point != Vector3.INF:
		return false
	# Finish moving to the firing position first.
	if order.has_destination and not _at_position(order.destination):
		return false
	return true


func _get_destination() -> Vector3:
	if _backoff_point != Vector3.INF:
		return _backoff_point
	if order.is_fresh():
		return order.destination
	# No orders: hold. Never run at the target, we have no melee attack.
	return global_position


func _get_look_position() -> Vector3:
	if order.is_fresh():
		return order.aim_position
	if last_known_target_position != Vector3.ZERO:
		return last_known_target_position
	return global_position + global_basis.z


## Keeps a minimum distance from the target. `_backoff_point` is INF when there is no need to
## retreat, or nowhere to retreat to. Broken enemies already get retreat orders from the squad.
func _update_backoff(delta: float) -> void:
	_backoff_timer -= delta
	var distance: float = _flat_distance_to(global_position, target.global_position)
	# Starts inside min_attack_range and ends a bit outside it, so it does not flicker.
	var limit: float = min_attack_range + (1.5 if _backoff_point != Vector3.INF else 0.0)
	if is_broken() or not has_recent_sight(1.0) or distance >= limit:
		_backoff_point = Vector3.INF
		return
	if _backoff_timer > 0.0:
		return
	_backoff_timer = 0.4
	_backoff_point = _find_backoff_point(distance)


func _find_backoff_point(current_distance: float) -> Vector3:
	var away: Vector3 = global_position - target.global_position
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = -global_basis.z
	away = away.normalized()
	var map: RID = get_world_3d().navigation_map
	for angle: float in [0.0, 45.0, -45.0, 90.0, -90.0]:
		var raw: Vector3 = global_position + away.rotated(Vector3.UP, deg_to_rad(angle)) * 4.0
		var point: Vector3 = NavigationServer3D.map_get_closest_point(map, raw)
		if _flat_distance_to(point, target.global_position) > current_distance + 1.0:
			return point
	return Vector3.INF


func _flat_distance_to(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _at_position(point: Vector3, tolerance: float = -1.0) -> bool:
	var limit: float = arrive_tolerance if tolerance < 0.0 else tolerance
	return Vector2(point.x - global_position.x, point.z - global_position.z).length() <= limit


func _move_to(destination: Vector3, delta: float, speed_scale: float = 1.0) -> void:
	# Only re-path when the goal really moved; setting target_position every frame is expensive.
	if _last_nav_target.distance_squared_to(destination) > 0.25:
		navigation_agent.target_position = destination
		_last_nav_target = destination

	if navigation_agent.is_navigation_finished():
		_stop_moving(delta)
		return

	var next_position: Vector3 = navigation_agent.get_next_path_position()
	var direction: Vector3 = next_position - global_position
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		_stop_moving(delta)
		return
	direction = direction.normalized()

	var speed: float = follow_speed * speed_scale
	var remaining: float = Vector2(destination.x - global_position.x, destination.z - global_position.z).length()
	speed *= clampf(remaining / maxf(arrive_slow_radius, 0.01), 0.35, 1.0)
	var desired_velocity: Vector3 = direction * speed

	if navigation_agent.avoidance_enabled:
		# _on_velocity_computed applies the avoidance-corrected velocity.
		navigation_agent.velocity = desired_velocity
	else:
		velocity.x = move_toward(velocity.x, desired_velocity.x, acceleration * delta)
		velocity.z = move_toward(velocity.z, desired_velocity.z, acceleration * delta)

	_turn_towards(direction, turn_speed_moving, delta)


func _stop_moving(delta: float) -> void:
	navigation_agent.velocity = Vector3.ZERO
	if not navigation_agent.avoidance_enabled:
		velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
		velocity.z = move_toward(velocity.z, 0.0, deceleration * delta)


func _update_stuck(delta: float) -> void:
	if Vector2(velocity.x, velocity.z).length() < 0.3:
		_stuck_timer += delta
		if _stuck_timer >= stuck_time:
			_stuck_timer = 0.0
			_last_nav_target = Vector3.INF
			if _ensure_squad_coordinator():
				squad_coordinator.report_stuck(self)
	else:
		_stuck_timer = 0.0


func _turn_towards(direction: Vector3, speed: float, delta: float) -> void:
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		return
	rotation.y = lerp_angle(rotation.y, atan2(direction.x, direction.z), 1.0 - exp(-speed * delta))


func reset_navigation() -> void:
	_last_nav_target = Vector3.INF
	_stuck_timer = 0.0
	if is_instance_valid(navigation_agent):
		navigation_agent.velocity = Vector3.ZERO
		navigation_agent.target_position = global_position


func _on_velocity_computed(suggested_velocity: Vector3) -> void:
	# While reeling or dead, motion is driven by something else (e.g. knockback).
	if is_incapacitated():
		return
	var target_velocity: Vector3 = Vector3(suggested_velocity.x, velocity.y, suggested_velocity.z)
	var rate: float = acceleration if suggested_velocity.length() > 0.01 else deceleration
	velocity.x = move_toward(velocity.x, target_velocity.x, rate * get_physics_process_delta_time())
	velocity.z = move_toward(velocity.z, target_velocity.z, rate * get_physics_process_delta_time())

#endregion


#region Attack state: stand and shoot

func _on_attack_state_physics_processing(delta: float) -> void:
	if not _can_act():
		return
	_ensure_engaged()
	if not is_instance_valid(target):
		state_chart.send_event("toFollow")
		return

	_on_combat_state(delta)
	_update_backoff(delta)
	burst_pause_timer = maxf(burst_pause_timer - delta, 0.0)

	var distance: float = global_position.distance_to(target.global_position)
	var lost_sight: bool = not target_visible and time_since_seen >= lost_target_memory
	var must_relocate: bool = order.has_destination and not _at_position(order.destination, arrive_tolerance * 2.5)
	if distance > attack_range + attack_reach_tolerance or lost_sight or must_relocate or not order.may_fire \
			or _backoff_point != Vector3.INF:
		aim_time = 0.0
		state_chart.send_event("toFollow")
		return

	_stop_moving(delta)
	aim_time += delta
	_aim_at_target(delta)

	if burst_pause_timer > 0.0:
		return
	if burst_shots_remaining <= 0 or is_reloading() or not has_ammo():
		_finish_burst()
		return

	# Hold fire while an ally is in the line of fire; after a moment ask for another position.
	if _ally_in_line_of_fire:
		_blocked_shot_timer += delta
		if _blocked_shot_timer >= 0.8:
			_blocked_shot_timer = 0.0
			if _ensure_squad_coordinator():
				squad_coordinator.report_stuck(self)
		return
	_blocked_shot_timer = 0.0

	enemy_shoot_component.external_accuracy_multiplier = _get_accuracy_multiplier()
	enemy_shoot_component.fire()
	if enemy_shoot_component.fire_timer > 0.0:
		_emit_sound_event(&"enemy_weapon_fire", enemy_shoot_component.global_position)
		burst_shots_remaining -= 1


## The burst is over: pause, then hand the attack token to someone else.
func _finish_burst() -> void:
	burst_shots_remaining = maxi(1, roundi(randi_range(burst_min_shots, burst_max_shots) * get_burst_scale()))
	burst_pause_timer = randf_range(burst_pause_min, burst_pause_max) * get_pause_scale()
	aim_time *= 0.5
	# Empty magazine: poke the weapon so it starts reloading (while we move to cover).
	if not has_ammo() and not is_reloading():
		enemy_shoot_component.fire()
	if _ensure_squad_coordinator():
		squad_coordinator.report_burst_finished(self)


func _aim_at_target(delta: float) -> void:
	var flat_direction: Vector3 = target.global_position - global_position
	_turn_towards(flat_direction, turn_speed_aiming, delta)

	if not is_instance_valid(enemy_shoot_component.shoot_position):
		return
	var shoot_pos: Node3D = enemy_shoot_component.shoot_position
	var aim_direction: Vector3 = (_get_target_aim_position() - shoot_pos.global_position).normalized()
	if aim_direction.length_squared() <= 0.001:
		return

	var target_basis: Basis = Basis.looking_at(aim_direction, Vector3.UP)
	var current_quat: Quaternion = shoot_pos.global_basis.orthonormalized().get_rotation_quaternion()
	var target_quat: Quaternion = target_basis.get_rotation_quaternion()
	shoot_pos.global_basis = Basis(current_quat.slerp(target_quat, 1.0 - exp(-15.0 * delta)))


## Spread multiplier for the weapon: worse right after starting to aim and when the target is moving,
## then scaled by morale (and recent hits). 1.0 = the weapon's own accuracy.
func _get_accuracy_multiplier() -> float:
	var settle: float = clampf(aim_time / maxf(aim_settle_time, 0.01), 0.0, 1.0)
	var multiplier: float = lerpf(aim_start_multiplier, 1.0, settle)
	if morale:
		multiplier *= morale.get_accuracy_multiplier()
	var target_velocity: Variant = target.get(&"velocity") if is_instance_valid(target) else null
	if target_velocity is Vector3:
		multiplier *= 1.0 + clampf((target_velocity as Vector3).length() / 8.0, 0.0, 1.0) * target_movement_penalty
	return multiplier

#endregion


#region Traversal: stairs, vaulting, jumps

func _can_act() -> bool:
	return traversal_state == TraversalState.GROUND and not is_incapacitated()


func _is_character_blocker(result: PhysicsTestMotionResult3D) -> bool:
	var collider: Object = result.get_collider()
	return collider is CharacterBody3D or collider is PhysicalBone3D


func _try_stair_stepping(motion: Vector3) -> bool:
	if motion.length_squared() == 0 or not is_on_floor():
		return false

	var jt_transform: Transform3D = global_transform
	var params: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()
	params.from = jt_transform
	params.motion = motion
	var result: PhysicsTestMotionResult3D = PhysicsTestMotionResult3D.new()

	# 1. Test forward motion. If we don't hit a wall/stair, return false.
	# We let _physics_process handle normal move_and_slide().
	if not PhysicsServer3D.body_test_motion(get_rid(), params, result):
		return false
	# Never step up onto other characters.
	if _is_character_blocker(result):
		return false

	# 2. We hit something! Test if we can step up over it.
	var step_up_transform: Transform3D = jt_transform.translated(Vector3(0, max_step_up, 0))
	params.from = step_up_transform
	params.motion = motion

	if not PhysicsServer3D.body_test_motion(get_rid(), params, result):
		# We can move forward up high. Now cast down to find the stair tread.
		var step_down_transform: Transform3D = step_up_transform.translated(result.get_travel())
		params.from = step_down_transform
		params.motion = Vector3(0, -max_step_up * 2.0, 0)

		if PhysicsServer3D.body_test_motion(get_rid(), params, result):
			# We found the stair floor! Move the enemy up and forward cleanly.
			global_position = step_down_transform.origin + result.get_travel()
			return true # We handled the movement, skip move_and_slide!

	return false


func _on_airborne_state_physics_processing(_delta: float) -> void:
	traversal_state = TraversalState.AIRBORNE

	if is_on_floor() and velocity.y < 0.0:
		traversal_state = TraversalState.GROUND
		state_chart.send_event("toFollow")
		reset_navigation()


func _on_navigation_agent_3d_link_reached(details: Dictionary) -> void:
	if is_dead or traversal_state == TraversalState.VAULTING:
		return

	var exit_position: Vector3 = _get_link_position(details, &"link_exit_position")
	var jump_direction: Vector3 = exit_position - global_position
	jump_direction.y = 0.0

	if jump_direction.length_squared() <= 0.001:
		jump_direction = global_basis.z

	jump_direction = jump_direction.normalized()
	velocity.x = jump_direction.x * follow_speed
	velocity.z = jump_direction.z * follow_speed
	velocity.y = gap_jump_speed
	traversal_state = TraversalState.AIRBORNE
	state_chart.send_event("toAirborne")


func _get_link_position(details: Dictionary, key: StringName) -> Vector3:
	var position_variant: Variant = details.get(key, global_position)
	if position_variant is Vector3:
		return position_variant as Vector3
	return global_position


func _try_begin_vault() -> bool:
	if _stagger_timer > 0.0:
		return false
	if traversal_state != TraversalState.GROUND or not is_on_floor() or not is_engaged:
		return false

	var horizontal_velocity: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if horizontal_velocity.length_squared() <= 0.001:
		return false

	var direction: Vector3 = horizontal_velocity.normalized()
	var body_test_parameters: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()
	var body_test_result: PhysicsTestMotionResult3D = PhysicsTestMotionResult3D.new()
	body_test_parameters.from = global_transform
	body_test_parameters.motion = direction * vault_obstacle_check_distance

	if not PhysicsServer3D.body_test_motion(get_rid(), body_test_parameters, body_test_result):
		return false
	# Do not vault over allies standing in the way.
	if _is_character_blocker(body_test_result):
		return false

	var raised_transform: Transform3D = global_transform.translated(Vector3.UP * vault_height)
	body_test_parameters.from = raised_transform
	body_test_parameters.motion = direction * vault_distance

	if PhysicsServer3D.body_test_motion(get_rid(), body_test_parameters, body_test_result):
		return false

	var landing_transform: Transform3D = raised_transform.translated(direction * vault_distance)
	body_test_parameters.from = landing_transform
	body_test_parameters.motion = Vector3.DOWN * (vault_height + max_step_down)

	if not PhysicsServer3D.body_test_motion(get_rid(), body_test_parameters, body_test_result):
		return false

	var landing_position: Vector3 = landing_transform.origin + body_test_result.get_travel()

	_begin_vault(landing_position, direction)
	return true


func apply_explosion_knockback(impulse: Vector3, _origin: Vector3) -> void:
	if is_dead:
		return
	if traversal_state == TraversalState.VAULTING:
		_cancel_vault()
	var launch: Vector3 = (impulse * knockback_scale).limit_length(max_knockback_speed)
	velocity += launch
	_stagger_timer = maxf(_stagger_timer, minf(launch.length() * stagger_per_speed, max_stagger_time))
	aim_time = 0.0
	burst_pause_timer = maxf(burst_pause_timer, 0.4)
	reset_navigation()


func _begin_vault(landing_position: Vector3, direction: Vector3) -> void:
	traversal_state = TraversalState.VAULTING
	velocity = Vector3.ZERO
	navigation_agent.velocity = Vector3.ZERO
	vault_start_position = global_position
	vault_end_position = landing_position

	if vault_tween != null:
		vault_tween.kill()

	var vault_apex: Vector3 = vault_start_position.lerp(vault_end_position, 0.5)
	vault_apex.y = maxf(vault_start_position.y, vault_end_position.y) + vault_height
	vault_tween = create_tween()
	vault_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	vault_tween.tween_method(_set_vault_position, vault_start_position, vault_apex, vault_duration * 0.5)
	vault_tween.tween_method(_set_vault_position, vault_apex, vault_end_position, vault_duration * 0.5)
	vault_tween.finished.connect(_finish_vault)

	rotation.y = atan2(direction.x, direction.z)


func _set_vault_position(new_position: Vector3) -> void:
	global_position = new_position


func _finish_vault() -> void:
	if is_dead:
		return

	vault_tween = null
	global_position = vault_end_position
	traversal_state = TraversalState.GROUND
	reset_navigation()


func _cancel_vault() -> void:
	if vault_tween:
		vault_tween.kill()
		vault_tween = null
	if traversal_state == TraversalState.VAULTING:
		traversal_state = TraversalState.GROUND

#endregion


#region Morale and hit resolution

func _setup_morale() -> void:
	if not morale_enabled:
		return
	if morale == null:
		morale = EnemyMoraleComponent.new()
		morale.name = &"EnemyMorale"
		add_child(morale)
	morale.bind_health(health_component)


func is_broken() -> bool:
	return morale != null and morale.is_broken()


func can_be_executed() -> bool:
	if "is_stumbling" in self and bool(get(&"is_stumbling")):
		return true
	if "is_fallen" in self and bool(get(&"is_fallen")):
		return true
	return is_broken() or is_incapacitated()


func pin_for_bullet_time() -> void:
	if is_dead or _bullet_time_pinned:
		return
	_process_mode_before_bullet_time_pin = process_mode
	_bullet_time_pinned = true
	process_mode = Node.PROCESS_MODE_DISABLED


func release_from_bullet_time() -> void:
	if not _bullet_time_pinned:
		return
	process_mode = _process_mode_before_bullet_time_pin
	_bullet_time_pinned = false


func can_flank() -> bool:
	return morale == null or morale.can_flank()


func get_speed_scale() -> float:
	return morale.get_speed_scale() if morale else 1.0


func get_burst_scale() -> float:
	return morale.get_burst_scale() if morale else 1.0


func get_pause_scale() -> float:
	return morale.get_pause_scale() if morale else 1.0


func get_range_preference() -> float:
	return morale.get_range_preference() if morale else 0.5


func get_token_bonus() -> float:
	return morale.get_token_bonus() if morale else 0.0


func get_token_cooldown_scale() -> float:
	return morale.get_token_cooldown_scale() if morale else 1.0


func interrupt_attack_token(duration: float) -> void:
	if _ensure_squad_coordinator():
		squad_coordinator.interrupt_attack_token(self, duration)


func _ensure_squad_coordinator() -> bool:
	if is_instance_valid(squad_coordinator) and not squad_coordinator.is_queued_for_deletion():
		return true
	squad_coordinator = _get_or_create_squad_coordinator()
	if not is_instance_valid(squad_coordinator) or squad_coordinator.is_queued_for_deletion():
		return false
	squad_coordinator.register_enemy(self)
	return true


## Shots from BaseShootingComponent that land on the body capsule call this to get re-cast against
## the more precise hitbox bones. Returns an empty Dictionary if no bone of this enemy is on the path.
func resolve_hit(from: Vector3, to: Vector3) -> Dictionary:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, hitbox_collision_mask)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return {}
	var collider: Node = result.get("collider") as Node
	if collider == null or not is_ancestor_of(collider):
		return {}
	return result


## Fallback when a shot lands on the capsule itself (e.g. between two bones): plain body damage.
func take_damage(damage_amount: float, source: Node3D = null, is_headshot: bool = false, is_crit: bool = false, armor_penetration: float = 0.0) -> void:
	if is_dead:
		return
	if Factions.is_friendly(source, self):
		return
	damage_amount *= Factions.damage_scale(source)
	health_component.take_damage(damage_amount, source, is_headshot, is_crit, armor_penetration)


## True when another enemy stands in the way of our shot.
func _is_ally_in_line_of_fire() -> bool:
	if enemy_shoot_component == null or not is_instance_valid(enemy_shoot_component.shoot_position):
		return false
	var from: Vector3 = enemy_shoot_component.shoot_position.global_position
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, _get_target_aim_position())
	query.exclude = enemy_shoot_component._get_ray_exclusions()
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return false
	var node: Node = result.get("collider") as Node
	while node != null and not (node is BaseEnemy):
		node = node.get_parent()
	return node != null and node != self and not Factions.are_hostile(faction, (node as BaseEnemy).faction)


## Damage arrives from a shooting component; the shooter's body is the real attacker.
func _resolve_attacker(source: Node) -> Node3D:
	if source == null:
		return null
	var shooter: Variant = source.get(&"shooter_body")
	if shooter is Node3D:
		return shooter as Node3D
	return source as Node3D

#endregion


## The weapon only starts reloading when asked to fire with an empty magazine. Without this an
## enemy that ran dry would never be picked for an attack token again and stop shooting forever.
func _reload_if_empty() -> void:
	if is_dead or not is_engaged or enemy_shoot_component == null:
		return
	if not has_ammo() and not is_reloading():
		enemy_shoot_component.fire()


func _update_debug_label() -> void:
	if not debug_ai:
		if _debug_label:
			_debug_label.queue_free()
			_debug_label = null
		return
	if _debug_label == null:
		_debug_label = Label3D.new()
		_debug_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_debug_label.no_depth_test = true
		_debug_label.pixel_size = 0.004
		_debug_label.font_size = 40
		_debug_label.outline_size = 12
		_debug_label.position = Vector3(0.0, 2.6, 0.0)
		add_child(_debug_label)
	var distance: float = global_position.distance_to(target.global_position) if is_instance_valid(target) else -1.0
	var stance_name: String = EnemyMoraleComponent.Stance.keys()[morale.stance] if morale else "-"
	var morale_value: float = morale.morale if morale else -1.0
	_debug_label.text = "%s  fire:%s  order:%s  engaged:%s\n%s  morale:%.2f\nsee:%s (%.1fs)  dist:%.1f  blocked:%s\nammo:%d  reloading:%s" % [
		order.role, order.may_fire, order.is_fresh(), is_engaged,
		stance_name, morale_value,
		target_visible, minf(time_since_seen, 99.0), distance, _ally_in_line_of_fire,
		enemy_shoot_component.current_ammo if enemy_shoot_component else -1, is_reloading()
	]


#region Damage and death

func _on_damage_received(info: DamageInfo, _applied_damage: float) -> void:
	if is_dead:
		return
	_last_damage_attacker = _resolve_attacker(info.attacker)
	_emit_sound_event(&"enemy_hit", global_position)
	# Being shot reveals where the shot came from, and wakes the squad up.
	var attacker: Node3D = _resolve_attacker(info.attacker)
	if attacker != null and Factions.are_hostile(faction, Factions.of(attacker)):
		_last_attacker = attacker
		_last_attacked_at = Time.get_ticks_msec() / 1000.0
		_target_timer = 0.0
		if not is_instance_valid(target):
			target = attacker
		if attacker == target:
			last_known_target_position = attacker.global_position
			time_since_seen = minf(time_since_seen, 0.5)
	engage()


func _on_armor_broken(info: DamageInfo) -> void:
	EventBus.on_armor_broken.emit(self, _resolve_attacker(info.attacker))


func _on_died() -> void:
	if is_dead:
		return
	# Set immediately so nothing (hit reactions, vaulting, damage) can start after this point.
	is_dead = true
	EventBus.on_enemy_killed.emit(self, _last_damage_attacker)
	_emit_sound_event(&"enemy_death", global_position)
	add_to_group("dead")
	if is_instance_valid(squad_coordinator):
		# Allies near a dead squad mate know there is a fight.
		if is_instance_valid(target):
			squad_coordinator.alert_nearby(self, target.global_position, alert_share_radius)
		squad_coordinator.notify_ally_died(self)
		squad_coordinator.unregister_enemy(self)
	_cancel_vault()
	_on_death_started()
	state_chart.send_event("toDead")
	# put the enemy into a ragdoll group so the player can kick it around
	add_to_group("ragdoll")
	if is_instance_valid(body_kicker):
		body_kicker.queue_free()
	if is_instance_valid(navigation_agent):
		navigation_agent.queue_free()


func _emit_sound_event(event_id: StringName, event_position: Vector3) -> void:
	EventBus.sound_requested.emit(event_id, event_position, 1.0, 1.0, true)


func _on_dead_state_entered() -> void:
	# Stop the root body from running gravity / move_and_slide so it can't drag the ragdoll around.
	set_physics_process(false)
	is_dead = true
	if is_instance_valid(navigation_agent):
		navigation_agent.velocity = Vector3.ZERO
		navigation_agent.target_position = global_position

	if triggerable_component:
		triggerable_component.queue_free()
		triggerable_component = null

	# Turn the root body into a ghost to prevent collision explosions
	collision_layer = 0
	collision_mask = 0
	_disable_root_collision()

	_on_death_ragdoll()
	EventBus.on_enemy_ragdolled.emit(self, _last_damage_attacker)

	# Free the corpse after 5 seconds. Connecting (instead of awaiting) is safe if we're freed earlier.
	get_tree().create_timer(5.0).timeout.connect(queue_free)


## Override to also disable the capsule collision shape.
func _disable_root_collision() -> void:
	pass


# The scene connects DeadState's physics-processing signal here; nothing to do while dead.
func _on_dead_state_physics_processing(_delta: float) -> void:
	pass

#endregion


func _get_or_create_squad_coordinator() -> EnemySquadCoordinator:
	var scene_root: Node = get_tree().root
	var key: StringName = StringName("enemy_squad_coordinator_%d" % faction)
	if scene_root.has_meta(key):
		var existing_variant: Variant = scene_root.get_meta(key)
		var existing_coordinator: EnemySquadCoordinator = existing_variant as EnemySquadCoordinator
		if is_instance_valid(existing_coordinator) and not existing_coordinator.is_queued_for_deletion():
			return existing_coordinator

	var created: EnemySquadCoordinator = EnemySquadCoordinator.new()
	created.meta_key = key
	created.add_to_group("enemy_squad_coordinator")
	scene_root.set_meta(key, created)
	scene_root.add_child.call_deferred(created)
	return created
	