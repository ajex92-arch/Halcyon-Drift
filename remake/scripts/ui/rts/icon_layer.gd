class_name IconLayer
extends Node2D
## WHAT THIS IS: the far-zoom icon layer (RT6 C1, decisions 7 and 8). When the view is wider than the icon line (16,000 world
## units by default, which the player may move between 11,000 and 30,000 in the pause menu; there is no off switch) the ships are
## drawn as small flat class silhouettes of a constant size on the screen, one for each bought squadron or big ship, instead
## of their full drawings. Motherships and structures keep their own pictures. The minimap keeps its discs (decision 8).
##
## HOW IT WORKS: CommandOverlay makes one and puts it under itself (z_index -1, so the overlay's own marks stay above it), in the
## world, so positions are world positions. Every frame it works out the view's width (the viewport's width / the camera zoom)
## and whether the icons are on: on at or above `line_w`, off again only below line_w * (1 - RtsUiCalls.ICON_GAP), and in
## between it keeps what it was, so a view resting on the line never flickers. While on it takes a snapshot of what to
## draw (one record for each squadron at the middle of its ships that the viewer sees, with a pip for each ship of the
## squadron, lit if alive; one for each big ship; a small disc for a pilot's ship, at 70% for a wingman; a small mark for a
## minion) and draws it once, with fixed point lists and no node for any icon. Each different icon (kind, team, shape, living
## and full strength, selected) is made ready once as triangles in screen pixels (LineList) and kept; a picture puts the
## ready ones one after the other, each moved and sized by one Transform2D, into one drawing command (a new one before
## BATCH_POINTS points are passed: a command's points must stay under 65,536).
## The shapes (one for each class, never rotated, never the reserved ones):
##   chevron   Scout, Fighter, Lance (strike craft)       10 x 9
##   bowtie    Bomber                                      11 x 8
##   plus      Logistics, Support (corvettes)              10 x 10
##   hex_s     Flak, Ion (frigates)                        12 x 8
##   hex_l     Destroyer                                   20 x 7
##   hex_xl    Battlecruiser                               25 x 8.6
## Aurelian (team 0) is solid with a 1 px dark edge; Vhorr is hollow: a dark core inside a 1.4 px line in the team colour.
## Selected squadrons get four light corner brackets. The ships' own painters (ShipVisual, UnitVisual) hand over with one line
## each, takes_over(): while the layer is on they draw nothing and keep no picture up to date. The layer also sets the
## "Visual" node of each ship and minion hidden or shown the moment it switches, so a paused match changes at once too.
## It only reads the match; the simulation never reads it. No tween or timer.
##
## WHO USES IT: CommandOverlay (makes it), ShipVisual and UnitVisual (takes_over), the pause menu (the line row),
## tests/icon_layer_check.gd, tests/wide1_check.gd.

