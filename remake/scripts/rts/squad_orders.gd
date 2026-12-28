class_name SquadOrders
extends RefCounted
## WHAT THIS IS: the squad orders of a pilot's wing: the rules that say whether an order is allowed
## (check), the carrying out of it (handle), the choice of what the mouse is pointing at
## (pick_under_reticle), and one function for each thing a pilot can do with the wing (the
## gestures: tap, "Form on me", "Cover me", "Attack my target", "Guard that ship", "Hold here",
## "Regroup", a formation, a fire setting) that builds the order record for the order queue.
##
## HOW IT WORKS: register() hands check() and handle() to the world's OrderQueue for the seven
## squad kinds (ESCORT, ATTACK, HOLD, MOVE, GUARD, SET_FORMATION, SET_STANCE). check() answers "" or
## a refusal text and runs when the order is submitted and again when it is carried out. handle()
## runs at the start of the next tick: it drops a repeat of the wing's last order (the same kind and
## target within 30 ticks), then writes the order, the formation or the stances into every record of
## the wing. The wing's brains read the records. A bought squadron's order carries a mode (replace, append or front): append
## lines it up behind the standing order in the record's order list, front makes it stand now, and a mass order (setting mass)
## skips the squadrons that cannot take it. A gesture function never changes the game: it only
## returns the order record (Order.make) the pilot's screen submits, or the text of why it can't.
## The words on the screen ("Cover me", "Wing: attacking Vhorr-2") come from the label functions
## here, so no screen keeps a second copy.
##
## WHO USES IT: Squads.register() (the registration), the wing wheel, the tap and the preset B
## keys through Hud.wing_command() (the gestures), the HUD's order listener (confirm_text),
## tests/wing_probe.gd and tests/squad_engine_check.gd.

# The refusal texts of the wing orders (OrderKinds maps each to its code).
## The pilot has no wingman left.
const TEXT_NO_WING := "You have no wingmen"
## The target is not visible to the pilot's team any more (or never was).
const TEXT_NOT_SEEN := "Target not in sight"
## The mouse is not on an enemy.
const TEXT_NO_TARGET := "No target under the reticle"
## The mouse is not on one of our big ships.
const TEXT_NO_BIG := "No big ship under the reticle"
## The target or the ward is farther from the leader than the wing may go.
const TEXT_FAR := "Too far for the wing"
## A merge names a host of another ship type (starts with the mapped text of a bad value, so its code is "value").
const TEXT_MERGE_HULL := "That order is not valid: only the same ship type can merge"
## A merge names a host that has no room.
const TEXT_MERGE_FULL := "That order is not valid: that squadron is full"
## A merge names the donor itself as the host.
const TEXT_MERGE_SELF := "That order is not valid: a squadron cannot merge into itself"
## A merge names a host or a donor that has ships inside the mothership (its code is "time": OrderKinds holds the same words).
const TEXT_MERGE_DOCKED := "Not while docked"

## An enemy this close (world units) to the reticle can be picked.
const PICK_ENEMY_RADIUS := 300.0
## One of our big ships this close to the reticle can be picked.
const PICK_BIG_RADIUS := 600.0

## The shown name of each ESCORT role (the data word "defend" shows as "Cover me").
const ROLE_LABELS := {"follow": "Form on me", "defend": "Cover me"}


# --- registering ------------------------------------------------------------------------------

## Hand the checker and the handler of the seven squad kinds, and of STOP, DEFEND, PUSH_LANE, MERGE and RETREAT (a bought squadron's
## orders), to world `w`'s order queue.
static func register(w: World) -> void:
	var kinds: Array = OrderKinds.SQUADRON_KINDS.duplicate()
	kinds.append_array([OrderKinds.STOP, OrderKinds.DEFEND, OrderKinds.PUSH_LANE, OrderKinds.MERGE, OrderKinds.RETREAT])
	for kind: String in kinds:
		w.orders.checkers[kind] = func(o: Dictionary) -> String: return check(w, o)
		w.orders.handlers[kind] = func(o: Dictionary) -> String: return handle(w, o)


## Is `rec` a bought squadron's record (a squadron of small ships or one big ship the yard made, flown by the
## stand-in brain), as opposed to a pilot's wingman?
static func is_bought(rec: Variant) -> bool:
	if rec == null or not (rec is Squad):
		return false
	var s := rec as Squad
	return s.kind == "squadron" or s.kind == "ship"


# --- the checks ---------------------------------------------------------------------------------

## The lead record of the wing order `o` is for: its first subject, or the lead of the wing that
## record belongs to (a sibling's own id is accepted). Null when the order names no wing record.
static func wing_of(w: World, o: Dictionary) -> Squad:
	var subjects: Array = o.get("subjects", [])
	if subjects.is_empty():
		return null
	var rec: Squad = w.squads.get(int(subjects[0]))
	if rec == null or rec.kind != "wing":
		return null
	return w.squads.get(rec.wing_id)


## May the wing order `o` be given now? Returns "" or the refusal text. It runs at submit and again
## when the order is carried out (it does not look for repeats: handle() does).
static func check(w: World, o: Dictionary) -> String:
	var kind := str(o.get("kind", ""))
	var subjects: Array = o.get("subjects", [])
	if subjects.is_empty():
		return OrderKinds.TEXT_VALUE
	var first: Variant = w.squads.get(int(subjects[0]))
	if first == null:
		return OrderKinds.TEXT_GONE_SQUAD
	# A bought squadron (the Admiral's) takes Move, Hold, Stop and Attack only (OrderKinds.BOUGHT_KINDS).
	if is_bought(first):
		return check_bought(w, o)
	# The list modes are for bought squadrons; a pilot's wing keeps the one standing order.
	if str(o.get("mode", "replace")) != "replace":
		return OrderKinds.TEXT_UNBUILT
	if kind == OrderKinds.STOP or kind == OrderKinds.RETREAT:
		return OrderKinds.TEXT_UNBUILT
	# Otherwise only a pilot's wing has a brain; the other squadron orders come with a later stage.
	var lead := wing_of(w, o)
	if lead == null:
		return OrderKinds.TEXT_UNBUILT
	if not Squads.wing_alive(w, lead.wing_id):
		return TEXT_NO_WING
	var leader := Squads.leader_ship(w, lead)
	if leader == null:
		return OrderKinds.TEXT_GONE_UNIT
	var target_kind := str(o.get("target_kind", "none"))
	match kind:
		OrderKinds.ESCORT, OrderKinds.MOVE:
			if target_kind != "unit" or int(o["target"]) != leader.uid:
				return OrderKinds.TEXT_VALUE
		OrderKinds.ATTACK:
			var t := w.orders.unit_by_uid(int(o["target"]))
			if t == null or t.team != Rules.enemy_of(lead.team) or not t.visible_to(lead.team):
				return TEXT_NOT_SEEN
			if _reach(leader, t) > SquadEngine.ATTACK_LEASH:
				return TEXT_FAR
		OrderKinds.GUARD:
			var g := w.orders.unit_by_uid(int(o["target"]))
			if g == null or not is_ward(g, lead.team) or g == leader:
				return TEXT_NO_BIG
			if _reach(leader, g) > SquadEngine.ATTACK_LEASH:
				return TEXT_FAR
	return ""


