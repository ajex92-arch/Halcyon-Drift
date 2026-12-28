class_name OrderLines
extends RefCounted
## WHAT THIS IS: the picture of a squadron's order list on the map: for each selected squadron a steady dashed line from its
## ships through the point of the standing order and of every waiting order, a numbered dot (1 to 6) at each waiting order, a small
## square end mark round the dot of an order that ends the list (a Hold), and a steady ring where its goal is. The same file
## holds the small helpers the other screens use: the words of an order (entry_word), the chips of the selection panel
## (chip_items) and the pick of a numbered dot under the mouse (dot_at). The lines of a mass order that is armed (the first press
## of Full retreat, Full assault or Rally) are drawn here too (draw_mass), and the mark of a first order: while a row of the
## build list is picked and its ships have one, a dashed line from the mothership to where it points (draw_first; first_line is
## what the minimap draws too).
##
## HOW IT WORKS: static functions that read the match and draw; they send nothing and write nothing the simulation reads. draw()
## is called from CommandOverlayDraw beside the order feedback with the overlay being drawn and `px`, the world size of one screen
## pixel. The lines show while the Shift key is held and for LINE_S seconds after an order was added to a list (note_append sets
## the time in the overlay's meta, so the overlay's own file keeps no state of this). It walks the selected squadrons, lowest id
## first, at most LINES_MAX_SQUADS of them. Everything is one light colour and nothing blinks. A waiting order has a point when it
## is a Move or Hold (its point), an Attack on a living unit the team sees (the unit's place) or a Retreat (the squadron's dock point).
##
## WHO USES IT: CommandOverlayDraw (draw, draw_mass, draw_first), Minimap (first_line), CommandOverlay (dot_at, through the
## right-click), RtsSquadOrders (note_append), SelectionPanel (chip_items) and tests/rts_tour.gd.

## How close (screen pixels) a click must be to a numbered dot to take it.
const DOT_PICK_PX := 10.0
## Seconds the lines stay after an order was added to a list (the same as the order feedback's dashed line).
const LINE_S := 1.5
## The most squadrons whose lines are drawn at once.
const LINES_MAX_SQUADS := 24
## The length of a dash, in screen pixels.
const DASH := 8.0
## The width of a line, in screen pixels.
const WIDTH := 1.5
## The radius of a numbered dot, in screen pixels.
const DOT_R := 7.0
## The radius of the small dot of the standing order, in screen pixels.
const STAND_R := 4.0
## The radius of the goal's ring, in screen pixels.
const RING_R := 12.0
## How far (screen pixels) a ring round a unit stands clear of it.
const RING_CLEAR := 8.0
## How far a lane tower's legs and a repair bay's pads reach, as a part of its radius (StructureShapes).
const TOWER_REACH := 1.16
## The half-size of the end mark's square, in screen pixels.
const END_HALF := 10.0
## The key of the overlay's meta that holds the millisecond until which the lines show after an order was added.
const META_UNTIL := "order_lines_until"
## How many ticks the point of a first order on a lane is kept: finding it walks the lane's structures and waves, too dear
## for every picture.
const LANE_TICKS := 30
## The key of the overlay's meta that holds the last such point, [for what, point].
const META_LANE := "first_lane_point"


## Note that an order was just added to a list: the lines of the selected squadrons show for LINE_S seconds.
static func note_append(ov: CommandOverlay) -> void:
	ov.set_meta(META_UNTIL, Time.get_ticks_msec() + int(LINE_S * 1000.0))


## Are the lines showing: the Shift key is held, or an order was added within LINE_S seconds?
static func shown(ov: CommandOverlay) -> bool:
	if Input.is_key_pressed(KEY_SHIFT):
		return true
	if ov.has_meta(META_UNTIL):
		return Time.get_ticks_msec() < int(ov.get_meta(META_UNTIL))
	return false


## The word of an order record or a list entry: "Move", "Attack", "Hold", "Retreat" or "Stop" ("Order" for anything else).
static func entry_word(entry: Dictionary) -> String:
	match str(entry.get("kind", "")):
		OrderKinds.MOVE:
			return "Move"
		OrderKinds.ATTACK:
			return "Attack"
		OrderKinds.HOLD:
			return "Hold"
		OrderKinds.RETREAT:
			return "Retreat"
		OrderKinds.STOP:
			return "Stop"
	return "Order"