## The smallest and the largest icon line (world units across) and the step of the pause menu's row.
const LINE_MIN := 11000
const LINE_MAX := 30000
const LINE_STEP := 1000
## The class shapes: name -> {"fill": [polygons], "edge": the closed outline, "h": half the height (the pips go under it)}.
## The points are screen pixels from the icon's middle.
const SHAPES := {
	"chevron": {"fill": [[Vector2(0, -4.5), Vector2(5, 4.5), Vector2(0, 1.5), Vector2(-5, 4.5)]],
		"edge": [Vector2(0, -4.5), Vector2(5, 4.5), Vector2(0, 1.5), Vector2(-5, 4.5), Vector2(0, -4.5)], "h": 4.5, "w": 5.0},
	"bowtie": {"fill": [[Vector2(-5.5, -4), Vector2(0, 0), Vector2(-5.5, 4)], [Vector2(5.5, -4), Vector2(0, 0), Vector2(5.5, 4)]],
		"edge": [Vector2(-5.5, -4), Vector2(0, 0), Vector2(5.5, -4), Vector2(5.5, 4), Vector2(0, 0), Vector2(-5.5, 4), Vector2(-5.5, -4)], "h": 4.0, "w": 5.5},
	"plus": {"fill": [[Vector2(-1.7, -5), Vector2(1.7, -5), Vector2(1.7, -1.7), Vector2(5, -1.7), Vector2(5, 1.7), Vector2(1.7, 1.7),
			Vector2(1.7, 5), Vector2(-1.7, 5), Vector2(-1.7, 1.7), Vector2(-5, 1.7), Vector2(-5, -1.7), Vector2(-1.7, -1.7)]],
		"edge": [Vector2(-1.7, -5), Vector2(1.7, -5), Vector2(1.7, -1.7), Vector2(5, -1.7), Vector2(5, 1.7), Vector2(1.7, 1.7),
			Vector2(1.7, 5), Vector2(-1.7, 5), Vector2(-1.7, 1.7), Vector2(-5, 1.7), Vector2(-5, -1.7), Vector2(-1.7, -1.7), Vector2(-1.7, -5)], "h": 5.0, "w": 5.0},
	"hex_s": {"fill": [[Vector2(-6, 0), Vector2(-3.5, -4), Vector2(3.5, -4), Vector2(6, 0), Vector2(3.5, 4), Vector2(-3.5, 4)]],
		"edge": [Vector2(-6, 0), Vector2(-3.5, -4), Vector2(3.5, -4), Vector2(6, 0), Vector2(3.5, 4), Vector2(-3.5, 4), Vector2(-6, 0)], "h": 4.0, "w": 6.0},
	"hex_l": {"fill": [[Vector2(-10, 0), Vector2(-6.5, -3.5), Vector2(6.5, -3.5), Vector2(10, 0), Vector2(6.5, 3.5), Vector2(-6.5, 3.5)]],
		"edge": [Vector2(-10, 0), Vector2(-6.5, -3.5), Vector2(6.5, -3.5), Vector2(10, 0), Vector2(6.5, 3.5), Vector2(-6.5, 3.5), Vector2(-10, 0)], "h": 3.5, "w": 10.0},
	"hex_xl": {"fill": [[Vector2(-12.5, 0), Vector2(-8, -4.3), Vector2(8, -4.3), Vector2(12.5, 0), Vector2(8, 4.3), Vector2(-8, 4.3)]],
		"edge": [Vector2(-12.5, 0), Vector2(-8, -4.3), Vector2(8, -4.3), Vector2(12.5, 0), Vector2(8, 4.3), Vector2(-8, 4.3), Vector2(-12.5, 0)], "h": 4.3, "w": 12.5},
}
## The radius (screen pixels) of a pilot's disc, a wingman's (70%), and of a minion's mark.
const PILOT_R := 3.3
const WING_R := 2.3
const MINION_R := 2.2
## One drawing command holds at most this many points.
const BATCH_POINTS := 60000

## The icons made ready: shape -> {the rest of what an icon shows: [points, colours]}, in screen pixels round the icon's
## middle (see _ready_icon()).
static var _kept := {}
## The team colours they were made with: other colours make them anew.
static var _kept_cols: Array = []
## Team colours a check puts in place of the palette's, by team (empty, as in every match: the palette's).
static var check_cols: Array = []
## The numbers 0, 1, 2, ... (the triangles of a command share no point).
static var _seq := PackedInt32Array()

## The icon line now (world units across the view): RtsUiCalls.ICON_VIEW_W until the player moves it. Static, so the pause menu
## sets it without a node. Saved in the [game] section of the settings file.
static var line_w: int = RtsUiCalls.ICON_VIEW_W
## Are the icons on now? (Static: ShipVisual and UnitVisual read it every frame through takes_over().)
static var active := false
static var _prefs_read := false

var world: World
var overlay: CommandOverlay
## The snapshot of what the next _draw() draws: records [kind, x, y, team, shape, alive, max, selected] (kind: 0 squadron or
## big ship, 1 pilot, 2 wingman, 3 minion).
var _items: Array = []
## The camera zoom at the snapshot (the icons are drawn 1 / zoom world units to the pixel).
var _zoom := 1.0
## How many icons the last _draw() drew (the check reads it).
var icons_drawn := 0
## The points of each drawing command the last _draw() handed over, in order (the check reads it).
var sent := PackedInt32Array()
## The view's width in world units at the last frame.
var view_w := 0.0


## Read the saved line once. Not in a test run (--auto or --test): those never touch the profile.
static func read_prefs() -> void:
	if _prefs_read:
		return
	_prefs_read = true
	if Game.opt("auto", false) or Game.opt("test", "") != "":
		return
	var cfg := ConfigFile.new()
	if cfg.load(Game.SETTINGS_FILE) != OK:
		return
	var v: Variant = cfg.get_value("game", "icon_line", RtsUiCalls.ICON_VIEW_W)
	line_w = clamp_line(int(v)) if typeof(v) == TYPE_INT else RtsUiCalls.ICON_VIEW_W


## `w` world units kept inside the allowed range and rounded to a step.
static func clamp_line(w: int) -> int:
	var lo := int(RtsUiCalls.ICON_VIEW_RANGE[0])
	var hi := int(RtsUiCalls.ICON_VIEW_RANGE[1])
	return clampi(int(round(float(w) / float(LINE_STEP))) * LINE_STEP, lo, hi)


## Move the icon line to `w` (kept in range) and, with `save`, remember it through Game._remember.
static func set_line(w: int, save: bool = true) -> void:
	line_w = clamp_line(w)
	if save:
		Game._remember("icon_line", line_w, "The icon line")


