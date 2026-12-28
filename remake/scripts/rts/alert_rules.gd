class_name AlertRules
extends RefCounted
## WHAT THIS IS: the rules that raise the alerts the match's own events do not raise: a bought squadron or a
## structure of ours takes damage, a squadron loses its last ship, a ship leaves the yard. Together with what
## RtsEvents already files (the mothership under attack, a ship, turret or post lost, a refusal, research and
## module done, the fleet cap full) these are the kinds of the alert list that the alert feed shows.
##
## HOW IT WORKS: a screen-side reader. The alert feed owns one AlertRules and calls poll() a few times a second.
## poll() READS the match (the units' damage stamps, the squadron records, the event stream from its own cursor)
## and writes only to the team's AlertList (World.alerts[team]): it files no record in the event stream,
## issues no order, draws no random number and changes nothing the simulation reads. Eight rules:
##   squadron_under_attack: a ship of a bought squadron (kind "squadron" or "ship") took hull damage since the last
##     poll; the place is the middle of the squadron's ships. (The list merges by 2,000-unit cell.)
##   structure_under_attack: a turret, defense post, repair bay or ward of ours took hull damage since the last poll.
##   squadron_lost: the event stream's "ship_lost" of a crew ship says which squadron it was in; when that record has
##     no ship left, the squadron is lost, and its live "under attack" rows in that cell give way to the "lost" row.
##   build_done: arrivals.gd files "ship_built" (not a kind of the list); the rule files it as "build_done".
##   ship_under_fire (RT7, "Under Fire!"): the human's own ship (`watch`, which the feed sets before each poll: null while the
##     Admiral is docked or the ship is dead) took a hull hit since the last poll (_was_hit, so a shield hit does not count);
##     the place is the ship's, so J reaches it. A wingman, a turret and a squadron never raise it.
##   siege_empty: the human Admiral's own siege goes to a place seen empty (the pilots' test, TeamState.known_ems
##     "lost"; they fly on, PilotGoals): once for each siege. The place is where the mothership was known.
##   squadron_breach (damage_model "on" for this team): a bought squadron has a holed ship. One row a squadron, with the
##     seconds until that ship is lost if nobody helps ("Breach"), or until its own crew shuts the one hole in time
##     ("Sealing"). Unlike the others it is rewritten at every poll and taken out when the hole is shut or the ship is
##     docked or lost.
##   drone_wait: a mining drone of a human Admiral begins to wait at a dry field (MiningDrone.waits()): one row and one
##     short sound for the field, none again until it has held one drone's load (DRY_OVER) since; and the list lets one
##     field sound at most once in three minutes (the kind's "gap"), the row coming all the same.
## ANY_DAMAGE true makes shield hits count too (the design says hull damage; a shielded squadron is attacked sooner).
## Times are World ticks, never seconds, so a pause stops alert lifetimes; poll() in a pause finds nothing new.
##
## attacked() names the squadrons whose squadron_under_attack alert is still alive (the army row's attacked frame).
##
## WHO USES IT: AlertFeed (poll, attacked); tests/alert_feed_check.gd.

## Count a hit on the shield as an attack too (false: only hull damage, as the design says).
const ANY_DAMAGE := false
## The priority of a "Sealing" row (DRAFT): below the alarms, so that a crew at work never hides "Squadron under
## attack", and no danger ring on the minimap. A "Breach" row keeps the kind's own.
const SEALING_PRIORITY := 5

## The team whose alerts are raised.
var team := 0
## The world.
var world: World
## The match time (seconds) of the last poll: damage stamped after it is new.
var _last_time := 0.0
## The event stream's cursor (the next record this rule has not read).
var _cursor := 0
## The squadrons already reported lost (a squadron whose ships die in one tick is lost once): id -> true.
var _lost := {}
## The alert each attacked squadron was raised or merged into: squadron id -> that alert of the list (attacked()).
var _hit := {}
## The alert the last _raise() got from the list ({} when the list took nothing).
var _last_alert := {}
## The ship whose hull hits raise "Under Fire!": the human's own ship, set by the feed before each poll (null for none).
var watch: Ship = null
## The siege (its TeamState.siege_t) siege_empty was last raised for.
var _siege_told := -1.0
## The holed squadrons that have a row: squadron id -> {"alert", and of the last poll "uid", "open" and "seal_work"}.
var _holed := {}
## Does the next poll() look at the holed ships? The feed sets it on every other beat (twice a second is enough for a
## number in whole seconds); anyone else who polls looks every time.
var breaches_due := true
## Set by poll() when a dry field's row is to be heard now; AlertFeed plays the sound and clears it.
var dry_sound := false
## A dry spell of a field is over once it holds this much ore again (one drone's load).
const DRY_OVER := 300.0
## The dry fields the Admiral has been told of: field id -> {"alert": its row, "sounded": has its sound been played}.
var _dry := {}