## The rules for an order to bought squadrons (every record the order names is checked, not only the first): only
## OrderKinds.BOUGHT_KINDS are carried out (every other kind is "Comes with a later stage"); each record must be a
## bought squadron of the order's own team that still has a ship alive. Move and Hold take a point, Stop none, Attack
## a unit of another team that the order's team sees now (the enemy mothership too; there is no leash, a bought
## squadron flies as far as the target is). Defend takes a point, a unit of the order's own team or a lane; Escort
## any friendly ship (a big one too) that is not in the squadron itself; Push lane a lane id. The stance and formation
## orders take no target. Merge takes the host squadron (see _check_merge); Retreat takes none (see _check_retreat). A squadron
## with ships aboard the mothership is not gone; with some ships aboard and some still out it takes only a stance or a
## formation ("Already docked" for the rest). The mode of the order (OrderKinds.MODES) adds the list rules: a Stop or a Merge
## in a list mode is "Not in an order list"; a Stop with the setting entry names 0 or a place of the squadron's list; a Move,
## Attack, Hold or Retreat appended or put first obeys _check_list_mode. An order with the setting mass (a mass order) skips
## a squadron that cannot take it (see mass_skips) instead of refusing the whole order, and is refused "No squadron can take
## that" only when none is left. Returns "" or the refusal text.
static func check_bought(w: World, o: Dictionary) -> String:
	var kind := str(o.get("kind", ""))
	if not OrderKinds.BOUGHT_KINDS.has(kind):
		return OrderKinds.TEXT_UNBUILT
	var team := int(o.get("team", -1))
	var mode := str(o.get("mode", "replace"))
	var settings: Dictionary = o.get("settings", {})
	if mode != "replace" and (kind == OrderKinds.STOP or kind == OrderKinds.MERGE):
		return OrderKinds.TEXT_NOT_LISTED
	var mass := int(settings.get("mass", 0)) == 1
	var joined := 0
	for sid in o.get("subjects", []):
		var rec: Squad = w.squads.get(int(sid))
		if mass and mass_skips(rec, kind):
			continue
		joined += 1
		if rec == null or rec.member_uids.size() + rec.aboard == 0:
			return OrderKinds.TEXT_GONE_SQUAD
		if not is_bought(rec):
			return OrderKinds.TEXT_VALUE
		if rec.team != team:
			return OrderKinds.TEXT_SEAT
		# Half inside: some ships aboard and some still flying home. The retreat is past the point where a plain order can
		# cancel it, so only a stance or a formation is taken (the docked record needs its Retreat to finish the dock).
		if rec.aboard > 0 and not rec.member_uids.is_empty() and kind != OrderKinds.SET_STANCE and kind != OrderKinds.SET_FORMATION:
			return OrderKinds.TEXT_DOCKED
	if mass and joined == 0:
		return OrderKinds.TEXT_NONE_JOIN
	var target_kind := str(o.get("target_kind", "none"))
	match kind:
		OrderKinds.STOP, OrderKinds.SET_STANCE, OrderKinds.SET_FORMATION:
			if target_kind != "none":
				return OrderKinds.TEXT_VALUE
			# Stop with an entry: 0 (the running order) or a place of the list of every squadron named.
			if kind == OrderKinds.STOP and settings.has("entry"):
				for sid in o.get("subjects", []):
					var listed: Squad = w.squads.get(int(sid))
					var entry := int(settings["entry"])
					if entry != 0 and entry > listed.order_list.size():
						return OrderKinds.TEXT_VALUE
		OrderKinds.MERGE:
			return _check_merge(w, o, team)
		OrderKinds.RETREAT:
			var why := _check_retreat(w, o, team)
			if why != "":
				return why
			if mode != "replace" and int(settings.get("cancel", 0)) == 1:
				return OrderKinds.TEXT_NOT_LISTED
		_:
			var bad := check_target(w, kind, team, target_kind, o.get("target", 0), o.get("subjects", []))
			if bad != "":
				return bad
	if mode != "replace" and OrderKinds.LIST_KINDS.has(kind):
		return _check_list_mode(w, o, mode)
	return ""


## Is `target` something a `kind` order of team `team` may be aimed at? Attack, Defend, Escort and Push lane have their own rules;
## every other kind takes a point. `subjects` are the squadrons ordered (none for the first order of ships still being built).
## check_bought() and ProductionOrders.check_first() ask it. Returns "" or the refusal text.
static func check_target(w: World, kind: String, team: int, target_kind: String, target: Variant, subjects: Array) -> String:
	match kind:
		OrderKinds.ATTACK:
			if target_kind != "unit":
				return OrderKinds.TEXT_VALUE
			var t := w.orders.unit_by_uid(int(target))
			if t == null or t.team == team:
				return TEXT_NO_TARGET
			if not t.visible_to(team):
				return TEXT_NOT_SEEN
		OrderKinds.DEFEND:
			if target_kind == "unit":
				var d := w.orders.unit_by_uid(int(target))
				if d == null or not d.alive:
					return OrderKinds.TEXT_GONE_UNIT
				if d.team != team:
					return OrderKinds.TEXT_VALUE
			elif target_kind == "lane":
				if not MapLayout.LANE_ORDER.has(str(target)):
					return OrderKinds.TEXT_VALUE
			elif target_kind != "point":
				return OrderKinds.TEXT_VALUE
		OrderKinds.ESCORT:
			if target_kind != "unit":
				return OrderKinds.TEXT_VALUE
			var c := w.orders.unit_by_uid(int(target))
			if c == null or not c.alive:
				return OrderKinds.TEXT_GONE_UNIT
			if c.team != team or not (c is Ship or c is Mothership):
				return OrderKinds.TEXT_VALUE
			for sid in subjects:
				if (w.squads.get(int(sid)) as Squad).member_uids.has(c.uid):
					return OrderKinds.TEXT_VALUE
		OrderKinds.PUSH_LANE:
			if target_kind != "lane" or not MapLayout.LANE_ORDER.has(str(target)):
				return OrderKinds.TEXT_VALUE
		_:
			if target_kind != "point":
				return OrderKinds.TEXT_VALUE
	return ""


