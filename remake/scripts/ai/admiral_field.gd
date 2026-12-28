class_name AdmiralField
extends RefCounted
## WHAT THIS IS: the part of the computer admiral that takes the field. The
## admiral has a seat of its own (a pilot record, role "admiral", see
## Rules.ADMIRAL_SEAT) and a pilot brain (PilotAI), just like a human
## admiral who launches a ship from the hangar. Most of the match it stays
## on the bridge. It flies a "field trip" in two cases:
##   - "defend": the mothership is under attack (TeamState.defending(), the
##     same alarm that calls every pilot home);
##   - "pilots_down": 2 or more of the team's pilots are dead and waiting to
##     respawn (MIN_DOWN), so the admiral fills in for them on their lane.
## When neither is true any more, it flies home and docks on the bridge.
##
## HOW IT WORKS: AdmiralAI calls update() once a second at the end of its
## think, so the admiral keeps managing the team (money, research, waypoint,
## sieges) while the ship is out. update() looks at the admiral's seat:
##   - docked and a trigger is on (and the last trip ended at least COOLDOWN
##     seconds ago): shop with the seat's own credits (PilotShopping), launch,
##     and open a new trip;
##   - flying, on a trip, the trigger is over and the trip has lasted at
##     least MIN_TRIP seconds: recall the ship (PilotAI.recalled), which then
##     flies to the mothership and docks by itself. If the trigger comes back
##     before it docks, the recall is cancelled;
##   - docked while on a trip: the trip ends ("docked"), unless a trigger is
##     still on (a damaged ship that went home to repair): then it launches
##     again and the same trip goes on (`resupplies` counts these);
##   - dead: the trip ends ("destroyed").
## The mothership's fall-back comes first (chair_needed()): while the
## mothership is under half hull and far from home, only a docked admiral can
## order it back (AdmiralCommand.move_blocker()). Then the admiral does not
## launch, and a ship in the field is recalled at once, whatever the trigger
## and the age of the trip. The order goes out in the think after the seat is
## back in the chair (a docked or destroyed admiral is in it at once).
## Every trip is written to `trips` (start, end, reason, how it ended),
## announced on Events.admiral_field and printed as ONE line when it ends,
##   FIELD_TRIP t=<start s> team=<0|1> reason=<...> dur=<s> result=<...> hull=<id> resupplies=<n>
## where result is "docked", "destroyed", "handed_back" (the human took the ship back in the middle of a trip they were away from:
## see THE TAKEOVER) or "match_end" (the match, or the
## test run, ended while the ship was out: World.end_field_trips()). The
## cloud logs can be counted with these lines. The two team news lines
## go to the admiral's own team.
##
## THE TAKEOVER (a deputy's field only): when the human goes away with their own ship already flying, there is no launch to make, so
## Deputy asks take_over() for the ship instead. It makes the seat's brain if there is none (or reuses it, giving it a fresh plan from
## where the ship is, with `recalled` false and no home reason), and opens a trip at once from where the ship is. The trip's reason is
## the trigger that holds (defend, pilots_down), else the word "takeover"; with no trigger the field's own recall (above) flies the ship
## home after MIN_TRIP and docks it. The takeover is one `f` line (op "takeover", the reason, the lane to cover). When the human
## gives the ship back (their next input) Deputy calls end_handed_back(): the trip closes with the result word "handed_back" (an
## `f` line with the op "end"), and the ship is not recalled, since it is the human's again.
##
## THE WAIT AFTER A DESTROYED TRIP (a deputy's field only): the launch from docked has no test of how dangerous the field is, so a
## seat shot down at once is launched again after COOLDOWN, again and again. While the deputy may fly the seat (_deputy_may_fly(): the
## human away), the launch from docked therefore also waits RELAUNCH_WAIT_S seconds after the last trip that ended "destroyed"
## (`last_destroyed_at`, set in _end). A computer team's field (`deputy_seat` false) and a computer-only match never wait. The same
## wait covers the launches of a docked-away seat. The mid-trip repair launch is not touched.
##
## THE EDGE CASES (all tested in tests/seats_probe.gd):
##   - The ship is destroyed: MatchRules.on_pilot_died() puts the admiral back
##     in the chair at once (TeamState.admiral_docked), so every order works
##     again, including moving the mothership. AdmiralAI never stops thinking,
##     so nothing is missed. The trip ends "destroyed" at the next think and
##     COOLDOWN starts. When the seat has respawned (it waits like any pilot)
##     it may launch for a new trip if a trigger is still on.
##   - The trigger ends in the middle of a fight: the recall comes after
##     MIN_TRIP seconds whatever the ship is doing. PilotGoals.think_home()
##     shoots only what is within 900 units on the way and flies on; a hurt
##     ship retreats home the same way (PilotAI keeps `recalled` through a
##     retreat). If the mothership cannot take it (systems failure), the ship
##     waits at the bow, and the trip stays open.
##   - The trigger comes back while the ship is on its way home: the recall is
##     cancelled and the ship goes back to its lane. A ship that is retreating
##     (hurt on the way home) keeps retreating until its hull is back to 85%.
##   - Decisions per minute: the admiral's thinking, spending and orders are
##     the same whether the ship is out or not. Only moving the mothership
##     needs the admiral docked (AdmiralCommand.move_blocker()), exactly as
##     for a human admiral; AdmiralMothershipMover then does not try (and
##     does not use up its 2-minute timer).
##   - A human and the computer never share an admiral seat: the seat is
##     chosen at the start and locked. A team with a human admiral has an
##     AdmiralAI only as the deputy's hands (Deputy), and its field (`deputy_seat`)
##     flies the human's own seat only while the human is away: it makes the
##     seat's brain at its first launch, spends none of the seat's credits (the hull
##     the seat picked, else the free scout), never counts the chair as needed and
##     is recalled home when the human is back. A human pilot's seat is never
##     launched by this part.
##
## RANDOM NUMBERS: none of its choices uses a random number. The trigger, the
## lane to cover, and when to launch or recall depend only on the match state
## and clock (World.time). The only random draws near it are the ones the
## game's normal launch makes (World.launch, through the game's one shared
## random sequence, seeded by --seed) and PilotAI's creation at the start of
## the match; no real-world clock is read.
##
## WHO USES IT: AdmiralAI makes one (AdmiralAI.field) and calls update(). Deputy calls take_over() and end_handed_back()
## for the human's ship.
## Tests read `trips` and may set `force_reason` (tests/perf_probe.gd keeps
## the admiral in space for its worst-case runs; tests/seats_probe.gd).
## World.end_field_trips() closes a running trip at the end of a match.
## The option --no-admiral-field switches the trips off.
##
## THE MATCH LOG (F461): every decision made here that changes the match is
## written to the match log as an `f` line on its tick (_note(): "launch" with
## the reason and the lane to cover, "takeover" with the reason and the lane (the deputy took the human's flying ship over),
## "recall", "resume", "end" with how ("handed_back" among them), and
## "reason" for a further reason during a trip). A replay of the computer
## Admirals (--admiral-replay) does not think, so update() never runs there:
## OrderQueue.replay_ai() calls replay() with each logged line instead.

