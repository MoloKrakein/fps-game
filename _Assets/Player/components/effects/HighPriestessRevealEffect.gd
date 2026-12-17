class_name HighPriestessRevealEffect extends PerkEffect
## The High Priestess, slot I (Identity): hidden knowledge.
##  - Holding aim for a moment marks the weak point of every enemy in view.
##  - Gadget "opening_sight": marks every weak point in range for a few seconds, through walls.

const CARD_ID: StringName = &"DECK_02"
const GADGET_ID: StringName = &"opening_sight"

@export var aim_hold_seconds: float = 1.0
@export var scan_interval: float = 0.2
@export var scan_radius: float = 30.0
## Must be longer than scan_interval, or the marker flickers between scans.
@export var passive_mark_seconds: float = 0.35
@export var gadget_mark_seconds: float = 3.0

var _aim_time: float = 0.0
var _scan_left: float = 0.0
var _markers: Dictionary[EnemyHitbox, Dictionary] = {}
var _head_hitboxes: Dictionary[BaseEnemy, EnemyHitbox] = {}


func _init() -> void:
	effect_id = &"high_priestess_reveal"


func _on_activate() -> void:
	listen(EventBus.on_gadget_activated, _on_gadget_activated)


func _on_deactivate() -> void:
	_clear_markers()
	_head_hitboxes.clear()
	_aim_time = 0.0
	_scan_left = 0.0


func _on_tick(delta: float) -> void:
	_expire_markers()
	var controller: WeaponController = ctx.weapon_controller()
	if controller == null or not controller.is_aiming:
		_aim_time = 0.0
		_scan_left = 0.0
		return
	_aim_time += delta
	if _aim_time < aim_hold_seconds:
		return
	_scan_left -= delta
	if _scan_left > 0.0:
		return
	_scan_left = scan_interval
	_prune_head_cache()
	for enemy: BaseEnemy in ctx.enemies_in_radius(scan_radius):
		var hitbox: EnemyHitbox = _head_hitbox(enemy)
		if hitbox != null and _in_view(hitbox.global_position):
			_mark(hitbox, passive_mark_seconds, false)


func _on_gadget_activated(user: Node, card_id: StringName, gadget_id: StringName) -> void:
	if not ctx.is_player(user) or card_id != CARD_ID or gadget_id != GADGET_ID:
		return
	var gadget: GadgetDef = ctx.resolver.get_active_gadget()
	var radius: float = gadget.radius if gadget != null else scan_radius
	for enemy: BaseEnemy in ctx.enemies_in_radius(radius):
		var hitbox: EnemyHitbox = _head_hitbox(enemy)
		if hitbox != null:
			_mark(hitbox, gadget_mark_seconds, true)


#region Markers
func _mark(hitbox: EnemyHitbox, seconds: float, through_walls: bool) -> void:
	if not is_instance_valid(hitbox):
		return
	var now: int = Time.get_ticks_msec()
	var entry: Dictionary = _markers.get(hitbox, {})
	var keep_through_walls: bool = (
		bool(entry.get("through_walls", false)) and int(entry.get("expires_at", 0)) > now
	)
	var label: Label3D = entry.get("label") as Label3D
	if not is_instance_valid(label):
		label = Label3D.new()
		label.text = "WEAKPOINT"
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.font_size = 24
		label.position = Vector3.UP * 0.2
		hitbox.add_child(label)
	label.no_depth_test = through_walls or keep_through_walls
	_markers[hitbox] = {
		"label": label,
		"expires_at": maxi(int(entry.get("expires_at", 0)), now + int(seconds * 1000.0)),
		"through_walls": through_walls or keep_through_walls,
	}


func _expire_markers() -> void:
	if _markers.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	for hitbox: EnemyHitbox in _markers.keys():
		var entry: Dictionary = _markers[hitbox]
		if is_instance_valid(hitbox) and int(entry.get("expires_at", 0)) > now:
			continue
		var label: Label3D = entry.get("label") as Label3D
		if is_instance_valid(label):
			label.queue_free()
		_markers.erase(hitbox)


func _clear_markers() -> void:
	for entry: Dictionary in _markers.values():
		var label: Label3D = entry.get("label") as Label3D
		if is_instance_valid(label):
			label.queue_free()
	_markers.clear()
#endregion


#region Lookups
## The head hitbox never changes for an enemy, so it is searched once and cached.
func _head_hitbox(enemy: BaseEnemy) -> EnemyHitbox:
	var cached: EnemyHitbox = _head_hitboxes.get(enemy)
	if is_instance_valid(cached):
		return cached
	for node: Node in enemy.find_children("*", "EnemyHitbox", true, false):
		var hitbox: EnemyHitbox = node as EnemyHitbox
		if hitbox != null and hitbox.is_head:
			_head_hitboxes[enemy] = hitbox
			return hitbox
	return null


func _prune_head_cache() -> void:
	for enemy: BaseEnemy in _head_hitboxes.keys():
		if not is_instance_valid(enemy):
			_head_hitboxes.erase(enemy)


func _in_view(world_position: Vector3) -> bool:
	var camera: Camera3D = ctx.player.get_viewport().get_camera_3d()
	if camera == null or camera.is_position_behind(world_position):
		return false
	return camera.get_viewport().get_visible_rect().has_point(
		camera.unproject_position(world_position)
	)
#endregion
