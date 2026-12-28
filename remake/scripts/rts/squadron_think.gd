class_name SquadronThink
extends RefCounted
## WHAT THIS IS: the thinking of a bought squadron, one think for the whole squadron (not one per ship). It
## reads what the squadron was told (a one-off order, else its goal, else nothing) and works out the three
## things its ships need: the anchor (the one point or ship the squadron belongs to), the one target to fight
## (at most one pick per think) and the facts for the strip (the state). The ships' brains (SquadronBrain) only
## fly what this writes.
##
## HOW IT WORKS: Production calls tick_team() every tick for its own team; a squadron whose brain value is
## "squad" thinks every SquadronRules.THINK_EVERY ticks (staggered by its id), and at once on the tick after a new
## order, goal, stance or formation. A think writes its plan into the record's `engine` notes (not hashed, no
## dice): "mode" (idle, move, hold, stop, attack, defend, escort, push or retreat), "anchor", "anchored" (the ships hold
## slots round the anchor; else the guide, the first living ship, flies to it and the others fly slots round the
## guide), "heading" (degrees, for the slots), "target" (a unit id or 0), "leash" ("slot" or "point"), "leash_at",
## "chase", "charge" and "pocket" (an escort), "stand_firm", "catching" and "idle_t" (ticks with no target).
## The jobs: a standing one-off order (Move, Hold, Stop, Attack) wins over the goal; Hold keeps the goal but
## pauses it while it stands; a Move or an Attack that has run and ended gives the squadron back to its goal
## (an Attack with no goal turns into a Stop, as the stand-in did); when it ends, the first order waiting in the squadron's list
## (the Shift list) starts, before the goal. A Retreat is a standing order too: the squadron flies home by
## a planned route (mode "retreat", DockRefit) and its ships dock as they come within the mothership's dock radius; a capital ship
## flies to its berth beside the mothership and holds there; with an order waiting behind it, the Retreat ends at the berth and that order starts (_capital_home); the fire stance is left as it is. Goals: Defend (a point, a unit or a lane),
## Escort (any friendly ship) and Push lane. A goal that cannot be reached (the guide gains under 300 on the
## anchor in 600 ticks) is held where the guide is, one "squadron_blocked" event is filed and it is tried
## again every 1,800 ticks; the goal is kept. Under "move_net" a person's Move that comes no nearer is blocked too (_net()). An escort whose charge is gone holds its last spot and goes idle;
## one more than 6,000 units from its charge for 1,200 ticks ends its goal where it stands.
##
## WHO USES IT: Production (tick_team, once a tick per team), SquadronBrain (slot_of, stand_firm facts) and
## tests/squad_check.gd.

## The list the spatial hash fills while a target is looked for (kept so none is made each time).
static var _scratch: Array = []


## Do the rules of a person's order hold for `team`: the variant "order_hold" is not "off" and a person is its Admiral.
## Every rule that a computer's team does not follow asks this first, so computer matches play as before.
static func person_rules(w: World, team: int) -> bool:
	return Game.variant("order_hold") != "off" and str(w.teams[team].admiral) == "human"


## Do a person's orders keep out of rocks for `team`: person_rules() and the variant "move_free" not "off". A recording made
## before the rule names no such variant and plays it off.
static func move_rules(w: World, team: int) -> bool:
	return person_rules(w, team) and Game.variant("move_free") != "off"


## Does a person's road go on to a dot that sees where it ends, when none of the 8 nearest does, for `team`:
## person_rules() and the variant "move_dot" not "off". A recording made before the rule plays it off.
static func dot_rules(w: World, team: int) -> bool:
	return person_rules(w, team) and Game.variant("move_dot") != "off"


## Is the net under a person's Move on for `team` (_net()): person_rules() and the variant "move_net" not "off" (its default,
## and what a recording made before it plays).
static func net_rules(w: World, team: int) -> bool:
	return person_rules(w, team) and Game.variant("move_net") != "off"


## Did a person give `rec`'s running order, or an order waiting behind it (the mark "person")? The deputy's fleet layer and
## its call home both leave such a squadron alone: an order of theirs would wipe what waits.
static func has_persons_order(rec: Squad) -> bool:
	if int(rec.order.get("person", 0)) == 1:
		return true
	return rec.order_list.any(func(e: Dictionary) -> bool: return int(e.get("person", 0)) == 1)


## Every squadron id of `team`, rising (not to be changed by the caller). Speed: one walk of the records makes the
## lists of both teams, and they are walked again only on another tick, when the count of records has changed, or when
## a maker or eraser of records has raised World.squad_changes. A record's team never changes. An id in a list may have
## lost its record since: the caller skips it.
static func team_ids(w: World, team: int) -> Array:
	if w.squad_ids_tick != w.tick_count or w.squad_ids_size != w.squads.size() or w.squad_ids_changes != w.squad_changes:
		w.squad_ids_tick = w.tick_count
		w.squad_ids_size = w.squads.size()
		w.squad_ids_changes = w.squad_changes
		# New lists, never the old ones emptied: a caller may be walking an old one.
		var lists: Array = [[], []]
		var sorted := true
		for id: Variant in w.squads:
			var rec: Squad = w.squads[id]
			if rec.team != 0 and rec.team != 1:
				continue
			var list: Array = lists[rec.team]
			if not list.is_empty() and int(id) < int(list[-1]):
				sorted = false
			list.append(int(id))
		if not sorted:
			(lists[0] as Array).sort()
			(lists[1] as Array).sort()
		w.squad_ids = lists
	return w.squad_ids[team]


## Think for every due squadron of `team` whose brain value is "squad", in record-id order.
static func tick_team(w: World, team: int) -> void:
	for id: int in team_ids(w, team):
		var rec: Squad = w.squads.get(id) as Squad
		if rec != null and rec.brain == SquadronRules.BRAIN_SQUAD and _due(w, rec):
			think(w, rec)


## Is squadron `rec` due to think now (its turn in the staggered cycle, or something changed since its last think)?
static func _due(w: World, rec: Squad) -> bool:
	if w.tick_count % SquadronRules.THINK_EVERY == rec.id % SquadronRules.THINK_EVERY:
		return true
	var e := rec.engine
	return int(rec.order.get("tick", -1)) != int(e.get("seen_order", -2)) or int(rec.goal.get("tick", -1)) != int(e.get("seen_goal", -2)) \
		or rec.fire_stance != int(e.get("seen_fire", -1)) or rec.move_stance != int(e.get("seen_move", -1)) or rec.formation != int(e.get("seen_form", -1))


## The living ships of `rec`, in member order (the first is the guide).
static func live_ships(w: World, rec: Squad) -> Array[Ship]:
	var out: Array[Ship] = []
	for uid: int in rec.member_uids:
		var u: Variant = w.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive and u is Ship:
			out.append(u as Ship)
	return out


## The point of an order target `t` (a Vector2i for a human, a Vector2 for the computer).
static func point_of(t: Variant) -> Vector2:
	if t is Vector2 or t is Vector2i:
		return Vector2(t)
	return Vector2.ZERO