## Give squadron `rec`, at its launch, the first order `first` of its build item ({"kind", "target_kind", "target"}), as a click
## of the person would give it now: checked like one and not sent through the queue (a replay makes it again from the FIRST_ORDER
## line). An enemy turret, post, bay or ward is attacked even unseen (it does not move), and the enemy mothership too unless the
## team knows it is lost. Returns true when it was carried out; a refused one is filed as an "order_refused" event ("own_end":
## not the person's input). With no person in the team's seat any more it does nothing.
static func give_first(w: World, rec: Squad, first: Dictionary) -> bool:
	if str(w.teams[rec.team].admiral) != "human":
		return false
	var o := Order.make(str(first["kind"]), rec.team, Rules.ADMIRAL_SEAT, true, {}, [rec.id], str(first["target_kind"]), first["target"])
	o["apply_tick"] = w.tick_count
	o["mode"] = "replace"
	var why := check_bought(w, o)
	if str(o["kind"]) == OrderKinds.ATTACK:
		var u := w.orders.unit_by_uid(int(o["target"]))
		if u != null and u.kind == Unit.K_MOTHERSHIP and u.team != rec.team:
			if bool(w.teams[rec.team].known_ems()["lost"]):
				why = TEXT_NOT_SEEN
			elif why == TEXT_NOT_SEEN:
				why = ""
		elif u != null and why == TEXT_NOT_SEEN and [Unit.K_TURRET, Unit.K_POST, Unit.K_BAY, Unit.K_WARD].has(u.kind):
			why = ""
	if why != "":
		# The alert says which ships and why ("note": AlertList shows it in place of the refusal line).
		var ships := str(Ships.HULLS[rec.hull_id]["label"]) + (" x%d" % rec.member_uids.size() if rec.member_uids.size() > 1 else "")
		# The squadron has no order and no goal then, so it gathers at its rally point as any new one does.
		var hidden := why == TEXT_NOT_SEEN
		# An attack is on the enemy: what became of one of theirs that moves, or of one not found, the team is not told.
		if str(o["kind"]) == OrderKinds.ATTACK:
			var t := w.orders.unit_by_uid(int(o["target"]))
			hidden = hidden or t == null or (t.team != rec.team and [Unit.K_SHIP, Unit.K_MINION, Unit.K_MINING_DRONE].has(t.kind))
		var tip := "The first order's target is %s. %s as usual." % ["out of sight" if hidden else "gone", "The ships gather" if rec.member_uids.size() > 1 else "It gathers"]
		var mine := SquadronThink.live_ships(w, rec)
		OrderApply.file_event(w, o, OrderKinds.reason_code(why), "apply", {"own_end": true, "note": "Order dropped: %s" % ships, "tip": tip, "pos": null if mine.is_empty() else Order.point(mine[0].global_position)})
		return false
	_handle_bought(w, o)
	# The rule of a launch after a dock: the give-up clock of an Escort starts once the squadron has been near its charge.
	if str(o["kind"]) == OrderKinds.ESCORT:
		rec.engine["escort_wait"] = true
	return true


## The list rules for a Move, Attack, Hold or Retreat sent in mode "append" or "front", for every squadron named: with no standing
## order, or a Stop standing, and an empty list an append just stands (see _stands_open); otherwise an append is refused "Nothing runs after that order" when the last
## order of the squadron (the last waiting one, else the standing one) is of an ending kind (OrderKinds.ENDING_KINDS) and "The
## order list is full" at OrderKinds.ORDER_LIST_CAP waiting orders; a put-first is refused "The order list is full" when the old
## standing order is a Move or an Attack and the list is full (an old Hold, Retreat or Stop is dropped, so nothing grows).
## Returns "" or the refusal text.
static func _check_list_mode(w: World, o: Dictionary, mode: String) -> String:
	for sid in o.get("subjects", []):
		var rec: Squad = w.squads.get(int(sid))
		if mode == "append":
			if _stands_open(rec) and rec.order_list.is_empty():
				continue
			if OrderKinds.ENDING_KINDS.has(_tail_kind(rec)):
				return OrderKinds.TEXT_AFTER_END
			if rec.order_list.size() >= OrderKinds.ORDER_LIST_CAP:
				return OrderKinds.TEXT_LIST_FULL
		elif mode == "front":
			var old := str(rec.order.get("kind", ""))
			if (old == OrderKinds.MOVE or old == OrderKinds.ATTACK) and rec.order_list.size() >= OrderKinds.ORDER_LIST_CAP:
				return OrderKinds.TEXT_LIST_FULL
	return ""


## Does squadron `rec` have no standing order that an appended order has to wait behind: nothing stands, or a Stop stands (a Stop never
## ends by itself, so an order behind it would never start)? The appended order then becomes the standing order.
static func _stands_open(rec: Squad) -> bool:
	return rec.order.is_empty() or str(rec.order.get("kind", "")) == OrderKinds.STOP


## The kind of the last order of `rec`: the last waiting order, else the standing one ("" for none).
static func _tail_kind(rec: Squad) -> String:
	if not rec.order_list.is_empty():
		return str((rec.order_list[rec.order_list.size() - 1] as Dictionary).get("kind", ""))
	return str(rec.order.get("kind", ""))