## Read from now on: nothing that already happened raises an alert.
func setup(w: World, t: int) -> void:
	world = w
	team = t
	_last_time = w.time
	if w.events_rts != null:
		_cursor = w.events_rts.next_index(t)


## One look at the match. Returns how many alerts it raised or merged.
func poll() -> int:
	if world == null or world.alerts[team] == null:
		return 0
	var n := 0
	n += _read_events()
	n += _damage()
	n += _ship_fire()
	n += _empty_siege()
	if breaches_due:
		n += _breaches()
	n += _dry_fields()
	_last_time = world.time
	return n


## Read the new records of the team's stream: ship_built becomes build_done, a crew ship lost may end a squadron.
func _read_events() -> int:
	if world.events_rts == null:
		return 0
	var n := 0
	var recs := world.events_rts.read_from(team, _cursor)
	_cursor = world.events_rts.next_index(team)
	for rec: Dictionary in recs:
		match str(rec["kind"]):
			"ship_built":
				n += _raise("build_done", rec["pos"], int(rec["uid"]), {}, int(rec["tick"]))
			"ship_lost":
				var id := int((rec["data"] as Dictionary).get("squad", 0))
				var squad := world.squads.get(id) as Squad
				if squad != null and _is_bought(squad) and squad.member_uids.is_empty() and squad.aboard == 0 and not _lost.has(id):
					_lost[id] = true
					var list: AlertList = world.alerts[team]
					list.drop_in_cell("squadron_under_attack", rec["pos"])
					n += _raise("squadron_lost", rec["pos"], id, {"squad": id}, int(rec["tick"]))
	return n


## Raise the damage alerts for what was hit since the last poll.
func _damage() -> int:
	var n := 0
	for squad: Squad in world.squads.values():
		if squad.team != team or not _is_bought(squad):
			continue
		var hit := false
		var sum := Vector2.ZERO
		var count := 0
		for uid: int in squad.member_uids:
			var u: Variant = world.by_uid.get(uid)
			if u == null or not is_instance_valid(u) or not (u as Unit).alive:
				continue
			var unit := u as Unit
			sum += unit.global_position
			count += 1
			hit = hit or _was_hit(unit)
		if hit and count > 0:
			var got := _raise("squadron_under_attack", RtsEvents.point_of(sum / float(count)), squad.id, {"squad": squad.id}, world.tick_count)
			n += got
			if got > 0:
				_hit[squad.id] = _last_alert
	for list: Array in [world.turrets, world.posts, world.bays, world.wards]:
		for s: Variant in list:
			if s == null or not is_instance_valid(s):
				continue
			var unit := s as Unit
			if unit.team == team and unit.alive and _was_hit(unit):
				n += _raise("structure_under_attack", RtsEvents.point_of(unit.global_position), unit.uid, {}, world.tick_count)
	return n


## "Under Fire!": 1 when the watched ship (the human's) is alive and took a hull hit since the last poll (a second hit while the
## row lives merges into it: the list keeps its text without a count).
func _ship_fire() -> int:
	if watch == null or not is_instance_valid(watch) or not watch.alive or not _was_hit(watch):
		return 0
	return _raise("ship_under_fire", RtsEvents.point_of(watch.global_position), watch.uid, {}, world.tick_count)


## siege_empty: 1 the first time a siege a person declared is found going to an empty place. A waypoint away from the
## enemy mothership ends the siege (AdmiralCommand.set_waypoint); a computer's or the deputy's the pilots drop. Once the
## siege is over or the mothership is found again the row is taken out at once, before its time runs out.
func _empty_siege() -> int:
	var ts := world.teams[team]
	var ems := ts.known_ems()
	if ts.siege_phase != "assault" or not bool(ems["lost"]):
		# (A point that is no point: the kind's row without a place, which is the key of a "team" kind.)
		(world.alerts[team] as AlertList).drop_in_cell("siege_empty", null)
		return 0
	if ts.admiral != "human" or ts.siege_by != "human" or ts.siege_t == _siege_told:
		return 0
	_siege_told = ts.siege_t
	return _raise("siege_empty", RtsEvents.point_of(ems["pos"] as Vector2), 0, {}, world.tick_count)