## The word of a goal record: "Defend", "Escort" or "Push lane" (empty for no goal).
static func goal_word(goal: Dictionary) -> String:
	match str(goal.get("kind", "")):
		OrderKinds.DEFEND:
			return "Defend"
		OrderKinds.ESCORT:
			return "Escort"
		OrderKinds.PUSH_LANE:
			return "Push lane"
	return ""


## The world point of order record `entry` of squadron `rec` (the point, the place of the unit attacked, or the dock point of a
## Retreat), or Vector2.INF when it has none now. The place of a unit is given only for a living unit the squadron's team sees (or
## with the No fog option on): an enemy it has lost sight of gives no point, so the line never shows where it is through the fog.
static func point_of(world: World, rec: Squad, entry: Dictionary) -> Vector2:
	var at := place_of(world, rec.team, entry)
	if at != Vector2.INF:
		return at
	if str(entry.get("kind", "")) == OrderKinds.RETREAT:
		var ms := world.mothership(rec.team)
		if ms != null and is_instance_valid(ms):
			return DockRefit.dock_point(ms, rec)
	return Vector2.INF


## The point of order record `entry` of `team`, or the place of its unit while that is alive and the team sees it (or with the
## No fog option on); else Vector2.INF.
static func place_of(world: World, team: int, entry: Dictionary) -> Vector2:
	var t: Variant = entry.get("target")
	match str(entry.get("target_kind", "")):
		"point":
			if t is Vector2 or t is Vector2i:
				return Vector2(t)
		"unit":
			var u: Variant = world.by_uid.get(int(t))
			if u != null and is_instance_valid(u) and (u as Unit).alive and (FogOff.is_on() or (u as Unit).visible_to(team)):
				return CameraRig.pos(u as Unit)
	return Vector2.INF


## Where an order of `kind` on lane `lane` shows for `team`: the point a push goes to, else the lane's anchor.
static func lane_point(world: World, team: int, kind: String, lane: String) -> Vector2:
	if kind == OrderKinds.PUSH_LANE:
		return GoalPoints.push_point(world, team, lane)
	return GoalPoints.lane_anchor(world, team, lane)


## The world point of the goal of squadron `rec` (a point, a unit, a lane's anchor or the point a push goes to), or Vector2.INF.
static func goal_point(world: World, rec: Squad) -> Vector2:
	var g := rec.goal
	if g.is_empty():
		return Vector2.INF
	var t: Variant = g.get("target")
	match str(g.get("target_kind", "")):
		"point":
			if t is Vector2 or t is Vector2i:
				return Vector2(t)
		"unit":
			var u: Variant = world.by_uid.get(int(t))
			if u != null and is_instance_valid(u) and (u as Unit).alive:
				return CameraRig.pos(u as Unit)
		"lane":
			return lane_point(world, rec.team, str(g.get("kind", "")), str(t))
	return Vector2.INF


## The marks of squadron `rec`: the standing order first (number 0), then each waiting order (numbers 1 to the list's size), each
## {"n", "p" (Vector2.INF for none), "kind", "end" (true when the order ends the list)}.
static func marks(world: World, rec: Squad) -> Array:
	var out: Array = []
	if not rec.order.is_empty():
		out.append({"n": 0, "p": point_of(world, rec, rec.order), "kind": str(rec.order.get("kind", "")), "end": OrderKinds.ENDING_KINDS.has(str(rec.order.get("kind", "")))})
	for i in rec.order_list.size():
		var e: Dictionary = rec.order_list[i]
		out.append({"n": i + 1, "p": point_of(world, rec, e), "kind": str(e.get("kind", "")), "end": OrderKinds.ENDING_KINDS.has(str(e.get("kind", "")))})
	return out


## The chips of the selection panel for squadron `rec`: the standing order (n 0), each waiting order (n 1 to 6) and the goal last
## (n -1, which has no x), each {"text", "n", "tip"}.
static func chip_items(_world: World, rec: Squad) -> Array:
	var out: Array = []
	if not rec.order.is_empty():
		out.append({"text": entry_word(rec.order), "n": 0, "tip": "Running now: %s. The x drops it and starts the next waiting order." % entry_word(rec.order)})
	for i in rec.order_list.size():
		var w := entry_word(rec.order_list[i])
		out.append({"text": "%d %s" % [i + 1, w], "n": i + 1, "tip": "Waiting order %d: %s. The x takes it off the list." % [i + 1, w]})
	var gw := goal_word(rec.goal)
	if gw != "":
		out.append({"text": "o %s" % gw, "n": -1, "tip": "Its goal: %s. It runs when its orders are done. Stop, or a plain Move or Attack, cancels it; Hold pauses it." % gw})
	return out


