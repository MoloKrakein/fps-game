class_name WeaponMelee extends RefCounted
## Quick melee. The swing is played from the knife model's own AnimationPlayer (see MeleeModel).
## This class spawns the model, runs the clip with the player's real-time delta, hides and
## returns the gun, and resolves the hit sweep. It does no procedural posing or tweening.
##
## Phases follow the clip:
##   HOLSTER  - clip started, gun not hidden yet (only while MeleeProfile.gun_hide_delay > 0)
##   WINDUP   - clip playing, before the frame of impact
##   STRIKE   - the frame of impact; the sweep runs here (a single-frame marker)
##   RECOVERY - clip playing after the impact
##   RETURN   - gun is back and playing its Equip animation
##   COOLDOWN - extra lockout from MeleeProfile.cooldown

enum Phase { NONE, HOLSTER, WINDUP, STRIKE, RECOVERY, RETURN, COOLDOWN }

## Safety net: if a clip never reports that it finished, end the swing this long after its length.
const SWING_TIMEOUT_GRACE: float = 0.5
## Fire lockout held between request() and start(), replaced by the exact length in start().
const GUARD_LOCK_TIME: float = 5.0

var ctrl: WeaponController
var profile: MeleeProfile
var phase: Phase = Phase.NONE

var _knife: MeleeModel
var _clip: StringName = &""
var _clip_speed: float = 1.0
var _clip_length: float = 0.0 # real seconds the swing lasts at the current speed
var _elapsed: float = 0.0
var _hit_time: float = 0.0
var _hit_from_clip: bool = false
var _hit_done: bool = false
var _gun_hide_time: float = 0.0
var _gun_hidden: bool = false
var _return_left: float = 0.0
var _cooldown_left: float = 0.0
var _pre_melee_fire_timer: float = 0.0
var _hit_targets: Dictionary = {}
var _warned_no_clip: bool = false


func _init(controller: WeaponController) -> void:
	ctrl = controller


func set_profile(new_profile: MeleeProfile) -> void:
	profile = new_profile
	if profile != null:
		profile.stats_component = ctrl.player_stats_component


## Call every frame with the player's real-time delta.
func process(delta: float) -> void:
	match phase:
		Phase.HOLSTER, Phase.WINDUP, Phase.STRIKE, Phase.RECOVERY:
			_process_swing(delta)
		Phase.RETURN:
			_return_left -= delta
			if _return_left <= 0.0:
				_finish()
		Phase.COOLDOWN:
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
	if phase == Phase.NONE:
		# The state chart has not entered MeleeState yet. start() sets the exact lockout when it does.
		ctrl.fire_timer = _pre_melee_fire_timer


## Called by the MeleeState of the weapon state chart.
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
	_elapsed = 0.0
	_hit_done = false
	_gun_hidden = false
	_clip = _knife.find_swing_clip(profile.swing_animation)
	if _clip == &"":
		_start_without_clip()
		return

	_clip_speed = profile.get_swing_speed()
	_clip_length = _knife.get_clip_length(_clip) / _clip_speed
	_hit_from_clip = _knife.clip_has_hit_event(_clip)
	_hit_time = _clip_length * clampf(profile.hit_frame_ratio, 0.0, 1.0)
	_gun_hide_time = profile.get_phase_time(profile.gun_hide_delay)

	_knife.hit_frame.connect(_on_hit_frame)
	_knife.swing_finished.connect(_on_swing_finished)
	if not _knife.play_swing(_clip):
		push_error("WeaponMelee could not play the swing clip '%s'." % _clip)
		cancel()
		return

	ctrl.fire_timer = maxf(
		_pre_melee_fire_timer,
		_clip_length + _get_gun_return_time() + profile.get_phase_time(profile.cooldown)
	)
	_knife.visible = true
	_play_sound_event(&"draw")
	if not profile.hide_gun_during_swing or _gun_hide_time <= 0.0:
		if profile.hide_gun_during_swing:
			_hide_gun()
		phase = Phase.WINDUP


func cancel() -> void:
	if phase == Phase.NONE:
		return
	_disconnect_knife()
	_free_knife()
	_show_gun()
	_restore_weapon_stance()
	phase = Phase.NONE
	_cooldown_left = 0.0
	_return_left = 0.0
	_pre_melee_fire_timer = 0.0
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
	_pre_melee_fire_timer = ctrl.fire_timer
	ctrl.fire_timer = maxf(ctrl.fire_timer, GUARD_LOCK_TIME)

	var mount: Node = ctrl.player.weapon_mount
	if mount != null and mount.has_method(&"is_mounted") and bool(mount.call(&"is_mounted")):
		if mount.has_method(&"force_unmount"):
			mount.call(&"force_unmount")
		else:
			push_warning("WeaponMelee: mounted weapon cannot be unmounted by this WeaponMount.")


