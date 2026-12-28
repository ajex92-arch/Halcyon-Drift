class_name RtsSquadOrders
extends RefCounted
## WHAT THIS IS: the orders the Admiral's screens send to the selected squadrons (Move, Hold, Stop, Retreat and its cancel, the
## stance, formation and Position settings, and Attack through the smart right-click), as functions on the map layer (CommandOverlay), which keeps the selection and the answer line.
##
## HOW IT WORKS: only static functions that take the overlay. Every order is
## `world.orders.submit(Order.make(kind, team, Rules.ADMIRAL_SEAT, true, {}, subjects, target_kind, target))` with
## human = true, so a replay refuses it and the match recorder logs it. Nothing here changes the match itself: the
## order queue does, on the next tick (the first tick after a pause ends). The answer of each click is said on the
## overlay's result line: the refusal text the queue gives at once, or "Move: 3 squadrons", with "; the mothership
## stays: Base, Move" when the mothership is selected too (a squadron order never goes to it). The smart right-click
## is Move on open ground and Attack on an enemy unit the team sees (the enemy mothership too), Escort on any friendly ship and
## Defend on a structure of ours; our mothership is Retreat (the squadrons fly home and dock). An order carries the overlay's
## next mode (replace, append for Shift or the Then cell, front for Ctrl or the First cell) and remove_entry takes one order off a list.
##
## WHO USES IT: CommandOverlay (the armed Move verb, the right click), CommandCard (Hold, Stop, Stance, Formation and the
## Position pick), tests/rts_tour.gd.

## "3 squadrons" / "1 squadron".
static func squads_word(n: int) -> String:
	return "%d squadron%s" % [n, "" if n == 1 else "s"]


## World units per screen pixel now (1 with no camera, as in a headless check).
static func view_px(world: World) -> float:
	if world.camera == null:
		return 1.0
	return 1.0 / maxf(0.0001, world.camera.zoom.x)


## The cursor word and the banner of each armed squadron verb (the tools of the card's Orders cells; Goal picks its order by
## what is clicked).
const VERB_LABELS := {"verb_move": "Move", "verb_defend": "Defend", "verb_escort": "Escort", "verb_push": "Push lane", "verb_merge": "Merge", "verb_goal": "Goal"}
## What Goal answers on an enemy ship (Harass is not built): the first right-click only puts the tool away, so it says so.
const TEXT_HARASS_LATER := "Right-click ends Goal; right-click again to attack."


## The friendly unit under world point `p` (nearest, within the pick radius): a ship of ours (a pilot's or a bought one), or
## with `ships_only` false also a structure of ours or our mothership. Null for none.
static func ours_at(ov: CommandOverlay, p: Vector2, ships_only: bool) -> Unit:
	var world := ov.world
	var team := ov.team
	var px := view_px(world)
	var r := RtsSelect.PICK_PX * px
	var best: Unit = null
	var best_d := INF
	var seen: Array = []
	for u in world.unit_hash.query(p, r + 200.0, seen):
		if u == null or not is_instance_valid(u) or not (u as Unit).alive:
			continue
		var unit := u as Unit
		if unit.team != team:
			continue
		var is_ship := unit is Ship
		if not is_ship and (ships_only or not [Unit.K_TURRET, Unit.K_BAY, Unit.K_WARD, Unit.K_POST, Unit.K_EXTRACTOR].has(unit.kind)):
			continue
		var d := maxf(0.0, unit.global_position.distance_to(p) - unit.radius)
		if d <= r and d < best_d:
			best_d = d
			best = unit
	return best


## The armed verb `tool` at world point `p`: Move sends Move, the others send their goal order (see the functions below). Returns
## the refusal text, "" for a sent order.
static func verb_at(ov: CommandOverlay, tool: String, p: Vector2) -> String:
	match tool:
		"verb_move":
			return send(ov, OrderKinds.MOVE, "point", Order.point(p), ov.sel_squads, "Move")
		"verb_defend":
			return defend_at(ov, p)
		"verb_escort":
			return escort_at(ov, p)
		"verb_push":
			return push_at(ov, p)
		"verb_merge":
			return merge_at(ov, p)
		"verb_goal":
			return goal_at(ov, p)
	return ""