## Does squadron `rec` stand under a one-off order that makes its ships stand firm under turret fire (Move, Hold or Stop)?
static func stands_firm(rec: Squad) -> bool:
	var kind := str(rec.order.get("kind", ""))
	return kind == OrderKinds.MOVE or kind == OrderKinds.HOLD or kind == OrderKinds.STOP


## The breach work a bought capital ship's crew does in one regular think of `team`'s squadron: RepairData.CREW_SEAL_S
## seconds a breach (the test option --ai-set=crew_seal_s tries others), 0 = none.
static func seal_rate(team: int) -> int:
	var seconds := AiSet.value(team, "crew_seal_s", RepairData.CREW_SEAL_S)
	return 0 if seconds <= 0.0 else maxi(1, int(RepairData.SEAL_S[3] * 100 * SquadronRules.THINK_EVERY / seconds))


## Does the crew of `ship`, of squadron `rec`, work on a breach itself now: a capital ship that dies by function, holed,
## with crew enough to repair, under its squadron's own brain (not while a person or the Admiral flies it).
static func crew_seals(rec: Squad, ship: Ship) -> bool:
	if not ship.by_function or not RtsHulls.is_capital(rec.hull_id) or seal_rate(rec.team) <= 0:
		return false
	if ship.repair == null or ship.air_crew == null or ship.air_crew.open.is_empty() or not ship.air_crew.can_repair():
		return false
	return ship.controller is SquadronBrain


## A bought capital ship shuts a breach with no drone, slowly (seal_rate()). Only on the squadron's regular turn, so an
## extra think after an order does not speed it up; a drone's work adds to it. `guide` is the squadron's first living
## ship.
static func _seal(w: World, rec: Squad, guide: Ship) -> void:
	if w.tick_count % SquadronRules.THINK_EVERY != rec.id % SquadronRules.THINK_EVERY:
		return
	if crew_seals(rec, guide):
		guide.repair.mend(guide, seal_rate(rec.team))


## One think of squadron `rec` (see the top). Writes the plan into rec.engine and the state into rec.state.
static func think(w: World, rec: Squad) -> void:
	var e := rec.engine
	var tick := w.tick_count
	var changed := int(rec.order.get("tick", -1)) != int(e.get("seen_order", -2)) or int(rec.goal.get("tick", -1)) != int(e.get("seen_goal", -2))
	e["seen_order"] = int(rec.order.get("tick", -1))
	e["seen_goal"] = int(rec.goal.get("tick", -1))
	e["seen_fire"] = rec.fire_stance
	e["seen_move"] = rec.move_stance
	e["seen_form"] = rec.formation
	var ships := live_ships(w, rec)
	if str(rec.order.get("kind", "")) == OrderKinds.RETREAT and not ships.is_empty() and DockRefit.dock_inside(w, rec, ships):
		# Ships within the dock radius went aboard at once; think for what is left (the dock may be complete).
		ships = live_ships(w, rec)
	if ships.is_empty():
		# No ship yet (the record of a build that has not arrived is "launching") or none left (or all aboard): the state is left as it is.
		e["target"] = 0
		e["mode"] = "idle"
		e.erase("stand_busy")
		e.erase("net_order")
		return
	var guide: Ship = ships[0]
	_seal(w, rec, guide)
	var uids: Array = []
	for s: Ship in ships:
		uids.append(s.uid)
	e["uids"] = uids
	e["guide"] = guide.uid
	var reach := PilotTargeting.main_reach(guide)
	e["reach"] = reach
	var sp := SquadEngine.spacing(guide.radius)
	e["spacing"] = sp
	var jungle := SquadEngine.in_jungle(w, guide.global_position)
	e["jungle"] = jungle
	e["shape"] = SquadEngine.effective_formation(rec.formation, jungle)
	if changed:
		# A new order or goal: go at once, and judge the way again.
		e["idle_t"] = SquadronRules.RESUME_TICKS
		e.erase("prog_t")
		e.erase("blocked_until")
		e["anchored"] = false
	_pull_back(w, rec, ships.size())
	_net(w, rec, guide)
	_end_finished_order(w, rec, guide)
	_stand_here(w, rec, guide)
	var j := _resolve(w, rec, guide)
	var mode := str(j["mode"])
	# A standing Attack changes its mode when its mothership goes out of sight or comes back (_resolve): the way
	# is then judged afresh, or a squadron marked blocked would go back to the old spot.
	if str(rec.order.get("kind", "")) == OrderKinds.ATTACK and mode != str(e.get("mode", mode)):
		e.erase("blocked_until")
		e.erase("prog_t")
	var anchor: Vector2 = j["anchor"]
	var stance := int(j["stance"])
	# The arrived mark: the guide close to its anchor, the ships hold slots round it.
	var anchored := false
	var blocked := false
	if mode == "escort" or mode == "attack" or mode == "stop" or mode == "retreat":
		e["anchored"] = false
	else:
		anchored = bool(e.get("anchored", false))
		# Unreachable: no gain on the anchor for BLOCKED_TICKS ticks. A held goal is tried again when its time is up.
		if e.has("blocked_until") and tick >= int(e["blocked_until"]):
			e.erase("blocked_until")
			e.erase("prog_t")
			anchored = anchored and not net_rules(w, rec.team)  # the mark of a held squadron is no arrival
		# Under "move_net" a squadron that has arrived is not judged blocked: its guide flies on to its own place in the
		# shape (slot_from()), which may be far from the point, and a heavy hull needs more than BLOCKED_TICKS to get there.
		# (Pushed behind a rock it is judged again: _still_there().)
		var parked := anchored and net_rules(w, rec.team)
		var arrived := parked and _still_there(w, e, guide, anchor)
		var d := guide.global_position.distance_to(anchor)
		if tick < int(e.get("blocked_until", -1)):
			blocked = true
			anchor = e.get("blocked_at", guide.global_position)
			anchored = true
		elif (d > SquadronRules.ANCHOR_NEAR and int(e.get("target", 0)) == 0 and not arrived) or (not anchored and d > SquadronRules.HOLD_CHASE):
			# On the way a target does not start the count again: the leading ship shoots there without stopping for it.
			if not e.has("prog_t") or (e.get("prog_anchor", Vector2.INF) as Vector2).distance_to(anchor) > 600.0:
				e["prog_t"] = tick
				e["prog_d"] = d
				e["prog_anchor"] = anchor
				e["prog_pos"] = guide.global_position
			# (A heavy hull may need more than BLOCKED_TICKS to turn round and get under way; under "move_net" it has NET_TICKS.)
			elif tick - int(e["prog_t"]) >= (SquadronRules.NET_TICKS if guide.size_class >= Rules.SIZE_LARGE and net_rules(w, rec.team) else SquadronRules.BLOCKED_TICKS):
				# For a person's team a road that first leads away from the point is no block: the leader has to have stayed put too.
				var moved := guide.global_position.distance_to(e.get("prog_pos", guide.global_position) as Vector2)
				if float(e["prog_d"]) - d < SquadronRules.BLOCKED_GAIN and (not person_rules(w, rec.team) or moved < SquadronRules.BLOCKED_GAIN):
					e["blocked_until"] = tick + SquadronRules.RETRY_TICKS
					e["blocked_at"] = guide.global_position
					_file_blocked(w, rec, guide)
					blocked = true
					anchor = guide.global_position
					anchored = true
				e["prog_t"] = tick
				e["prog_d"] = d
				e["prog_pos"] = guide.global_position
		else:
			e.erase("prog_t")
		if not blocked:
			# (Far off is measured from the guide's own place: a Battlecruiser's in Loose lies more than ANCHOR_FAR out.)
			var d2 := guide.global_position.distance_to(_own_place(e, anchor) if parked else anchor)
			if anchored and d2 > SquadronRules.ANCHOR_FAR:
				anchored = false
			elif not anchored and d2 <= SquadronRules.ANCHOR_NEAR:
				anchored = true
				if float(j["heading"]) == INF:
					e["heading"] = rad_to_deg(SquadEngine.frame_heading(e, tick, guide.velocity, guide.rotation))
		e["anchored"] = anchored
	if float(j["heading"]) != INF:
		e["heading"] = float(j["heading"])
	elif not e.has("heading"):
		e["heading"] = rad_to_deg(guide.rotation)
	e["mode"] = mode
	e["anchor"] = anchor
	e["blocked"] = blocked
	e["charge"] = int(j["charge"])
	e["pocket"] = bool(j["pocket"])
	e["cone"] = float(j["cone"])
	e["stand_firm"] = stands_firm(rec)
	# The leash of the ships and where the squadron looks.
	var scan_at: Vector2 = anchor
	var radius := SquadronRules.scan_radius(stance, reach)
	var keep := SquadronRules.keep_limit(stance, reach)
	e["leash"] = "slot"
	e["chase"] = SquadronRules.HOLD_CHASE
	e["leash_at"] = anchor
	if mode == "escort":
		var charge := w.orders.unit_by_uid(int(j["charge"]))
		scan_at = charge.global_position if charge != null else anchor
		radius = SquadEngine.GUARD_ENGAGE if bool(j["pocket"]) else SquadEngine.COVER_RADIUS
		keep = SquadEngine.GUARD_LEASH if bool(j["pocket"]) else SquadEngine.COVER_LEASH
		e["leash"] = "point"
		e["chase"] = keep
		e["leash_at"] = scan_at
	elif mode == "attack":
		e["leash"] = "point"
		e["chase"] = INF
	elif mode == "stop":
		scan_at = guide.global_position if not e.has("stop_pts") else _stop_point(e, guide)
	elif not anchored:
		# On the way: shoot what is in gun reach of the place, chase no further than the hold leash.
		scan_at = guide.global_position
		radius = SquadronRules.scan_radius(0, reach)
		keep = SquadronRules.keep_limit(0, reach)
	elif stance != 0:
		e["leash"] = "point"
		e["chase"] = SquadronRules.chase_limit(stance, reach)
	# The one target.
	var target := _pick(w, rec, ships, j, scan_at, radius, keep)
	e["target"] = target.uid if target != null else 0
	if target == null:
		e["idle_t"] = mini(int(e.get("idle_t", SquadronRules.RESUME_TICKS)) + SquadronRules.THINK_EVERY, 100000)
	else:
		e["idle_t"] = 0
	# The facts for the strip.
	var catching := false
	var all_in := true
	for s: Ship in ships:
		var d3 := s.global_position.distance_to(slot_of(w, rec, s))
		if s != guide or mode == "escort":
			catching = catching or SquadEngine.catching_up(d3, sp)
		all_in = all_in and d3 <= SquadEngine.IN_SLOT * 2.0
	e["catching"] = catching
	if blocked:
		rec.state = 0
	elif mode == "retreat":
		# A retreating squadron reads "retreating" even while it fires; a capital ship that reached its berth holds there, idle.
		var holding := RtsHulls.is_capital(rec.hull_id) and guide.global_position.distance_to(anchor) <= SquadronRules.MOVE_END
		rec.state = Squads.STATE_IDLE if holding else Squads.STATE_HOME
	elif target != null:
		rec.state = Squads.STATE_FIGHTING
	elif mode == "stop" or ((anchored or mode == "escort") and all_in):
		rec.state = Squads.STATE_IDLE
	else:
		rec.state = Squads.STATE_MOVING