## The numbered dot of a waiting order of a selected squadron within DOT_PICK_PX screen pixels of world point `p` (`px` world
## units a pixel): [squadron id, number 1 to 6] of the nearest, or [] for none.
static func dot_at(ov: CommandOverlay, p: Vector2, px: float) -> Array:
	var world := ov.world
	var best: Array = []
	var best_d := DOT_PICK_PX * px
	for id: int in ov.sel_squads:
		var rec: Squad = world.squads.get(id)
		if rec == null:
			continue
		for m: Dictionary in marks(world, rec):
			if int(m["n"]) < 1 or (m["p"] as Vector2) == Vector2.INF:
				continue
			var d := (m["p"] as Vector2).distance_to(p)
			if d < best_d or (best.is_empty() and d <= best_d):  # a tie goes to the dot found first
				best_d = d
				best = [id, int(m["n"])]
	return best


## Draw the lines of every selected squadron on `ov` while they show (see the top).
static func draw(ov: CommandOverlay, px: float) -> void:
	var world := ov.world
	if world == null or ov.sel_squads.is_empty() or not shown(ov):
		return
	var tint := Palette.with_alpha(Palette.ICE, 0.8)
	var ids: Array = ov.sel_squads.duplicate()
	ids.sort()
	var drawn := 0
	for id: int in ids:
		if drawn >= LINES_MAX_SQUADS:
			return
		var rec: Squad = world.squads.get(id)
		if rec == null or RtsSelect.ships_of(world, rec).is_empty():
			continue
		drawn += 1
		var at := RtsSelect.centre_of(world, rec)
		for m: Dictionary in marks(world, rec):
			var p: Vector2 = m["p"]
			if p == Vector2.INF:
				continue
			ov.draw_dashed_line(at, p, tint, WIDTH * px, DASH * px)
			at = p
			if int(m["n"]) == 0:
				ov.draw_circle(p, STAND_R * px, tint)
			else:
				_dot(ov, p, int(m["n"]), px, tint)
			if bool(m["end"]):
				var r := END_HALF * px
				ov.draw_rect(Rect2(p - Vector2(r, r), Vector2(2.0 * r, 2.0 * r)), tint, false, WIDTH * px)
		var gp := goal_point(world, rec)
		if gp != Vector2.INF:
			_goal_ring(ov, gp, px, tint, unit_of(world, rec.goal))


## The mark of the picked build row's first order: {"from": our mothership (where its ships will leave), "to": where the order
## points, "dot": true for a Move (the dot of a standing order), false for the rest (the ring of a goal)}. {} when no row is
## picked, the row has no first order, or the order's unit is dead or out of the team's sight. An order given in the command
## pause counts at once, though the item gets it on the next tick.
static func first_line(ov: CommandOverlay) -> Dictionary:
	if ov.build_pick == "":
		return {}
	var world := ov.world
	var item := (world.teams[ov.team] as TeamState).production.find(ov.build_pick)
	var ms := world.mothership(ov.team)
	if item.is_empty() or ms == null or not is_instance_valid(ms):
		return {}
	var first := RtsSquadOrders.first_ahead(world, ov.team, item)
	var to := Vector2.INF
	if str(first.get("target_kind", "")) == "lane":
		to = _kept_lane_point(ov, str(first["kind"]), str(first["target"]))
	else:
		to = place_of(world, ov.team, first)
	if to == Vector2.INF:
		return {}
	var unit := unit_of(world, first)
	return {"from": CameraRig.pos(ms), "to": to, "dot": str(first["kind"]) == OrderKinds.MOVE, "uid": 0 if unit == null else unit.uid}


## lane_point for the overlay's team, found at most once in LANE_TICKS ticks for one kind and lane.
static func _kept_lane_point(ov: CommandOverlay, kind: String, lane: String) -> Vector2:
	var wanted := [kind, lane, floori(float(ov.world.tick_count) / float(LANE_TICKS))]
	var kept: Array = ov.get_meta(META_LANE, [])
	if kept.is_empty() or kept[0] != wanted:
		kept = [wanted, lane_point(ov.world, ov.team, kind, lane)]
		ov.set_meta(META_LANE, kept)
	return kept[1]


