class_name ImpactFX
extends RefCounted
## Single entry point for bullet impact visuals. Static, no autoload needed.
## Phase 1: pooled bullet hole decals.
##
## Usage (hitscan or projectile):
##   ImpactFX.spawn_surface_hit(get_tree().current_scene, hit_pos, hit_normal, collider)

const POOL_SIZE := 96
## Shotguns fire many pellets in one frame; extra decals past this are skipped.
const MAX_DECALS_PER_FRAME := 4
## Decal box depth (Decal size.y). Keep small so it does not wrap around corners.
const DECAL_DEPTH := 0.12
## Render layers the decal projects onto. Layer 1 = default level geometry.
## Put enemies / viewmodel on another render layer if holes show up on them.
const DECAL_CULL_MASK := 1

## Default bullet hole spritesheet (2x2 grid, empty cells are skipped).
const DEFAULT_HOLE_SHEET := "res://Art/2D/VFX/custom_vfx/Bullet_hole_1-Sheet.png"
const DEFAULT_SHEET_COLUMNS := 2
const DEFAULT_SHEET_ROWS := 2

static var decals_enabled: bool = true

static var _pool_root: Node3D
# Untyped on purpose: entries can become freed objects (decal attached to a prop that got freed).
static var _slots: Array = []
static var _next: int = 0
static var _frame: int = -1
static var _frame_count: int = 0
static var _default_profile: SurfaceProfile


## Spawns the visuals for a bullet hitting world geometry (not flesh).
static func spawn_surface_hit(
		root: Node,
		position: Vector3,
		normal: Vector3,
		collider: Object = null,
		profile: SurfaceProfile = null) -> void:
	if not decals_enabled or root == null or not root.is_inside_tree():
		return
	if _is_flesh(collider):
		return
	if not _take_frame_budget():
		return

	var p: SurfaceProfile = profile if profile != null else _get_default_profile()
	if p.hole_albedo.is_empty():
		return

	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP
	var decal := _acquire_decal(root)
	if decal == null:
		return

	var variant := randi() % p.hole_albedo.size()
	var size := randf_range(p.hole_size_range.x, p.hole_size_range.y)

	decal.texture_albedo = p.hole_albedo[variant]
	decal.texture_normal = p.hole_normal[variant] if variant < p.hole_normal.size() else null
	decal.size = Vector3(size, DECAL_DEPTH, size)
	decal.modulate = p.hole_tint
	decal.show()

	# The decal projects along its local -Y, so local +Y must be the surface normal.
	# Offset a little along the normal so the box straddles the surface (mostly in front of it).
	decal.global_transform = Transform3D(
			_surface_basis(n, randf() * TAU),
			position + n * (DECAL_DEPTH * 0.25))

	# Holes on physics props follow them.
	if collider is RigidBody3D:
		decal.reparent(collider as Node, true)

	_start_fade(decal, p)


static func _take_frame_budget() -> bool:
	var frame := Engine.get_physics_frames()
	if frame != _frame:
		_frame = frame
		_frame_count = 0
	if _frame_count >= MAX_DECALS_PER_FRAME:
		return false
	_frame_count += 1
	return true


static func _is_flesh(collider: Object) -> bool:
	var node := collider as Node
	while node != null:
		if node is BaseEnemy:
			return true
		node = node.get_parent()
	return false


static func _surface_basis(normal: Vector3, roll: float) -> Basis:
	var ref := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var x := ref.cross(normal).normalized()
	var z := x.cross(normal).normalized()
	return Basis(x, normal, z).rotated(normal, roll)


static func _ensure_pool_root(root: Node) -> bool:
	if _pool_root != null and is_instance_valid(_pool_root) and _pool_root.is_inside_tree():
		return true
	_pool_root = Node3D.new()
	_pool_root.name = "ImpactDecalPool"
	root.add_child(_pool_root)
	_slots.clear()
	_next = 0
	return true


static func _acquire_decal(root: Node) -> Decal:
	_ensure_pool_root(root)

	if _slots.size() < POOL_SIZE:
		var fresh := _make_decal()
		_pool_root.add_child(fresh)
		_slots.append(fresh)
		return fresh

	# Pool is full: recycle the oldest.
	var decal = _slots[_next]
	if decal == null or not is_instance_valid(decal):
		decal = _make_decal()
		_pool_root.add_child(decal)
		_slots[_next] = decal
	elif decal.get_parent() != _pool_root:
		decal.reparent(_pool_root, false)
	_next = (_next + 1) % POOL_SIZE

	if decal.has_meta(&"fx_tween"):
		var old: Tween = decal.get_meta(&"fx_tween")
		if old != null and old.is_valid():
			old.kill()
	return decal


static func _make_decal() -> Decal:
	var d := Decal.new()
	d.cull_mask = DECAL_CULL_MASK
	d.upper_fade = 0.3
	d.lower_fade = 0.3
	d.normal_fade = 0.3
	d.distance_fade_enabled = true
	d.distance_fade_begin = 35.0
	d.distance_fade_length = 10.0
	return d


static func _start_fade(decal: Decal, p: SurfaceProfile) -> void:
	var tw := decal.create_tween()
	tw.tween_interval(maxf(p.hole_lifetime - p.hole_fade_time, 0.0))
	tw.tween_property(decal, "modulate:a", 0.0, p.hole_fade_time)
	tw.tween_callback(decal.hide)
	decal.set_meta(&"fx_tween", tw)


static func _get_default_profile() -> SurfaceProfile:
	if _default_profile != null:
		return _default_profile
	var p := SurfaceProfile.new()
	p.surface_name = &"default"
	if ResourceLoader.exists(DEFAULT_HOLE_SHEET):
		p.hole_sheet = load(DEFAULT_HOLE_SHEET)
		p.hole_sheet_columns = DEFAULT_SHEET_COLUMNS
		p.hole_sheet_rows = DEFAULT_SHEET_ROWS
		p.build_hole_frames()
	if p.hole_albedo.is_empty():
		push_warning("ImpactFX: no bullet hole frames built from %s" % DEFAULT_HOLE_SHEET)
	_default_profile = p
	return p

# function to call the surface profile to get the debris particles and puff particles
static func get_surface_profile(surface_name: String) -> SurfaceProfile:
	var profile := SurfaceProfile.new()
	profile.surface_name = surface_name
	# Load the surface profile resource based on the surface name for now debugging purposes, get the path to the resource based on the default
	var profile_path := "res://Assets/VFX/Impact/surface_profiles/%s.tres" % surface_name
	if ResourceLoader.exists(profile_path):
		profile = load(profile_path)
	else:
		push_warning("ImpactFX: no surface profile found for %s, using default" % surface_name)
		profile = _get_default_profile()
	return profile

# function to spawn the debris particles and puff particles based on the surface profile
static func spawn_debris_and_puff(root: Node, position: Vector3, normal: Vector3, surface_name: String) -> void:
	var profile := get_surface_profile(surface_name)
	if profile.debris_particles != null:
		var debris := profile.debris_particles.instantiate() as GPUParticles3D
		if debris != null:
			root.add_child(debris)
			debris.global_transform.origin = position
			debris.emitting = true
	if profile.puff_particles != null:
		var puff := profile.puff_particles.instantiate() as GPUParticles3D
		if puff != null:
			root.add_child(puff)
			puff.global_transform.origin = position
			puff.emitting = true
		elif profile.debris_particles == null:
		push_warning("ImpactFX: no debris particles found for surface profile %s" % surface_name)
	elif profile.puff_particles == null:
		push_warning("ImpactFX: no puff particles found for surface profile %s" % surface_name)