## Should the icons be on for a view `width` units across, when they were `was_on`? On from the line, off below the line less
## the gap, unchanged in between.
static func decide(width: float, was_on: bool, line: float = float(line_w)) -> bool:
	if width >= line:
		return true
	if width < line * (1.0 - RtsUiCalls.ICON_GAP):
		return false
	return was_on


## The shape name of hull `hull_id` ("chevron" for one this table does not know).
static func shape_of(hull_id: String) -> String:
	return str(HullTables.ICON_SHAPES.get(hull_id, "chevron"))


## The one line of ShipVisual and UnitVisual: true while the icon layer draws this unit instead of `v` (the unit's painter),
## which is then hidden. Motherships and structures are never handed over.
static func takes_over(v: CanvasItem, u: Unit) -> bool:
	var want := active and (u.kind == Unit.K_SHIP or u.kind == Unit.K_MINION)
	if v.visible == want:
		v.visible = not want
	return want


## Remember the world and the overlay (CommandOverlay.setup() makes the layer and calls this).
func setup(w: World, ov: CommandOverlay) -> void:
	world = w
	overlay = ov
	read_prefs()
	active = false
	z_index = -1


func _process(_dt: float) -> void:
	if world == null or world.camera == null:
		return
	var cam := world.camera
	_zoom = maxf(0.0001, cam.zoom.x)
	view_w = get_viewport_rect().size.x / _zoom
	var on := decide(view_w, active)
	if on != active:
		active = on
		_hand_over(on)
	if active:
		_snapshot()
		queue_redraw()
	elif not _items.is_empty():
		_items.clear()
		queue_redraw()


## Hide (or show) the painter of every ship and minion that exists now. New ones are kept the same by takes_over().
func _hand_over(on: bool) -> void:
	for u: Unit in world.units:
		if u == null or not is_instance_valid(u) or not (u.kind == Unit.K_SHIP or u.kind == Unit.K_MINION):
			continue
		var v := u.get_node_or_null("Visual") as CanvasItem
		if v != null:
			v.visible = not on


## The records to draw: see _items.
func _snapshot() -> void:
	_items.clear()
	var sel: Array = overlay.sel_squads if overlay != null else []
	var bought := {}
	for rec: Squad in world.squads.values():
		if rec.kind != "squadron" and rec.kind != "ship":
			continue
		var sum := Vector2.ZERO
		var n := 0
		for uid: int in rec.member_uids:
			var u: Variant = world.by_uid.get(uid)
			if u == null or not is_instance_valid(u) or not (u as Unit).alive or not (u is Ship):
				continue
			bought[uid] = true
			if (u as Unit).visible:
				sum += CameraRig.pos(u as Unit)
				n += 1
		if n == 0:
			continue
		var centre := sum / float(n)
		_items.append([0, centre.x, centre.y, rec.team, shape_of(rec.hull_id), n, rec.max_members if rec.kind == "squadron" else 0, sel.has(rec.id)])
	for u: Unit in world.units:
		if u == null or not is_instance_valid(u) or not u.alive or not u.visible:
			continue
		if u.kind == Unit.K_SHIP:
			if bought.has(u.uid):
				continue
			var crew := (u as Ship).profile
			var wing := crew != null and crew.slot >= Squads.CREW_SLOT_BASE
			var at := CameraRig.pos(u)
			_items.append([2 if wing else 1, at.x, at.y, u.team, "", 1, 0, false])
		elif u.kind == Unit.K_MINION:
			var at := CameraRig.pos(u)
			_items.append([3, at.x, at.y, u.team, "", 1, 0, false])


## How many records the snapshot holds now, by kind (0 squadrons and big ships, 1 pilots, 2 wingmen, 3 minions).
func count_of(kind: int) -> int:
	var n := 0
	for it: Array in _items:
		if int(it[0]) == kind:
			n += 1
	return n


## The snapshot (the check reads it).
func items() -> Array:
	return _items


## Put the ready icons of the snapshot one after the other into drawing commands.
func _draw() -> void:
	icons_drawn = 0
	sent = PackedInt32Array()
	if not active:
		return
	var tint: Array = [_team_col(0), _team_col(1)]
	if tint != _kept_cols:
		_kept_cols = tint
		_kept.clear()
	var size := Vector2(1.0 / _zoom, 1.0 / _zoom)
	var pts := PackedVector2Array()
	var cols := PackedColorArray()
	for it: Array in _items:
		var pic := _ready_icon(it)
		var ready := pic[0] as PackedVector2Array
		if pts.size() + ready.size() > BATCH_POINTS:
			_flush(pts, cols)
			pts = PackedVector2Array()
			cols = PackedColorArray()
		pts.append_array(Transform2D(0.0, size, 0.0, Vector2(float(it[1]), float(it[2]))) * ready)
		cols.append_array(pic[1] as PackedColorArray)
		icons_drawn += 1
	_flush(pts, cols)