## Is squadron `rec` left out of a mass order of `kind` (setting mass 1)? A record that is gone, is not a bought squadron, has
## any ship inside the mothership (docked, or half inside) or, for a mass Retreat, already stands under Retreat takes no part:
## the order goes on for the others, and refuses only when none is left. The check and the carrying out both ask this, so a
## squadron that docked between the press and the apply is skipped.
static func mass_skips(rec: Squad, kind: String) -> bool:
	if rec == null or rec.member_uids.size() + rec.aboard == 0 or not is_bought(rec):
		return true
	if rec.aboard > 0:
		return true
	return kind == OrderKinds.RETREAT and str(rec.order.get("kind", "")) == OrderKinds.RETREAT


## The merge rules: the host (the order's target) is a bought squadron of the order's team with a ship alive, no donor is
## the host, every donor flies the host's hull, and the host has room (fewer ships than its maximum). Returns "" or the
## refusal text.
static func _check_merge(w: World, o: Dictionary, team: int) -> String:
	if str(o.get("target_kind", "")) != "squadron":
		return OrderKinds.TEXT_VALUE
	var host: Squad = w.squads.get(int(o.get("target", 0)))
	if host == null or host.member_uids.size() + host.aboard == 0:
		return OrderKinds.TEXT_GONE_SQUAD
	if not is_bought(host):
		return OrderKinds.TEXT_VALUE
	if host.team != team:
		return OrderKinds.TEXT_SEAT
	if host.aboard > 0:
		return TEXT_MERGE_DOCKED
	for sid in o.get("subjects", []):
		var donor: Squad = w.squads.get(int(sid))
		if donor.id == host.id:
			return TEXT_MERGE_SELF
		if donor.aboard > 0:
			return TEXT_MERGE_DOCKED
		if donor.hull_id != host.hull_id:
			return TEXT_MERGE_HULL
	if host.member_uids.size() >= host.max_members:
		return TEXT_MERGE_FULL
	return ""


## The Retreat rules: the target is none; the team has a mothership to dock at (not asked for the cancel setting); no
## record named has a ship aboard (the retreat is under way or done: only a plain order after the dock, and never a second
## Retreat or a cancel); the cancel setting needs a record whose standing order is a Retreat. Returns "" or the refusal text.
static func _check_retreat(w: World, o: Dictionary, team: int) -> String:
	if str(o.get("target_kind", "none")) != "none":
		return OrderKinds.TEXT_VALUE
	var cancel := int((o.get("settings", {}) as Dictionary).get("cancel", 0)) == 1
	var mass := int((o.get("settings", {}) as Dictionary).get("mass", 0)) == 1
	if not cancel and w.mothership(team) == null:
		return OrderKinds.TEXT_NO_HOME
	for sid in o.get("subjects", []):
		var rec: Squad = w.squads.get(int(sid))
		if mass and mass_skips(rec, OrderKinds.RETREAT):
			continue
		if rec.aboard > 0:
			return OrderKinds.TEXT_DOCKED
		if cancel and str(rec.order.get("kind", "")) != OrderKinds.RETREAT:
			return OrderKinds.TEXT_NOT_RETREATING
	return ""


## Carry out an order for every bought squadron it names. Move, Hold and Attack write the squadron's standing order (a Hold
## pauses the goal; a person's plain Move or Attack cancels it, under SquadronThink.person_rules(); any other Move or Attack
## that ends gives the squadron back to it). Stop clears the goal and stands
## still. Defend, Escort and Push lane write a new goal and clear the standing order and the old goal's notes. The stance
## and formation orders write only the settings they carry. Retreat writes the standing order (clearing the list and the route
## notes; the goal is kept) or, with the setting cancel, clears it and the waiting orders start on the next think (see remake\scripts\rts\squadron_think.gd). The mode of the order decides how a Move,
## Attack, Hold or Retreat is written (_place_order): replace empties the list, append adds to its end, front stands now and sends
## the old Move or Attack to the list's front; a goal sent in a list mode only sets the goal; a Stop with the setting entry removes
## one order of the list (_remove_entry). A mass order skips the squadrons mass_skips names. Merge moves ships from the donors to the host (see _merge). The
## move stance is no longer overwritten by an order (it used to be set to hold by a Hold and to manoeuvre by every other order);
## the brain treats a Hold order as the hold leash by the order itself. A repeat is not looked for.
static func _handle_bought(w: World, o: Dictionary) -> String:
	var kind := str(o["kind"])
	# A deputy's order filed before the person came back does not land: it would erase what they ordered since.
	if int(o.get("seat", Rules.ADMIRAL_SEAT)) == OrderKinds.DEPUTY_SEAT and SquadronThink.person_rules(w, int(o.get("team", -1))) \
			and w.orders.deputy != null and not w.orders.deputy.away:
		return OrderKinds.TEXT_LATE
	if kind == OrderKinds.MERGE:
		return _merge(w, o)
	var apply_tick := int(o["apply_tick"])
	var settings: Dictionary = o["settings"]
	var mode := str(o.get("mode", "replace"))
	var mass := int(settings.get("mass", 0)) == 1
	# The free place of this order's point, searched once for each hull, size and shape.
	var places := {}
	for sid in o["subjects"]:
		var rec: Squad = w.squads.get(int(sid))
		if mass and mass_skips(rec, kind):
			continue
		if rec == null:
			return OrderKinds.TEXT_GONE_SQUAD
		# A person's Move, Hold or Defend of a point in a rock goes to the nearest free place, and its mark stands there.
		var target: Variant = o["target"]
		if [OrderKinds.MOVE, OrderKinds.HOLD, OrderKinds.DEFEND].has(kind) and str(o["target_kind"]) == "point" \
				and _by_person(w, rec, o) and SquadronThink.move_rules(w, rec.team):
			var key := [rec.hull_id, rec.max_members, rec.formation]
			if not places.has(key):
				places[key] = free_point(w, target, rec.hull_id, rec.max_members, rec.formation)
			target = places[key]
		var entry := {"kind": kind, "target_kind": str(o["target_kind"]), "target": target, "tick": apply_tick, "settings": settings.duplicate()}
		# An order taken off before the squadron's first think still leaves it where it stands (SquadronThink._stand_here()).
		if SquadronThink.person_rules(w, rec.team) and not (rec.order.is_empty() and rec.order_list.is_empty() and rec.goal.is_empty()):
			rec.engine["stand_busy"] = true
		# A person's Move, Hold, Attack and Stop are marked, in every mode: the deputy leaves such a squadron alone
		# (AdmiralFleet.free_squads()), and the Attack's chase can end (SquadronThink._person_chase_over()). The Stop a
		# finished Attack leaves behind is made without the mark (SquadronThink), so that squadron stays free.
		if [OrderKinds.MOVE, OrderKinds.HOLD, OrderKinds.ATTACK, OrderKinds.STOP].has(kind) and _by_person(w, rec, o):
			entry["person"] = 1
		match kind:
			OrderKinds.SET_STANCE:
				if settings.has("fire"):
					rec.fire_stance = int(settings["fire"])
				if settings.has("move"):
					rec.move_stance = int(settings["move"])
			OrderKinds.SET_FORMATION:
				rec.formation = int(settings["formation"])
			OrderKinds.DEFEND, OrderKinds.ESCORT, OrderKinds.PUSH_LANE:
				# A goal sent in a list mode is set for when the list ends: the standing order and the list stay.
				rec.goal = {"kind": kind, "target_kind": str(o["target_kind"]), "target": target, "tick": apply_tick, "settings": settings.duplicate(), "phase": ""}
				if mode == "replace":
					rec.order = {}
					rec.order_list = []
				_forget_goal_notes(rec)
			OrderKinds.STOP:
				if settings.has("entry"):
					_remove_entry(rec, int(settings["entry"]), apply_tick)
					continue
				rec.goal = {}
				_forget_goal_notes(rec)
				rec.order = entry
				rec.order_list = []
			OrderKinds.RETREAT:
				if int(settings.get("cancel", 0)) == 1:
					# Cancel retreat: the standing Retreat goes. The waiting orders are not held: the think of the next tick starts the first
					# of them (_end_finished_order in squadron_think.gd), then the rest in turn, then the goal.
					DockRefit.forget_route(rec)
					rec.order = {}
				elif _place_order(rec, entry, mode):
					# A Retreat sent as a plain order replaces the standing order and the list; only the goal is kept (it comes back
					# after the launch).
					DockRefit.forget_route(rec)
					if w.events_rts != null:
						w.events_rts.push({"kind": "squadron_retreating", "team": rec.team, "uid": 0, "data": {"squad": rec.id}})
			_:
				_place_order(rec, entry, mode)
				# The person's plain Move or Attack cancels the job (a Shift or Ctrl order, a deputy's and a computer's keep it).
				if mode == "replace" and SquadronRules.GOAL_ENDERS.has(kind) and _by_person(w, rec, o):
					rec.goal = {}
					_forget_goal_notes(rec)
	return ""