## Defend: one of our units or structures under the click, else the point snapped to the nearest named thing.
static func defend_at(ov: CommandOverlay, p: Vector2) -> String:
	var u := ours_at(ov, p, false)
	if u != null:
		return send(ov, OrderKinds.DEFEND, "unit", u.uid, ov.sel_squads, "Defend")
	return send(ov, OrderKinds.DEFEND, "point", GoalPoints.snap(ov.world, p), ov.sel_squads, "Defend")


## Escort: a friendly ship under the click (a big one too).
static func escort_at(ov: CommandOverlay, p: Vector2) -> String:
	var u := ours_at(ov, p, true)
	if u == null:
		ov.say("Click one of your ships to escort", false)
		return "No ship"
	return send(ov, OrderKinds.ESCORT, "unit", u.uid, ov.sel_squads, "Escort")


## Push lane: the lane band under the click.
static func push_at(ov: CommandOverlay, p: Vector2) -> String:
	var lane := GoalPoints.lane_at(ov.world, p)
	if lane == "":
		ov.say("Click inside a lane to push it", false)
		return "No lane"
	return send(ov, OrderKinds.PUSH_LANE, "lane", lane, ov.sel_squads, "Push lane")


## Merge: the selected squadrons (but the host) give their ships to the squadron under the click.
static func merge_at(ov: CommandOverlay, p: Vector2) -> String:
	var px := view_px(ov.world)
	var host := RtsSelect.squad_at(ov.world, ov.team, p, px)
	if host < 0:
		ov.say("Click the squadron to merge into", false)
		return "No squadron"
	var ids: Array[int] = []
	for id in ov.sel_squads:
		if id != host:
			ids.append(id)
	if ids.is_empty():
		ov.say("Select other squadrons to merge into it", false)
		return "No donors"
	return send(ov, OrderKinds.MERGE, "squadron", host, ids, "Merge")


## Goal: an enemy ship is refused (Harass comes with a later stage), a friendly ship is Escort, one of our structures is Defend
## on it, a lane band is Push lane, and anything else is Defend on the point snapped to the nearest named thing.
static func goal_at(ov: CommandOverlay, p: Vector2) -> String:
	if enemy_at(ov, p) != null:
		ov.say(TEXT_HARASS_LATER, false)
		return TEXT_HARASS_LATER
	var ship := ours_at(ov, p, true)
	if ship != null:
		return send(ov, OrderKinds.ESCORT, "unit", ship.uid, ov.sel_squads, "Escort")
	var structure := ours_at(ov, p, false)
	if structure != null:
		return send(ov, OrderKinds.DEFEND, "unit", structure.uid, ov.sel_squads, "Defend")
	var lane := GoalPoints.lane_at(ov.world, p)
	if lane != "":
		return send(ov, OrderKinds.PUSH_LANE, "lane", lane, ov.sel_squads, "Push lane")
	return send(ov, OrderKinds.DEFEND, "point", GoalPoints.snap(ov.world, p), ov.sel_squads, "Defend")


## One order with settings for every selected squadron (the stance and formation cells). Says `text` on success. A pending Then or
## First is used up by it (take_mode puts the overlay's next mode back to "replace"; the order itself ignores the mode).
static func send_set(ov: CommandOverlay, kind: String, settings: Dictionary, text: String) -> String:
	if ov.sel_squads.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	take_mode(ov)
	var why := ov.world.orders.submit(Order.make(kind, ov.team, Rules.ADMIRAL_SEAT, true, settings, ov.sel_squads.duplicate(), "none", 0))
	if why != "":
		ov.say(why, false)
		return why
	ov.say(_done_text(ov, text, ov.sel_squads.size()), true)
	return ""