## Draw that mark on the map layer, in the dashes and the light colour of the order lines; it shows while the row is picked,
## with or without Shift.
static func draw_first(ov: CommandOverlay, px: float) -> void:
	var mark := first_line(ov)
	if mark.is_empty():
		return
	var tint := Palette.with_alpha(Palette.ICE, 0.8)
	var to: Vector2 = mark["to"]
	ov.draw_dashed_line(mark["from"], to, tint, WIDTH * px, DASH * px)
	if mark["dot"]:
		ov.draw_circle(to, STAND_R * px, tint)
	else:
		mark["r"] = _goal_ring(ov, to, px, tint, ov.world.by_uid.get(int(mark["uid"])) as Unit)
	ov.first_shown = mark


## The steady ring of a goal at world point `p`, round unit `unit` when the goal is one. Returns its radius (world units).
static func _goal_ring(ov: CommandOverlay, p: Vector2, px: float, tint: Color, unit: Unit) -> float:
	var r := ring_radius(unit, px)
	ov.draw_arc(p, r, 0.0, TAU, 28 if r < 2.0 * RING_R * px else 64, tint, WIDTH * px, true)
	return r


## The unit order record `entry` names, or null (a point, a lane, or a unit that is gone).
static func unit_of(world: World, entry: Dictionary) -> Unit:
	if str(entry.get("target_kind", "")) != "unit":
		return null
	var u: Variant = world.by_uid.get(int(entry.get("target", 0)))
	return u as Unit if u != null and is_instance_valid(u) else null


## The radius (world units) of a goal's ring at `px` world units a pixel: RING_R pixels, or clear of the unit as it is drawn
## when that is larger (a structure and a ship keep a smallest size on screen).
static func ring_radius(unit: Unit, px: float) -> float:
	var r := RING_R * px
	if unit == null:
		return r
	var drawn := maxf(unit.radius, 0.5 * ShipVisual.MIN_PX * px)
	match unit.kind:
		Unit.K_TURRET:
			drawn = maxf(unit.radius, 10.0 * px) * TOWER_REACH
		Unit.K_POST:
			drawn = maxf(unit.radius, 10.0 * px)
		Unit.K_BAY:
			drawn = maxf(unit.radius, 9.0 * px) * TOWER_REACH
		Unit.K_MOTHERSHIP:
			drawn = float((unit as Mothership).def["length"]) * 0.5
	return maxf(r, drawn + RING_CLEAR * px)


## Draw what an armed mass order will do (the first press was made): a steady dashed line from each squadron of its set to its
## dock point (Full retreat), to the push point of its nearest lane (Full assault) or to the rally target with one ring there
## (Rally). Nothing is drawn while no mass order is armed.
static func draw_mass(ov: CommandOverlay, px: float) -> void:
	var world := ov.world
	if world == null:
		return
	var which := RtsSquadOrders.mass_armed(ov)
	if which == "":
		return
	var tint := Palette.with_alpha(Palette.ICE, 0.8)
	var ms := world.mothership(ov.team)
	var target := Vector2.INF
	if which == "rally":
		var ts: TeamState = world.teams[ov.team]
		target = ts.waypoint if ts.has_waypoint() else Vector2(ts.production.rally_point("mothership", 0, 0))
	var drawn := 0
	for id: int in RtsSquadOrders.mass_set(ov, which):
		if drawn >= LINES_MAX_SQUADS:
			break
		var rec: Squad = world.squads.get(id)
		if rec == null:
			continue
		var to := target
		if which == "retreat" and ms != null and is_instance_valid(ms):
			to = DockRefit.dock_point(ms, rec)
		elif which == "assault":
			to = GoalPoints.push_point(world, rec.team, RtsSquadOrders.nearest_lane(world, rec))
		if to == Vector2.INF:
			continue
		drawn += 1
		ov.draw_dashed_line(RtsSelect.centre_of(world, rec), to, tint, WIDTH * px, DASH * px)
		ov.draw_circle(to, STAND_R * px, tint)
	if which == "rally" and target != Vector2.INF:
		ov.draw_arc(target, RING_R * px, 0.0, TAU, 28, tint, WIDTH * px, true)


## A numbered dot: a filled circle with the number in the dark colour, `px` keeping its screen size.
static func _dot(ov: CommandOverlay, p: Vector2, n: int, px: float, tint: Color) -> void:
	ov.draw_circle(p, DOT_R * px, tint)
	ov.draw_set_transform(p, 0.0, Vector2(px, px))
	var t := str(n)
	var w := ov._font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	ov.draw_string(ov._font, Vector2(-w * 0.5, 4.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.VOID)
	ov.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