## The net under a person's Move (net_rules()), for a way that never gets there, a loop round a rock included: when the
## guide has not arrived (the anchored mark) and has come no BLOCKED_GAIN nearer the point in NET_TICKS with no target,
## the squadron counts as blocked and one "squadron_blocked" event is filed. With an order or a goal waiting, the Move
## ends and that starts; with nothing waiting it holds where it is, as any blocked squadron does, and tries again. "Nearer" is on the way still to fly: along the route of
## the leading ship while it flies one, and in a straight line, each against the best so far. The count starts again for a
## new order, a new leading ship, and (NET_AGAIN times an order at most) when a route comes or goes or is planned longer.
## While it is held with nothing behind, the new starts and the best route are forgotten, so a retry has all of them.
## The engine notes: net_order (the order the others are of), net_guide, net_d and net_way (the best distances), net_t (the
## tick of the last of them), net_road and net_routed (the route at the last think), net_again, and net_gave (the order the
## net gave up).
static func _net(w: World, rec: Squad, guide: Ship) -> void:
	if str(rec.order.get("kind", "")) != OrderKinds.MOVE or int(rec.order.get("person", 0)) != 1 or not net_rules(w, rec.team):
		return
	var e := rec.engine
	var tick := w.tick_count
	var p := guide.global_position
	var to := point_of(rec.order.get("target"))
	var d := p.distance_to(to)
	var ai := guide.controller as PilotAI
	var routed := ai != null and not ai.path.is_empty() and ai.path_goal != Vector2.INF and ai.path_goal.distance_to(to) <= SquadronRules.NET_ROUTE_NEAR
	var road := ai.path.slice(ai.path_i, ai.path.size() - 1) if routed else PackedVector2Array()
	var way := _way(p, road, to) if routed else INF
	var held := tick < int(e.get("blocked_until", -1))
	var waits := not rec.order_list.is_empty() or not rec.goal.is_empty()
	var new_order := int(e.get("net_order", -2)) != int(rec.order.get("tick", -1))
	var new_way := new_order or int(e.get("net_guide", -1)) != guide.uid
	# Counted anew for a new order or leading ship, at the point or once arrived, in a fight, and while it is held with
	# nothing behind.
	var anew := new_way or d <= SquadronRules.ANCHOR_NEAR or (not held and _still_there(w, e, guide, to)) or int(e.get("target", 0)) != 0 or (held and not waits)
	var rested := held and not waits
	if new_order or rested:
		e["net_again"] = 0
	if new_way or rested:
		e["net_way"] = INF
	elif not anew and int(e["net_again"]) < SquadronRules.NET_AGAIN:
		var flew: bool = e["net_routed"]
		var changed := flew != routed and (flew or float(e["net_way"]) < INF)
		if changed or (flew and routed and way > _way(p, e["net_road"], to) + SquadronRules.BLOCKED_GAIN):
			anew = true
			e["net_again"] = int(e["net_again"]) + 1
	e["net_order"] = int(rec.order.get("tick", -1))
	e["net_guide"] = guide.uid
	e["net_routed"] = routed
	e["net_road"] = road
	var nearer := anew
	if anew or d <= float(e["net_d"]) - SquadronRules.BLOCKED_GAIN:
		e["net_d"] = d
		nearer = true
	if routed and (anew or way <= float(e["net_way"]) - SquadronRules.BLOCKED_GAIN):
		e["net_way"] = way
		nearer = true
	if nearer:
		e["net_t"] = tick
	elif tick - int(e["net_t"]) >= SquadronRules.NET_TICKS:
		if not held:
			_file_blocked(w, rec, guide)
		e["net_gave"] = int(rec.order.get("tick", -1))
		if waits:
			rec.order = {}
			e["idle_spot"] = p
			e.erase("blocked_until")
		else:
			e["blocked_until"] = tick + SquadronRules.RETRY_TICKS
			e["blocked_at"] = p