## Where a person's order to the point `t` goes for `count` ships of hull `hull` in shape `formation`: `t` itself when such a
## ship stands there clear of every rock, else a place near it, looked for on rings round it (`t` when none is near). The
## nearest place with room for the whole shape is taken, if it lies not much more than the shape's reach past the nearest
## place for one ship; else that one. On the standard map a ship above the small size takes a place on an open lane when the
## search finds one; on the new map such ships have jungle roads of their own, so the nearest place is theirs too.
static func free_point(w: World, t: Variant, hull: String, count: int, formation: int = Formations.WEDGE) -> Variant:
	var p := SquadronThink.point_of(t)
	var def := Ships.get_def(hull)
	var need := float(def["radius"]) + SquadronRules.ROCK_PAD
	if not w.asteroids.blocked(p, need):
		return t
	var shape := SquadEngine.effective_formation(formation, SquadEngine.in_jungle(w, p))
	var reach := 0.0
	for k in count:
		reach = maxf(reach, SquadEngine.slot_offset(shape, k, SquadEngine.spacing(float(def["radius"]))).length())
	var lanes := int(def["size"]) > Rules.SIZE_SMALL and not JungleBigFeature.new_map_levels()
	var inside := Rect2(Vector2.ZERO, Vector2(MapLayout.W, MapLayout.H)).grow(-need)
	var found: Variant = null
	var anywhere: Variant = null
	var last := SquadronRules.FREE_RINGS
	for ring in range(1, SquadronRules.FREE_RINGS + 1):
		if ring > last:
			break
		for spoke in SquadronRules.FREE_SPOKES:
			var q := Order.point(p + Vector2.from_angle(TAU * spoke / SquadronRules.FREE_SPOKES) * (ring * SquadronRules.FREE_STEP))
			if not inside.has_point(Vector2(q)) or w.asteroids.blocked(Vector2(q), need):
				continue
			if anywhere == null:
				anywhere = q
			if lanes and not w.map.in_open_lane(Vector2(q)):
				continue
			if found == null:
				found = q
				last = ring + ceili(reach / SquadronRules.FREE_STEP) + 1
			if not w.asteroids.blocked(Vector2(q), need + reach):
				return q
	if found != null:
		return found
	return anywhere if anywhere != null else t


## Is order `o` to squadron `rec` one a person gave under the person's rules: not the deputy's and not a computer's?
static func _by_person(w: World, rec: Squad, o: Dictionary) -> bool:
	return SquadronThink.person_rules(w, rec.team) and bool(o.get("human", false)) and int(o.get("seat", OrderKinds.DEPUTY_SEAT)) == Rules.ADMIRAL_SEAT


## Put `entry` (an order record without the mode) into `rec` by `mode`: "replace" makes it the standing order and empties the
## list; "append" makes it the standing order when the squadron has no standing order, or a Stop standing, and no list, else adds it to the end of
## the list; "front" makes it the standing order now and sends an old Move or Attack to the front of the list (an old Hold, Retreat
## or Stop is dropped). Returns true when `entry` became the standing order.
static func _place_order(rec: Squad, entry: Dictionary, mode: String) -> bool:
	if mode == "append":
		if _stands_open(rec) and rec.order_list.is_empty():
			rec.order = entry
			return true
		rec.order_list.append(entry)
		return false
	if mode == "front":
		var old := str(rec.order.get("kind", ""))
		if old == OrderKinds.MOVE or old == OrderKinds.ATTACK:
			rec.order_list.push_front(rec.order)
		rec.order = entry
		return true
	rec.order = entry
	rec.order_list = []
	return true


## Take one order off `rec`'s list: entry 0 is the running order (it is dropped and the first waiting order starts, else the goal
## runs); entry 1 to ORDER_LIST_CAP is that place of the list. The goal and the stances are not touched.
static func _remove_entry(rec: Squad, entry: int, apply_tick: int) -> void:
	if entry == 0:
		rec.order = {}
		if not rec.order_list.is_empty():
			var next: Dictionary = rec.order_list.pop_front()
			next["tick"] = apply_tick
			rec.order = next
		return
	rec.order_list.remove_at(entry - 1)


