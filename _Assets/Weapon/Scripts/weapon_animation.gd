class_name WeaponAnimation extends Node
## Thin wrapper around the weapon AnimationTree.
## Game timing lives in WeaponActions. This node:
##   - finds the weapon's clips and bones by ROLE (see ClipResolver), so animators can
##     name them differently
##   - plays any action through ONE OneShot layer: right before an action starts it writes
##     the action's clip and fades into the tree, then fires the OneShot
##   - holds the authored mechanism pose while the action is open
##   - sets the action playback speed (ActionSpeed TimeScale)
##   - writes the slide blend value (BoltPosition), driven by SlideDriver
##
## The action path stays shared by every action; the held-open overlay is a separate persistent layer:
##   CloseBolt, OpenBolt -> BoltPosition -> ActionLayer (OneShot) -> output
##   ActionClip -> ActionSpeed -> ActionLayer (shot)
##   ActionLayer + HeldOpenClip -> HeldOpenLayer (slide/handle bones) -> output
##
## USED AS A COMPONENT: instance weapon_animation_rig.tscn under the weapon model root and
## name it "WeaponAnimation". With auto_wire on (default) it finds the model's
## AnimationPlayer and skeleton itself and gives the weapon its own copy of the tree.
## The only per-weapon data is `actions` and, optionally, `clip_map`.

## Node names inside the AnimationTree (part of the scene contract).
const NODE_CLOSE_BOLT: StringName = &"CloseBolt"
const NODE_OPEN_BOLT: StringName = &"OpenBolt"
const NODE_ACTION_CLIP: StringName = &"ActionClip"
const NODE_ACTION_LAYER: StringName = &"ActionLayer"
const NODE_HELD_OPEN_CLIP: StringName = &"HeldOpenClip"
const NODE_HELD_OPEN_LAYER: StringName = &"HeldOpenLayer"

@export_category("Wiring")
## On: find the model's AnimationPlayer and point the tree at it (no paths to set).
## Off: use the tree / player assigned in the scene, as a hand-wired weapon does.
@export var auto_wire: bool = true
## Found automatically as the "AnimationTree" child when empty.
@export var weapon_animation_tree: AnimationTree
## Found automatically under the model root when empty.
@export var animation_player: AnimationPlayer

@export_category("Naming")
## Optional overrides. Leave empty to auto-detect every clip and bone by role.
@export var clip_map: WeaponClipMap

@export_category("Actions")
## Per-weapon action settings: clip role, fades and events (see ActionDef).
@export var actions: Array[ActionDef] = []

@export_category("Tree parameters")
## BoltPosition Blend2: 0 = closed pose, 1 = open pose.
@export var slide_blend_param: String = "parameters/BoltPosition/blend_amount"
## ActionLayer OneShot request.
@export var action_request_param: String = "parameters/ActionLayer/request"
## Blend amount for the persistent mechanism held-open pose.
@export var held_open_blend_param: String = "parameters/HeldOpenLayer/blend_amount"
## TimeScale node on the action clip. Scales the playing clip.
@export var action_speed_param: String = "parameters/ActionSpeed/scale"
## True while the ActionLayer shot is playing or fading out.
@export var action_active_param: String = "parameters/ActionLayer/active"

@export_category("Diagnostics")
## Prints the clip audit (which bones each clip keys) for this weapon when it spawns. Warnings about
## clips that would animate a bone twice are always printed in debug builds.
@export var audit_verbose: bool = false

@export_category("ADS action motion")
## Ease the ADS body-motion scale into and out of weapon actions.
@export_range(0.0, 1.0, 0.01, "suffix:s") var body_damping_blend_time: float = 0.12

## role -> resolved clip name ("" = not found)
var _clips: Dictionary = {}
var _warned_roles: Dictionary = {}
var _slide_paths: Array[String] = []   # track paths of the slide bones, as written in the layer filter
var _skeleton: Skeleton3D
var _slide_driven: bool = false        # the current action's clip animates the slide bone
var _shot_started: bool = false        # the ActionLayer has been seen playing since play_action()
var _shot_wait: float = 0.0            # seconds since play_action() while the shot has not started
var _slide_bone_names: PackedStringArray = PackedStringArray()
var _body_bones: PackedStringArray = PackedStringArray()
var _body_bone_idx: PackedInt32Array = PackedInt32Array()
var _physics_nodes: Array[SkeletonModifier3D] = []
var _active_action_id: StringName = &""
var _damp_pos: float = 1.0
var _damp_rot: float = 1.0
var _damp_requested: bool = false
var _damp_blend: float = 0.0
var _part_cache: Dictionary = {}     # part name -> Node3D (or null)
var _part_original: Dictionary = {}  # Node3D -> visibility before the action changed it
var _warned_parts: Dictionary = {}