#region Swing (driven by the model's own animation)
func _process_swing(delta: float) -> void:
	_elapsed += delta
	if _clip != &"" and is_instance_valid(_knife):
		# May emit hit_frame and swing_finished, which can end the swing.
		_knife.advance_swing(delta * _clip_speed)
	if not _is_swinging():
		return

	if phase == Phase.HOLSTER and profile.hide_gun_during_swing and _elapsed >= _gun_hide_time:
		_hide_gun()
		phase = Phase.WINDUP
	if not _hit_done and not _hit_from_clip and _elapsed >= _hit_time:
		_on_hit_frame()
	if not _is_swinging():
		return
	if _elapsed >= _clip_length + (0.0 if _clip == &"" else SWING_TIMEOUT_GRACE):
		_end_swing()


## The clip reached its impact frame (melee_hit() key), or the fallback ratio time passed.
func _on_hit_frame() -> void:
	if _hit_done or not _is_swinging():
		return
	_hit_done = true
	phase = Phase.STRIKE
	_sweep()
	if _is_swinging():
		phase = Phase.RECOVERY


func _on_swing_finished() -> void:
	_end_swing()


func _end_swing() -> void:
	if not _is_swinging():
		return
	if not _hit_done:
		# The clip ended before its hit moment was reached: still resolve the swing once.
		_hit_done = true
		_sweep()
	_disconnect_knife()
	_free_knife()
	_show_gun()
	phase = Phase.RETURN
	_return_left = _start_gun_return()
	if _return_left <= 0.0:
		_finish()


## Used when the knife model has no clip: gameplay only (timer, hit, gun stays visible).
func _start_without_clip() -> void:
	if not _warned_no_clip:
		_warned_no_clip = true
		push_warning(
			"WeaponMelee: the knife model has no swing clip. Add a clip to its AnimationPlayer (see melee_model.gd). Running without visuals."
		)
	_free_knife()
	_clip_speed = 1.0
	_clip_length = profile.get_phase_time(profile.fallback_swing_time)
	_hit_from_clip = false
	_hit_time = _clip_length * clampf(profile.hit_frame_ratio, 0.0, 1.0)
	_gun_hide_time = INF
	ctrl.fire_timer = maxf(_pre_melee_fire_timer, _clip_length + profile.get_phase_time(profile.cooldown))
	phase = Phase.WINDUP


func _is_swinging() -> bool:
	return phase == Phase.HOLSTER or phase == Phase.WINDUP or phase == Phase.STRIKE or phase == Phase.RECOVERY
#endregion


#region Gun hide / return
func _hide_gun() -> void:
	if is_instance_valid(ctrl.current_weapon_model):
		ctrl.current_weapon_model.visible = false
		_gun_hidden = true


func _show_gun() -> void:
	if is_instance_valid(ctrl.current_weapon_model):
		ctrl.current_weapon_model.visible = true


## Seconds the gun's own Equip clip takes (0 when disabled or the gun has none).
func _get_gun_return_time() -> float:
	if profile == null or not profile.hide_gun_during_swing or not profile.play_gun_equip_on_return:
		return 0.0
	var gun_animation: WeaponAnimation = ctrl.weapon_animation_player
	if gun_animation == null:
		return 0.0
	return gun_animation.get_animation_length("Equip")


## Plays the gun's Equip clip as it comes back. Returns how long that takes.
func _start_gun_return() -> float:
	if not _gun_hidden:
		return 0.0
	var length: float = _get_gun_return_time()
	if length <= 0.0:
		return 0.0
	ctrl.weapon_animation_player.play_animation("Equip")
	ctrl.fire_timer = maxf(ctrl.fire_timer, length)
	return length
#endregion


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
	_knife.scale = profile.knife_scale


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


func _play_sound_event(event: StringName) -> void:
	if profile == null or profile.sound_profile == null:
		return
	if event == &"draw":
		_play_sound(profile.sound_profile.draw)


func _disconnect_knife() -> void:
	if not is_instance_valid(_knife):
		return
	if _knife.hit_frame.is_connected(_on_hit_frame):
		_knife.hit_frame.disconnect(_on_hit_frame)
	if _knife.swing_finished.is_connected(_on_swing_finished):
		_knife.swing_finished.disconnect(_on_swing_finished)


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
	_pre_melee_fire_timer = 0.0
	phase = Phase.COOLDOWN
	_cooldown_left = profile.get_phase_time(profile.cooldown) if profile != null else 0.0
	if ctrl.weapon_state_chart != null:
		ctrl.send_state_event(&"onMeleeFinish")
	if _cooldown_left <= 0.0:
		phase = Phase.NONE