## This many dead pilots (waiting to respawn) call the admiral out.
const MIN_DOWN := AdmiralProfileData.TABLE["field_min_down"][0] / 1000.0
## A trip lasts at least this long (seconds) before the admiral is recalled,
## so that a trigger that flickers does not make it launch and dock again
## and again.
const MIN_TRIP := AdmiralProfileData.TABLE["field_min_trip_s"][0] / 1000.0
## After a trip ends the admiral waits this long (seconds) before it may
## launch for a new one.
const COOLDOWN := AdmiralProfileData.TABLE["field_cooldown_s"][0] / 1000.0
## A deputy's field (while the human is away) waits this long (seconds) after a trip that ended "destroyed" before it launches again
## (a feel value, the default: the designer sees it after play).
const RELAUNCH_WAIT_S: float = 60.0

## The game world (the admiral's seat, the team's pilots and the clock).
var world: World
## Our team: 0 = Aurelian, 1 = Cinder.
var team := 0
## The admiral's seat (World.admiral_profile[team]); null if there is none,
## and then update() does nothing.
var profile: PilotProfile
## The admiral's numbers (AdmiralProfile); the constants above are its standard values.
var prof: AdmiralProfile
## What our team knows (our own pilots and mothership exactly: TeamView).
var view: TeamView
## The pilot brain that flies the admiral's ship (World.pilot_ai).
var brain: PilotAI
## False with the option --no-admiral-field: the admiral never takes the
## field.
var enabled := true
## Tests only: a name here (for example "forced") makes the trigger always
## on, with that reason, and lets the admiral launch again at once after a
## trip. "" = the real triggers (see trigger()).
var force_reason := ""
## True while a field trip is running (from the launch until the admiral is
## docked again, dead, or the trip is closed).
var on_trip := false
## The running trip's record (an entry of `trips`); empty between trips.
var trip := {}
## Every trip so far, oldest first. Each entry is a Dictionary: "team",
## "start" (match time in seconds), "end" (match time, -1 while it runs),
## "reason" ("defend", "pilots_down", "takeover" or the forced name), "ended" ("" while it
## runs, then "docked", "destroyed", "handed_back" or "match_end"), "hull" (the hull id it
## flew), "resupplies" (how many times a damaged ship went home and out
## again) and "reasons" (every reason that held during the trip).
var trips: Array = []
## Match time (seconds) before which the admiral may not launch again.
var cooldown_until := 0.0
## Match time (seconds) at which the last trip that ended "destroyed" ended (a very early time before any); a deputy's field waits
## RELAUNCH_WAIT_S from it.
var last_destroyed_at: float = -1e9
## True for the field of a deputy's Admiral (Deputy._apply sets it): the Admiral's ship is the human's, so this field
## flies it only while the human is away, with a brain made at the first launch, never spends the seat's credits, and never
## counts the chair as needed (the deputy never moves the mothership).
var deputy_seat := false
## What the last jump was aimed at, in the log's words ("" = the last launch did not jump).
var jump_aim := ""


