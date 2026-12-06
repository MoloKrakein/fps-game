class_name WeaponMelee extends RefCounted

enum Phase { NONE, HOLSTER, WINDUP, STRIKE, RECOVERY, RETURN, COOLDOWN }

var ctrl: WeaponController
var profile: MeleeProfile
var phase: Phase = Phase.NONE

var _knife: MeleeModel
var _tween: Tween
var _cooldown_left: float = 0.0
var _hit_targets: Dictionary = {}


func _init(controller: WeaponController) -> void:
	ctrl = controller


func set_profile(new_profile: MeleeProfile) -> void:
	profile = new_profile
	if profile != null:
		profile.stats_component = ctrl.player_stats_component


func process(delta: float) -> void:
	if phase != Phase.COOLDOWN:
		return
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	if _cooldown_left <= 0.0:
		phase = Phase.NONE


func can_melee() -> bool:
	if profile == null or profile.knife_model == null or phase != Phase.NONE:
		return false
	if _cooldown_left > 0.0 or ctrl.current_weapon == null:
		return false
	if ctrl.weapon_model_parent == null or ctrl.current_weapon_model == null:
		return false
	if ctrl.player == null or ctrl.player.health_component == null:
		return false
	if not ctrl.player.health_component.is_alive:
		return false
	if ctrl.wall_tuck != null and ctrl.wall_tuck.is_blocked():
		return false
	if ctrl.is_reloading and not profile.cancel_reload:
		return false
	if ctrl.is_aiming and not profile.cancel_ads:
		return false
	if ctrl.player.is_sprinting and not profile.allow_while_sprinting:
		return false
	if not ctrl.player.is_on_floor() and not profile.allow_while_airborne:
		return false
	if ctrl.player.is_crouching and not profile.allow_while_crouched:
		return false
	if ctrl.player.is_diving or ctrl.player.is_prone:
		return false
	return true


func request() -> void:
	if not can_melee():
		return

	_prepare()
	ctrl.send_state_event(&"onMelee")


func start() -> void:
	phase = Phase.HOLSTER
	EventBus.on_melee_swing_started.emit()
	if profile == null or profile.knife_model == null:
		push_error("WeaponMelee requires a profile with a knife model.")
		cancel()
		return
	if ctrl.current_weapon == null or ctrl.current_weapon_model == null:
		push_error("WeaponMelee cannot start without an equipped weapon model.")
		cancel()
		return

	_spawn_knife()
	if not is_instance_valid(_knife):
		return
	_hit_targets.clear()
	_tween = PlayerTime.real_tween(ctrl.create_tween())
	_tween.set_trans(Tween.TRANS_SINE)
	_tween.set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(
		ctrl, "current_stance_pos", profile.gun_lowered_position,
		profile.get_phase_time(profile.holster_time)
	)
	_tween.parallel().tween_property(
		ctrl, "current_stance_rot", profile.gun_lowered_rotation,
		profile.get_phase_time(profile.holster_time)
	)
	_tween.tween_callback(_show_knife)
	_tween.tween_callback(_set_phase.bind(Phase.WINDUP))
	_tween.tween_property(
		_knife, "position", profile.knife_windup_position,
		profile.get_phase_time(profile.windup_time)
	)
	_tween.parallel().tween_property(
		_knife, "rotation", profile.knife_windup_rotation,
		profile.get_phase_time(profile.windup_time)
	)
	_tween.tween_callback(_set_phase.bind(Phase.STRIKE))
	var strike_time: float = profile.get_phase_time(profile.strike_time)
	_tween.tween_property(_knife, "position", profile.knife_strike_position, strike_time)
	_tween.parallel().tween_property(_knife, "rotation", profile.knife_strike_rotation, strike_time)
	_tween.parallel().tween_callback(_sweep).set_delay(
		strike_time * clampf(profile.hit_frame_ratio, 0.0, 1.0)
	)
	_tween.tween_callback(_set_phase.bind(Phase.RECOVERY))
	_tween.tween_property(
		_knife, "position", profile.knife_hidden_position,
		profile.get_phase_time(profile.recovery_time)
	)
	_tween.parallel().tween_property(
		_knife, "rotation", profile.knife_hidden_rotation,
		profile.get_phase_time(profile.recovery_time)
	)
	_tween.tween_callback(_free_knife)
	_tween.tween_callback(_set_phase.bind(Phase.RETURN))
	_tween.tween_property(
		ctrl, "current_stance_pos", ctrl.current_weapon.weapon_position,
		profile.get_phase_time(profile.return_time)
	)
	_tween.parallel().tween_property(
		ctrl, "current_stance_rot", ctrl.current_weapon.weapon_rotation,
		profile.get_phase_time(profile.return_time)
	)
	_tween.tween_callback(_finish)


func cancel() -> void:
	if phase == Phase.NONE:
		return
	if _tween != null and _tween.is_running():
		_tween.kill()
	_tween = null
	_free_knife()
	_restore_weapon_stance()
	phase = Phase.NONE
	_cooldown_left = 0.0
	if ctrl.weapon_state_chart != null:
		ctrl.send_state_event(&"onMeleeFinish")