## The Stance cell: cycle the fire stance of the selected squadrons (at will, return fire, hold fire) from the first one's
## stance. The move stance is not touched (the order carries only "fire").
static func cycle_stance(ov: CommandOverlay) -> String:
	var recs := ov.selected_records()
	if recs.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var next := Formations.next_fire((recs[0] as Squad).fire_stance)
	return send_set(ov, OrderKinds.SET_STANCE, {"fire": next}, str(Formations.FIRE_TOASTS[clampi(next, 0, 2)]))


## The Position pick: set the chase setting (the move stance: 0 hold, 1 manoeuvre, 2 roam) of every selected squadron to
## `move`. The order names only "move", so the fire stance, the formation and any goal are left alone; a mixed selection takes
## the one pick. With none selected it says "Select squadrons first" and sends nothing. Returns the refusal text, "" for success.
static func set_position(ov: CommandOverlay, move: int) -> String:
	var m := clampi(move, 0, 2)
	return send_set(ov, OrderKinds.SET_STANCE, {"move": m}, "Position %s" % str(Formations.MOVE_NAMES[m]).to_lower())


## The Formation cell: cycle the formation of the selected squadrons from the first one's.
static func cycle_formation(ov: CommandOverlay) -> String:
	var recs := ov.selected_records()
	if recs.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var next := Formations.next_formation((recs[0] as Squad).formation)
	return send_set(ov, OrderKinds.SET_FORMATION, {"formation": next}, "%s formation" % Formations.formation_name(next))


## Send one order of `kind` to squadrons `ids` (every one of them) through the order queue and say the answer on
## the overlay's result line (see the top). Returns the refusal text, "" for success.
static func send(ov: CommandOverlay, kind: String, target_kind: String, target: Variant, ids: Array[int], label: String) -> String:
	if ov.build_pick != "":
		return send_first(ov, kind, target_kind, target)
	if ids.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var mode := take_mode(ov)
	var o := Order.make(kind, ov.team, Rules.ADMIRAL_SEAT, true, {}, ids.duplicate(), target_kind, target)
	o["mode"] = mode
	var why := ov.world.orders.submit(o)
	if why != "":
		ov.say(why, false)
		return why
	if mode == "append":
		OrderLines.note_append(ov)
	ov.say(_done_text(ov, label, ids.size()), true)
	return ""


## What a picked build row says to an order that needs ships that exist.
const TEXT_NOT_BUILT := "Not before it is built"
## What a picked build row says to a Stop with no first order to take off.
const TEXT_NO_FIRST := "No first order to take off"


## The word of a first order record ("Move", "Attack", "Defend", "Escort" or "Push lane"), "" for none.
static func first_word(first: Dictionary) -> String:
	if first.is_empty():
		return ""
	var word := OrderLines.goal_word(first)
	return word if word != "" else OrderLines.entry_word(first)


## The first order build item `item` of team `team` will have: the one on the item, then every FIRST_ORDER for it that still
## waits in the queue (the command pause), in order; a Stop leaves none. {} for none.
static func first_ahead(world: World, team: int, item: Dictionary) -> Dictionary:
	var out: Dictionary = item.get("first", {})
	for o: Dictionary in world.orders.queue:
		if str(o["kind"]) != OrderKinds.FIRST_ORDER or int(o["team"]) != team or str(o["target"]) != str(item["id"]) or int(o["apply_tick"]) <= world.tick_count:
			continue
		var s: Dictionary = o["settings"]
		out = {} if str(s["order"]) == OrderKinds.STOP else {"kind": str(s["order"]), "target_kind": str(s["at"]), "target": ProductionOrders.first_target(s)}
	return out


