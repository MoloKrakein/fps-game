class_name SurfaceProfile
extends Resource
## How one kind of surface (concrete, wood, metal...) looks when it is shot.
## Phase 1 only uses the bullet hole fields; debris / particle fields get added in Phase 2.

@export var surface_name: StringName = &"default"

@export_group("Bullet Hole")
## Spritesheet with the hole variants laid out in a grid. Sliced into hole_albedo by build_hole_frames().
@export var hole_sheet: Texture2D
@export_range(1, 16) var hole_sheet_columns: int = 2
@export_range(1, 16) var hole_sheet_rows: int = 2
## One entry is picked at random per hit. Filled from hole_sheet, or assign textures by hand.
@export var hole_albedo: Array[Texture2D] = []
## Optional. Same index as hole_albedo. Leave shorter / empty to skip normal maps.
@export var hole_normal: Array[Texture2D] = []
## Decal width/height in meters, random between x and y.
@export var hole_size_range: Vector2 = Vector2(0.07, 0.12)
@export var hole_tint: Color = Color.WHITE
## Total time a hole stays, including the fade out at the end.
@export var hole_lifetime: float = 30.0
@export var hole_fade_time: float = 3.0

@export_group("Debris / Particles")
@export var debris_particles: PackedScene
@export var puff_particles: PackedScene


## Slices hole_sheet into one texture per non-empty cell and stores them in hole_albedo.
## A Decal can't use an AtlasTexture region (it would sample the whole sheet), so each frame
## becomes its own ImageTexture. Import the sheet as Lossless so get_image() is exact.
func build_hole_frames() -> void:
	if hole_sheet == null:
		return
	var img: Image = hole_sheet.get_image()
	if img == null:
		push_warning("SurfaceProfile: could not read image from hole_sheet")
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var cell_w: int = floori(float(img.get_width()) / hole_sheet_columns)
	var cell_h: int = floori(float(img.get_height()) / hole_sheet_rows)
	hole_albedo.clear()
	for row: int in hole_sheet_rows:
		for col: int in hole_sheet_columns:
			var cell: Image = img.get_region(Rect2i(col * cell_w, row * cell_h, cell_w, cell_h))
			if cell.get_used_rect().size == Vector2i.ZERO:
				continue # empty cell in the sheet
			hole_albedo.append(ImageTexture.create_from_image(cell))