func _ready() -> void:
	if auto_wire:
		_auto_wire()
	if weapon_animation_tree == null:
		print("AnimationTree not assigned in WeaponAnimation script.")
		return
	weapon_animation_tree.active = true
	if auto_wire:
		_make_tree_unique()
	weapon_animation_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	resolve_names()


func _process(delta: float) -> void:
	if weapon_animation_tree == null:
		return
	var dt: float = PlayerTime.real(delta)
	weapon_animation_tree.advance(dt)

	# advance() has just written the animated pose into the skeleton, so ADS action
	# scaling adjusts the body pose before it is drawn.
	var active: bool = bool(weapon_animation_tree.get(action_active_param))
	_update_body_scaling(dt, active)
	# The slide bone goes back to the code only after the shot has really played and ended. Right after
	# play_action() the layer can still read "not active" for a frame, which must not count as "ended".
	if active:
		_shot_started = true
	if _slide_driven:
		if _shot_started and not active:
			set_slide_driven(false)
		elif not _shot_started:
			_shot_wait += dt
			if _shot_wait > 0.5:
				set_slide_driven(false) # the shot never started (no clip played): hand the bone back


#region Component wiring
## Finds the AnimationTree child and the model's AnimationPlayer, and points the tree at them.
func _auto_wire() -> void:
	if weapon_animation_tree == null:
		weapon_animation_tree = find_child("AnimationTree", false, false) as AnimationTree
	if weapon_animation_tree == null:
		push_warning("WeaponAnimation: no AnimationTree child found. Instance weapon_animation_rig.tscn.")
		return

	if animation_player == null:
		animation_player = _find_animation_player()
	if animation_player == null:
		push_warning("WeaponAnimation: no AnimationPlayer found under the weapon model.")
		return

	# Track paths are relative to the player's root node, so the tree must use the same one.
	var anim_root: Node = animation_player.get_node_or_null(animation_player.root_node)
	if anim_root != null:
		weapon_animation_tree.root_node = weapon_animation_tree.get_path_to(anim_root)
	weapon_animation_tree.anim_player = weapon_animation_tree.get_path_to(animation_player)


## The first AnimationPlayer under the model root (the rig's parent) that has clips.
func _find_animation_player() -> AnimationPlayer:
	var model_root: Node = get_parent()
	if model_root == null:
		return null
	var first: AnimationPlayer = null
	for node: Node in model_root.find_children("*", "AnimationPlayer", true, false):
		var player: AnimationPlayer = node as AnimationPlayer
		if first == null:
			first = player
		if not player.get_animation_list().is_empty():
			return player
	return first


## Every weapon gets its own copy of the tree, so two weapons alive at once (held, dropped,
## held by an enemy) never share and overwrite each other's clip names and fades.
func _make_tree_unique() -> void:
	var original: AnimationRootNode = weapon_animation_tree.tree_root
	if original == null:
		return
	var copy: AnimationRootNode = original.duplicate(true) as AnimationRootNode
	if copy == null:
		return
	weapon_animation_tree.tree_root = copy

	# Sanity check: the nodes we write to at runtime must not be shared with the original.
	var a: AnimationNodeBlendTree = original as AnimationNodeBlendTree
	var b: AnimationNodeBlendTree = copy as AnimationNodeBlendTree
	if a != null and b != null and a.has_node(NODE_ACTION_LAYER) and b.has_node(NODE_ACTION_LAYER):
		if a.get_node(NODE_ACTION_LAYER) == b.get_node(NODE_ACTION_LAYER):
			push_warning("WeaponAnimation: the tree copy still shares nodes with the original. Two weapons alive at once may overwrite each other's clips.")
#endregion