## send() with a build row picked: give the order to the item as its first order, or (Stop) take its first order off, and say
## so. There is one first order and no list, so a Shift or Ctrl order is the plain one. In a playback nothing is submitted (a
## refusal at submit would be counted as the person's input). Returns the refusal text, "" for success.
static func send_first(ov: CommandOverlay, kind: String, target_kind: String, target: Variant) -> String:
	var mode := take_mode(ov)
	var world := ov.world
	if world.orders.replaying:
		ov.say(OrderKinds.TEXT_REPLAY, false)
		return OrderKinds.TEXT_REPLAY
	var production: Production = (world.teams[ov.team] as TeamState).production
	var item := production.find(ov.build_pick)
	if item.is_empty():
		ov.say(OrderKinds.TEXT_NO_ITEM, false)
		return OrderKinds.TEXT_NO_ITEM
	if not [OrderKinds.MOVE, OrderKinds.ATTACK, OrderKinds.DEFEND, OrderKinds.ESCORT, OrderKinds.PUSH_LANE, OrderKinds.STOP].has(kind):
		ov.say(TEXT_NOT_BUILT, false)
		return TEXT_NOT_BUILT
	if kind == OrderKinds.STOP and first_ahead(world, ov.team, item).is_empty():
		ov.say(TEXT_NO_FIRST, false)
		return TEXT_NO_FIRST
	var settings := {"order": kind, "at": target_kind}
	match target_kind:
		"point":
			var at := Order.point(Vector2(target))
			settings["x"] = at.x
			settings["y"] = at.y
		"unit":
			settings["uid"] = int(target)
		"lane":
			settings["lane"] = str(target)
	var had := not first_ahead(world, ov.team, item).is_empty()
	var why := world.orders.submit(Order.make(OrderKinds.FIRST_ORDER, ov.team, Rules.ADMIRAL_SEAT, true, settings, [], "item", ov.build_pick))
	if why != "":
		ov.say(why, false)
		return why
	if kind == OrderKinds.STOP:
		ov.say("First order taken off", true)
		return ""
	var text := "First order: %s, for %s" % [first_word({"kind": kind}), production.label(item)]
	ov.say(text + (" (replaces the one before)" if mode != "replace" and had else ""), true)
	return ""


## The mode the next order carries: the overlay's `next_mode` (set by the Then and First cells, or by the right-click's Shift and
## Ctrl), which is put back to "replace" because one order uses it.
static func take_mode(ov: CommandOverlay) -> String:
	var mode := ov.next_mode
	ov.next_mode = "replace"
	return mode


## Where the order record `order` (that very Dictionary) is on squadron `rec`'s list now: 0 the running order, 1 to 6 a waiting
## one, -1 when it is no longer there.
static func place_of(rec: Squad, order: Dictionary) -> int:
	if is_same(rec.order, order):
		return 0
	for k in rec.order_list.size():
		if is_same(rec.order_list[k], order):
			return k + 1
	return -1


## The number a Stop must carry to take off entry `n` of squadron `rec`'s list, counting the Stops that still wait in the queue
## (a paused match carries them out later): `n` less the entries before it that are being taken off, or -1 when `n` is one.
static func place_after_queue(world: World, rec: Squad, n: int) -> int:
	var left: Array = range(rec.order_list.size() + 1)
	for order: Dictionary in world.orders.queue:
		var subjects: Array = order.get("subjects", [])
		var settings: Dictionary = order.get("settings", {})
		if str(order.get("kind", "")) != OrderKinds.STOP or not subjects.has(rec.id) or not settings.has("entry"):
			continue
		if int(settings["entry"]) < left.size():
			left.remove_at(int(settings["entry"]))
	return left.find(n)


## Take one order off squadron `squad_id`'s list: a Stop with the setting entry `n` (0 is the running order, 1 to 6 a waiting one).
## Returns the refusal text, "" for a sent order (or for one already being taken off, which sends nothing).
static func remove_entry(ov: CommandOverlay, squad_id: int, n: int) -> String:
	var rec: Squad = ov.world.squads.get(squad_id)
	var send := n if rec == null else place_after_queue(ov.world, rec, n)
	if send < 0:
		return ""
	var why := ov.world.orders.submit(Order.make(OrderKinds.STOP, ov.team, Rules.ADMIRAL_SEAT, true, {"entry": send}, [squad_id], "none", 0))
	if why != "":
		ov.say(why, false)
		return why
	ov.say("Order dropped" if n == 0 else "Order %d taken off the list" % n, true)
	return ""


