class_name FogView
extends Sprite2D
## WHAT THIS IS: the dark cover drawn over the map where the viewing team
## can't see: the fog of war on the screen.
##
## HOW IT WORKS: it is one small picture with one pixel per Vision cell,
## stretched over the whole map. Linear filtering blends neighbouring
## pixels, which gives the fog soft edges. Every pixel has the fog colour
## (Palette.FOG) and a see-through amount ("alpha": 0 = clear, 1 = solid):
##   - lit cells (seen right now): clear (alpha 0);
##   - lit cover cells (gas clouds, hidden pockets) that the team may not see
##     into right now (no unit of its own inside the patch, no reveal): a
##     light haze, ALPHA_COVER (0.3), because the cell is lit but ships
##     standing in it are not seen;
##   - explored cells (seen before, not now): ALPHA_EXPLORED (0.5);
##   - never-seen cells: ALPHA_DARK (0.78).
## The picture is redrawn every 0.2 s (5 times a second, as often as
## Vision updates each team). A spectator (World.viewer_team -1) sees no
## fog, and neither does anyone while the No fog option is on (FogOff): the picture is hidden and
## never redrawn. The picture is still made, so the minimap can take it.
##
## Painting all the cells in one frame is a stutter a player can feel, so the work of a redraw (a
## "beat") is spread over FRAMES_A_BEAT frames, a band of rows each. The bytes are kept for the
## match and only each cell's alpha byte is written again. The picture and the texture get the new
## bytes once, when the last band is done, so a half painted fog is never on the screen. The first
## beat, a change of the viewing team and the first beat after a time without fog are painted
## whole, in one frame.
##
## WHO USES IT: it is the "FogView" child node of the World scene.
## WorldSetup calls setup(). It reads World.vision (lit, explored, stamp)
## and World.viewer_team. The Minimap shows this same picture.

## How dark never-seen cells are (alpha, 0..1).
const ALPHA_DARK := 0.78
## How dark explored cells are when not seen right now (alpha, 0..1).
const ALPHA_EXPLORED := 0.5
## How dark a lit cover cell is when the team may not see into it (alpha,
## 0..1): lighter than explored fog, because the place itself is in view.
const ALPHA_COVER := 0.3
## The frames the work of one beat is spread over.
const FRAMES_A_BEAT := 6

## The world whose fog we draw.
var world: World
## The fog picture: one pixel per Vision cell (cols x rows pixels).
var image: Image
## The picture as a texture the graphics card can draw; updated from image.
var tex: ImageTexture
## Seconds until the next beat may start (counts down every frame).
var _t := 0.0
## The picture's bytes, four a cell, kept for the match: setup() writes the colour bytes once,
## a beat writes only the alpha bytes.
var _bytes := PackedByteArray()
## The first row the beat under way has not painted yet; -1 when no beat is under way.
var _row := -1
## The team the picture was last started for; -2 before the first beat and after a time without
## fog (a spectator, No fog), so that the next beat is painted whole.
var _team := -2


## Make the picture (all dark at first), stretch it over the map (each
## pixel as big as one Vision cell) and draw it above the effects
## (z_index 8). Hidden for a spectator. WorldSetup calls this once. With
## --sim-only (Game.sim_only) nothing is drawn, so no picture is made at all:
## we hide ourselves and stop the per-frame work.
func setup(w: World) -> void:
	world = w
	if Game.sim_only:
		visible = false
		set_process(false)
		return
	z_index = 8
	centered = false
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	image = Image.create(w.vision.cols, w.vision.rows, false, Image.FORMAT_RGBA8)
	image.fill(Color(Palette.FOG.r, Palette.FOG.g, Palette.FOG.b, ALPHA_DARK))
	# The kept bytes: the fog colour as whole numbers 0-255 (how the picture stores it) in every
	# cell; every beat writes every alpha byte before the picture takes them.
	_bytes = image.get_data()
	var fr := int(Palette.FOG.r * 255.0)
	var fg := int(Palette.FOG.g * 255.0)
	var fb := int(Palette.FOG.b * 255.0)
	for i in w.vision.cols * w.vision.rows:
		_bytes[i * 4] = fr
		_bytes[i * 4 + 1] = fg
		_bytes[i * 4 + 2] = fb
	tex = ImageTexture.create_from_image(image)
	texture = tex
	scale = Vector2(w.vision.cell, w.vision.cell)
	visible = w.viewer_team >= 0 and not FogOff.is_on()


## Every frame (`dt` seconds): start a beat 0.2 s after the last one began (at once when that
## one took longer), paint the next band of the beat under way, and put the picture on the screen
## when its last band is done.
func _process(dt: float) -> void:
	# Step 1: nothing to do for a spectator or with No fog. Whatever comes back after is painted
	# whole.
	if world == null or world.viewer_team < 0 or FogOff.is_on():
		_row = -1
		_team = -2
		return
	_t -= dt
	var team := world.viewer_team
	# Step 2: start a beat when one is due. A change of team also drops a beat half done.
	var whole := false
	if _row < 0 or team != _team:
		if _row < 0 and _t > 0.0:
			return
		_t = 0.2
		_row = 0
		whole = team != _team
		_team = team
	# Step 3: paint the next band of rows, or all of them.
	var rows := world.vision.rows
	var to := rows if whole else mini(rows, _row + ceili(float(rows) / FRAMES_A_BEAT))
	_paint(_row, to)
	_row = to
	# Step 4: the last band done, put the new pixels into the picture and the texture.
	if _row < rows:
		return
	_row = -1
	image.set_data(world.vision.cols, rows, false, Image.FORMAT_RGBA8, _bytes)
	tex.update(image)


## Write the alpha byte of every cell of rows `from` up to `to` (not included) from the lists of
## the team being painted, as they are now.
func _paint(from: int, to: int) -> void:
	var v := world.vision
	var lit: PackedInt32Array = v.lit[_team]
	var explored: PackedByteArray = v.explored[_team]
	var s: int = v.stamp[_team]
	var a_dark := int(ALPHA_DARK * 255.0)
	var a_exp := int(ALPHA_EXPLORED * 255.0)
	var a_cover := int(ALPHA_COVER * 255.0)
	# With cover patches on the map, the cover ids and this team's "open"
	# stamps decide which lit cells stay hazy.
	var has_cover := v.cover.any
	var cover_id: PackedByteArray = v.cover.id_of
	var cover_open: PackedInt32Array = v.cover.open[_team]
	# The alpha says lit (clear), lit but hidden cover (hazy), explored (half dark) or never seen
	# (dark).
	for i in range(from * v.cols, to * v.cols):
		var o := i * 4 + 3
		if lit[i] == s:
			if has_cover and cover_id[i] != 0 and cover_open[i] != s:
				_bytes[o] = a_cover
			else:
				_bytes[o] = 0
		elif explored[i] == 1:
			_bytes[o] = a_exp
		else:
			_bytes[o] = a_dark