#region Name resolution (animator-friendly naming)
## Finds every clip and the slide bone(s) by role. Runs on spawn; call it again after
## changing clip_map in code.
func resolve_names() -> void:
	_clips.clear()

	var available: PackedStringArray = PackedStringArray()
	if animation_player != null:
		available = animation_player.get_animation_list()

	var lines: PackedStringArray = PackedStringArray()
	var missing: PackedStringArray = PackedStringArray()
	var critical_missing: PackedStringArray = PackedStringArray()
	var roles: Array[StringName] = []
	roles.append_array(ClipResolver.ALL_ROLES)
	roles.append_array(ClipResolver.OPTIONAL_ROLES)
	for role: StringName in roles:
		var explicit: String = clip_map.get_explicit(role) if clip_map != null else ""
		var clip: String = ClipResolver.resolve_clip(role, available, explicit)
		_clips[role] = clip

		if clip == "" and ClipResolver.OPTIONAL_ROLES.has(role):
			var fallback: StringName = ClipResolver.ROLE_FALLBACKS.get(role, &"")
			if fallback != &"":
				lines.append("  %s -> uses the %s clip" % [String(role).rpad(14), fallback])
			else:
				lines.append("  %s -> not configured" % String(role).rpad(14))
		elif clip == "":
			missing.append(String(role))
			if ClipResolver.CRITICAL_ROLES.has(role):
				critical_missing.append(String(role))
			var why: String = ""
			if explicit != "":
				why = " (clip_map name '%s' does not exist)" % explicit
			lines.append("  %s -> not found yet%s" % [String(role).rpad(14), why])
		else:
			lines.append("  %s -> \"%s\" (%s)" % [String(role).rpad(14), clip, "clip_map" if explicit != "" else "auto"])

	_apply_slide_clips()
	var slide_bones: PackedStringArray = _apply_action_filter()
	if slide_bones.is_empty():
		lines.append("  slide bones    -> NOT FOUND")
	else:
		var explicit_bones: bool = clip_map != null and not clip_map.slide_bones.is_empty()
		lines.append("  slide bones    -> %s (%s)" % [", ".join(slide_bones), "clip_map" if explicit_bones else "auto"])

	if _body_bones.is_empty():
		lines.append("  body bones     -> none found (ADS reload pinning unavailable)")
	else:
		var explicit_body: bool = clip_map != null and not clip_map.body_bones.is_empty()
		lines.append("  body bones     -> %s (%s)" % [", ".join(_body_bones), "clip_map" if explicit_body else "auto"])
	if not _physics_nodes.is_empty():
		lines.append("  physics        -> %d spring bone simulator(s) under the skeleton" % _physics_nodes.size())

	_report(lines, critical_missing, slide_bones.is_empty(), available)
	audit_clips()


## The clip for a role. A role with no clip of its own uses its fallback (quick reload -> empty reload).
func get_clip(role: StringName) -> String:
	var clip: String = _clips.get(role, "")
	if clip == "" and ClipResolver.ROLE_FALLBACKS.has(role):
		return get_clip(ClipResolver.ROLE_FALLBACKS[role])
	return clip


func get_clip_length(role: StringName) -> float:
	var clip: String = get_clip(role)
	if clip == "" or animation_player == null or not animation_player.has_animation(clip):
		return 0.0
	return animation_player.get_animation(clip).length


func _apply_slide_clips() -> void:
	var blend_tree: AnimationNodeBlendTree = weapon_animation_tree.tree_root as AnimationNodeBlendTree
	if blend_tree == null:
		return
	_set_node_clip(blend_tree, NODE_CLOSE_BOLT, ClipResolver.ROLE_SLIDE_CLOSED)
	_set_node_clip(blend_tree, NODE_OPEN_BOLT, ClipResolver.ROLE_SLIDE_OPEN)
	_set_node_clip(blend_tree, NODE_HELD_OPEN_CLIP, ClipResolver.ROLE_HELD_OPEN)


func _set_node_clip(blend_tree: AnimationNodeBlendTree, node_name: StringName, role: StringName) -> void:
	var clip: String = _clips.get(role, "")
	if clip == "" or not blend_tree.has_node(node_name):
		return
	var anim_node: AnimationNodeAnimation = blend_tree.get_node(node_name) as AnimationNodeAnimation
	if anim_node != null and anim_node.animation != StringName(clip):
		anim_node.animation = StringName(clip)
	if anim_node != null and role == ClipResolver.ROLE_HELD_OPEN and animation_player != null \
			and animation_player.has_animation(clip):
		anim_node.start_offset = animation_player.get_animation(clip).length


