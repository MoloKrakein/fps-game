class_name WeaponShooter extends RefCounted
## Everything that happens when a shot leaves the barrel: hitscan rays,
## projectiles, pellet spread, impact effects, damage and ejected casings.

# const IMPACT_DECAL = preload("res://Scenes/debug/impact_node.tscn") # Replace with your actual path!
# const IMPACT_LIFETIME: float = 0.5
var ctrl: WeaponController
var _casing_tube: CasingTube = CasingTube.new()


func _init(controller: WeaponController) -> void:
	ctrl = controller


#region Firing
func fire_hitscan() -> void:
	var weapon: Weapon = ctrl.current_weapon
	var muzzle: Node3D = ctrl.shoot_position
	if weapon == null or muzzle == null:
		return

	var space_state: PhysicsDirectSpaceState3D = muzzle.get_world_3d().direct_space_state
	var muzzle_basis: Basis = muzzle.global_transform.basis
	var from: Vector3 = muzzle.global_transform.origin + ctrl.shoot_position_offset
	var accuracy_spread_degrees: float = get_effective_spread_degrees()

	for i in range(weapon.pellet_count):
		var direction: Vector3 = Weapon.sample_accuracy_direction(muzzle_basis, accuracy_spread_degrees)
		var damage: float = weapon.get_calculated_damage()
		var is_critical: bool = randf() < weapon.get_calculated_crit_chance()

		if weapon.pellet_count > 1:
			direction = (direction + _pellet_spread(muzzle_basis)).normalized()
			damage = _damage_per_pellet()

		if ctrl.next_shot_buff != null and ctrl.next_shot_buff.penetrating:
			_fire_penetrating_pellet(from, direction, damage, weapon, is_critical)
		else:
			var to: Vector3 = from + direction * weapon.shoot_range
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
			var result: Dictionary = space_state.intersect_ray(query)
			if result:
				_resolve_hit(result, direction, damage, weapon, is_critical)


func fire_projectile() -> void:
	var weapon: Weapon = ctrl.current_weapon
	var muzzle: Node3D = ctrl.shoot_position
	if weapon == null or muzzle == null:
		return

	var muzzle_basis: Basis = muzzle.global_transform.basis
	var accuracy_spread_degrees: float = get_effective_spread_degrees()

	for i in range(weapon.pellet_count):
		var projectile: Projectile = weapon.projectile_scene.instantiate() as Projectile
		ctrl.get_tree().current_scene.add_child(projectile)
		projectile.global_position = muzzle.global_position + ctrl.shoot_position_offset

		var direction: Vector3 = Weapon.sample_accuracy_direction(muzzle_basis, accuracy_spread_degrees)
		var damage: float = weapon.get_calculated_damage()
		var is_critical: bool = randf() < weapon.get_calculated_crit_chance()

		if weapon.pellet_count > 1:
			direction = (direction + _pellet_spread(muzzle_basis)).normalized()
			damage = _damage_per_pellet()

		var projectile_velocity: Vector3 = direction * weapon.get_muzzle_velocity_mps()

		projectile.look_at(projectile.global_position + direction, Vector3.UP)
		projectile.setup(
			projectile_velocity,
			damage,
			ctrl.player,
			weapon.ammo_type == Weapon.WeaponAmmoType.EXPLOSIVE,
			weapon.explosion_radius,
			weapon.get_calculated_damage_for(weapon.explosion_damage),
			weapon.explosion_falloff,
			weapon.explosion_force,
			_get_armor_penetration(weapon),
			weapon.headshot_multiplier
		)
		projectile.set_combat_modifiers(
			is_critical,
			weapon.get_calculated_crit_multiplier(),
			weapon.get_calculated_impact_multiplier() * (1.5 if is_critical else 1.0),
			weapon.bypass_armor_gating
		)


## Extra random offset for multi-pellet weapons (shotguns).
func _pellet_spread(muzzle_basis: Basis) -> Vector3:
	var angle: float = ctrl.current_weapon.spread_angle
	var spread_x: float = randf_range(-angle, angle)
	var spread_y: float = randf_range(-angle, angle)
	return Vector3(spread_x, spread_y, 0) * muzzle_basis


func _damage_per_pellet() -> float:
	var weapon: Weapon = ctrl.current_weapon
	return (weapon.get_calculated_damage() / weapon.pellet_count) * 10