## Forget the private notes of the old goal in `rec`'s engine notes (the straggler count, the push point, the last
## places, the blocked mark, the escort's wait for its first approach), so the next goal starts clean.
static func _forget_goal_notes(rec: Squad) -> void:
	for key: String in ["strag", "push_at", "push_t", "push_lane", "defend_last", "charge_last", "blocked_until", "blocked_at", "prog_t", "escort_wait"]:
		rec.engine.erase(key)


## Merge: the ships of the donors (the order's subjects, in order, each in member order) fill the host (the order's target) up
## to its maximum; the rest stay in their donor, short. A ship that moves has its crew's squadron number changed to the host's.
## A donor left with no ship is kept as an idle record with no members (nothing removes a squadron record today); the event
## "squadron_merged" is filed for each donor that gave ships. The host keeps its goal, stances and formation.
static func _merge(w: World, o: Dictionary) -> String:
	var host: Squad = w.squads.get(int(o["target"]))
	if host == null:
		return OrderKinds.TEXT_GONE_SQUAD
	for sid in o["subjects"]:
		var donor: Squad = w.squads.get(int(sid))
		if donor == null:
			return OrderKinds.TEXT_GONE_SQUAD
		var keep: Array[int] = []
		var moved := 0
		for uid: int in donor.member_uids:
			if host.member_uids.size() < host.max_members:
				host.member_uids.append(uid)
				var ship: Variant = w.by_uid.get(uid)
				if ship != null and is_instance_valid(ship) and (ship as Ship).profile != null:
					(ship as Ship).profile.squad_id = host.id
				moved += 1
			else:
				keep.append(uid)
		donor.member_uids = keep
		# Ships from far away move the squadron's centre at once: the chase of a person's Attack starts its notes anew, or
		# the jump would read as ships flown past the limit (SquadronThink._person_chase_over()).
		if moved > 0:
			host.engine.erase("chase_tick")
		if keep.is_empty():
			donor.order = {}
			donor.goal = {}
			donor.state = 0
		if moved > 0 and w.events_rts != null:
			w.events_rts.push({"kind": "squadron_merged", "team": host.team, "uid": 0, "data": {"squad": host.id, "donor": donor.id, "moved": moved}})
	return ""


## The distance from the leader to unit `u` for the 3,200 rule: from the unit's hull for a
## mothership, else between the centres.
static func _reach(leader: Ship, u: Unit) -> float:
	if u is Mothership:
		return (u as Mothership).hull_dist(leader.global_position)
	return leader.global_position.distance_to(u.global_position)


## Is unit `u` something team `team` may guard: a friendly ship of a corvette's size or more, or
## the team's own mothership?
static func is_ward(u: Unit, team: int) -> bool:
	if u == null or not u.alive or u.team != team:
		return false
	if u is Mothership:
		return true
	return u is Ship and u.size_class >= Rules.SIZE_MEDIUM


# --- carrying out ---------------------------------------------------------------------------------

## Carry out wing order `o` (the queue calls it at the start of the next tick, after check()).
## Returns "" or the refusal text; a repeat of the wing's last order within 30 ticks is refused
## "Same order again" (code duplicate), which is logged and never shown.
static func handle(w: World, o: Dictionary) -> String:
	var subjects: Array = o.get("subjects", [])
	if not subjects.is_empty() and is_bought(w.squads.get(int(subjects[0]))):
		return _handle_bought(w, o)
	var lead := wing_of(w, o)
	if lead == null:
		return OrderKinds.TEXT_GONE_SQUAD
	var kind := str(o["kind"])
	var key := dedup_key(o)
	var apply_tick := int(o["apply_tick"])
	if SquadEngine.is_duplicate(lead.engine, kind, key, apply_tick):
		return OrderKinds.TEXT_DUPLICATE
	SquadEngine.note_order(lead.engine, kind, key, apply_tick)
	var settings: Dictionary = o["settings"]
	var recs := Squads.wing_records(w, lead.wing_id)
	for rec: Squad in recs:
		match kind:
			OrderKinds.SET_FORMATION:
				rec.formation = int(settings["formation"])
			OrderKinds.SET_STANCE:
				if settings.has("fire"):
					rec.fire_stance = int(settings["fire"])
				if settings.has("move"):
					rec.move_stance = int(settings["move"])
			_:
				rec.order = {"kind": kind, "target_kind": str(o["target_kind"]), "target": o["target"], "tick": apply_tick, "settings": settings.duplicate()}
				rec.move_stance = 0 if kind == OrderKinds.HOLD else 1
	if kind == OrderKinds.MOVE:
		lead.engine["regroup_t"] = w.tick_count
		# Nobody counts as in its place until its own next think says so.
		for rec: Squad in recs:
			rec.engine["in_slot"] = false
	if kind != OrderKinds.SET_FORMATION and kind != OrderKinds.SET_STANCE:
		# A new standing order clears the old order's private notes.
		lead.engine.erase("attack_hidden")
		lead.engine.erase("guard_idle")
	return ""


## What makes two orders "the same order" for the repeat window: the target, the role of an
## ESCORT, the value of a formation or stance order.
static func dedup_key(o: Dictionary) -> String:
	var settings: Dictionary = o.get("settings", {})
	match str(o["kind"]):
		OrderKinds.SET_FORMATION:
			return "f%d" % int(settings.get("formation", -1))
		OrderKinds.SET_STANCE:
			return "s%d/%d" % [int(settings.get("fire", -1)), int(settings.get("move", -1))]
		OrderKinds.ESCORT:
			return "%s/%s" % [str(o["target"]), str(settings.get("role", "follow"))]
	return str(o["target"])


# --- what the mouse is on ------------------------------------------------------------------------

## The tap's pick from two lists of candidates, each entry a Dictionary {uid, d}: `d` the distance
## from the reticle (for a mothership, from its hull). The nearest enemy within PICK_ENEMY_RADIUS
## gives {"kind": "attack", "uid"}; else the nearest big friendly ship within PICK_BIG_RADIUS gives
## {"kind": "guard", "uid"}; else {"kind": "none", "uid": 0}.
static func pick_from(enemies: Array, bigs: Array) -> Dictionary:
	var e := _nearest(enemies, PICK_ENEMY_RADIUS)
	if e >= 0:
		return {"kind": "attack", "uid": int((enemies[e] as Dictionary)["uid"])}
	var b := _nearest(bigs, PICK_BIG_RADIUS)
	if b >= 0:
		return {"kind": "guard", "uid": int((bigs[b] as Dictionary)["uid"])}
	return {"kind": "none", "uid": 0}


