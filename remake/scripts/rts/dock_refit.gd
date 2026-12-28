class_name DockRefit
extends RefCounted
## WHAT THIS IS: the retreat of a bought squadron to the mothership and everything that follows it: the route home, the
## docking of each ship that gets there, the minimum stay inside, the refit that rebuilds the ships that were lost, and the
## launch again of the same squadron with its goal. A capital ship never docks: it flies to a spot beside the mothership and holds
## there. It is plain rules on the squad record (Squad.aboard, Squad.refit_item and the notes in its `engine`); no node is kept.
##
## HOW IT WORKS: static functions.
##   - The route. A squadron whose standing order is a Retreat is thought for by SquadronThink, which asks retreat_anchor() for
##     the point to fly to: the next point of a route planned with the map's route graph (plan_route: at most ROUTE_MAX points,
##     planned on the first think and again every ROUTE_REPLAN_TICKS ticks, staggered by the record's number so a Full Retreat of
##     many records plans one or two a tick; the way blocked means a straight line to the dock point and one "squadron_blocked"
##     event). The dock point is the record's own bow launch spot, read at every plan so a moving mothership is followed.
##   - The dock. In each think dock_inside() docks every ship within the mothership's dock radius, at once and in member order
##     (dock_ship: the steps of the pilot's docking, copied because a bought crew is refused there by design): the crew reads
##     "docked", the ship leaves the game, `member_uids` shrinks and `aboard` grows, and a picture of the ship sliding in is queued.
##     With the last ship aboard (or the last one in space shot) complete_dock() writes state 4, the tick in `engine["docked_at"]`
##     and the event "squadron_docked"; a record with ships missing gets a refit item in the build list (Production.add_refit).
##   - The stay and the launch. tick() runs every tick for a team's records that have ships aboard: it completes a dock that no
##     think could, and launches (relaunch) a record that has no refit item once DOCK_TURNAROUND_TICKS passed and the mothership
##     can launch. A record with a refit item is launched by that item when it is complete (Production._progress_ships), or by
##     tick() after the item was cancelled. The same record comes out: its id, goal, stances, formation and rally are kept, the
##     docked crews launch first and one new crew for each ship the refit made.
##   - The capital ship. capital_berth() reads the first free warp spot once and follows the mothership's moves; the ship flies there
##     (by a gate point past the end of the hull, so it never cuts across the mothership: capital_anchor) and holds under its
##     Retreat order, and is never docked, repaired or refitted.
## No random number is drawn here. The notes in `engine` are not hashed. (A relaunched ship's brain draws one number when it is made,
## as every bought ship's does.)
##
## WHO USES IT: SquadronThink (retreat_anchor, dock_inside), Production (tick, relaunch, launch_block, yard_open), SquadOrders
## (forget_route), RetreatPreview (the route notes) and tests/dock_check.gd.

## The most points a planned route keeps (the end is always kept).
const ROUTE_MAX := 12
## Ticks between two plans of one record's route (staggered by the record's number).
const ROUTE_REPLAN_TICKS := 60
## The most ships one record launches in one tick.
const LAUNCH_PER_TICK := 3
## The notes of a route and a berth in a record's `engine` (erased when a new Retreat is sent or the retreat is cancelled).
const ROUTE_NOTES := ["route", "route_i", "route_t", "route_blocked", "berth", "berth_ms", "gate_done"]


# --- the dock point and the route --------------------------------------------------------

## The dock point of record `rec` at mothership `ms`: the record's own bow launch spot (the spot its first ship came out of).
static func dock_point(ms: Mothership, rec: Squad) -> Vector2:
	return ms.launch_point(rec.id % 5, float(Ships.get_def(rec.hull_id)["radius"]))


## Forget the route and the berth of `rec` (a new Retreat, a cancel, a new standing order).
static func forget_route(rec: Squad) -> void:
	for key: String in ROUTE_NOTES:
		rec.engine.erase(key)


## Can the mothership of the record's team launch and take ships (it is there and not failing)? The yard work of a refit asks
## the same: a knocked-out hangar part does not exist yet.
static func yard_open(ms: Mothership) -> bool:
	return ms != null and ms.available()