## Remember the world and our team, and find the admiral's seat and brain
## (WorldSetup made them just before the admiral). AdmiralAI makes this part
## once.
func _init(w: World, t: int, p: AdmiralProfile = null) -> void:
	world = w
	team = t
	prof = p if p != null else AdmiralProfile.for_team(t, Game.options)
	view = TeamView.of(w, t, prof)
	profile = w.admiral_profile[t]
	brain = w.pilot_ai.get(profile) if profile != null else null
	enabled = not Game.opt("no-admiral-field", false) and prof.on("field")


## The deputy of the match (set by Deputy.install), or null.
func _deputy() -> Deputy:
	return world.orders.deputy if world.orders != null else null


## May this field fly the human's Admiral seat now? Only a deputy's field, and only while the human is away.
func _deputy_may_fly() -> bool:
	if not deputy_seat:
		return false
	var dep := _deputy()
	return dep != null and dep.away


## Must a launch from docked still wait at match time `now`? Only a deputy's field while it may fly the human's seat, and only for
## RELAUNCH_WAIT_S after the last trip that ended "destroyed" (see THE WAIT AFTER A DESTROYED TRIP).
func _waits_after_destroyed(now: float) -> bool:
	return _deputy_may_fly() and now < last_destroyed_at + RELAUNCH_WAIT_S


## One look at the admiral's seat (see HOW IT WORKS). AdmiralAI calls it
## once a second, at the end of its think. `ts` is our team's shared state.
func update(ts: TeamState) -> void:
	if not enabled or profile == null:
		return
	# The human's seat has no brain: only a deputy's field, while the human is away, goes on (it makes the brain at its launch).
	if brain == null and not _deputy_may_fly():
		return
	# Step 1: which trigger is on right now ("" = none), and whether the
	# mothership needs the chair for its fall-back.
	var reason := trigger(ts)
	var now := world.time
	var chair := chair_needed()
	# Step 2: act by what the admiral's seat is doing.
	match profile.state:
		"flying":
			if on_trip:
				_while_flying(reason, now, chair)
		"docked":
			if on_trip:
				# Docked in the middle of a trip. With a trigger still on it
				# was a repair stop: out again (if it cannot launch, the trip
				# is over). Otherwise the trip is over.
				if reason != "" and not chair:
					_launch_step(reason)
				else:
					_note("end", "docked")
					_end("docked")
			elif reason != "" and not chair and (force_reason != "" or now >= cooldown_until) and not _waits_after_destroyed(now):
				var ms := view.own_ms()
				if ms != null and ms.alive:
					_launch_step(reason)
		"dead":
			if on_trip:
				_note("end", "destroyed")
				_end("destroyed")


