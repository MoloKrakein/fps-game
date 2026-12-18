class_name SurfaceProfile
extends Resource
## How one kind of surface (concrete, wood, metal...) looks when it is shot.
## Phase 1 only uses the bullet hole fields; debris / particle fields get added in Phase 2.

@export var surface_name: StringName = &"default"

@export_group("Bullet Hole")
## One entry is picked at random per hit.
@export var hole_albedo: Array[Texture2D] = []
## Optional. Same index as hole_albedo. Leave shorter / empty to skip normal maps.
@export var hole_normal: Array[Texture2D] = []
## Decal width/height in meters, random between x and y.
@export var hole_size_range: Vector2 = Vector2(0.07, 0.12)
@export var hole_tint: Color = Color.WHITE
## Total time a hole stays, including the fade out at the end.
@export var hole_lifetime: float = 30.0
@export var hole_fade_time: float = 3.0