## Where the leading ship of a squadron with the engine notes `e` stands when it is parked at `to`: its place in the shape.
static func _own_place(e: Dictionary, to: Vector2) -> Vector2:
	return to + SquadEngine.slot_offset(int(e.get("shape", 0)), 0, float(e.get("spacing", 110.0))).rotated(deg_to_rad(float(e.get("heading", 0.0))))


## Is a squadron marked arrived at `to` still to be taken as arrived (under "move_net")? Yes while its leading ship stands
## at its own place or has no rock between it and the point; pushed behind a rock it is judged like any other.
static func _still_there(w: World, e: Dictionary, guide: Ship, to: Vector2) -> bool:
	if not bool(e.get("anchored", false)):
		return false
	var p := guide.global_position
	return p.distance_to(_own_place(e, to)) <= SquadronRules.ANCHOR_NEAR or w.asteroids.segment_hit(p, to, guide.radius).is_empty()


## The length of the way from `p` by the corners `road` to `to`.
static func _way(p: Vector2, road: PackedVector2Array, to: Vector2) -> float:
	var at := p
	var sum := 0.0
	for q in road:
		sum += at.distance_to(q)
		at = q
	return sum + at.distance_to(to)


## A person's squadron that had an order, a waiting order or a goal and has none left stands where it is: the place is
## written once as "idle_spot", so it does not fly to an older one or to its rally. The note "stand_busy" says it had
## something (SquadOrders sets it too, for an order taken off before its first think). A new squadron never had it.
static func _stand_here(w: World, rec: Squad, guide: Ship) -> void:
	if not person_rules(w, rec.team):
		return
	var e := rec.engine
	if not rec.order.is_empty() or not rec.order_list.is_empty() or not rec.goal.is_empty():
		e["stand_busy"] = true
	elif e.has("stand_busy"):
		e["idle_spot"] = guide.global_position
		e.erase("stand_busy")


## The captured stop place of the guide (Stop: each ship stands where it was when the order applied).
static func _stop_point(e: Dictionary, guide: Ship) -> Vector2:
	var pts: Dictionary = e["stop_pts"]
	var p: Variant = pts.get(guide.uid)
	return p as Vector2 if p is Vector2 else guide.global_position


## File the one "squadron blocked" event of a goal that cannot be reached. Under net_rules() it carries the words of its
## alert row (without them there is no row: AlertList), and one order says it once in BLOCKED_SAY ticks at most.
static func _file_blocked(w: World, rec: Squad, guide: Ship) -> void:
	if w.events_rts == null:
		return
	var data := {"squad": rec.id}
	if net_rules(w, rec.team):
		var e := rec.engine
		var which := [rec.order.get("tick", -1), rec.goal.get("tick", -1)]  # (a waiting order gets its tick when it starts)
		if e.get("said_order", []) == which and w.tick_count - int(e["said_blocked"]) < SquadronRules.BLOCKED_SAY:
			return
		e["said_order"] = which
		e["said_blocked"] = w.tick_count
		# Only a person's Move gives way to what waits (_net()).
		var goes := int(rec.order.get("person", 0)) == 1 and str(rec.order.get("kind", "")) == OrderKinds.MOVE \
				and not (rec.order_list.is_empty() and rec.goal.is_empty())
		data["note"] = blocked_note(w, rec)
		data["tip"] = "It cannot reach the point. " + ("It goes on to its next order." if goes else "It holds and tries again.")
	w.events_rts.push({"kind": "squadron_blocked", "team": rec.team, "pos": RtsEvents.point_of(guide.global_position), "uid": 0, "data": data})


## The line of a "blocked" alert row: the ships' name, and how many when more than one.
static func blocked_note(w: World, rec: Squad) -> String:
	var n := live_ships(w, rec).size()
	return "Way blocked: %s%s" % [str(Ships.HULLS[rec.hull_id]["label"]), " x%d" % n if n > 1 else ""]


## The engine key of the pull-back note (a Dictionary with `peak`, `auto` and `hold`; not hashed, cleared at the relaunch after a dock).
const PULL_BACK_NOTE := "auto_retreat"
## The squadron size the pull-back rule covers (a bought squadron always has max_members 3; a lone big ship has 1 and is not covered).
const PULL_BACK_MAX_MEMBERS := 3
## The rule fires when exactly this many ships live ...
const PULL_BACK_LIVING := 1
## ... and the think has seen at least this many living since the last launch (a squadron bought or launched with one ship never fires).
const PULL_BACK_PEAK := 2


## The pull-back rule of a human Admiral's squadron (it pulls back by itself): down to its last ship after having had 2 or more,
## it sends itself home as a plain Retreat does. `living` is the count of living ships (more than 0). The note in rec.engine keeps `peak`
## (most living seen), `auto` (a Retreat has stood at a think, sent by the rule or by hand) and `hold` (the Admiral cancelled or replaced
## it: the rule leaves the record alone until a merge brings ships in or a relaunch clears the note). Cancel retreat carries no setting the
## rule could read, so steps 4 and 5 learn of it from the order's disappearance. Called once per think, before _end_finished_order.
static func _pull_back(w: World, rec: Squad, living: int) -> void:
	# 1. Not covered: not a bought squadron of 3, or not a human Admiral's team (a deputy-covered team counts as human).
	if rec.kind != "squadron" or rec.max_members != PULL_BACK_MAX_MEMBERS or str(w.teams[rec.team].admiral) != "human":
		return
	# 2. No mothership: the same test as DockRefit.retreat_anchor (dead in play: no squadron of such a team thinks).
	var ms := w.mothership(rec.team)
	if ms == null or not ms.alive:
		return
	var note: Dictionary = rec.engine.get(PULL_BACK_NOTE, {})
	# 3. The peak.
	note["peak"] = maxi(int(note.get("peak", 0)), living)
	var stands := str(rec.order.get("kind", "")) == OrderKinds.RETREAT
	if stands:
		# 4. A Retreat stands (the rule's or a manual one, at any count): remember it, so a Cancel that comes before the next think is seen.
		note["auto"] = true
	elif bool(note.get("auto", false)) and rec.aboard == 0 and rec.state != Squads.STATE_DOCKED:
		# 5. The Retreat that stood is gone and the squadron is not docked (a record with ships living is never state 4): the Admiral
		# cancelled or replaced it: hold the rule off.
		note["hold"] = true
		note["auto"] = false
	# 6. A merge brought ships in (or a Cancel at 2 or 3 living): the hold ends, the peak stays.
	if bool(note.get("hold", false)) and living > PULL_BACK_LIVING:
		note["hold"] = false
	rec.engine[PULL_BACK_NOTE] = note
	# 7. Fire.
	if living == PULL_BACK_LIVING and int(note["peak"]) >= PULL_BACK_PEAK and not bool(note.get("hold", false)) and not bool(note.get("auto", false)) and not stands and rec.aboard == 0:
		_send_home(w, rec, note)


