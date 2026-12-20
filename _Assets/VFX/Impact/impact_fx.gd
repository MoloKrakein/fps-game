class_name ImpactFX
extends RefCounted
## Single entry point for bullet impact visuals. Static, no autoload needed.
## Bullet hole decals (pooled) + puff / debris bursts taken from the SurfaceProfile scenes.
##
## Usage (hitscan or projectile):
##   ImpactFX.spawn_surface_hit(get_tree().current_scene, hit_pos, hit_normal, collider)
##
## Surface type: put metadata "surface_type" (e.g. &"concrete") on the collider to pick
## res://_Assets/VFX/Impact/surface_profiles/<surface_type>.tres. No metadata = "default".

const POOL_SIZE := 96
## Shotguns fire many pellets in one frame; extra decals past this are skipped.
const MAX_DECALS_PER_FRAME := 4
## Same idea for puff / debris bursts.
const MAX_BURSTS_PER_FRAME := 2
## Decal box depth (Decal size.y). Keep small so it does not wrap around corners.
const DECAL_DEPTH := 0.12
## Render layers the decal projects onto. Layer 1 = default level geometry.
## Put enemies / viewmodel on another render layer if holes show up on them.
const DECAL_CULL_MASK := 1

## Default bullet hole spritesheet (2x2 grid, empty cells are skipped).
const DEFAULT_HOLE_SHEET := "res://Art/2D/VFX/custom_vfx/Bullet_hole_1-Sheet.png"
const DEFAULT_SHEET_COLUMNS := 2
const DEFAULT_SHEET_ROWS := 2

## Note the leading underscore in _Assets.
const PROFILE_DIR := "res://_Assets/VFX/Impact/surface_profiles/"
## Profile used when a collider has no "surface_type" metadata. Assign puff / debris scenes in this .tres.
const DEFAULT_PROFILE_PATH := "res://Resources/VFX/Impact Profiles/generic_impact_profile.tres"

static var decals_enabled: bool = true
static var bursts_enabled: bool = true

static var _pool_root: Node3D
# Untyped on purpose: entries can become freed objects (decal attached to a prop that got freed).
static var _slots: Array = []
static var _next: int = 0
static var _frame: int = -1
static var _frame_count: int = 0
static var _burst_frame: int = -1
static var _burst_count: int = 0
static var _default_profile: SurfaceProfile
static var _profile_cache: Dictionary = {}


## Spawns the visuals for a bullet hitting world geometry (not flesh).
static func spawn_surface_hit(
		root: Node,
		position: Vector3,
		normal: Vector3,
		collider: Object = null,
		profile: SurfaceProfile = null) -> void:
	if root == null or not root.is_inside_tree():
		return
	if _is_flesh(collider):
		return
	if not _take_frame_budget():
		return

	var surface_name: StringName = _surface_name_of(collider)
	var p: SurfaceProfile = profile if profile != null else get_surface_profile(surface_name)
	var n := normal.normalized() if normal.length_squared() > 0.0001 else Vector3.UP

	if decals_enabled:
		_spawn_decal(root, p, position, n, collider)
	if bursts_enabled:
		_spawn_bursts(root, p, position, n, surface_name)


## Loads <PROFILE_DIR>/<surface_name>.tres (cached). Falls back to a code-built default.
static func get_surface_profile(surface_name: StringName = &"default") -> SurfaceProfile:
	if _profile_cache.has(surface_name):
		return _profile_cache[surface_name]

	var profile: SurfaceProfile = null
	var path := DEFAULT_PROFILE_PATH if surface_name == &"default" else "%s%s.tres" % [PROFILE_DIR, surface_name]
	if ResourceLoader.exists(path):
		profile = load(path) as SurfaceProfile
		# A .tres only stores the sheet; the per-frame textures have to be cut at runtime.
		if profile != null and profile.hole_albedo.is_empty() and profile.hole_sheet != null:
			profile.build_hole_frames()
	if profile == null:
		profile = _get_default_profile()

	_profile_cache[surface_name] = profile
	return profile


static func _surface_name_of(collider: Object) -> StringName:
	if collider != null and collider.has_meta(&"surface_type"):
		return StringName(str(collider.get_meta(&"surface_type")))
	return &"default"


#region Decal
static func _spawn_decal(root: Node, p: SurfaceProfile, position: Vector3, n: Vector3, collider: Object) -> void:
	if p.hole_albedo.is_empty():
		return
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
#endregion


#region Puff / debris bursts
static func _spawn_bursts(root: Node, p: SurfaceProfile, position: Vector3, n: Vector3, surface_name: StringName) -> void:
	if p.puff_particles == null and p.debris_particles == null:
		if not p.has_meta(&"warned_no_bursts"):
			p.set_meta(&"warned_no_bursts", true)
			push_warning("ImpactFX: profile '%s' (%s) has no puff_particles / debris_particles assigned" % [p.surface_name, p.resource_path])
		return
	var frame := Engine.get_physics_frames()
	if frame != _burst_frame:
		_burst_frame = frame
		_burst_count = 0
	if _burst_count >= MAX_BURSTS_PER_FRAME:
		return
	_burst_count += 1

	# Local +Y = surface normal, so particles authored to shoot "up" come out of the wall.
	var basis := _surface_basis(n, 0.0)
	var origin := position + n * 0.02
	# add a small offset start time so the particles don't all start at the same frame (which looks weird for multiple pellets hitting at once)
	var start_time := randf() * 0.1
	if p.puff_particles != null:
		_spawn_burst(p.puff_particles, root, origin, basis, surface_name, start_time)
	if p.debris_particles != null:
		_spawn_burst(p.debris_particles, root, origin, basis, surface_name, start_time)



static func _spawn_burst(scene: PackedScene, root: Node, origin: Vector3, basis: Basis, surface_name: StringName, start_time: float) -> void:
	var inst := scene.instantiate() as Node3D
	inst.set_meta(&"start_time", start_time)
	if inst == null:
		push_warning("ImpactFX: burst scene root must be a Node3D / GPUParticles3D")
		return
	var particles: Array[GPUParticles3D] = []
	_collect_particles(inst, particles)
	if particles.is_empty():
		push_warning("ImpactFX: burst scene '%s' has no GPUParticles3D" % scene.resource_path)
		inst.queue_free()
		return
	# boolean spawn chance
	if randf() > 0.5:
		inst.queue_free()
		return
	for fx: GPUParticles3D in particles:
		fx.one_shot = true
		fx.emitting = false
	root.add_child(inst) # _ready runs here (SurfaceDebrisColor duplicates its materials)
	inst.global_transform = Transform3D(basis, origin)

	# Free the whole scene once every particle node in it has finished.
	var remaining: Array[int] = [particles.size()]
	for fx: GPUParticles3D in particles:
		var debris := fx as SurfaceDebrisColor
		if debris != null:
			debris.apply_surface_color(String(surface_name))
		fx.finished.connect(func() -> void:
			remaining[0] -= 1
			if remaining[0] <= 0 and is_instance_valid(inst):
				inst.queue_free())
		fx.restart()
		fx.set_meta(&"start_time", start_time)
		fx.emitting = true


static func _collect_particles(node: Node, out: Array[GPUParticles3D]) -> void:
	var gp := node as GPUParticles3D
	if gp != null:
		out.append(gp)
	for child: Node in node.get_children():
		_collect_particles(child, out)
#endregion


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