#endregion


#region Accuracy
func get_effective_spread_degrees() -> float:
	var weapon: Weapon = ctrl.current_weapon
	if weapon == null:
		return 0.0

	var base_spread_degrees: float = weapon.get_accuracy_spread_degrees()

	var move_penalty: float = 1.0
	var player: PlayerController = ctrl.player
	if player != null:
		var stats: PlayerStats = player.player_stats
		var fool_movement: bool = (
			stats != null
			and stats.has_flag("fool_no_movement_spread")
			and (player.is_diving or player.is_sliding)
		)
		if not fool_movement:
			var speed: float = player.velocity.length()
			if not player.is_on_floor():
				move_penalty = 3.5 # In-air jump penalty
			elif speed > 5.0:
				move_penalty = 2.0 # Sprint penalty
			elif speed > 0.5:
				move_penalty = 1.3 # Walking penalty
	if ctrl.is_aiming:
		move_penalty *= 0.5 # Aiming reduces movement penalty

	var total_spread_degrees: float = (
		base_spread_degrees
		* ctrl.stance_accuracy_modifier
		* ctrl.accuracy_modifier
		* move_penalty
		+ ctrl.dynamic_accuracy_spread
	)
	if ctrl.player != null and ctrl.player.player_stats != null:
		var stats: PlayerStats = ctrl.player.player_stats
		total_spread_degrees *= stats.get_stat("spread_multiplier", 1.0)
		if ctrl.is_aiming and stats.has_flag("aim_steadiness"):
			total_spread_degrees *= 0.8
	return maxf(0.0, total_spread_degrees * ctrl.get_spread_multiplier())

func get_effective_spread() -> float:
	return deg_to_rad(get_effective_spread_degrees())
#endregion


#region Impact & damage
## One hitscan hit: damage (with enemy hitboxes / headshots) and the matching effect.
func _resolve_hit(
		result: Dictionary,
		direction: Vector3,
		damage: float,
		weapon: Weapon,
		is_critical: bool,
		penetration_bonus: float = 0.0
) -> void:
	var hit: Dictionary = HitResolver.apply_hit(
		result.collider,
		result.position,
		result.normal,
		direction,
		damage,
		ctrl.player,
		weapon.headshot_multiplier,
		clampf(_get_armor_penetration(weapon) + penetration_bonus, 0.0, 1.0),
		is_critical,
		weapon.get_calculated_crit_multiplier(),
		weapon.get_calculated_impact_multiplier() * (1.5 if is_critical else 1.0),
		weapon.bypass_armor_gating
	)
	if hit.flesh:
		HitEffects.spawn_flesh_hit(ctrl.get_tree().current_scene, hit.position, result.normal, direction, hit.headshot)
	# else:
	# 	# _spawn_impact_effect(result.position)
	# 	ImpactFX.Spaw
		else:
		ImpactFX.spawn_surface_hit(ctrl.get_tree().current_scene, result.position, result.normal, result.collider)


func _fire_penetrating_pellet(
	origin: Vector3,
	direction: Vector3,
	base_damage: float,
	weapon: Weapon,
	is_critical: bool
) -> void:
	var buff: WeaponShotBuff = ctrl.next_shot_buff
	if buff == null:
		return
	var ray_from: Vector3 = origin
	var ray_to: Vector3 = origin + direction * weapon.shoot_range
	var exclusions: Array[RID] = []
	var cover_passed: bool = false
	var first_enemy: BaseEnemy
	var enemy_hits: int = 0
	var space_state: PhysicsDirectSpaceState3D = ctrl.shoot_position.get_world_3d().direct_space_state
	for _hit_index: int in range(8):
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			ray_from, ray_to
		)
		query.exclude = exclusions
		var result: Dictionary = space_state.intersect_ray(query)
		if result.is_empty():
			return
		var collision: CollisionObject3D = result.get("collider") as CollisionObject3D
		if collision == null:
			return
		var enemy: BaseEnemy = _find_enemy(collision)
		if enemy == null:
			if cover_passed:
				return
			cover_passed = true
		else:
			if enemy == first_enemy:
				pass
			elif enemy_hits >= 2:
				return
			else:
				if enemy_hits == 0:
					first_enemy = enemy
				enemy_hits += 1
				_resolve_hit(
					result,
					direction,
					base_damage * buff.damage_multiplier,
					weapon,
					is_critical,
					buff.armor_penetration_bonus
				)
				if enemy_hits >= 2:
					return
		exclusions.append(collision.get_rid())
		ray_from = result.position + direction * 0.02
		