## Send `rec` home as a manual plain Retreat does (squad_orders.gd, the Retreat arm: the order replaces the standing order and the list,
## the goal is kept, the route is forgotten, one "squadron_retreating" event) and mark the note `auto`. The only place the rule sets rec.order.
static func _send_home(w: World, rec: Squad, note: Dictionary) -> void:
	rec.order = {"kind": OrderKinds.RETREAT, "target_kind": "none", "target": 0, "tick": w.tick_count, "settings": {}}
	rec.order_list = []
	DockRefit.forget_route(rec)
	if w.events_rts != null:
		w.events_rts.push({"kind": "squadron_retreating", "team": rec.team, "uid": 0, "data": {"squad": rec.id}})
	note["auto"] = true


## End a one-off order that has run its course: an Attack whose unit is gone, a Move that arrived (when a goal or a waiting order
## stands behind it). An Attack with no goal and no waiting order becomes a Stop where the ships stand (what the stand-in did);
## otherwise the order is cleared and the first waiting order of the list starts (_pop_entry), else the squadron goes back to its
## goal. A standing Hold never pops; a standing Retreat pops only for a capital ship at its berth with an order waiting (_capital_home). A squadron with no standing order and a waiting list starts its first entry at once (a
## Cancel retreat leaves its entries listed for this), and the goal runs once the list is empty.
static func _end_finished_order(w: World, rec: Squad, guide: Ship) -> void:
	var e := rec.engine
	var kind := str(rec.order.get("kind", ""))
	var listed := not rec.order_list.is_empty()
	var lost := 0  # the target of a person's Attack given up on this call (0 none): its alert is said once the list is read
	if kind == OrderKinds.ATTACK:
		var u := w.orders.unit_by_uid(int(rec.order.get("target", 0)))
		# (An enemy mothership that the team has looked for where it knew it, and not found, ends the Attack the
		# same way: TeamState.known_ems, "lost". An unpark job ends the same way too when its chase is over.)
		if u == null or not u.alive or (u is Mothership and bool(w.teams[rec.team].known_ems()["lost"])) \
				or (is_unpark_job(rec.order) and _chase_over(w, rec, u, guide)) \
				or (is_person_chase(w, rec, u) and _person_chase_over(w, rec, u, guide)):
			if u is Mothership and u.alive:
				_say_lost(w, rec)
			elif u != null and u.alive and is_person_chase(w, rec, u):
				lost = u.uid
			e["idle_spot"] = guide.global_position
			if rec.goal.is_empty() and not listed:
				rec.order = {"kind": OrderKinds.STOP, "target_kind": "none", "target": 0, "tick": w.tick_count, "settings": {}}
			else:
				rec.order = {}
	elif kind == OrderKinds.MOVE and (not rec.goal.is_empty() or listed):
		var p := point_of(rec.order.get("target"))
		# A person's Move clicked close to the leading ship is flown first: it ends once the leader is at the point or the
		# order is RESUME_TICKS old.
		var there := not person_rules(w, rec.team) or guide.global_position.distance_to(p) <= SquadronRules.ANCHOR_NEAR \
			or w.tick_count - int(rec.order.get("tick", w.tick_count)) >= SquadronRules.RESUME_TICKS
		# Under "move_net" a squadron marked arrived ends its Move by the same calm wherever its leader stands then: a
		# big ship's own place may lie farther from the point than MOVE_END. (A hold's mark is no arrival.)
		var arrived := net_rules(w, rec.team) and bool(e.get("anchored", false)) and not e.has("blocked_until")
		if (arrived or (there and guide.global_position.distance_to(p) <= SquadronRules.MOVE_END)) and int(e.get("idle_t", SquadronRules.RESUME_TICKS)) >= SquadronRules.RESUME_TICKS:
			e["idle_spot"] = p
			rec.order = {}
	elif kind == OrderKinds.RETREAT and listed and _capital_home(w, rec, guide):
		# Start on arrival: a capital ship at its berth ends its Retreat; the pop below starts the first waiting order.
		DockRefit.forget_route(rec)
		rec.order = {}
	if rec.order.is_empty() and not rec.order_list.is_empty():
		_pop_entry(w, rec)
	if lost != 0:
		_say_given_up(w, rec, guide, lost)


## Say that `rec` gave up a person's Attack on unit `target` (lost from sight, or too far), with what it does now: one
## alert, not the person's input ("own_end"). Squadrons that lose one target and do the same share one row ("merge").
static func _say_given_up(w: World, rec: Squad, guide: Ship, target: int) -> void:
	# The row is about 24 characters wide: it says what happened, and its tooltip what the squadrons do now.
	var ends := ["It stops here.", "They stop here."]
	if not rec.order.is_empty() and str(rec.order["kind"]) != OrderKinds.STOP:
		ends = ["It goes on to its next order.", "They go on to their next order."]
	elif rec.order.is_empty() and not rec.goal.is_empty():
		# An Escort whose charge has died or docked has nothing to go back to: the squadron stops (_resolve ends the goal).
		var charge: Unit = null
		if str(rec.goal.get("kind", "")) == OrderKinds.ESCORT:
			charge = w.orders.unit_by_uid(int(rec.goal.get("target", 0)))
		if str(rec.goal.get("kind", "")) != OrderKinds.ESCORT or (charge != null and charge.alive and charge.team == rec.team):
			ends = ["It goes back to its goal.", "They go back to their goal."]
	var data := {"note": "Target lost: %s" % str(Ships.HULLS[rec.hull_id]["label"]), "tip": "It lost its target, or chased it too far. " + str(ends[0]),
		"many": "Target lost: %d squadrons", "many_tip": "They lost their target, or chased it too far. " + str(ends[1]),
		"merge": "%d %s" % [target, ends[0]], "squad": rec.id, "own_end": true}
	w.events_rts.push({"kind": "squadron_idle", "team": rec.team, "pos": Order.point(guide.global_position), "uid": 0, "data": data})


## Is `order` the fleet layer's own unpark job: an Attack with the setting "unpark" (AdmiralFleet._unpark)? No order of a
## person or of another rule carries it.
static func is_unpark_job(order: Dictionary) -> bool:
	return str(order.get("kind", "")) == OrderKinds.ATTACK and int((order.get("settings", {}) as Dictionary).get("unpark", 0)) == 1