## The ActionLayer applies every bone EXCEPT the slide bone(s), so the animators' body
## bone names do not matter and an action clip can never fight the code-driven slide.
## Returns the slide bones that were found.
func _apply_action_filter() -> PackedStringArray:
	var skeleton: Skeleton3D = _find_skeleton()
	if skeleton == null:
		push_warning("WeaponAnimation: no Skeleton3D found under the AnimationTree root node.")
		return PackedStringArray()

	var bones: PackedStringArray = PackedStringArray()
	for i: int in skeleton.get_bone_count():
		bones.append(skeleton.get_bone_name(i))

	var explicit: PackedStringArray = clip_map.slide_bones if clip_map != null else PackedStringArray()
	var slide_bones: PackedStringArray = ClipResolver.resolve_slide_bones(bones, explicit)
	var layer: AnimationNodeOneShot = _action_layer()
	if slide_bones.is_empty():
		# No slide bone to protect: let the actions drive every bone so they still show.
		if layer != null:
			layer.filter_enabled = false
		return slide_bones

	var root: Node = weapon_animation_tree.get_node_or_null(weapon_animation_tree.root_node)
	if layer == null or root == null:
		return slide_bones

	var skeleton_path: String = String(root.get_path_to(skeleton))
	var filters: Array = []
	for bone: String in bones:
		if not slide_bones.has(bone):
			filters.append("%s:%s" % [skeleton_path, bone])

	# The weapon body / root bone(s), remembered so their motion can be scaled during an ADS reload.
	var root_bones: PackedStringArray = PackedStringArray()
	for i: int in skeleton.get_bone_count():
		if skeleton.get_bone_parent(i) == -1:
			root_bones.append(skeleton.get_bone_name(i))
	var explicit_body: PackedStringArray = clip_map.body_bones if clip_map != null else PackedStringArray()
	_body_bones = ClipResolver.resolve_body_bones(bones, explicit_body, slide_bones, root_bones)
	_skeleton = skeleton
	_slide_bone_names = slide_bones
	_slide_paths.clear()
	for bone: String in slide_bones:
		_slide_paths.append("%s:%s" % [skeleton_path, bone])
	_body_bone_idx.clear()
	for bone: String in _body_bones:
		var idx: int = skeleton.find_bone(bone)
		if idx >= 0:
			_body_bone_idx.append(idx)

	# Spring bone physics under the skeleton, so it can be calmed while an action plays.
	_physics_nodes.clear()
	for node: Node in skeleton.find_children("*", "SkeletonModifier3D", true, false):
		if node.get_class() == "SpringBoneSimulator3D":
			_physics_nodes.append(node as SkeletonModifier3D)
	layer.set("filters", filters)
	layer.filter_enabled = true
	_apply_held_open_filter()
	return slide_bones


## Keep the held-open clip's bolt/handle pose while letting reload clips animate the rest of the model.
func _apply_held_open_filter() -> void:
	var blend_tree: AnimationNodeBlendTree = weapon_animation_tree.tree_root as AnimationNodeBlendTree
	if blend_tree == null or not blend_tree.has_node(NODE_HELD_OPEN_LAYER):
		return
	var layer: AnimationNodeBlend2 = blend_tree.get_node(NODE_HELD_OPEN_LAYER) as AnimationNodeBlend2
	if layer == null:
		return
	layer.filter_enabled = true
	for path: String in _slide_paths:
		layer.set_filter_path(NodePath(path), true)


func _find_skeleton() -> Skeleton3D:
	var root: Node = weapon_animation_tree.get_node_or_null(weapon_animation_tree.root_node)
	if root == null:
		return null
	var found: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return null
	return found[0] as Skeleton3D


func _report(lines: PackedStringArray, critical_missing: PackedStringArray, no_slide_bone: bool, available: PackedStringArray) -> void:
	var owner_name: String = String(get_parent().name) if get_parent() != null else String(name)
	if OS.is_debug_build():
		print("[WeaponAnimation] name mapping for ", owner_name, "\n", "\n".join(lines))
	# Unfinished action clips are expected while animations are work in progress: they only
	# print. Missing slide clips or bones break the code-driven slide, so those warn.
	if not critical_missing.is_empty() or no_slide_bone:
		push_warning("WeaponAnimation (%s): slide setup incomplete. Missing: %s%s. Clips in this model: %s" % [
			owner_name, ", ".join(critical_missing), " + slide bone" if no_slide_bone else "", ", ".join(available)])
#endregion