## The point record `rec` flies to while it retreats, for the think of its guide `guide`: for a capital ship the berth (moved with
## the mothership), for the rest the next point of the planned route (the dock point itself on the last leg). With no mothership
## the Retreat is dropped and the guide stays where it is.
static func retreat_anchor(w: World, rec: Squad, guide: Ship) -> Vector2:
	var ms := w.mothership(rec.team)
	if ms == null or not ms.alive:
		rec.order = {}
		return guide.global_position
	var e := rec.engine
	if RtsHulls.is_capital(rec.hull_id):
		return capital_anchor(w, rec, ms, guide)
	var dock := dock_point(ms, rec)
	var tick := w.tick_count
	if not e.has("route_t") or (tick % ROUTE_REPLAN_TICKS == rec.id % ROUTE_REPLAN_TICKS and int(e["route_t"]) != tick):
		plan_route(w, rec, guide, dock)
	var route: Array = e.get("route", [])
	if route.is_empty():
		return dock
	var i := clampi(int(e.get("route_i", 0)), 0, route.size() - 1)
	while i < route.size() - 1 and guide.global_position.distance_to(route[i] as Vector2) <= SquadronRules.MOVE_END:
		i += 1
	e["route_i"] = i
	return dock if i == route.size() - 1 else route[i] as Vector2


## Plan the route of `rec` from its guide to `dock` with the map's route graph at the guide's size level (PilotAI.level_of), keep the first
## ROUTE_MAX - 1 points and the end, and note it in `rec.engine` ("route", "route_i" the next point, "route_t" the tick). An empty
## way (blocked) leaves an empty route, sets "route_blocked" and files one "squadron_blocked" event.
static func plan_route(w: World, rec: Squad, guide: Ship, dock: Vector2) -> void:
	var e := rec.engine
	e["route_t"] = w.tick_count
	var path := w.map.route.path_level(guide.global_position, dock, PilotAI.level_of(guide), guide.radius)
	if path.is_empty():
		e["route"] = []
		e["route_i"] = 0
		if not bool(e.get("route_blocked", false)):
			e["route_blocked"] = true
			var said := {"squad": rec.id}
			if SquadronThink.net_rules(w, rec.team):
				said["note"] = SquadronThink.blocked_note(w, rec)  # the words of its alert row
			_file(w, rec, "squadron_blocked", RtsEvents.point_of(guide.global_position), said)
		return
	e.erase("route_blocked")
	var pts: Array = []
	for p: Vector2 in path:
		pts.append(p)
	if pts.size() > ROUTE_MAX:
		var last: Vector2 = pts[pts.size() - 1]
		pts = pts.slice(0, ROUTE_MAX - 1)
		pts.append(last)
	e["route"] = pts
	e["route_i"] = 1 if pts.size() > 1 else 0


## Where capital ship record `rec` flies to while it holds beside the mothership: its berth, but a ship that is past one end of
## the hull with the berth beside the hull first flies to a gate point beyond that end at the berth's own distance from the hull's
## line (so it never cuts across the mothership), and from the gate (once within MOVE_END of it) on to the berth.
static func capital_anchor(w: World, rec: Squad, ms: Mothership, guide: Ship) -> Vector2:
	var berth := capital_berth(w, rec, ms)
	var e := rec.engine
	if bool(e.get("gate_done", false)):
		return berth
	var local_b := (berth - ms.global_position).rotated(-ms.rotation)
	var local_g := (guide.global_position - ms.global_position).rotated(-ms.rotation)
	var beyond := ms.half_len + guide.radius + 300.0
	if absf(local_b.x) < beyond and absf(local_g.x) > beyond:
		var gate := ms.global_position + Vector2(signf(local_g.x) * beyond, local_b.y).rotated(ms.rotation)
		if guide.global_position.distance_to(gate) > SquadronRules.MOVE_END:
			return gate
	e["gate_done"] = true
	return berth


## The berth of capital ship record `rec` beside mothership `ms`: the first free warp spot read once (on the first think after
## the order) and moved by however far the mothership has gone since. It is not read again: once the ship stands on the spot the
## ship itself would make it "not free" and the next read would give another spot.
static func capital_berth(w: World, rec: Squad, ms: Mothership) -> Vector2:
	var e := rec.engine
	if not e.has("berth"):
		e["berth"] = Vector2(Arrivals.warp_spot(w, ms, rec.hull_id))
		e["berth_ms"] = ms.global_position
	return (e["berth"] as Vector2) + (ms.global_position - (e["berth_ms"] as Vector2))


# --- docking -----------------------------------------------------------------------------

## Dock every ship of `ships` (the live ships of `rec`) that is within the mothership's dock radius, in member order. Nothing
## docks while the mothership cannot launch, and a capital ship never docks. When the last ship of the record is aboard the dock is
## completed. Returns true when a ship docked.
static func dock_inside(w: World, rec: Squad, ships: Array[Ship]) -> bool:
	var ms := w.mothership(rec.team)
	if ms == null or not ms.available() or RtsHulls.is_capital(rec.hull_id):
		return false
	var radius := ms.dock_radius()
	var any := false
	for s: Ship in ships:
		if ms.hull_dist(s.global_position) <= radius:
			dock_ship(w, rec, s)
			any = true
	if any and rec.member_uids.is_empty():
		complete_dock(w, rec)
	return any