## Is the chase of an unpark job over while its target `u` lives: the team has not seen it for UNPARK_UNSEEN_TICKS, or the
## squadron's centre is more than UNPARK_LEASH from where it stood at the job's first think. The engine notes: unpark_tick (the
## order they are for), unpark_from, unpark_seen (the last think that saw the target), unpark_hold (where it waits while the
## target is unseen) and unpark_end (why the last job ended: "unseen" or "far"). The turret question is not asked here: it
## needs what the Admiral remembers, so the fleet layer asks it and sends a Stop (AdmiralFleet._end_jobs_under_turret).
static func _chase_over(w: World, rec: Squad, u: Unit, guide: Ship) -> bool:
	var e := rec.engine
	var tick := w.tick_count
	var ships := live_ships(w, rec)
	var centre := Vector2.ZERO
	for s: Ship in ships:
		centre += s.global_position
	centre /= float(ships.size())
	if int(e.get("unpark_tick", -1)) != int(rec.order.get("tick", -1)):
		e["unpark_tick"] = int(rec.order.get("tick", -1))
		e["unpark_from"] = centre
		e["unpark_seen"] = tick
		e.erase("unpark_hold")
		e.erase("unpark_end")
	if u.visible_to(rec.team):
		e["unpark_seen"] = tick
		e.erase("unpark_hold")
	elif not e.has("unpark_hold"):
		e["unpark_hold"] = guide.global_position
	if tick - int(e["unpark_seen"]) >= SquadronRules.UNPARK_UNSEEN_TICKS:
		e["unpark_end"] = "unseen"
	elif centre.distance_to(e["unpark_from"] as Vector2) > SquadronRules.UNPARK_LEASH:
		e["unpark_end"] = "far"
	else:
		return false
	return true


## Is `rec`'s Attack on `u` one whose chase can end: a person's order (the mark "person"), under the person's rules, on a
## ship or a drone. Turrets, posts, bays, wards and the mothership are chased as before.
static func is_person_chase(w: World, rec: Squad, u: Unit) -> bool:
	return int(rec.order.get("person", 0)) == 1 and person_rules(w, rec.team) \
		and (u is Ship or u is MiningDrone or u is Minion or u is RepairDrone)


## Is the chase of a person's Attack over while its target `u` lives: the team has not seen it for CHASE_UNSEEN_TICKS, or
## the squadron's centre is farther from where it stood at the job's first think than the target was then plus
## CHASE_PAST, so a long attack ordered on purpose is not cut short. The engine notes: chase_tick (the order they are
## for), chase_from, chase_dist, chase_seen (the last think that saw the target) and chase_hold (where it waits while
## the target is unseen).
static func _person_chase_over(w: World, rec: Squad, u: Unit, guide: Ship) -> bool:
	var e := rec.engine
	var tick := w.tick_count
	var ships := live_ships(w, rec)
	var centre := Vector2.ZERO
	for s: Ship in ships:
		centre += s.global_position
	centre /= float(ships.size())
	if int(e.get("chase_tick", -1)) != int(rec.order.get("tick", -1)):
		e["chase_tick"] = int(rec.order.get("tick", -1))
		e["chase_from"] = centre
		e["chase_dist"] = centre.distance_to(u.global_position)
		e["chase_seen"] = tick
		e.erase("chase_hold")
	if u.visible_to(rec.team):
		e["chase_seen"] = tick
		e.erase("chase_hold")
	elif not e.has("chase_hold"):
		e["chase_hold"] = guide.global_position
	return tick - int(e["chase_seen"]) >= SquadronRules.CHASE_UNSEEN_TICKS \
		or centre.distance_to(e["chase_from"] as Vector2) > float(e["chase_dist"]) + SquadronRules.CHASE_PAST


## Say that `rec`'s Attack on the mothership ends because the enemy's is lost: one "gone" event marked "lost" (the
## feed reads "Attack ended", not a refusal), when a human Admiral's bought squadron held it. The squadrons that share the order
## (the same target, sent in the same tick) are named in it and marked, so one order says it once. The event is also marked
## "own_end": the order ended by itself, so it is not the human's input (Absence).
static func _say_lost(w: World, rec: Squad) -> void:
	var tick := int(rec.order.get("tick", -1))
	if w.teams[rec.team].admiral != "human" or not (rec.kind == "squadron" or rec.kind == "ship") or int(rec.engine.get("lost_told", -2)) == tick:
		return
	var target := int(rec.order.get("target", 0))
	var ids: Array = [rec.id]
	rec.engine["lost_told"] = tick
	for other: Squad in w.squads.values():
		if other != rec and other.team == rec.team and str(other.order.get("kind", "")) == OrderKinds.ATTACK and int(other.order.get("target", 0)) == target and int(other.order.get("tick", -1)) == tick:
			ids.append(other.id)
			other.engine["lost_told"] = tick
	OrderApply.file_event(w, Order.make(OrderKinds.ATTACK, rec.team, Rules.ADMIRAL_SEAT, true, {}, ids, "unit", target), "gone", "apply", {"lost": true, "own_end": true})


## Start the first waiting order of `rec`'s list as the standing order, with the tick of now (so the next think sees a new order).
## An Attack entry whose unit is dead or gone is dropped (one "order_refused" event is filed, as the order queue files one, marked
## "own_end": not the human's input, Absence) and the next entry is tried in the same call.
static func _pop_entry(w: World, rec: Squad) -> void:
	while not rec.order_list.is_empty():
		var next: Dictionary = rec.order_list.pop_front()
		if str(next.get("kind", "")) == OrderKinds.ATTACK:
			var u := w.orders.unit_by_uid(int(next.get("target", 0)))
			if u == null or not u.alive:
				var gone := Order.make(OrderKinds.ATTACK, rec.team, Rules.ADMIRAL_SEAT, true, {}, [rec.id], "unit", int(next.get("target", 0)))
				OrderApply.file_event(w, gone, "gone", "apply", {"own_end": true})
				continue
		next["tick"] = w.tick_count
		rec.order = next
		return


## Is capital ship `rec` at its berth under its Retreat: is its guide within MOVE_END of the point the Retreat flies to? This is the
## think's own holding test (DockRefit.capital_anchor, which may set its note gate_done as the think's call does). Only a capital ship can be.
static func _capital_home(w: World, rec: Squad, guide: Ship) -> bool:
	var ms := w.mothership(rec.team)
	if not RtsHulls.is_capital(rec.hull_id) or ms == null or not ms.alive:
		return false
	return guide.global_position.distance_to(DockRefit.capital_anchor(w, rec, ms, guide)) <= SquadronRules.MOVE_END


