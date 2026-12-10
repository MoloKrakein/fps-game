class_name SurfaceDebrisColor
extends GPUParticles3D

@export var default_color: Color = Color(0.65, 0.65, 0.65, 1.0)
@export var surface_colors: Dictionary = {
	"concrete": Color(0.55, 0.55, 0.58, 1.0),
	"wood": Color(0.58, 0.39, 0.22, 1.0),
	"metal": Color(0.85, 0.88, 0.92, 1.0),
	"dirt": Color(0.42, 0.30, 0.18, 1.0),
}

@export_group("Randomness")
## Randomizes left/right (X) velocity bias on each burst so shards veer left or right.
@export var random_side_bias: float = 0.35
## Randomizes PrismMesh X width per burst (0.0 = keep Inspector size).
@export_range(0.0, 1.0, 0.05) var mesh_width_jitter: float = 0.25

var _mat: ParticleProcessMaterial
var _prism: PrismMesh
var _base_prism_size: Vector3


func _ready() -> void:
	# Duplicate once at runtime so changing color or mesh size for one hit does not mutate shared .tres assets.
	if process_material is ParticleProcessMaterial:
		_mat = (process_material as ParticleProcessMaterial).duplicate() as ParticleProcessMaterial
		process_material = _mat

	var mesh := draw_pass_1 as PrismMesh
	if mesh != null:
		_prism = mesh.duplicate() as PrismMesh
		draw_pass_1 = _prism
		_base_prism_size = _prism.size


func apply_surface_color(surface_key: String = "") -> void:
	if _mat != null:
		var key: String = surface_key.to_lower()
		_mat.color = surface_colors.get(key, default_color)

		# Nudge X direction slightly left/right per burst while keeping your manual material settings
		if random_side_bias != 0.0:
			var dir: Vector3 = _mat.direction
			dir.x += randf_range(-random_side_bias, random_side_bias)
			_mat.direction = dir.normalized()

	if _prism != null and mesh_width_jitter > 0.0:
		var width_mult: float = 1.0 + randf_range(-mesh_width_jitter, mesh_width_jitter)
		_prism.size = Vector3(_base_prism_size.x * width_mult, _base_prism_size.y, _base_prism_size.z)