## The index of the entry of `list` with the smallest `d` that is within `radius` (the first one
## on a tie, so the stored order decides), or -1.
static func _nearest(list: Array, radius: float) -> int:
	var best := -1
	var best_d := radius
	for i in list.size():
		var d := float((list[i] as Dictionary)["d"])
		if d <= radius and (best < 0 or d < best_d):
			best_d = d
			best = i
	return best


## What team `team` has under the reticle at world point `aim`: the two candidate lists of
## pick_from() read from the world (an enemy unit our team can see, nearest first; a friendly ship
## of a corvette's size or more that is not `leader`, or our mothership). The units come from the
## spatial hash; a mothership is measured to its hull.
## A unit that died since the hash was filled may be freed but still stand in it, so each entry is checked before it is read.
static func candidates_at(w: World, team: int, aim: Vector2, leader: Ship) -> Dictionary:
	var enemies: Array = []
	var bigs: Array = []
	var seen: Array = []
	for uv: Variant in w.unit_hash.query(aim, PICK_BIG_RADIUS, seen):
		if uv == null or not is_instance_valid(uv):
			continue
		var u := uv as Unit
		if not u.alive:
			continue
		var d := aim.distance_to(u.global_position)
		if u.team == Rules.enemy_of(team):
			if d <= PICK_ENEMY_RADIUS and u.visible_to(team):
				enemies.append({"uid": u.uid, "d": d})
		elif u.team == team and u != leader and u is Ship and u.size_class >= Rules.SIZE_MEDIUM and d <= PICK_BIG_RADIUS:
			bigs.append({"uid": u.uid, "d": d})
	for t in 2:
		var ms := w.mothership(t)
		if ms == null or not ms.alive:
			continue
		var md := ms.hull_dist(aim)
		if t == team and md <= PICK_BIG_RADIUS:
			bigs.append({"uid": ms.uid, "d": maxf(md, 0.0)})
		elif t != team and md <= PICK_ENEMY_RADIUS and ms.visible_to(team):
			enemies.append({"uid": ms.uid, "d": maxf(md, 0.0)})
	return {"enemies": enemies, "bigs": bigs}


## The tap's pick at `aim` for the wing of `pilot` (see pick_from()).
static func pick_under_reticle(w: World, team: int, aim: Vector2, leader: Ship = null) -> Dictionary:
	var c := candidates_at(w, team, aim, leader)
	return pick_from(c["enemies"], c["bigs"])


# --- the gestures -----------------------------------------------------------------------------------

## The result of a gesture that built an order: {"order": the record to submit, "text": ""}.
static func _built(o: Dictionary) -> Dictionary:
	return {"order": o, "text": ""}


## The result of a gesture that built nothing: {"order": {}, "text": why}.
static func _nothing(text: String) -> Dictionary:
	return {"order": {}, "text": text}


## The order record for `kind` from `pilot` to their wing, with `target_kind` and `target` and the
## settings; a wing that does not exist gives "You have no wingmen" instead.
static func _record(w: World, pilot: PilotProfile, kind: String, settings: Dictionary, target_kind: String, target: Variant) -> Dictionary:
	var lead := Squads.lead_record(w, pilot.team, pilot.slot)
	if lead == null or not Squads.wing_alive(w, lead.wing_id):
		return _nothing(TEXT_NO_WING)
	return _built(Order.make(kind, pilot.team, pilot.slot, true, settings, [lead.wing_id], target_kind, target))


## The pilot's ship, or null.
static func _ship_of(pilot: PilotProfile) -> Ship:
	var s: Variant = pilot.ship
	if s == null or not is_instance_valid(s) or not (s as Ship).alive:
		return null
	return s as Ship


## "Form on me" (`role` "follow") or "Cover me" (`role` "defend"): ESCORT on the leader's ship.
static func escort(w: World, pilot: PilotProfile, role: String) -> Dictionary:
	var ship := _ship_of(pilot)
	if ship == null:
		return _nothing(TEXT_NO_WING)
	return _record(w, pilot, OrderKinds.ESCORT, {"role": role}, "unit", ship.uid)


## "Attack my target": ATTACK on the enemy nearest the reticle `aim`, or "No target under the reticle".
static func attack(w: World, pilot: PilotProfile, aim: Vector2) -> Dictionary:
	var pick := pick_under_reticle(w, pilot.team, aim, _ship_of(pilot))
	if str(pick["kind"]) != "attack":
		return _nothing(TEXT_NO_TARGET)
	return _record(w, pilot, OrderKinds.ATTACK, {}, "unit", int(pick["uid"]))


## "Guard that ship": GUARD on our big ship (or the mothership) nearest the reticle `aim`, or "No
## big ship under the reticle". An enemy near the reticle does not stop it: the nearest big ship
## of ours counts.
static func guard(w: World, pilot: PilotProfile, aim: Vector2) -> Dictionary:
	var c := candidates_at(w, pilot.team, aim, _ship_of(pilot))
	var pick := pick_from([], c["bigs"])
	if str(pick["kind"]) != "guard":
		return _nothing(TEXT_NO_BIG)
	return _record(w, pilot, OrderKinds.GUARD, {}, "unit", int(pick["uid"]))


## "Hold here": HOLD at the leader's position (whole numbers) with the leader's heading in whole degrees.
static func hold(w: World, pilot: PilotProfile) -> Dictionary:
	var ship := _ship_of(pilot)
	if ship == null:
		return _nothing(TEXT_NO_WING)
	var heading := posmod(roundi(rad_to_deg(ship.rotation)), 360)
	return _record(w, pilot, OrderKinds.HOLD, {"heading": heading}, "point", Order.point(ship.global_position))


## "Regroup": MOVE to the leader (the target is the leader's ship uid).
static func regroup(w: World, pilot: PilotProfile) -> Dictionary:
	var ship := _ship_of(pilot)
	if ship == null:
		return _nothing(TEXT_NO_WING)
	return _record(w, pilot, OrderKinds.MOVE, {}, "unit", ship.uid)


