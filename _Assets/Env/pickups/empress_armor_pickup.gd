class_name EmpressArmorPickup extends BasePickup

@export var armor_amount: float = 5.0


func _ready() -> void:
	super._ready()
	var collision := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.3
	collision.shape = sphere
	add_child(collision)
	var mesh_instance := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.15
	mesh.height = 0.3
	mesh_instance.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.65, 0.25, 0.55)
	material.emission_enabled = true
	material.emission = Color(0.35, 0.08, 0.28)
	mesh_instance.material_override = material
	add_child(mesh_instance)
	get_tree().create_timer(20.0).timeout.connect(queue_free)


func can_pickup(player: PlayerController) -> bool:
	var health: HealthComponent = player.health_component
	return health != null and health.current_armor < health.armor_value


func apply_pickup(player: PlayerController) -> void:
	var health: HealthComponent = player.health_component
	if health == null:
		return
	var previous_armor: float = health.current_armor
	health.current_armor = minf(health.armor_value, previous_armor + armor_amount)
	if health.current_armor != previous_armor:
		health.armor_changed.emit(health.current_armor, health.armor_value)


func set_world_position(world_position: Vector3) -> void:
	global_position = world_position
	start_y = position.y