## Take the order whose dot was clicked (waiting entry `n` of squadron `squad_id`) off every selected squadron that has it: a
## waiting order of the same kind within one world unit of the same point, one for each squadron (number `n` when that one
## matches, else the lowest). The squadrons are grouped by the number their Stop must carry (place_after_queue()), one Stop for
## each group. Returns the refusal text, else "".
static func remove_at_dot(ov: CommandOverlay, squad_id: int, n: int) -> String:
	var world := ov.world
	var first: Squad = world.squads.get(squad_id)
	var clicked: Dictionary = {}
	for m: Dictionary in ([] if first == null else OrderLines.marks(world, first)):
		if int(m["n"]) == n:
			clicked = m
	if clicked.is_empty():
		return ""
	var groups := {}  # the number the Stop carries -> the squadron ids
	for id: int in ov.sel_squads:
		var rec: Squad = world.squads.get(id)
		if rec == null:
			continue
		var take := -1
		for m: Dictionary in OrderLines.marks(world, rec):
			var k := int(m["n"])
			if k < 1 or str(m["kind"]) != str(clicked["kind"]) or (m["p"] as Vector2).distance_to(clicked["p"]) > 1.0:
				continue
			if take < 0 or k == n:
				take = k
		var send := -1 if take < 0 else place_after_queue(world, rec, take)
		if send < 0:
			continue
		var ids: Array = groups.get(send, [])
		ids.append(id)
		groups[send] = ids
	if groups.is_empty():
		return ""
	for send: int in groups:
		var why := world.orders.submit(Order.make(OrderKinds.STOP, ov.team, Rules.ADMIRAL_SEAT, true, {"entry": send}, groups[send], "none", 0))
		if why != "":
			ov.say(why, false)
			return why
	ov.say("Order %d taken off the list" % n, true)
	return ""


## The success line: "<label>: 3 squadrons", with the mothership's note when it is selected too.
static func _done_text(ov: CommandOverlay, label: String, n: int) -> String:
	var text := "%s: %s" % [label, squads_word(n)]
	if ov.sel_base:
		text += "; the mothership stays: Base, Move"
	return text


## The Hold verb: every selected squadron holds where it is now (one Hold order each, at its centre).
static func hold(ov: CommandOverlay) -> String:
	if ov.build_pick != "":
		ov.next_mode = "replace"
		ov.say(TEXT_NOT_BUILT, false)
		return TEXT_NOT_BUILT
	var recs := ov.selected_records()
	if recs.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var mode := take_mode(ov)
	for rec in recs:
		var at := Order.point(RtsSelect.centre_of(ov.world, rec))
		var o := Order.make(OrderKinds.HOLD, ov.team, Rules.ADMIRAL_SEAT, true, {}, [rec.id], "point", at)
		o["mode"] = mode
		var why := ov.world.orders.submit(o)
		if why != "":
			ov.say(why, false)
			return why
	if mode == "append":
		OrderLines.note_append(ov)
	ov.say(_done_text(ov, "Hold", recs.size()), true)
	return ""


## The Stop verb: every selected squadron stops where it is (one Stop order for all of them).
static func stop(ov: CommandOverlay) -> String:
	return send(ov, OrderKinds.STOP, "none", 0, ov.sel_squads, "Stop")