## A formation chip: SET_FORMATION with the explicit value `formation`.
static func set_formation(w: World, pilot: PilotProfile, formation: int) -> Dictionary:
	return _record(w, pilot, OrderKinds.SET_FORMATION, {"formation": formation}, "none", 0)


## A fire chip: SET_STANCE with the explicit fire setting `fire`.
static func set_fire(w: World, pilot: PilotProfile, fire: int) -> Dictionary:
	return _record(w, pilot, OrderKinds.SET_STANCE, {"fire": fire}, "none", 0)


## The tap: ATTACK on an enemy within 300 of the reticle, else GUARD on a big ship of ours within
## 600, else "Form on me".
static func tap(w: World, pilot: PilotProfile, aim: Vector2) -> Dictionary:
	var pick := pick_under_reticle(w, pilot.team, aim, _ship_of(pilot))
	match str(pick["kind"]):
		"attack":
			return _record(w, pilot, OrderKinds.ATTACK, {}, "unit", int(pick["uid"]))
		"guard":
			return _record(w, pilot, OrderKinds.GUARD, {}, "unit", int(pick["uid"]))
	return escort(w, pilot, "follow")


## The next formation after the wing's current one, as an explicit SET_FORMATION (key preset B's
## "next formation": the key layer computes the value, no toggle reaches the record).
static func next_formation(w: World, pilot: PilotProfile) -> Dictionary:
	var lead := Squads.lead_record(w, pilot.team, pilot.slot)
	if lead == null:
		return _nothing(TEXT_NO_WING)
	return set_formation(w, pilot, Formations.next_formation(lead.formation))


## The next fire setting after the wing's current one, as an explicit SET_STANCE.
static func next_fire(w: World, pilot: PilotProfile) -> Dictionary:
	var lead := Squads.lead_record(w, pilot.team, pilot.slot)
	if lead == null:
		return _nothing(TEXT_NO_WING)
	return set_fire(w, pilot, Formations.next_fire(lead.fire_stance))


## The gesture named `name` ("tap", "follow", "cover", "attack", "guard", "hold", "regroup",
## "formation", "fire", "next_formation", "next_fire") for `pilot`; `arg` is the value of a
## formation or fire chip and `aim` the reticle. This is the one door the wheel, the tap and the
## key preset use. Returns {"order": record or {}, "text": why not}.
static func gesture(w: World, pilot: PilotProfile, name: String, arg: int = 0, aim: Vector2 = Vector2.ZERO) -> Dictionary:
	match name:
		"tap":
			return tap(w, pilot, aim)
		"follow":
			return escort(w, pilot, "follow")
		"cover":
			return escort(w, pilot, "defend")
		"attack":
			return attack(w, pilot, aim)
		"guard":
			return guard(w, pilot, aim)
		"hold":
			return hold(w, pilot)
		"regroup":
			return regroup(w, pilot)
		"formation":
			return set_formation(w, pilot, arg)
		"fire":
			return set_fire(w, pilot, arg)
		"next_formation":
			return next_formation(w, pilot)
		"next_fire":
			return next_fire(w, pilot)
	return _nothing(OrderKinds.TEXT_VALUE)


## Give a gesture's order to the order queue. Returns {"submitted": true, "text": ""} when the queue
## took it, {"submitted": true, "text": why} when the queue refused it at once (its event is filed;
## the screen shows `text`), and {"submitted": false, "text": why} when no order could be built
## (nothing under the reticle; the screen shows `text`, nothing is logged).
static func send(w: World, g: Dictionary) -> Dictionary:
	if (g["order"] as Dictionary).is_empty():
		return {"submitted": false, "text": str(g["text"])}
	return {"submitted": true, "text": w.orders.submit(g["order"])}


# --- the words ------------------------------------------------------------------------------------------

## The name of unit `u` for a pop-up: a pilot's callsign, else a ship's short hull name, else the
## kind of unit.
static func unit_name(u: Unit) -> String:
	if u == null:
		return "target"
	if u is Mothership:
		return "the mothership"
	if u.display_name != "":
		return Rules.display_label(u.display_name)
	if u is Ship:
		return Formations.short_hull((u as Ship).hull_id)
	return str(Unit.KIND_NAMES[u.kind]).capitalize()


## The pop-up that confirms a wing order that was carried out: "Wing: forming on you", "Wing: covering
## you", "Wing: attacking <name>", "Wing: guarding <name>", "Wing: holding here", "Wing: regrouping",
## "Wing: <Wedge> formation", "Wing: fire at will" (or return fire, hold fire). It reads the wing's
## lead record (`squad_id` is the wing's id), so it says what the record says.
static func confirm_text(w: World, kind: String, squad_id: int) -> String:
	var lead: Squad = w.squads.get(squad_id)
	if lead == null:
		return ""
	match kind:
		OrderKinds.ESCORT:
			var role := str((lead.order.get("settings", {}) as Dictionary).get("role", "follow"))
			return "Wing: covering you" if role == "defend" else "Wing: forming on you"
		OrderKinds.ATTACK:
			return "Wing: attacking %s" % unit_name(w.orders.unit_by_uid(int(lead.order.get("target", 0))))
		OrderKinds.GUARD:
			return "Wing: guarding %s" % unit_name(w.orders.unit_by_uid(int(lead.order.get("target", 0))))
		OrderKinds.HOLD:
			return "Wing: holding here"
		OrderKinds.MOVE:
			return "Wing: regrouping"
		OrderKinds.SET_FORMATION:
			return "Wing: %s formation" % Formations.formation_name(lead.formation)
		OrderKinds.SET_STANCE:
			return "Wing: %s" % str(Formations.FIRE_TOASTS[clampi(lead.fire_stance, 0, 2)])
	return ""


## The pop-up for an order refused by its reason `code` when it was carried out (the screen that
## submitted it shows its own refusal text at once). "" for a code that is not shown (a repeat).
static func refusal_text(code: String) -> String:
	match code:
		"gone":
			return TEXT_NOT_SEEN
		"place":
			return TEXT_FAR
		"value":
			return OrderKinds.TEXT_VALUE
		"seat":
			return OrderKinds.TEXT_SEAT
		"late":
			return OrderKinds.TEXT_LATE
	return ""