## The bought squadrons with a breach: one row each, rewritten at every poll and taken out when the last hole is shut or
## the ship is docked or lost. Returns how many rows it raised.
func _breaches() -> int:
	var on := Game.variant_for(team, "damage_model") == "on"
	if not on and _holed.is_empty():
		return 0
	var list: AlertList = world.alerts[team]
	var n := 0
	var seen := {}
	for squad: Squad in world.squads.values():
		if not on or squad.team != team or not _is_bought(squad):
			continue
		var worst := _worst_breach(squad)
		if not worst.is_empty():
			seen[squad.id] = true
			n += _show_breach(list, squad, worst)
	for id: int in _holed.keys():
		if not seen.has(id):
			list.drop(_holed[id]["alert"])
			_holed.erase(id)
	return n


## "Dry: <field>", with "A drone waits - <field> is dry" (or "Drones wait - ...") in its tip: raised, with its sound, when
## the first of the team's drones waits at a dry field; the row lives its normal time. A sound the list held back is asked
## for again at later polls while the row lives. The dry spell is over once the field holds DRY_OVER ore again, read only
## while a drone of ours is there (waiting, mining or hauling from it); until then there is no second row and no second
## sound. Returns how many rows it raised.
func _dry_fields() -> int:
	var waiting := {}
	var there := {}
	for d: MiningDrone in world.mining_drones:
		if d.team != team or not d.alive:
			continue
		if d.waits():
			waiting[d.node_id] = int(waiting.get(d.node_id, 0)) + 1
			there[d.node_id] = true
		elif d.state == "mine" or d.state == "home":
			there[d.node_id] = true
	var list: AlertList = world.alerts[team]
	for id: String in _dry.keys():
		if there.has(id) and world.node_by_id(id).total_ore() >= DRY_OVER:
			_dry.erase(id)
	var made := 0
	for id: String in waiting:
		var n := world.node_by_id(id)
		var field := Rules.display_label(n.node_name)
		var whole := ("A drone waits - %s is dry" if int(waiting[id]) == 1 else "Drones wait - %s is dry") % field
		if not _dry.has(id):
			if _raise("drone_wait", RtsEvents.point_of(n.global_position), 0, {"merge": id, "note": "Dry: %s" % field, "tip": whole}, world.tick_count) == 0:
				continue
			made += 1
			_dry[id] = {"alert": _last_alert, "sounded": false}
		_dry[id]["alert"]["tip"] = whole
	for id: String in _dry:
		var row: Dictionary = _dry[id]["alert"]
		if not _dry[id]["sounded"] and int(row["expires"]) > world.tick_count and (row["voice"] or list.ask_voice(row, world.tick_count)):
			_dry[id]["sounded"] = true
			dry_sound = true
	return made


## The holed ship of `squad` with the least time: {"ship", "ticks", "sealing", "order"}, {} for none.
func _worst_breach(squad: Squad) -> Dictionary:
	var out := {}
	for uid: int in squad.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u == null or not is_instance_valid(u) or not (u as Unit).alive:
			continue
		var ship := u as Ship
		if ship == null or HurtRule.holes(ship) == 0:
			continue
		var ticks := _seal_ticks(squad, ship)
		var sealing := ticks >= 0
		if not sealing:
			ticks = HurtRule.until(ship, 0)
		var order := ticks * 1024 + squad.id % 1024
		if out.is_empty() or order < int(out["order"]):
			out = {"ship": ship, "ticks": ticks, "sealing": sealing, "order": order}
	return out


## The ticks until the crew of `ship` has shut its one hole by itself, on the squadron's own turns, or -1 when that will
## not happen in time: two holes, no crew's seal (SquadronThink.crew_seals()), or the crew falls under the share that may
## repair first. A drone's help only makes it shorter.
func _seal_ticks(squad: Squad, ship: Ship) -> int:
	if HurtRule.holes(ship) != 1 or not SquadronThink.crew_seals(squad, ship):
		return -1
	var rate := SquadronThink.seal_rate(squad.team)
	var work: int = ship.repair.seal_work
	var turns := (int(RepairData.SEAL_S[3]) * 60 * 100 - work + rate - 1) / rate
	var every := SquadronRules.THINK_EVERY
	var ticks := posmod(squad.id - world.tick_count - 1, every) + 1 + (turns - 1) * every
	# (A turn comes before that tick's drain.)
	return ticks if ticks <= HurtRule.until(ship, CrewData.REPAIR_STOP_PCT) + 1 else -1