## The Retreat verb (the Retreat key, the Retreat cell, the right-click on our mothership): every selected squadron whose
## standing order is not already a Retreat turns for home at once and docks. One press sends; a press with every selected
## squadron already retreating sends nothing and says "Same order again". Returns the refusal text, "" for a sent order.
static func retreat(ov: CommandOverlay) -> String:
	if ov.build_pick != "":
		ov.next_mode = "replace"
		ov.say(TEXT_NOT_BUILT, false)
		return TEXT_NOT_BUILT
	if ov.sel_squads.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var ids: Array[int] = []
	for id in ov.sel_squads:
		var rec: Squad = ov.world.squads.get(id) as Squad
		if rec != null and str(rec.order.get("kind", "")) != OrderKinds.RETREAT:
			ids.append(id)
	if ids.is_empty():
		ov.say(OrderKinds.TEXT_DUPLICATE, false)
		return OrderKinds.TEXT_DUPLICATE
	# A Retreat is always a plain order: the mode of a Shift or Ctrl click on our mothership is ignored.
	ov.next_mode = "replace"
	return send(ov, OrderKinds.RETREAT, "none", 0, ids, "Retreat")


## The Cancel retreat cell: the selected squadrons that are on their way home with no ship inside turn back to their goal. With
## none of them retreating it says "Not retreating" and sends nothing. A pending Then or First is used up by a sent order (take_mode).
## Returns the refusal text, "" for a sent order.
static func cancel_retreat(ov: CommandOverlay) -> String:
	if ov.sel_squads.is_empty():
		ov.say("Select squadrons first", false)
		return "Select squadrons first"
	var ids: Array[int] = []
	for id in ov.sel_squads:
		var rec: Squad = ov.world.squads.get(id) as Squad
		if rec != null and str(rec.order.get("kind", "")) == OrderKinds.RETREAT and rec.aboard == 0:
			ids.append(id)
	if ids.is_empty():
		ov.say(OrderKinds.TEXT_NOT_RETREATING, false)
		return OrderKinds.TEXT_NOT_RETREATING
	take_mode(ov)
	var why := ov.world.orders.submit(Order.make(OrderKinds.RETREAT, ov.team, Rules.ADMIRAL_SEAT, true, {"cancel": 1}, ids.duplicate(), "none", 0))
	if why != "":
		ov.say(why, false)
		return why
	ov.say(_done_text(ov, "Retreat cancelled", ids.size()), true)
	return ""


# --- the three mass orders --------------------------------------------------------------------

## How long the first press of a mass order stays armed, in real seconds (the second press of the same one within it sends).
const MASS_ARM_S := 3.0
## The mass order of each mass cell of the Orders page.
const MASS_OF := {"full_retreat": "retreat", "full_assault": "assault", "rally_all": "rally"}
## The key of the overlay's meta that holds the armed mass order: {"which", "ms" (the real millisecond of the first press),
## "said" (the words the first press put on the result line)}.
const META_ARMED := "mass_armed"


## The squadrons a mass order `which` ("retreat", "assault" or "rally") names now: every squadron of our team with a ship out, lowest
## id first, but not those whose standing order is a Retreat (on their way home, or a capital ship holding beside the mothership).
## A squadron inside the mothership or still launching has no ship out and is left out.
static func mass_set(ov: CommandOverlay, _which: String) -> Array[int]:
	var out: Array[int] = []
	for rec: Squad in RtsSelect.our_squads(ov.world, ov.team):
		if str(rec.order.get("kind", "")) == OrderKinds.RETREAT:
			continue
		out.append(rec.id)
	return out


## The lane of MapLayout.LANE_ORDER whose anchor is nearest to the middle of squadron `rec` (a tie goes to the lane first in the
## list).
static func nearest_lane(world: World, rec: Squad) -> String:
	var centre := RtsSelect.centre_of(world, rec)
	var best := ""
	var best_d := INF
	for lane: String in MapLayout.LANE_ORDER:
		var d := centre.distance_to(GoalPoints.lane_anchor(world, rec.team, lane))
		if d < best_d:
			best_d = d
			best = lane
	return best


## The mass order `which` that is armed (the first press made no longer than MASS_ARM_S ago), or "" when none is.
static func mass_armed(ov: CommandOverlay) -> String:
	if not ov.has_meta(META_ARMED):
		return ""
	var meta: Dictionary = ov.get_meta(META_ARMED)
	if Time.get_ticks_msec() - int(meta.get("ms", 0)) > int(MASS_ARM_S * 1000.0):
		return ""
	return str(meta.get("which", ""))