## Try to launch, for `reason`, and book what came of it: a new trip, or (in
## the middle of a trip) one more resupply; a launch that fails in the middle of
## a trip ends it. update() calls it when it has decided to launch, and
## replay() for a logged "launch" line. `lane` is the lane to cover as the log
## has it ("" for none); null (a live match) lets _launch() work it out.
func _launch_step(reason: String, lane: Variant = null) -> void:
	var ok := _launch(lane)
	if lane == null:
		_note("launch", reason, brain.cover_lane if ok else "")
	if on_trip:
		if ok:
			trip["resupplies"] = int(trip["resupplies"]) + 1
		else:
			_end("docked")
	elif ok:
		_begin(reason)


## Write one decision to the match log (an `f` line, OrderQueue.record_field),
## so that a replay of the computer Admirals can make it again. Does nothing
## when no log is open.
func _note(op: String, a: String = "", b: String = "") -> void:
	if world.orders != null:
		world.orders.record_field(team, op, a, b)


## A replay of the computer Admirals (--admiral-replay) calls this for each
## `f` line of the match log, on the line's tick, in place of update(): the
## decision `op` ("launch", "takeover", "recall", "resume", "end" or "reason") is carried out as the
## log has it, with its words `a` and `b`. Nothing is decided here.
func replay(op: String, a: String, b: String) -> void:
	if not enabled or profile == null:
		return
	if brain == null and not _deputy_may_fly():
		return
	match op:
		"launch":
			_launch_step(a, b)
		"takeover":
			# The deputy takes the human's flying ship over, with the log's reason (a) and lane (b).
			var dep := _deputy()
			if dep != null:
				dep.replay_takeover(a, b)
		"recall":
			brain.recalled = true
			brain.home_reason = "recall"
		"resume":
			_resume()
		"end":
			_end(a)
		"reason":
			if on_trip and not (trip["reasons"] as Array).has(a):
				(trip["reasons"] as Array).append(a)


## Which reason the admiral should be in the field for right now: the forced
## name (tests), "defend" (the base is under attack), "pilots_down"
## (MIN_DOWN or more pilots are dead), or "" for none. "defend" comes first.
func trigger(ts: TeamState) -> String:
	if force_reason != "":
		return force_reason
	if ts.defending(world.time):
		return "defend"
	if pilots_down() >= prof.i("field_min_down"):
		return "pilots_down"
	return ""


## Does the mothership need the admiral in the chair right now? True while
## its fall-back is due (AdmiralMothershipMover.fallback_due(): under half
## hull and more than 2,000 from home) and the order needs a docked admiral.
## A weak admiral (test option) never moves the mothership, so it never does.
func chair_needed() -> bool:
	# A deputy never moves the mothership, so its field never needs the chair.
	if deputy_seat:
		return false
	if not prof.on("mover") or not bool(Rules.tune("mothership_move_needs_dock", true)):
		return false
	return AdmiralMothershipMover.fallback_due(world, team, prof)


## How many of our pilots are dead and waiting to respawn (the admiral's own
## seat does not count, and neither does an empty seat: a profile that is not the
## human's and has no pilot brain, as in a practice range that cleared the seat).
func pilots_down() -> int:
	var n := 0
	for p: PilotProfile in view.own_profiles():
		if p.role != "admiral" and p.state == "dead" and (p.is_human or world.pilot_ai.has(p)):
			n += 1
	return n


## The lane the admiral covers on a "pilots_down" trip: the lane of the first
## dead pilot (lowest seat number) who holds one; the mid lane if only the
## jungler is down.
func cover_lane() -> String:
	var best: PilotProfile = null
	for p: PilotProfile in view.own_profiles():
		if p.role != "admiral" and p.state == "dead" and (best == null or p.slot < best.slot):
			best = p
	if best != null and best.role in ["top", "mid", "bot"]:
		return best.role
	return "mid"


## Close the running trip because the match (or the test run) is ending while
## the ship is out: it ends with `result` ("match_end") and its line is
## printed. Does nothing when no trip is running. World.end_field_trips()
## calls it for both teams.
func close_open(result: String) -> void:
	_end(result)


# --- the trip -----------------------------------------------------------------------------