func _prepare() -> void:
	if profile.cancel_reload and ctrl.is_reloading:
		ctrl.reload.cancel_for_weapon_switch()
	if profile.cancel_ads and ctrl.is_aiming:
		ctrl.send_state_event(&"onHipfire")
	if ctrl.aim_tween != null and ctrl.aim_tween.is_running():
		ctrl.aim_tween.kill()
		if ctrl.current_weapon != null:
			ctrl.current_stance_pos = ctrl.current_weapon.weapon_position
			ctrl.current_stance_rot = ctrl.current_weapon.weapon_rotation
	if ctrl.trigger_held:
		ctrl.stop_trigger()
	ctrl.reset_trigger()
	ctrl.fire_timer = maxf(ctrl.fire_timer, profile.get_total_duration())

	var mount: Node = ctrl.player.weapon_mount
	if mount != null and mount.has_method(&"is_mounted") and bool(mount.call(&"is_mounted")):
		if mount.has_method(&"force_unmount"):
			mount.call(&"force_unmount")
		else:
			push_warning("WeaponMelee: mounted weapon cannot be unmounted by this WeaponMount.")


func _spawn_knife() -> void:
	if ctrl.weapon_model_parent == null or profile == null or profile.knife_model == null:
		push_error("WeaponMelee cannot spawn the configured knife viewmodel.")
		cancel()
		return
	_knife = profile.knife_model.instantiate() as MeleeModel
	if _knife == null:
		push_error("MeleeProfile.knife_model root must use MeleeModel.")
		cancel()
		return
	ctrl.weapon_model_parent.add_child(_knife)
	_knife.visible = false
	_knife.position = profile.knife_hidden_position
	_knife.rotation = profile.knife_hidden_rotation
	_knife.scale = profile.knife_scale


func _show_knife() -> void:
	if is_instance_valid(_knife):
		_knife.visible = true
	if profile.sound_profile != null:
		_play_sound(profile.sound_profile.draw)


func _sweep() -> void:
	if profile == null or ctrl.camera == null or ctrl.player == null:
		return

	if profile.sound_profile != null:
		_play_sound(profile.sound_profile.swing)
	var origin: Vector3 = ctrl.camera.global_position
	var direction: Vector3 = -ctrl.camera.global_basis.z.normalized()
	var reach: float = profile.get_calculated_reach()
	var hit_mask: int = profile.get_hit_mask()
	var space: PhysicsDirectSpaceState3D = ctrl.camera.get_world_3d().direct_space_state
	var ray_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		origin, origin + direction * reach, hit_mask
	)
	ray_query.exclude = [ctrl.player.get_rid()]
	ray_query.collide_with_areas = true
	var ray_hit: Dictionary = space.intersect_ray(ray_query)
	var obstruction_distance: float = reach
	if not ray_hit.is_empty():
		obstruction_distance = origin.distance_to(ray_hit.position)

	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = maxf(profile.hit_radius, 0.0)
	var shape_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	shape_query.shape = shape
	shape_query.transform = Transform3D(Basis.IDENTITY, origin + direction * reach)
	shape_query.collision_mask = hit_mask
	shape_query.exclude = [ctrl.player.get_rid()]
	shape_query.collide_with_areas = true
	var overlaps: Array[Dictionary] = space.intersect_shape(shape_query, 32)
	var candidates: Array[Dictionary] = []
	for overlap: Dictionary in overlaps:
		var collider: Object = overlap.get("collider")
		var target_node: Node3D = collider as Node3D
		if target_node == null:
			continue
		var distance: float = (target_node.global_position - origin).dot(direction)
		if not _is_damage_target(collider):
			continue
		candidates.append({"collider": collider, "distance": distance})
	candidates.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
				return float(a["distance"]) < float(b["distance"])
	)

	var successful_hits: int = 0
		var ray_collider: Object = null
		if not ray_hit.is_empty():
			ray_collider = ray_hit.get("collider")
	var ray_is_target: bool = _is_damage_target(ray_collider)
	if profile.aim_ray_priority and ray_is_target:
		if _resolve_hit(
			ray_collider, ray_hit.position, ray_hit.normal, direction
		):
			successful_hits += 1

	for candidate: Dictionary in candidates:
		if successful_hits >= profile.max_targets:
			break
		var collider: Object = candidate.collider
		var key: int = _get_target_key(collider)
		if _hit_targets.has(key):
			continue
		var distance: float = float(candidate.distance)
		if distance < 0.0 or distance > reach:
			continue
		if (
			not ray_hit.is_empty()
			and not (ray_is_target and _get_target_key(ray_collider) == key)
			and distance >= obstruction_distance
		):
			continue
		var hit_position: Vector3 = (collider as Node3D).global_position
		var normal: Vector3 = -direction
		if ray_is_target and _get_target_key(ray_collider) == key:
			hit_position = ray_hit.position
			normal = ray_hit.normal
		if _resolve_hit(collider, hit_position, normal, direction):
			successful_hits += 1

	if not profile.aim_ray_priority and ray_is_target and successful_hits < profile.max_targets:
		var ray_key: int = _get_target_key(ray_collider)
		if not _hit_targets.has(ray_key) and _resolve_hit(
			ray_collider, ray_hit.position, ray_hit.normal, direction
		):
			successful_hits += 1

	if successful_hits == 0:
		if not ray_hit.is_empty() and not ray_is_target:
			ctrl.shooter._spawn_impact_effect(ray_hit.position)
			if profile.sound_profile != null:
				_play_sound(profile.sound_profile.hit_world)

	if ctrl.camera != null:
		ctrl.camera.add_weapon_recoil(
			profile.cam_kick_pitch,
			randf_range(-profile.cam_kick_yaw, profile.cam_kick_yaw),
			profile.cam_kick_roll
		)
		ctrl.camera.add_fov_punch(profile.fov_punch)
	if ctrl.player != null:
		ctrl.player.increase_tiredness(profile.tiredness_cost)