## Raise or rewrite the row of `squad` from `worst` (_worst_breach()). Returns 1 when a new row was raised.
func _show_breach(list: AlertList, squad: Squad, worst: Dictionary) -> int:
	var ship: Ship = worst["ship"]
	var held: Dictionary = _holed.get(squad.id, {})
	# A new alert, so that a row the player clicked away shows again: for a new hole, and when the crew no longer has it in
	# hand ("Sealing" turns to "Breach").
	var lost_grip: bool = not held.is_empty() and bool(held["alert"]["sealing"]) and not bool(worst["sealing"])
	if not held.is_empty() and (lost_grip or _new_hole(held, ship) or int(held["alert"]["expires"]) <= world.tick_count):
		list.drop(held["alert"])
		held = {}
	var at := RtsEvents.point_of(ship.global_position)
	var n := 0
	var alert: Dictionary
	if held.is_empty():
		n = _raise("squadron_breach", at, squad.id, {"squad": squad.id}, world.tick_count)
		if n == 0:
			_holed.erase(squad.id)
			return 0
		alert = _last_alert
	else:
		alert = held["alert"]
	alert.merge({"squad": squad.id, "hull": squad.hull_id, "pos": at, "ticks": worst["ticks"], "sealing": worst["sealing"], "order": worst["order"]}, true)
	var row: Dictionary = AlertList.KINDS["squadron_breach"]
	alert["priority"] = SEALING_PRIORITY if worst["sealing"] else int(row["priority"])
	alert["expires"] = world.tick_count + int(row["life"])
	var work: int = 0 if ship.repair == null else ship.repair.seal_work
	_holed[squad.id] = {"alert": alert, "uid": ship.uid, "open": ship.air_crew.open.duplicate(), "seal_work": work}
	return n


## Has the one hole of the last poll been shut, so that what is open now is a new one? It is shut now, or it was sealed
## and hit again, which only the seal's lower work shows.
func _new_hole(held: Dictionary, ship: Ship) -> bool:
	var open: PackedInt32Array = held["open"]
	if int(held["uid"]) != ship.uid or open.size() != 1:
		return false
	return not ship.air_crew.is_open(open[0]) or (ship.repair != null and ship.repair.seal_work < int(held["seal_work"]))


## Did `u` take a hit since the last poll (a hull hit, or any hit with ANY_DAMAGE)?
func _was_hit(u: Unit) -> bool:
	var stamp := u.last_damage_time if ANY_DAMAGE else u.last_hull_damage_time
	return stamp > _last_time


## Is `squad` one the Admiral bought (a squadron or one big ship, not a wingman)?
func _is_bought(squad: Squad) -> bool:
	return squad.kind == "squadron" or squad.kind == "ship"


## File one alert of `kind` into the team's list; 1 when the list took it.
func _raise(kind: String, pos: Variant, uid: int, data: Dictionary, tick: int) -> int:
	var list: AlertList = world.alerts[team]
	var got := list.on_event({"tick": tick, "kind": kind, "team": team, "pos": pos, "uid": uid, "data": data}, tick)
	_last_alert = got
	return 0 if got.is_empty() else 1


## The squadrons under attack at `tick`, lowest id first: the ones whose squadron_under_attack alert is still alive in the
## list (an alert that ran out, or gave way to "Squadron lost", frees its squadrons). It reads the list and writes only
## this rule's own notes.
func attacked(tick: int) -> Array[int]:
	var out: Array[int] = []
	if world == null or world.alerts[team] == null or _hit.is_empty():
		return out
	var live: Array = (world.alerts[team] as AlertList).live(tick)
	for id: int in _hit.keys():
		var alive := false
		for a: Dictionary in live:
			if is_same(a, _hit[id]):
				alive = true
				break
		if alive and world.squads.has(id):
			out.append(id)
		else:
			_hit.erase(id)
	out.sort()
	return out