## The admiral's ship is flying on a trip. Recall it at once while the
## mothership needs the chair (`chair`). Otherwise, once the trigger is over
## and the trip has lasted MIN_TRIP, recall it; if a trigger comes back before
## it has docked, cancel the recall.
func _while_flying(reason: String, now: float, chair: bool) -> void:
	if reason != "" and not (trip["reasons"] as Array).has(reason):
		# Keep a list of every reason that held (the trip's "reasons").
		(trip["reasons"] as Array).append(reason)
		_note("reason", reason)
	if chair:
		if not brain.recalled:
			_note("recall")
			brain.recalled = true
			brain.home_reason = "recall"
	elif reason == "":
		if not brain.recalled and now - float(trip["start"]) >= prof.f("field_min_trip_s"):
			_note("recall")
			brain.recalled = true
			brain.home_reason = "recall"
	# (A captain flying home in an escape Scout, ShipWreck, is never sent back out.)
	elif brain.recalled and brain.home_reason != "escape":
		_note("resume")
		_resume()


## Cancel a recall: the ship goes back to work.
func _resume() -> void:
	# Back to work: the ship leaves the "home" state it was in. A ship that
	# is retreating (hurt on its way home) keeps its retreat, which ends at
	# 85% hull like every pilot's.
	brain.recalled = false
	brain.home_reason = ""
	if brain.state == "home":
		brain.state = "lane"


## Shop with the seat's own credits and launch the admiral's ship. Returns
## false if it could not launch (no mothership and no repair bay). A
## "pilots_down" trip sets the lane to cover; every other trip holds the mid
## lane (and the defend call sends the ship to the base anyway). A replay
## gives the lane the log has (`lane`, a String); null works it out.
func _launch(lane: Variant = null) -> bool:
	var ts := world.teams[team]
	# A deputy's field makes the human seat's brain now, at its first launch (never at match start: the brain draws a random number).
	if brain == null:
		if not _deputy_may_fly():
			return false
		brain = PilotAI.new(world, profile)
		world.pilot_ai[profile] = brain
	# Step 1: buy a hull the same way an AI pilot does at the hangar; with
	# the mothership offline, only a free scout. A deputy spends none of the human seat's credits: it flies the hull
	# the seat has picked, else the free scout.
	var ms := view.own_ms()
	if ms != null and ms.available() and not deputy_seat:
		brain.shopping.shop()
	if profile.hull_id == "":
		profile.buy_hull(Ships.FREE_HULL, ts)
	# Step 2: launch. A fresh ship starts a fresh plan, on the right lane. The deputy's ship gets the brain, not a PlayerController.
	var dep: Deputy = _deputy() if deputy_seat else null
	if dep != null:
		dep.flies_seat = true
	# The trip's lane is set first: a jump may aim at the front of it.
	if lane != null:
		brain.cover_lane = str(lane)
	else:
		brain.cover_lane = cover_lane() if trigger(ts) == "pilots_down" else ""
	if not _jump(ts):
		if world.launch(profile) == null:
			if dep != null:
				dep.flies_seat = false
			return false
	brain._reset_after_launch()
	return true


## The Admiral's own jump, chosen as a computer pilot chooses it (RedeployFeature.pick_site: it saves more than
## MIN_GAIN and no enemy the team sees is near the site), on a defend trip or while our siege runs. True when the
## spool started. Never for a deputy's flight of the human's ship. A siege place is worked out on the enemy
## mothership the team KNOWS (TeamView), for the hulls destination() sends to a siege: larger than a strike craft, or
## with the "siege" role. The log's words name what was aimed at.
func _jump(ts: TeamState) -> bool:
	jump_aim = ""
	if deputy_seat or not prof.on("field_jump") or not (trigger(ts) == "defend" or ts.siege_lane != ""):
		return false
	if not FeatureRegistry.active_for(world, team, "redeploy"):
		return false
	var dest := Vector2.INF
	var aim := "the front of the %s lane" % brain.goals.lane_id()
	if ts.siege_lane != "" and (Ships.size_of(profile.hull_id) != Rules.SIZE_SMALL or Ships.has_role(profile.hull_id, "siege")):
		dest = view.stage_point(ts.siege_lane) if ts.siege_phase == "gather" else view.assault_point(ts.siege_lane)
		aim = "the siege on the %s lane" % ts.siege_lane
	elif ts.defending(world.time) and ts.defend_point != Vector2.INF:
		aim = "the base alarm"
	var site := (world.features["redeploy"] as RedeployFeature).pick_site(brain, dest)
	if site == null or world.hyperspace_launch(profile, site) != "":
		return false
	jump_aim = aim
	var text := "jumps to %s for %s, saving at least %d units of flight" % [world.place_name(site.global_position), aim, int(RedeployFeature.MIN_GAIN)]
	print("FIELD_JUMP t=%.1f team=%d %s" % [world.time, team, text])
	AdmiralLog.of(world).note(team, "field.jump", text)
	return true