#region Actions (reload / rack / equip)
## Plays an action's clip through the ActionLayer. Returns false when the weapon has no
## clip for that role yet: the visual is skipped, gameplay timing is unaffected.
## `speed` scales the clip (1.0 = authored speed). `body_motion` scales the
## body movement and rotation for ADS actions, leaving hands and weapon parts intact.
func play_action(def: ActionDef, speed: float = 1.0, body_motion: Vector2 = Vector2.ONE) -> bool:
	if weapon_animation_tree == null or def == null:
		return false

	var role: StringName = def.get_clip_role()
	var clip: String = get_clip(role)
	if clip == "":
		_note_missing_role(role)
		return false

	var blend_tree: AnimationNodeBlendTree = weapon_animation_tree.tree_root as AnimationNodeBlendTree
	var layer: AnimationNodeOneShot = _action_layer()
	if blend_tree == null or layer == null or not blend_tree.has_node(NODE_ACTION_CLIP):
		push_warning("WeaponAnimation: the tree has no ActionClip / ActionLayer nodes.")
		return false

	var clip_node: AnimationNodeAnimation = blend_tree.get_node(NODE_ACTION_CLIP) as AnimationNodeAnimation
	if clip_node == null:
		return false

	clip_node.animation = StringName(clip)
	_active_action_id = def.id
	if def.id == &"empty_reload" or def.id == &"loaded_reload" or def.id == &"quick_reload":
		# Reload clips own the complete pose and must never blend.
		layer.fadein_time = 0.0
		layer.fadeout_time = 0.0
	else:
		# Rack clips retain their OneShot fades, except clips that explicitly
		# drive the slide/bolt so they remain in sole control of that bone.
		layer.fadein_time = 0.0 if def.drives_slide else def.fade_in
		layer.fadeout_time = 0.0 if def.drives_slide else def.fade_out
	_shot_started = false
	_shot_wait = 0.0
	_damp_pos = body_motion.x
	_damp_rot = body_motion.y
	_damp_requested = body_motion.x < 1.0 or body_motion.y < 1.0
	set_slide_driven(def.drives_slide)
	set_action_speed(speed)
	weapon_animation_tree.set(action_request_param, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	return true


## Scale the action's body bones around their rest pose while ADS, easing both
## the scale-in and restore to avoid snapping at action boundaries.
func _update_body_scaling(dt: float, active: bool) -> void:
	var target: float = 1.0 if (active and _damp_requested) else 0.0
	var step: float = dt / maxf(body_damping_blend_time, 0.001)
	_damp_blend = move_toward(_damp_blend, target, step)
	if _damp_blend <= 0.0001 or _skeleton == null:
		return

	var pos_scale: float = lerpf(1.0, _damp_pos, _damp_blend)
	var rot_scale: float = lerpf(1.0, _damp_rot, _damp_blend)
	for idx: int in _body_bone_idx:
		var rest: Transform3D = _skeleton.get_bone_rest(idx)
		var rest_rot: Quaternion = rest.basis.get_rotation_quaternion()
		var pos: Vector3 = _skeleton.get_bone_pose_position(idx)
		var rot: Quaternion = _skeleton.get_bone_pose_rotation(idx)
		_skeleton.set_bone_pose_position(idx, rest.origin + (pos - rest.origin) * pos_scale)
		_skeleton.set_bone_pose_rotation(idx, rest_rot.slerp(rot, rot_scale))


## Fade the action out (if its clip is still playing) and reset the playback speed.
func end_action() -> void:
	if weapon_animation_tree == null:
		return
	set_action_speed(1.0)
	if _active_action_id == &"empty_reload" or _active_action_id == &"loaded_reload" or _active_action_id == &"quick_reload":
		weapon_animation_tree.set(action_request_param, AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	else:
		weapon_animation_tree.set(action_request_param, AnimationNodeOneShot.ONE_SHOT_REQUEST_FADE_OUT)


## Synchronizes the held-open clip's final frame with WeaponData.bolt_held_open.
func set_bolt_held_open(held: bool) -> void:
	var blend: float = 1.0 if held else 0.0
	if held and get_clip(ClipResolver.ROLE_HELD_OPEN) == "":
		_note_missing_role(ClipResolver.ROLE_HELD_OPEN)
		blend = 0.0
	if weapon_animation_tree != null and weapon_animation_tree.get(held_open_blend_param) != null:
		weapon_animation_tree.set(held_open_blend_param, blend)


## Lets the action layer apply the slide / charging handle bone too (the clip animates it), or hands it back
## to the code. Released automatically when the action has ended.
func set_slide_driven(driven: bool) -> void:
	if driven == _slide_driven:
		return
	var layer: AnimationNodeOneShot = _action_layer()
	if layer == null or _slide_paths.is_empty():
		return
	for path: String in _slide_paths:
		layer.set_filter_path(NodePath(path), driven)
	_slide_driven = driven


## True once the ActionLayer has been seen playing since the last play_action().
func is_action_started() -> bool:
	return _shot_started


func set_action_speed(speed: float) -> void:
	if weapon_animation_tree == null:
		return
	if weapon_animation_tree.get(action_speed_param) == null:
		return # tree has no ActionSpeed node
	weapon_animation_tree.set(action_speed_param, clampf(speed, 0.05, 100.0))


func get_action_def(id: StringName) -> ActionDef:
	for def: ActionDef in actions:
		if def != null and def.id == id:
			return def
	return null


func get_action_def_or_default(id: StringName) -> ActionDef:
	var def: ActionDef = get_action_def(id)
	return def if def != null else make_default_action_def(id)


## A default rack card uses the authored slide tracks when the clip actually moves them.
func make_default_action_def(id: StringName) -> ActionDef:
	var def: ActionDef = ActionDef.make_default(id)
	if id != &"rack" or animation_player == null:
		return def

	var clip: String = get_clip(def.get_clip_role())
	if clip == "" or not animation_player.has_animation(clip):
		return def
	if _animation_moves_slide_bone(animation_player.get_animation(clip)):
		def.drives_slide = true
	return def


func _action_layer() -> AnimationNodeOneShot:
	var blend_tree: AnimationNodeBlendTree = weapon_animation_tree.tree_root as AnimationNodeBlendTree
	if blend_tree == null or not blend_tree.has_node(NODE_ACTION_LAYER):
		return null
	return blend_tree.get_node(NODE_ACTION_LAYER) as AnimationNodeOneShot


func _note_missing_role(role: StringName) -> void:
	if _warned_roles.has(role):
		return
	_warned_roles[role] = true
	print("[WeaponAnimation] no clip for role '", role, "' yet: its visual is skipped (gameplay timing still runs).")
#endregion


#region Clip audit (finds bones that would be animated twice)
const _AUDIT_ACTIONS: Array[StringName] = [
	&"rack", &"rack_hold", &"rack_release", &"rack_empty_open", &"rack_empty_close",
	&"loaded_reload", &"empty_reload", &"quick_reload", &"equip",
]


## Lists which bones each clip keys and warns about setups where one bone is animated by two things at
## once. Runs at spawn in debug builds. Set audit_verbose to print the full table.
func audit_clips() -> void:
	if animation_player == null or not OS.is_debug_build():
		return

	var warnings: PackedStringArray = PackedStringArray()
	var table: PackedStringArray = PackedStringArray()
	var keyed_cache: Dictionary = {}  # clip name -> PackedStringArray of bones

	# pose clips (the code-driven slide base)
	var pose_bones: PackedStringArray = PackedStringArray()
	for role: StringName in [ClipResolver.ROLE_SLIDE_OPEN, ClipResolver.ROLE_SLIDE_CLOSED]:
		var clip: String = get_clip(role)
		if clip == "" or not animation_player.has_animation(clip):
			continue
		var bones: PackedStringArray = _keyed_bones(animation_player.get_animation(clip))
		keyed_cache[clip] = bones
		table.append("  pose   %s  \"%s\"  keys: %s" % [String(role).rpad(13), clip, _join_or_none(bones)])
		if bones.is_empty():
			warnings.append("pose clip '%s' has no bone tracks. If its pose equals the rest pose, the importer removed the tracks (animation/remove_immutable_tracks); that is fine for the closed pose only." % clip)
		for b: String in bones:
			if not pose_bones.has(b):
				pose_bones.append(b)
			if not _slide_bone_names.has(b):
				warnings.append("pose clip '%s' keys '%s', which is not a slide bone: the code's pose and the action clips both animate it. Remove it from the pose clip, or add it to slide_bones in a WeaponClipMap." % [clip, b])

	# action cards and their clips
	var rack_clips: Dictionary = {}  # clip name -> action ids using it
	for id: StringName in _AUDIT_ACTIONS:
		var def: ActionDef = get_action_def_or_default(id)
		var role: StringName = def.get_clip_role()
		var clip: String = get_clip(role)
		if clip == "":
			table.append("  action %s  (no clip for role %s yet)" % [String(id).rpad(13), role])
			continue
		if not animation_player.has_animation(clip):
			continue
		if not keyed_cache.has(clip):
			keyed_cache[clip] = _keyed_bones(animation_player.get_animation(clip))
		var bones: PackedStringArray = keyed_cache[clip]
		table.append("  action %s  \"%s\"  %.2fs  drives_slide=%s  keys: %s" % [String(id).rpad(13), clip, animation_player.get_animation(clip).length, def.drives_slide, _join_or_none(bones)])

		var clip_moves_slide: bool = _animation_moves_slide_bone(animation_player.get_animation(clip))
		var keys_slide: PackedStringArray = PackedStringArray()
		for b: String in bones:
			if _slide_bone_names.has(b):
				keys_slide.append(b)
		if def.drives_slide and not clip_moves_slide:
			warnings.append("card '%s' has drives_slide ON but its clip '%s' does not move a slide bone." % [id, clip])
		elif not def.drives_slide and clip_moves_slide and id != &"equip":
			warnings.append("card '%s' has drives_slide OFF but its clip '%s' moves the slide bone '%s': that motion is ignored (the code moves it). Turn drives_slide ON to use it." % [id, clip, keys_slide[0]])
		if id == &"rack" or id == &"rack_hold" or id == &"rack_release":
			if not rack_clips.has(clip):
				rack_clips[clip] = []
			rack_clips[clip].append(String(id))

	for clip: String in rack_clips:
		var ids: Array = rack_clips[clip]
		if ids.has("rack_hold") and ids.has("rack_release"):
			warnings.append("rack_hold and rack_release both play the clip '%s': the second press replays the first. Name or map a separate clip for each." % clip)

	if _slide_bone_names.is_empty():
		warnings.append("no slide bone was found, so the handle / slide cannot be driven. Name it with slide, bolt or charging in it, or set slide_bones in a WeaponClipMap.")

	var owner_name: String = String(get_parent().name) if get_parent() != null else String(name)
	if audit_verbose:
		print("[WeaponAnimation] clip audit for ", owner_name, "\n  slide bones: ", _join_or_none(_slide_bone_names), "\n", "\n".join(table))
	if not warnings.is_empty():
		push_warning("WeaponAnimation (%s) clip audit:\n  - %s" % [owner_name, "\n  - ".join(warnings)])


## Names of the bones a clip animates (position, rotation or scale tracks on a skeleton bone).
func _keyed_bones(anim: Animation) -> PackedStringArray:
	var bones: PackedStringArray = PackedStringArray()
	for i: int in anim.get_track_count():
		var type: int = anim.track_get_type(i)
		if type != Animation.TYPE_POSITION_3D and type != Animation.TYPE_ROTATION_3D and type != Animation.TYPE_SCALE_3D:
			continue
		var path: NodePath = anim.track_get_path(i)
		if path.get_subname_count() == 0:
			continue # a node transform, not a bone
		var bone: String = String(path.get_concatenated_subnames())
		if not bones.has(bone):
			bones.append(bone)
	return bones


func _animation_moves_slide_bone(anim: Animation) -> bool:
	for i: int in anim.get_track_count():
		var type: int = anim.track_get_type(i)
		if type != Animation.TYPE_POSITION_3D and type != Animation.TYPE_ROTATION_3D \
				and type != Animation.TYPE_SCALE_3D:
			continue
		var path: NodePath = anim.track_get_path(i)
		if path.get_subname_count() == 0:
			continue
		var bone: String = String(path.get_concatenated_subnames())
		if not _slide_bone_names.has(bone) or anim.track_get_key_count(i) < 2:
			continue

		match type:
			Animation.TYPE_POSITION_3D, Animation.TYPE_SCALE_3D:
				var first_vector: Vector3 = anim.track_get_key_value(i, 0)
				for key: int in range(1, anim.track_get_key_count(i)):
					var vector_value: Vector3 = anim.track_get_key_value(i, key)
					if not first_vector.is_equal_approx(vector_value):
						return true
			Animation.TYPE_ROTATION_3D:
				var first_quaternion: Quaternion = anim.track_get_key_value(i, 0)
				for key: int in range(1, anim.track_get_key_count(i)):
					var quaternion_value: Quaternion = anim.track_get_key_value(i, key)
					if not first_quaternion.is_equal_approx(quaternion_value):
						return true
	return false


func _join_or_none(names: PackedStringArray) -> String:
	return ", ".join(names) if not names.is_empty() else "(none)"
#endregion


#region Part visibility
## Show / hide named nodes of the weapon model (for example a dummy magazine). The original
## visibility of every touched node is remembered and put back by restore_parts().
func set_parts_visible(show_names: PackedStringArray, hide_names: PackedStringArray) -> void:
	_set_parts(show_names, true)
	_set_parts(hide_names, false)


func restore_parts() -> void:
	for key: Variant in _part_original.keys():
		if is_instance_valid(key):
			(key as Node3D).visible = _part_original[key]
	_part_original.clear()


func _set_parts(part_names: PackedStringArray, make_visible: bool) -> void:
	for part_name: String in part_names:
		var node: Node3D = _find_part(part_name)
		if node == null:
			continue
		if not _part_original.has(node):
			_part_original[node] = node.visible
		node.visible = make_visible


func _find_part(part_name: String) -> Node3D:
	if _part_cache.has(part_name):
		return _part_cache[part_name]

	var found: Node3D = null
	var model_root: Node = get_parent()
	if model_root != null:
		found = model_root.find_child(part_name, true, false) as Node3D
	if found == null and not _warned_parts.has(part_name):
		_warned_parts[part_name] = true
		push_warning("WeaponAnimation: no part named '%s' under the weapon model (check the name in the ActionEvent)." % part_name)
	_part_cache[part_name] = found
	return found
#endregion


#region Code-driven slide
## Written every frame by SlideDriver. 0 = closed, 1 = open.
func set_slide_value(value: float) -> void:
	if weapon_animation_tree == null:
		return
	weapon_animation_tree.set(slide_blend_param, value)


## Deprecated: instant pose change. The animated slide now comes from SlideDriver.
func set_bolt_position(is_open: bool) -> void:
	set_slide_value(1.0 if is_open else 0.0)
#endregion


#region Compatibility wrappers (old callers keep working)
func play_animation(animation_name: String) -> void:
	if not weapon_animation_tree:
		print("AnimationTree is not assigned. Cannot play animation.")
		return

	match animation_name.to_lower():
		"fire":
			pass # legacy: the slide kick is code-driven now
		"reload":
			play_action(_def_or_default(&"loaded_reload"))
		"rack":
			play_action(_def_or_default(&"rack"))
		"equip":
			play_action(_def_or_default(&"equip"))
		"idle":
			end_action()
		"empty":
			set_bolt_position(true)
		"loaded":
			set_bolt_position(false)
		_:
			print("Animation name not recognized: ", animation_name)


func reload_weapon_animation(reload_type: String = "empty_reload") -> void:
	var id: StringName = &"empty_reload" if reload_type.to_lower().contains("empty") else &"loaded_reload"
	play_action(_def_or_default(id))


func set_trigger_pressed(is_pressed: bool) -> void:
	if not weapon_animation_tree:
		print("AnimationTree is not assigned. Cannot set trigger state.")
		return
	var target: float = 1.0 if is_pressed else 0.0
	weapon_animation_tree.set("parameters/TriggerBlend/blend_amount", target)


## Length of a clip. Accepts the old action strings ("empty_reload", "loaded_reload",
## "Rack", "Equip") or a literal clip name.
func get_animation_length(animation_name: String) -> float:
	var role: StringName = &""
	match animation_name.to_lower():
		"empty_reload":
			role = ClipResolver.ROLE_RELOAD_EMPTY
		"quick_reload":
			role = ClipResolver.ROLE_RELOAD_QUICK
		"loaded_reload", "reload":
			role = ClipResolver.ROLE_RELOAD_LOADED
		"rack":
			role = ClipResolver.ROLE_RACK
		"rack_hold":
			role = ClipResolver.ROLE_RACK_HOLD
		"rack_release":
			role = ClipResolver.ROLE_RACK_RELEASE
		"rack_empty_open":
			role = ClipResolver.ROLE_RACK_EMPTY_OPEN
		"rack_empty_close":
			role = ClipResolver.ROLE_RACK_EMPTY_CLOSE
		"equip":
			role = ClipResolver.ROLE_EQUIP

	if role != &"":
		return get_clip_length(role)

	if animation_player != null and animation_player.has_animation(animation_name):
		return animation_player.get_animation(animation_name).length
	return 0.0


func _def_or_default(id: StringName) -> ActionDef:
	return get_action_def_or_default(id)
#endregion