## Drop an armed mass order (Esc, or the time), with the words it left on the result line. Returns true when one was armed and
## its time had not run out.
static func mass_disarm(ov: CommandOverlay) -> bool:
	if not ov.has_meta(META_ARMED):
		return false
	var live := mass_armed(ov) != ""
	var said := str((ov.get_meta(META_ARMED) as Dictionary).get("said", ""))
	ov.remove_meta(META_ARMED)
	if said != "" and ov.result_text == said:
		ov.say("", true)
	return live


## A press of a mass order's cell or key at real millisecond `now_ms`. With nothing armed (or another one armed, or the first one
## armed longer ago than MASS_ARM_S) it arms `which`, says on the result line what will happen and sends nothing; the same press
## within MASS_ARM_S sends the order and disarms. With no squadron in the field it says "No squadron in the field". Returns the
## words said when it armed, else the refusal text, "" for a sent order.
static func mass_press(ov: CommandOverlay, which: String, now_ms: int) -> String:
	var ids := mass_set(ov, which)
	if ids.is_empty():
		mass_disarm(ov)
		ov.say("No squadron in the field", false)
		return "No squadron in the field"
	if ov.has_meta(META_ARMED):
		var armed: Dictionary = ov.get_meta(META_ARMED)
		if str(armed.get("which", "")) == which and now_ms - int(armed.get("ms", 0)) <= int(MASS_ARM_S * 1000.0):
			mass_disarm(ov)
			return mass_send(ov, which, ids)
	var n := squads_word(ids.size())
	var text := ""
	match which:
		"retreat":
			text = "Full retreat: %s go home. Press again to send." % n
		"assault":
			text = "Full assault: %s push their nearest lane. Press again to send." % n
		_:
			if (ov.world.teams[ov.team] as TeamState).has_waypoint():
				text = "Gather fleet: %s go to the waypoint. Press again to send." % n
			else:
				text = "Gather fleet: %s gather at base. Press again to send." % n
	ov.set_meta(META_ARMED, {"which": which, "ms": now_ms, "said": text})
	ov.say(text, true)
	return text


## Send the mass order `which` to squadrons `ids`: Full retreat is one Retreat for all of them, Full assault one Push lane for each
## lane that has a squadron (each squadron on its nearest lane, at most three orders), Rally one Move to the team's waypoint when it
## is live, else to the mothership's rally point. Every order carries the setting mass, so a squadron that docks before the order
## is carried out is skipped. A pending Then or First is used up by the order that is sent (take_mode; the first press, which only
## arms, does not take it). Returns the first refusal text, "" when all were sent.
static func mass_send(ov: CommandOverlay, which: String, ids: Array[int]) -> String:
	take_mode(ov)
	var world := ov.world
	var orders: Array[Dictionary] = []
	match which:
		"retreat":
			orders.append(Order.make(OrderKinds.RETREAT, ov.team, Rules.ADMIRAL_SEAT, true, {"mass": 1}, ids.duplicate(), "none", 0))
		"assault":
			for lane: String in MapLayout.LANE_ORDER:
				var on_lane: Array[int] = []
				for id in ids:
					if nearest_lane(world, world.squads[id]) == lane:
						on_lane.append(id)
				if not on_lane.is_empty():
					orders.append(Order.make(OrderKinds.PUSH_LANE, ov.team, Rules.ADMIRAL_SEAT, true, {"mass": 1}, on_lane, "lane", lane))
		_:
			var ts: TeamState = world.teams[ov.team]
			var at: Vector2i = Order.point(ts.waypoint) if ts.has_waypoint() else ts.production.rally_point("mothership", 0, 0)
			orders.append(Order.make(OrderKinds.MOVE, ov.team, Rules.ADMIRAL_SEAT, true, {"mass": 1}, ids.duplicate(), "point", at))
	for o in orders:
		var why := world.orders.submit(o)
		if why != "":
			ov.say(why, false)
			return why
	var word := "Full retreat" if which == "retreat" else ("Full assault" if which == "assault" else "Gather fleet")
	ov.say("%s: %s" % [word, squads_word(ids.size())], true)
	return ""