## The deputy takes the human's flying ship over (Deputy._try_takeover calls this; a deputy's field only, while the human is away): make
## the seat's brain if there is none, or reuse it with a fresh plan from where the ship is (recalled false, no home reason), and open a
## trip now. A trip left open by an earlier absence (its ship has docked since) is closed first ("docked"). A live takeover (`lane` null)
## picks the reason (the trigger that holds, else "takeover"), the lane to cover and writes the "takeover" line; a replay passes the
## log's `reason` and `lane`. Returns the brain, or null when this field cannot fly the seat.
func take_over(ts: TeamState, reason: String = "", lane: Variant = null) -> PilotAI:
	if not deputy_seat or not enabled or profile == null or not _deputy_may_fly():
		return null
	if on_trip:
		_note("end", "docked")
		_end("docked")
	if brain == null:
		brain = PilotAI.new(world, profile)
		world.pilot_ai[profile] = brain
	# A ship already in flight needs the fresh plan _reset_after_launch gives (state, targets, timers, path, recalled false) and no
	# home reason left from an earlier recall.
	brain._reset_after_launch()
	brain.home_reason = ""
	# (A seat in an escape Scout, ShipWreck, flies it home to dock.)
	if profile.ship != null and profile.ship.escape_craft:
		brain.recalled = true
		brain.state = "home"
		brain.home_reason = "escape"
	var why := reason
	if lane == null:
		why = trigger(ts)
		if why == "":
			why = "takeover"
		brain.cover_lane = cover_lane() if why == "pilots_down" else ""
		_note("takeover", why, brain.cover_lane)
	else:
		brain.cover_lane = str(lane)
	_begin(why)
	return brain


## The human took the ship back: close the running trip with the result word "handed_back" (an "end" line in the match log). The ship
## is not recalled. Does nothing when no trip is running.
func end_handed_back() -> void:
	if not on_trip:
		return
	_note("end", "handed_back")
	_end("handed_back")


## Open a new trip record for a launch that just worked (`reason` is why),
## announce it and tell the team.
func _begin(reason: String) -> void:
	on_trip = true
	trip = {"team": team, "start": world.time, "end": -1.0, "reason": reason, "ended": "",
		"hull": profile.hull_id, "resupplies": 0, "reasons": [reason]}
	trips.append(trip)
	Events.admiral_field.emit(team, true, reason)
	var why := "to defend the mothership" if reason == "defend" else ("to fill in for pilots who are down" if reason == "pilots_down" else "(%s)" % reason)
	Events.feed.emit("The %s admiral takes the field %s." % [Rules.TEAM_DISPLAY[team], why], "team", team)


## Close the running trip: it ended in the way `result` says ("docked",
## "destroyed", "handed_back" or "match_end"). Prints the trip's FIELD_TRIP line. A trip
## that ended by a landing or a loss starts the cooldown for the next launch.
func _end(result: String) -> void:
	if not on_trip:
		return
	on_trip = false
	if deputy_seat and _deputy() != null:
		_deputy().flies_seat = false
	trip["end"] = world.time
	trip["ended"] = result
	cooldown_until = world.time + prof.f("field_cooldown_s")
	if result == "destroyed":
		last_destroyed_at = world.time
	Events.admiral_field.emit(team, false, result)
	print("FIELD_TRIP t=%.1f team=%d reason=%s dur=%.1f result=%s hull=%s resupplies=%d" % [float(trip["start"]), team, trip["reason"],
		world.time - float(trip["start"]), result, trip["hull"], int(trip["resupplies"])])
	if result == "docked":
		Events.feed.emit("The %s admiral is back on the bridge." % Rules.TEAM_DISPLAY[team], "team", team)
	elif result == "destroyed":
		var how := "lost its crew" if profile != null and profile.crew_lost else "was shot down"
		Events.feed.emit("The %s admiral's ship %s." % [Rules.TEAM_DISPLAY[team], how], "team", team)
	trip = {}