## What the squadron is doing now: a Dictionary with "mode", "anchor", "stance" (the move stance to use), "heading" (degrees, or
## INF for none), "charge", "pocket" and "cone" (an escort). May end a goal (an escort that lost its charge or its straggler time).
static func _resolve(w: World, rec: Squad, guide: Ship) -> Dictionary:
	var e := rec.engine
	var team := rec.team
	var tick := w.tick_count
	var j := {"mode": "idle", "anchor": Vector2.ZERO, "stance": rec.move_stance, "heading": INF, "charge": 0, "pocket": false, "cone": 70.0}
	var kind := str(rec.order.get("kind", ""))
	match kind:
		OrderKinds.MOVE:
			j["mode"] = "move"
			j["anchor"] = point_of(rec.order.get("target"))
			return j
		OrderKinds.HOLD:
			j["mode"] = "hold"
			j["anchor"] = point_of(rec.order.get("target"))
			j["stance"] = 0
			var st: Dictionary = rec.order.get("settings", {})
			if st.has("heading"):
				j["heading"] = float(int(st["heading"]))
			return j
		OrderKinds.STOP:
			j["mode"] = "stop"
			j["stance"] = 0
			if int(e.get("stop_tick", -1)) != int(rec.order.get("tick", -1)) or not e.has("stop_pts"):
				var pts := {}
				for s: Ship in live_ships(w, rec):
					pts[s.uid] = s.global_position
				e["stop_pts"] = pts
				e["stop_tick"] = int(rec.order.get("tick", -1))
			j["anchor"] = _stop_point(e, guide)
			return j
		OrderKinds.ATTACK:
			var u := w.orders.unit_by_uid(int(rec.order.get("target", 0)))
			if u is Mothership and u.alive and not w.teams[team].ms_in_sight(u):
				# Out of sight: fly to where the team knows it. The order stays an Attack and flies as one again
				# as soon as it is seen.
				j["mode"] = "move"
				j["anchor"] = w.teams[team].known_ems()["pos"]
				return j
			if u != null and is_unpark_job(rec.order) and not u.visible_to(team):
				# The unpark job never flies to the place of a ship nobody sees: it waits where sight was lost (_chase_over).
				j["mode"] = "move"
				j["anchor"] = e.get("unpark_hold", guide.global_position)
				return j
			if u != null and is_person_chase(w, rec, u) and not u.visible_to(team):
				# A person's Attack waits where sight was lost too (_person_chase_over). A job that came up in this very
				# think has no notes yet: the squadron waits where it is.
				var noted := int(e.get("chase_tick", -1)) == int(rec.order.get("tick", -1))
				j["mode"] = "move"
				j["anchor"] = e.get("chase_hold", guide.global_position) if noted else guide.global_position
				return j
			j["mode"] = "attack"
			j["anchor"] = u.global_position if u != null else guide.global_position
			j["charge"] = int(rec.order.get("target", 0))
			return j
		OrderKinds.RETREAT:
			# Fly home by the planned route (a capital ship to its berth). The fire stance is not read: the pick below runs as for
			# any move, so the guns fire as the fire setting says while the ships never turn for the enemy (SquadronBrain).
			j["mode"] = "retreat"
			j["stance"] = 0
			j["anchor"] = DockRefit.retreat_anchor(w, rec, guide)
			return j
	var spot: Vector2 = e.get("idle_spot", Vector2(rec.rally))
	var gk := str(rec.goal.get("kind", ""))
	var tk := str(rec.goal.get("target_kind", ""))
	var gt: Variant = rec.goal.get("target")
	if gk == OrderKinds.DEFEND:
		var anchor := spot
		if tk == "point":
			anchor = point_of(gt)
		elif tk == "unit":
			var du := w.orders.unit_by_uid(int(gt))
			if du != null and du.alive:
				e["defend_last"] = du.global_position
			anchor = e.get("defend_last", spot)
		elif tk == "lane":
			anchor = GoalPoints.lane_anchor(w, team, str(gt))
		j["mode"] = "defend"
		j["anchor"] = anchor
		var ms := w.mothership(team)
		if ms != null and ms.global_position.distance_to(anchor) > 1.0:
			j["heading"] = rad_to_deg((anchor - ms.global_position).angle())
		return j
	if gk == OrderKinds.ESCORT:
		var charge := w.orders.unit_by_uid(int(gt))
		if charge == null or not charge.alive or charge.team != team:
			# The charge died or docked: hold its last spot, then the idle rule.
			spot = e.get("charge_last", guide.global_position)
			# For a person's team that last place counts only while the squadron was escorting at its last think (the note
			# "mode" is still that think's): after a Hold or another order it is old news, and the squadron stands.
			if person_rules(w, team) and str(e.get("mode", "")) != "escort":
				spot = guide.global_position
			e["idle_spot"] = spot
			e["idle_t"] = SquadronRules.RESUME_TICKS
			rec.goal = {}
			# The charge's last spot is the place to hold: _stand_here() does not write over it.
			e.erase("stand_busy")
		else:
			e["charge_last"] = charge.global_position
			var charge_dist := guide.global_position.distance_to(charge.global_position)
			var st_t := SquadEngine.straggler_ticks(int(e.get("strag", 0)), charge_dist, SquadronRules.THINK_EVERY)
			if e.has("escort_wait"):
				# Just relaunched from the dock: the give-up clock waits for the first approach to the charge.
				if charge_dist > SquadEngine.STRAGGLER_DIST:
					st_t = 0
				else:
					e.erase("escort_wait")
			e["strag"] = st_t
			if SquadEngine.is_straggler(st_t):
				# Too far behind for too long: the goal ends where the squadron is.
				e.erase("strag")
				e["idle_spot"] = guide.global_position
				e["idle_t"] = SquadronRules.RESUME_TICKS
				spot = guide.global_position
				rec.goal = {}
			else:
				j["mode"] = "escort"
				j["anchor"] = charge.global_position
				j["charge"] = charge.uid
				var big := SquadOrders.is_ward(charge, team)
				j["pocket"] = big
				if charge is Ship:
					j["cone"] = SquadEngine.guard_cone(Ships.get_def((charge as Ship).hull_id))
				return j
	elif gk == OrderKinds.PUSH_LANE:
		var lane := str(gt)
		if not e.has("push_at") or tick - int(e.get("push_t", -100000)) >= SquadronRules.PUSH_EVERY or str(e.get("push_lane", "")) != lane:
			e["push_at"] = GoalPoints.push_point(w, team, lane)
			e["push_t"] = tick
			e["push_lane"] = lane
		j["mode"] = "push"
		j["anchor"] = e["push_at"]
		return j
	j["anchor"] = spot
	return j


## Where ship `ship` of squadron `rec` should be: its slot in the plan the last think wrote (see the top). Stop: where the ship
## stood; Attack: where it is; Escort: round the charge (the guard pocket for a big charge); anchored: the frozen shape round
## the anchor; else the guide's slot is the anchor and the others fly the shape round the guide.
## Speed: each branch reads only the notes it needs, and the shape's three offsets are kept in the notes (_offset).
## The leader's place, velocity and heading are read afresh at every call: a leader moves in the middle of a tick,
## between its followers' turns.
static func slot_of(w: World, rec: Squad, ship: Ship) -> Vector2:
	var e := rec.engine
	return slot_from(w, e, ship, str(e.get("mode", "idle")), int(e.get("guide", -1)), bool(e.get("anchored", false)))