## Put `ship` of `rec` aboard the mothership at once. The steps are those of the pilot's docking (WorldHangar.try_dock), copied
## because a bought crew is refused there: the crew keeps the modules and reads "docked" and has no ship BEFORE the ship leaves
## the game (a removal of a ship whose crew still flies counts as the crew's death); the ship and its drones leave quietly; then
## the record moves the ship from `member_uids` to `aboard`, the picture of the slide in is queued and "ship_docked" is filed.
static func dock_ship(w: World, rec: Squad, ship: Ship) -> void:
	var ms := w.mothership(rec.team)
	var from := ship.global_position
	var uid := ship.uid
	var p := ship.profile
	if p != null:
		p.modules.assign(ship.modules)
		p.state = "docked"
		p.ship = null
	ship.alive = false
	for d in ship.escort_drones + ship.kit_drones:
		if is_instance_valid(d) and d.alive:
			w.combat.kill_silently(d)
	w.remove_unit(ship)
	rec.member_uids.erase(uid)
	rec.aboard += 1
	if ms != null:
		Events.cue.emit("ui", ms.global_position)
		var prod: Production = w.teams[rec.team].production
		if prod != null:
			prod.fx.append({"kind": "dock", "from": from, "to": ms.global_position, "t0": w.tick_count, "t1": w.tick_count + RtsHulls.DOCK_TICKS, "uid": uid, "hull": rec.hull_id, "team": rec.team, "item": ""})
	_file(w, rec, "ship_docked", RtsEvents.point_of(from), {"squad": rec.id}, uid)


## Finish the dock of `rec` when ships are aboard, none is left in space and it was not finished yet: state 4, the tick in
## `engine["docked_at"]`, the event "squadron_docked" {squad, aboard, missing}, and the refit item when a ship of a squadron
## is missing or the repair rule asks something of it (Production.add_refit then sets state 5). One-ship records never have
## anything missing while they live.
static func complete_dock(w: World, rec: Squad) -> void:
	if rec.aboard <= 0 or not rec.member_uids.is_empty() or rec.engine.has("docked_at"):
		return
	rec.engine["docked_at"] = w.tick_count
	rec.state = Squads.STATE_DOCKED
	var missing := maxi(rec.max_members - rec.aboard, 0)
	var ms := w.mothership(rec.team)
	_file(w, rec, "squadron_docked", RtsEvents.point_of(ms.global_position) if ms != null else null, {"squad": rec.id, "aboard": rec.aboard, "missing": missing})
	var quote := DockRepair.quote(w, rec)
	if rec.kind == "squadron" and (missing > 0 or int(quote["ore"]) > 0 or int(quote["ticks"]) > 0):
		var prod: Production = w.teams[rec.team].production
		if prod != null:
			prod.add_refit(rec, missing)


# --- the stay and the launch -------------------------------------------------------------

## The work of every tick for team `team`: for each record with ships aboard, in record-id order, complete a dock no think could
## (the last ship in space was shot while others were inside), then launch the record when it has no refit item (a refit item
## launches its own record when it is complete). Called by Production.tick after the squadrons' thinks.
static func tick(w: World, team: int) -> void:
	var ids: Array = []
	for id: int in SquadronThink.team_ids(w, team):
		var rec: Squad = w.squads.get(id) as Squad
		if rec != null and rec.aboard > 0:
			ids.append(id)
	if ids.is_empty():
		return
	var prod: Production = w.teams[team].production
	for id: int in ids:
		var rec: Squad = w.squads[id]
		complete_dock(w, rec)
		if rec.refit_item != "":
			continue
		var why := launch_block(w, rec)
		if why == "":
			relaunch(w, rec, prod)
		elif why == "mothership" and rec.member_uids.is_empty() and rec.engine.has("docked_at"):
			rec.state = 6


## Why record `rec` cannot launch now: "" when it can, "dock" while the minimum stay is not over (or the dock is not complete),
## "mothership" while the mothership cannot launch. Ships still in space keep it "dock".
static func launch_block(w: World, rec: Squad) -> String:
	if rec.aboard <= 0 or not rec.member_uids.is_empty() or not rec.engine.has("docked_at"):
		return "dock"
	if w.tick_count - int(rec.engine["docked_at"]) < RtsHulls.DOCK_TURNAROUND_TICKS:
		return "dock"
	if not yard_open(w.mothership(rec.team)):
		return "mothership"
	return ""


