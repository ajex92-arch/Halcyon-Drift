class_name RetreatPreview
extends RefCounted
## WHAT THIS IS: the line a retreating squadron shows on the map: a steady dashed light line from its lead ship along the route
## it flies home to the dock point (a capital ship's line ends at its berth beside the mothership). With no way home found the
## line is straight, in the danger colour, with an x at the lead ship. It is drawn from the first tick of the order: until the
## squadron has planned its route (the first think after the order) the line runs straight from the lead ship to the dock point.
##
## HOW IT WORKS: static functions that read the match and draw; they send nothing and write nothing the simulation reads. draw()
## is called from CommandOverlayDraw beside the order feedback with the overlay being drawn and `px`, the world size of one
## screen pixel. It walks the team's squad records lowest id first, at most PREVIEW_MAX of them, and draws one line for each whose
## standing order is a Retreat and which has a ship in space. The route comes from the record's `engine` notes (DockRefit writes
## "route", "route_i" and "route_blocked"); the dock point is read from the mothership, so a moving mothership is followed.
## The line is a steady dashed line that nothing times and never blinks (the flash table lists it as "Retreat path").
##
## WHO USES IT: CommandOverlayDraw (one call in draw()).

## The most retreat lines drawn at once.
const PREVIEW_MAX := 24
## The length of a dash of the line, in screen pixels.
const DASH := 8.0
## The width of the line, in screen pixels.
const WIDTH := 1.5
## The half-size of the x of a blocked way, in screen pixels.
const X_HALF := 7.0


## Draw the retreat line of every retreating squadron of the overlay's team on `ov` (see the top).
static func draw(ov: CommandOverlay, px: float) -> void:
	var world := ov.world
	if world == null:
		return
	var ids: Array = world.squads.keys()
	ids.sort()
	var drawn := 0
	for id: int in ids:
		if drawn >= PREVIEW_MAX:
			return
		var rec: Squad = world.squads[id]
		if rec.team != ov.team or str(rec.order.get("kind", "")) != OrderKinds.RETREAT:
			continue
		var ships := RtsSelect.ships_of(world, rec)
		if ships.is_empty():
			continue
		_draw_one(ov, world, rec, CameraRig.pos(ships[0]), px)
		drawn += 1


## The line of record `rec` from `from` (its lead ship's place).
static func _draw_one(ov: CommandOverlay, world: World, rec: Squad, from: Vector2, px: float) -> void:
	var ms := world.mothership(rec.team)
	if ms == null or not is_instance_valid(ms):
		return
	var e := rec.engine
	var end := _end_of(rec, ms)
	if bool(e.get("route_blocked", false)):
		var danger := Palette.with_alpha(Palette.DANGER, 0.9)
		ov.draw_dashed_line(from, end, danger, WIDTH * px, DASH * px)
		var r := X_HALF * px
		ov.draw_line(from + Vector2(-r, -r), from + Vector2(r, r), danger, 2.0 * px)
		ov.draw_line(from + Vector2(-r, r), from + Vector2(r, -r), danger, 2.0 * px)
		return
	var tint := Palette.with_alpha(Palette.ICE, 0.8)
	var route: Array = e.get("route", [])
	var at := from
	if not RtsHulls.is_capital(rec.hull_id) and not route.is_empty():
		# The planned route: from here through the points still ahead, the last one being the dock point as it is now.
		for i in range(clampi(int(e.get("route_i", 0)), 0, route.size() - 1), route.size() - 1):
			var p: Vector2 = route[i]
			ov.draw_dashed_line(at, p, tint, WIDTH * px, DASH * px)
			at = p
	ov.draw_dashed_line(at, end, tint, WIDTH * px, DASH * px)
	ov.draw_circle(end, 4.0 * px, tint)


## Where the line ends: a capital ship's berth (moved with the mothership; the mothership's middle before the berth is chosen),
## else the record's dock point.
static func _end_of(rec: Squad, ms: Mothership) -> Vector2:
	var e := rec.engine
	if RtsHulls.is_capital(rec.hull_id):
		if e.has("berth"):
			return (e["berth"] as Vector2) + (CameraRig.pos(ms) - (e["berth_ms"] as Vector2))
		return CameraRig.pos(ms)
	return DockRefit.dock_point(ms, rec)