## slot_of() for a caller that has read the notes' mode, guide and anchored already (a steer asks about all three more
## than once; SquadronBrain). Speed: the anchored and the follower arms have _index_of(), _lead_slot() and
## SquadEngine.frame_to_world() written out: the same sums, added in the same order.
static func slot_from(w: World, e: Dictionary, ship: Ship, mode: String, guide_uid: int, anchored: bool) -> Vector2:
	if mode == "stop":
		var pts: Dictionary = e.get("stop_pts", {})
		var p: Variant = pts.get(ship.uid)
		return p as Vector2 if p is Vector2 else ship.global_position
	if mode == "attack":
		return ship.global_position
	var anchor: Vector2 = e.get("anchor", ship.global_position)
	if mode == "escort":
		var charge := w.orders.unit_by_uid(int(e.get("charge", 0)))
		if charge == null:
			return anchor
		var idx := _index_of(e, ship)
		if bool(e.get("pocket", false)):
			if charge is Mothership:
				var ms := charge as Mothership
				return SquadEngine.mothership_slot(ms.global_position, ms.rotation, ms.half_len, ms.beam, idx)
			return SquadEngine.guard_slot(charge.global_position, charge.rotation, charge.radius, float(e.get("cone", 70.0)), idx)
		var hc := SquadEngine.frame_heading(e, w.tick_count, charge.velocity, charge.rotation)
		return _lead_slot(e, charge, hc, idx)
	# The two arms differ in what the shape stands on ("from"), the way it faces ("h") and the ship's number in it.
	var from := anchor
	var h := 0.0
	var g: Ship = null
	if anchored:
		h = deg_to_rad(float(e.get("heading", 0.0)))
	else:
		if ship.uid == guide_uid:
			return anchor
		var gu: Variant = w.by_uid.get(guide_uid)
		if gu == null or not is_instance_valid(gu) or not (gu as Unit).alive:
			return anchor
		g = gu as Ship
		h = SquadEngine.frame_heading(e, w.tick_count, g.velocity, g.rotation)
	var idx := maxi((e.get("uids", []) as Array).find(ship.uid), 0)
	if g != null:
		from = g.global_position + g.velocity * SquadEngine.LEAD_TIME
		idx = maxi(idx - 1, 0)
	# (_offset() written out.)
	var shape := int(e.get("shape", 0))
	var sp := float(e.get("spacing", 110.0))
	if int(e.get("offs_shape", -1)) != shape or float(e.get("offs_sp", -1.0)) != sp:
		e["offs_shape"] = shape
		e["offs_sp"] = sp
		e["offs"] = PackedVector2Array([SquadEngine.slot_offset(shape, 0, sp), SquadEngine.slot_offset(shape, 1, sp), SquadEngine.slot_offset(shape, 2, sp)])
	var offs: PackedVector2Array = e["offs"]
	var off := offs[mini(idx, 2)]
	return from + (Vector2.from_angle(h) * off.x + Util.starboard_of(h) * off.y)


## The place of `ship` in the last think's list of members (0 when it is not in it).
static func _index_of(e: Dictionary, ship: Ship) -> int:
	var uids: Array = e.get("uids", [])
	return maxi(uids.find(ship.uid), 0)


## The slot with index `idx` round `leader` in a frame heading `h_s`: SquadEngine.slot_target(), with the offset from
## the kept ones.
static func _lead_slot(e: Dictionary, leader: Unit, h_s: float, idx: int) -> Vector2:
	return leader.global_position + leader.velocity * SquadEngine.LEAD_TIME + SquadEngine.frame_to_world(h_s, _offset(e, idx))


## SquadEngine.slot_offset() of the plan's shape and spacing for index `idx`. The three there are get worked out at
## their first use and are kept in the notes ("offs", with the shape and spacing they are for) while both stay the same.
static func _offset(e: Dictionary, idx: int) -> Vector2:
	var shape := int(e.get("shape", 0))
	var sp := float(e.get("spacing", 110.0))
	if int(e.get("offs_shape", -1)) != shape or float(e.get("offs_sp", -1.0)) != sp:
		e["offs_shape"] = shape
		e["offs_sp"] = sp
		e["offs"] = PackedVector2Array([SquadEngine.slot_offset(shape, 0, sp), SquadEngine.slot_offset(shape, 1, sp), SquadEngine.slot_offset(shape, 2, sp)])
	var offs: PackedVector2Array = e["offs"]
	return offs[mini(idx, 2)]


## The one target of this think: the order's unit for an Attack; else none under hold fire; else the target kept from the
## last think while it is still alive, seen and within `keep` of `scan_at`; else a new pick within `radius` of `scan_at` as
## the fire stance allows (at will: the nearest enemy; return fire: whoever hurt a member or the charge lately). Null for none.
static func _pick(w: World, rec: Squad, ships: Array[Ship], j: Dictionary, scan_at: Vector2, radius: float, keep: float) -> Unit:
	var team := rec.team
	var e := rec.engine
	if str(j["mode"]) == "attack":
		var u := w.orders.unit_by_uid(int(j["charge"]))
		return u
	# Hold fire drops a target already held too: only a direct Attack (above) beats it.
	var fire := rec.fire_stance
	if fire == 2:
		return null
	var cur := w.orders.unit_by_uid(int(e.get("target", 0)))
	if cur != null and cur.alive and cur.team == Rules.enemy_of(team) and cur.visible_to(team) and scan_at.distance_to(cur.global_position) <= keep:
		return cur
	var sources: Array = []
	for s: Ship in ships:
		sources.append(s)
	var charge: Unit = null
	if str(j["mode"]) == "escort":
		charge = w.orders.unit_by_uid(int(j["charge"]))
		if charge != null:
			sources = [charge] if bool(j["pocket"]) else sources + [charge]
	if str(j["mode"]) == "defend" and str(rec.goal.get("target_kind", "")) == "unit":
		var du := w.orders.unit_by_uid(int(rec.goal.get("target", 0)))
		if du != null and du.alive:
			var hurt := WingTargets.attackers(w, team, [du], scan_at)
			if hurt != null and scan_at.distance_to(hurt.global_position) <= keep:
				return hurt
	if fire == 1:
		var t1 := WingTargets.attackers(w, team, sources, scan_at)
		if t1 != null and scan_at.distance_to(t1.global_position) <= keep:
			return t1
		return null
	return nearest_enemy(w, team, scan_at, radius)

## The nearest visible enemy ship or minion within `radius` of `center`, or null. The spatial hash is filled once a tick, so a unit
## in it may have been freed since: each is checked before it is used.
static func nearest_enemy(w: World, team: int, center: Vector2, radius: float) -> Unit:
	var best: Unit = null
	var best_d := radius
	_scratch.clear()
	for u: Variant in w.unit_hash.query(center, radius, _scratch):
		if u == null or not is_instance_valid(u):
			continue
		var unit := u as Unit
		if not unit.alive or unit.team != Rules.enemy_of(team) or not unit.visible_to(team):
			continue
		if unit.kind != Unit.K_SHIP and unit.kind != Unit.K_MINION:
			continue
		var d := center.distance_to(unit.global_position)
		if d <= best_d:
			best_d = d
			best = unit
	return best