## Hand one list of triangles that share no point to the renderer as one command (nothing for an empty one).
func _flush(pts: PackedVector2Array, cols: PackedColorArray) -> void:
	var n := pts.size()
	if n == 0:
		return
	if _seq.size() < n:
		for i in range(_seq.size(), maxi(n, _seq.size() * 2 + 512)):
			_seq.append(i)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _seq.slice(0, n), pts, cols)
	sent.append(n)


## The colour of team `team` in the icons.
static func _team_col(team: int) -> Color:
	return check_cols[team] if team >= 0 and team < check_cols.size() else Palette.team(team)


## The triangles of record `it` in screen pixels round its middle: [points, colours]. Made at the first use of each
## different icon (its kind, team, shape, living and full strength, selected or not: a few dozen) and kept.
func _ready_icon(it: Array) -> Array:
	var shape := str(it[4])
	var key := Vector4i(int(it[0]), int(it[3]), int(it[5]), int(it[6]) * 2 + int(bool(it[7])))
	if not _kept.has(shape):
		_kept[shape] = {}
	var by: Dictionary = _kept[shape]
	if not by.has(key):
		var list := LineList.new()
		var team := int(it[3])
		var col := _team_col(team)
		match int(it[0]):
			0:
				_add_class(list, shape, team, col, int(it[5]), int(it[6]), bool(it[7]))
			1:
				_add_disc(list, PILOT_R, team, col)
			2:
				_add_disc(list, WING_R, team, col)
			3:
				_add_mark(list, team, col)
		by[key] = list.loose()
	return by[key]


## One class silhouette round (0, 0) (pixels), its pips and its selection brackets.
func _add_class(list: LineList, shape: String, team: int, col: Color, alive: int, most: int, selected: bool) -> void:
	var s: Dictionary = SHAPES[shape]
	var solid := team == Rules.HALCYON
	for poly: Array in s["fill"]:
		list.shape(PackedVector2Array(poly), col if solid else Palette.VOID)
	var edge := PackedVector2Array(s["edge"] as Array)
	list.line(edge, Palette.VOID if solid else col, 1.0 if solid else 1.4)
	var h := float(s["h"])
	for i in most:
		var x := (float(i) - float(most - 1) * 0.5) * 4.0
		list.disc(Vector2(x, h + 3.5), 1.2, col if i < alive else Palette.with_alpha(col, 0.3))
	if selected:
		var w := float(s["w"]) + 2.5
		var below := h + (6.5 if most > 0 else 2.5)
		_add_brackets(list, Rect2(Vector2(-w, -h - 2.5), Vector2(w * 2.0, below + h + 2.5)))


## Four light corner brackets round `r` (pixels).
func _add_brackets(list: LineList, r: Rect2) -> void:
	var c := Palette.ICE
	var a := 3.0
	var tl := r.position
	var br := r.end
	var tr := Vector2(br.x, tl.y)
	var bl := Vector2(tl.x, br.y)
	list.line(PackedVector2Array([tl + Vector2(0, a), tl, tl + Vector2(a, 0)]), c, 1.0, 0.0)
	list.line(PackedVector2Array([tr + Vector2(-a, 0), tr, tr + Vector2(0, a)]), c, 1.0, 0.0)
	list.line(PackedVector2Array([bl + Vector2(0, -a), bl, bl + Vector2(a, 0)]), c, 1.0, 0.0)
	list.line(PackedVector2Array([br + Vector2(-a, 0), br, br + Vector2(0, -a)]), c, 1.0, 0.0)


## A pilot's disc (or a wingman's): Aurelian solid with a dark edge, Vhorr a ring round a dark core.
func _add_disc(list: LineList, r: float, team: int, col: Color) -> void:
	if team == Rules.HALCYON:
		list.disc(Vector2.ZERO, r, col)
		list.arc(Vector2.ZERO, r, 0.0, TAU, 12, Palette.VOID, 1.0)
	else:
		list.disc(Vector2.ZERO, r, Palette.VOID)
		list.arc(Vector2.ZERO, r, 0.0, TAU, 12, col, 1.4)


## A minion's mark: Aurelian a small disc, Vhorr a small point-down triangle (the teams' map marks).
func _add_mark(list: LineList, team: int, col: Color) -> void:
	if team == Rules.HALCYON:
		list.disc(Vector2.ZERO, MINION_R, col)
	else:
		list.shape(PackedVector2Array([Vector2(-2.5, -2.0), Vector2(2.5, -2.0), Vector2(0.0, 2.5)]), col)