func _resolve_hit(
	collider: Object,
	hit_position: Vector3,
	hit_normal: Vector3,
	direction: Vector3
) -> bool:
	var key: int = _get_target_key(collider)
	if _hit_targets.has(key):
		return false
	var is_critical: bool = randf() < profile.get_calculated_crit_chance()
	var result: Dictionary = HitResolver.apply_hit(
		collider,
		hit_position,
		hit_normal,
		direction,
		profile.get_calculated_damage(),
		ctrl.player,
		profile.headshot_multiplier,
		profile.get_calculated_armor_penetration(),
		is_critical,
		profile.get_calculated_crit_multiplier(),
		profile.get_calculated_impact_multiplier() * (1.5 if is_critical else 1.0),
		profile.bypass_armor_gating
	)
	if not bool(result.get("handled", false)):
		return false
	_hit_targets[key] = true
	var target_node: Node = collider as Node
	var target_health: HealthComponent = null
	while target_node != null:
		if target_node is HealthComponent:
			target_health = target_node as HealthComponent
			break
		target_node = target_node.get_parent()
	if target_health == null:
		var enemy_hitbox: EnemyHitbox = collider as EnemyHitbox
		if enemy_hitbox != null:
			target_health = enemy_hitbox._enemy.health_component
	var damage_amount: float = profile.get_calculated_damage()
	EventBus.on_melee_hit.emit(
		collider,
		damage_amount,
		false
	)
	if target_health != null and not target_health.is_alive:
		var enemy: BaseEnemy = collider as BaseEnemy
		if enemy == null:
			var parent_node: Node = collider as Node
			while parent_node != null:
				if parent_node is BaseEnemy:
					enemy = parent_node as BaseEnemy
					break
				parent_node = parent_node.get_parent()
		if enemy != null:
			EventBus.on_melee_kill.emit(enemy)
	var resolved_position: Vector3 = result.get("position", hit_position)
	if bool(result.get("flesh", false)):
		HitEffects.spawn_flesh_hit(
			ctrl.get_tree().current_scene,
			resolved_position,
			hit_normal,
			direction,
			bool(result.get("headshot", false))
		)
		if profile.sound_profile != null:
			_play_sound(profile.sound_profile.hit_flesh)
	else:
		ctrl.shooter._spawn_impact_effect(resolved_position)
		if profile.sound_profile != null:
			_play_sound(profile.sound_profile.hit_world)
	return true


func _is_damage_target(collider: Object) -> bool:
	if collider is EnemyHitbox or collider is BaseEnemy:
		return true
	var node: Node = collider as Node
	while node != null:
		if node is HealthComponent or node.get_node_or_null("HealthComponent") != null:
			return true
		node = node.get_parent()
	return false


func _get_target_key(collider: Object) -> int:
	var node: Node = collider as Node
	while node != null:
		if node is BaseEnemy:
			return node.get_instance_id()
		node = node.get_parent()
	return collider.get_instance_id()


func _play_sound(sound: SoundEventDef) -> void:
	if sound == null or ctrl.camera == null:
		return
	SoundEngine.play_sound(sound, ctrl.camera.global_position, 1.0, 1.0, true)


func _set_phase(next_phase: Phase) -> void:
	phase = next_phase


func _free_knife() -> void:
	if is_instance_valid(_knife):
		_knife.queue_free()
	_knife = null


func _restore_weapon_stance() -> void:
	if ctrl.current_weapon != null:
		ctrl.current_stance_pos = ctrl.current_weapon.weapon_position
		ctrl.current_stance_rot = ctrl.current_weapon.weapon_rotation
	else:
		ctrl.current_stance_pos = ctrl.weapon_start_position
		ctrl.current_stance_rot = ctrl.weapon_start_rotation


func _finish() -> void:
	_tween = null
	phase = Phase.COOLDOWN
	_cooldown_left = profile.get_phase_time(profile.cooldown) if profile != null else 0.0
	if ctrl.weapon_state_chart != null:
		ctrl.send_state_event(&"onMeleeFinish")
	if _cooldown_left <= 0.0:
		phase = Phase.NONE