func _find_enemy(collider: CollisionObject3D) -> BaseEnemy:
	var node: Node = collider
	while node != null:
		if node is BaseEnemy:
			return node as BaseEnemy
		node = node.get_parent()
	return null


func _get_armor_penetration(weapon: Weapon) -> float:
	var bonus: float = 0.0
	if ctrl.player != null and ctrl.player.player_stats != null:
		bonus = ctrl.player.player_stats.get_stat("armor_penetration_bonus", 0.0)
	return clampf(weapon.armor_penetration + bonus, 0.0, 1.0)


func _spawn_impact_effect(hit_position: Vector3) -> void:
	if IMPACT_DECAL:
		var marker: Node3D = IMPACT_DECAL.instantiate()
		ctrl.get_tree().current_scene.add_child(marker)
		marker.global_transform.origin = hit_position

		# Not a true object pool (it still frees the node), but far cheaper than building meshes per hit.
		ctrl.get_tree().create_timer(IMPACT_LIFETIME).timeout.connect(marker.queue_free)


## Legacy direct damage (no hitboxes / headshots). fire_hitscan() now goes through HitResolver.
func _apply_damage_to_target(target: Node3D, damage: float) -> void:
	if target == null or damage <= 0:
		return

	var health_component = target.get_node_or_null("HealthComponent")
	if health_component and health_component.has_method("take_damage"):
		health_component.take_damage(damage, ctrl.owner)
#endregion


#region Casings
## casing_type: "empty" = spent casing, "alive" = unfired round (used when racking the slide).
func eject_casing(casing_type: String = "empty") -> void:
	var weapon: Weapon = ctrl.current_weapon
	if weapon == null or ctrl.casing_position == null:
		return

	var profile: CasingEjectionProfile = weapon.casing_profile
	var count: int = 1
	if casing_type == "empty":
		count = _casing_tube.add_shot(profile)

	for index: int in range(count):
		_spawn_casing(weapon, casing_type, profile, index)


func flush_casing_tube() -> void:
	var weapon: Weapon = ctrl.current_weapon
	if weapon == null or ctrl.casing_position == null:
		_casing_tube.reset()
		return

	var count: int = _casing_tube.flush()
	for index: int in range(count):
		_spawn_casing(weapon, "empty", weapon.casing_profile, index)


func _spawn_casing(weapon: Weapon, casing_type: String,
		profile: CasingEjectionProfile, index: int) -> void:
	var casing_scene: PackedScene = null
	match casing_type:
		"empty":
			casing_scene = weapon.bullet_case_scene
		"alive":
			casing_scene = weapon.alive_bullet_scene

	if casing_scene == null:
		return

	var casing: BulletCasing = casing_scene.instantiate() as BulletCasing
	ctrl.get_tree().current_scene.add_child(casing)
	casing.global_transform = ctrl.casing_position.global_transform
	casing.scale = weapon.bullet_case_scale

	if profile != null:
		var inherited_velocity: Vector3 = Vector3.ZERO
		if ctrl.player != null:
			inherited_velocity = ctrl.player.velocity
		casing.eject_with_profile(ctrl.casing_position, profile, inherited_velocity, index)
		return

	# Read the basis AFTER scaling, as before.
	var right_dir: Vector3 = casing.global_transform.basis.x
	var up_dir: Vector3 = casing.global_transform.basis.y
	var forward_dir: Vector3 = -casing.global_transform.basis.z

	var eject_dir: Vector3 = (
		right_dir * randf_range(0.8, 1.2) +
		up_dir * randf_range(0.3, 0.6) +
		forward_dir * randf_range(-0.2, 0.2)
	).normalized()

	var linear_velocity: Vector3 = eject_dir * randf_range(2.0, 4.0) * 5.0
	if ctrl.player:
		linear_velocity += ctrl.player.velocity * 0.5

	var torque: Vector3 = Vector3(
		randf_range(-1.0, 1.0),
		randf_range(-1.0, 1.0),
		randf_range(-1.0, 1.0)
	).normalized() * randf_range(0.5, 1.5) * 10.0

	casing.eject(linear_velocity, torque)


#endregion