## Launch record `rec` again: the docked crews first (in the order of the world's profiles), then one new crew for each ship the
## refit made (the count of the refit item when it is complete; a cancelled or missing item made none), each at its launch spot of
## the mothership, flown by the brain the record names. The record keeps its id, goal, stances, formation and rally; its notes
## are cleared (after which an Escort goal gets "escort_wait": the 20 second give-up clock waits for the first approach) and
## its Retreat is cleared (an order the player gave inside replaced the Retreat and is kept). Files "squadron_launched" {squad,
## count (the ships the refit made), short (the ships still missing)}. Returns true when the ships are out; false when the stay is
## not over, the mothership cannot launch or the record has nothing aboard.
static func relaunch(w: World, rec: Squad, prod: Production) -> bool:
	if launch_block(w, rec) != "":
		return false
	var ms := w.mothership(rec.team)
	var made := 0
	if rec.refit_item != "":
		var it := prod.find(rec.refit_item)
		if not it.is_empty() and int(it["done"]) >= int(it["ticks"]):
			made = int(it["count"])
	var crews: Array[PilotProfile] = []
	for p: PilotProfile in w.profiles:
		if p.is_crew and p.squad_id == rec.id and p.state == "docked":
			crews.append(p)
	var radius := float(Ships.get_def(rec.hull_id)["radius"])
	var first := rec.id % 5
	var total := mini(crews.size() + made, LAUNCH_PER_TICK)
	for i in total:
		var crew: PilotProfile
		if i < crews.size():
			crew = crews[i]
		else:
			crew = Crew.make(w, rec.team, rec.hull_id, rec, i)
			w.profiles.append(crew)
		var pos := ms.launch_point((first + i) % 5, radius)
		var ship := w.spawner.spawn_pilot_ship(crew, pos, ms.rotation)
		crew.ship = ship
		crew.state = "flying"
		rec.member_uids.append(ship.uid)
		if rec.brain == SquadronRules.BRAIN_SQUAD:
			SquadronBrain.attach(w, ship, rec)
		else:
			Standin.attach(w, ship, rec)
		if prod != null:
			prod.fx.append({"kind": "slide", "from": ms.global_position, "to": pos, "t0": w.tick_count, "t1": w.tick_count + RtsHulls.SLIDE_TICKS, "uid": ship.uid, "hull": rec.hull_id, "team": rec.team, "item": ""})
		Events.cue.emit("launch", pos)
	# The team's pictures that are over go at this launch; the rest stay in their order.
	if prod != null:
		prod.fx = prod.fx.filter(func(e: Dictionary) -> bool: return not _spent_picture(w, e))
	var was_retreat := str(rec.order.get("kind", "")) == OrderKinds.RETREAT
	rec.aboard = 0
	rec.refit_item = ""
	rec.engine.clear()
	if str(rec.goal.get("kind", "")) == OrderKinds.ESCORT:
		rec.engine["escort_wait"] = true
	rec.leader_uid = -1
	rec.state = Squads.STATE_IDLE
	if was_retreat:
		rec.order = {}
	_file(w, rec, "squadron_launched", RtsEvents.point_of(ms.global_position), {"squad": rec.id, "count": made, "short": maxi(rec.max_members - rec.member_uids.size(), 0)})
	return true


# --- small helpers -----------------------------------------------------------------------

## Is the picture row `e` (Production.fx) over, with two ticks of grace as Arrivals allows, and nothing left to draw from it: a
## dock line, or a slide whose ship is gone or dead (tested as SquadronThink.live_ships() does)? A finished slide of a living
## ship still sets its last pose, and a warp streak past its time is still drawn (RtsFx).
static func _spent_picture(w: World, e: Dictionary) -> bool:
	if int(e["t1"]) > w.tick_count - 2:
		return false
	if e["kind"] == "dock":
		return true
	if e["kind"] != "slide":
		return false
	var u: Variant = w.by_uid.get(int(e["uid"]))
	return not (u != null and is_instance_valid(u) and (u as Unit).alive and u is Ship)


## File the event `kind` for record `rec` ({squad ...} in `data`), at `pos` (null for none) and about unit `uid`.
static func _file(w: World, rec: Squad, kind: String, pos: Variant, data: Dictionary, uid: int = 0) -> void:
	if w.events_rts == null:
		return
	w.events_rts.push({"kind": kind, "team": rec.team, "pos": pos, "uid": uid, "data": data})