## The enemy unit under world point `p` for a right click, or null: the enemy mothership when its hull is within the
## pick radius, else the nearest enemy unit (the Scum too) the team sees. A unit the team does not see now is never
## picked.
static func enemy_at(ov: CommandOverlay, p: Vector2) -> Unit:
	var world := ov.world
	var team := ov.team
	var px := view_px(world)
	var r := RtsSelect.PICK_PX * px
	var enemy_ms := world.mothership(Rules.enemy_of(team))
	if enemy_ms != null and is_instance_valid(enemy_ms) and enemy_ms.alive and enemy_ms.hull_dist(p) <= r and enemy_ms.visible_to(team):
		return enemy_ms
	var best: Unit = null
	var best_d := INF
	var seen: Array = []
	for u in world.unit_hash.query(p, r + 200.0, seen):
		if u == null or not is_instance_valid(u) or not (u as Unit).alive:
			continue
		var unit := u as Unit
		var d := maxf(0.0, unit.global_position.distance_to(p) - unit.radius)
		if d > r or unit.team == team or not unit.visible_to(team) or unit.kind == Unit.K_MOTHERSHIP:
			continue
		if d < best_d:
			best_d = d
			best = unit
	return best


## What world point `p` is, for a right click: "enemy" (anything of theirs we see, or the Scum), "base" (our mothership),
## "pilot" (any ship of ours), "structure" (ours) or "ground". Enemy beats base beats pilot beats structure.
static func target_kind_at(ov: CommandOverlay, p: Vector2) -> String:
	var world := ov.world
	var team := ov.team
	var px := view_px(world)
	var r := RtsSelect.PICK_PX * px
	if enemy_at(ov, p) != null:
		return "enemy"
	if RtsSelect.base_at(world, team, p, px):
		return "base"
	var pilot := false
	var structure := false
	var seen: Array = []
	for u in world.unit_hash.query(p, r + 200.0, seen):
		if u == null or not is_instance_valid(u) or not (u as Unit).alive:
			continue
		var unit := u as Unit
		if maxf(0.0, unit.global_position.distance_to(p) - unit.radius) > r:
			continue
		if unit.team != team:
			continue
		if unit is Ship:
			pilot = true
		elif [Unit.K_TURRET, Unit.K_BAY, Unit.K_WARD, Unit.K_POST, Unit.K_EXTRACTOR].has(unit.kind):
			structure = true
	if pilot:
		return "pilot"
	if structure:
		return "structure"
	return "ground"


## The smart right-click at world point `p` with squadrons selected: open ground sends Move to the selection, an enemy
## sends Attack on it (the enemy mothership too), our pilot Escort, a structure of ours Defend and our mothership Retreat (the
## same as the Retreat key). `mode` is "replace" (the plain order), "append" (Shift: added to the end of the list) or "front"
## (Ctrl: put first); our mothership ignores it. Returns the refusal text ("" for a sent order).
static func smart_order_at(ov: CommandOverlay, p: Vector2, mode: String = "replace") -> String:
	if ov.sel_squads.is_empty() and ov.build_pick == "":
		return ""
	if mode != "replace":
		ov.next_mode = mode
	var what := target_kind_at(ov, p)
	if what == "ground":
		return send(ov, OrderKinds.MOVE, "point", Order.point(p), ov.sel_squads, "Move")
	if what == "enemy":
		return send(ov, OrderKinds.ATTACK, "unit", enemy_at(ov, p).uid, ov.sel_squads, "Attack")
	if what == "pilot":
		return escort_at(ov, p)
	if what == "structure":
		return defend_at(ov, p)
	if what == "base":
		return retreat(ov)
	ov.next_mode = "replace"
	var later := str(CommandOverlay.LATER_VERBS.get(what, ""))
	if later != "":
		ov.say("%s: unavailable" % later, false)
	return ""
