class_name AdmiralFleet
extends RefCounted
## WHAT THIS IS: the computer Admiral's fleet layer (RT8 build 8a): once a think it plays the bought squadrons as one
## fleet, in four jobs. It exists only while the profile switch fleet_play is on (AdmiralAI makes it then); with the switch
## off no object, no order, no read and no random number is added to the match.
##   1. BASE DEFENCE FIRST. While the base alarm is on (TeamState.defending) the fleet declares no push and sends no order:
##      RT5's react_under_attack (AdmiralReactions) calls the squadrons within reach home. A squadron that reaction has
##      called home or sent to fill in for dead pilots (its _called and _filler_id) is never ordered by this layer. Only
##      the goal lane may change at once (LaneInfluence).
##   2. THE GOAL LANE (LaneInfluence): the lane to push, chosen by advantage and held 60 s.
##   3. ATTACK OR RETREAT (AdmiralPosture): our fleet against the enemy in the fight area of the goal lane. Falling back is
##      a Move to the nearest turret of ours, else the base; going in is a Move to the attack point beyond the front of our
##      minions (not past the lane's middle without two squadrons together, never inside an enemy turret's reach without
##      our minions there).
##   4. HELP BEFORE BEING ASKED: a free group of squadrons goes to the lane where our living pilots are most outnumbered by
##      the enemy ships the team sees (RT5 already covers two or more dead pilots). With two lanes in need the lane in worst
##      need goes first and a human pilot's lane wins a tie (profile fleet_help_pilot_first = 0, the recommended rule), or a
##      human pilot's own lane goes first (= 1).
##
## HOW IT WORKS: think() runs after the Admiral's buying (step 8 of AdmiralAI). The "free" squadrons are our bought
## squadrons and ships with a ship alive that RT5 has not called or sent to fill in, in squadron-id order. They are put in
## GROUPS (lists of squadron ids; squadrons within fleet_group_join of each other form one group), and a group's order is
## one order naming all its squadrons, as a human's box-select is. A squadron whose standing order already is a Move to
## the wanted point (within react_resend_dist), or that was ordered less than react_resend_gap_s ago, is not ordered
## again. Every order is a Move from the Admiral's seat through the outbox (AdmiralOutbox, the seat door), so the match
## log's "a" lines and --admiral-replay carry it. Everything is read through TeamView; there is no Input, no frame time in
## any decision (the think's own run time is only measured for stats()), and no random number.
## Build 8b added: the orders cap, the 0.3 s delay and the waiting list by priority (the outbox's full version; orders are put
## on its list during a think and go out at the end of it, and a squadron whose order was dropped may be ordered again at the
## next think), the helper group left out of our strength in the fight area, a squadron that something else ordered (RT5's
## reactions, the stand-in brain) held from this layer's orders for the resend gap (_note_orders), the waypoint and the "lane"
## rally following the goal lane, and the talk lines on the team feed (at most one every fleet_talk_gap_s, none while the
## base alarm is on: "Pushing <lane>", "Fall back to our turrets", "Going back in", "Help coming to <lane>"; the two posture
## lines only while there is a free squadron, and "Going back in" only after a "Fall back" that was said).
## Replay of the goal lane: every change of influence.goal is written to the match log as an `f` line "goal" (_note_goal), and
## --admiral-replay, which runs no think, sets the goal lane from it (replay_goal), so the "lane" rally reads the same goal there.
## The unpark step (profile row fleet_unpark_s, 0 = off): a free squadron parked on its Move's target for that many seconds with an
## enemy ship or minion in reach (profile row fleet_unpark_reach) gets an Attack order on the nearest of either kind. Apart from that
## this layer sends Moves only, the merge step's Merge and the Retreat of the send-home and broken-squadron steps.
## The broken-squadron step (only with damage_model on for the team, see _send_broken): a bought squadron or ship, never a
## capital one, at least half of whose living ships HurtRule would send home (and none that could not get there) is sent
## home with one Retreat to dock, where it comes out new. It is left out of the rest of that think and out of
## free_squads while it flies (for HOME_LIMIT_S, while a ship of it is aboard, or while the assault is on). If it docks
## short of a ship and the yard has not begun its refit after BROKEN_REFIT_WAIT_TICKS, the refit is cancelled and it
## launches short. None is sent while the assault is on, never one of a human Admiral's team.
## The merge step (profile row fleet_merge, 0 = off): when two free squadrons of one ship type have both lost ships (one ship alive or
## more, fewer than the squadron's maximum), stand in one group (fleet_group_join) and no enemy ship or minion the team sees now is within
## fleet_unpark_reach of the group's centre, the one with fewer living ships is merged into the other (the lower id is the host on a tie):
## one Merge order a think, the first pair in squadron-id order. A squadron in the helper group of the last think, on an unpark job or
## ordered less than react_resend_gap_s ago is left alone; the pair gets no Move or Attack from this layer in the think that merged it.
## Ships that do not fit stay in the donor's squadron. Called after the retreat branch of _play; no random number is used.
## The siege step (TeamState.siege_fleet, --no-siege-fleet turns it off; computer Admirals only): while an assault on the enemy
## mothership is on and the mothership is not lost, every free squadron of frigates or capital ships is taken out of help and
## the goal lane: it gets an Attack on the mothership while the team sees it, else a Move to where it is remembered
## (SIEGE_NEAR). It obeys the base alarm and the fall-back like any squadron. When the assault ends it is sent to its rally
## point once, and the goal lane takes it back after the resend gap. No random number is used.
## The send-home step (profile row fleet_sendhome, 0 = off; it needs fleet_merge): when a merge this layer sent has landed (the host has more living ships than when the MERGE was sent) and both squadrons were below half strength before it (living ships x 2 below the maximum), the host is ordered home with one Retreat order (PRI_RETREAT, which "sendhome"), at most once in react_resend_gap_s, so it docks and refills (DockRefit). A squadron on its way home under that Retreat is left out of free_squads for HOME_LIMIT_S seconds from the think that saw the merge land; then it is free again. Never for a human Admiral's team. No random number is used.
##
## WHO USES IT: AdmiralAI makes one when fleet_play is on (AdmiralAI.fleet) and calls think() after step 8;
## tests/admiral_fleet_check.gd checks it; tests/admiral_audit.gd prints stats().

## How near a pilot is to a lane's path to count as on that lane (world units).
const LANE_BAND := 3000.0
## The share of fleet_help_edge below which a helper group is let go (so help does not flap at the edge).
const HELP_KEEP := 0.5
## Seconds a merged squadron may stay on its way home, counted from the think that saw its merge land; then this layer treats it as free again (a stand-in, the AI week tunes it).
const HOME_LIMIT_S := 240.0
## Ticks the refit of a squadron sent home as broken may wait unstarted before this layer cancels it, and the squadron
## launches short (30 s; DRAFT).
const BROKEN_REFIT_WAIT_TICKS := 30 * 60
## How near to the remembered mothership a squadron of the siege step must be ordered before its Move counts as standing
## (world units; a jammed frigate sees only about 675).
const SIEGE_NEAR := 500.0
## The two posture lines of the talk.
const FALL_BACK_LINE := "Fall back to our turrets"
const GOING_IN_LINE := "Going back in"

## The game world.
var world: World
## Our team: 0 = Aurelian, 1 = Vhorr.
var team := 0
## The lane helper.
var lanes: AdmiralLanes
## What the team knows.
var view: TeamView
## The reactions part: its _called and _filler_id name the squadrons this layer never orders.
var react: AdmiralReactions
## This Admiral's numbers.
var prof: AdmiralProfile
## The goal lane choice, the attack or retreat state and the door the orders go through.
var influence: LaneInfluence
var posture: AdmiralPosture  # the attack or retreat state
var outbox: AdmiralOutbox  # the door the orders go through
## How many times think() has run.
var thinks := 0
## Squad id -> the match second this layer last ordered it (or last saw something else order it: see _note_orders).
var _sent := {}
## Squad id -> the "tick" of the standing order this layer last saw on that squadron (-1 for none).
var _seen := {}
## Squad id -> true while the squadron has had no standing order at two looks in a row (the "unordered" count).
var _unordered := {}
## The talk lines of the think now going, as [rank, text] (rank 0 posture, 1 goal lane, 2 help), and the match second the last
## line was spoken (a long time ago to start with).
var _lines: Array = []
var _said_at := -1000000.0  # the match second the last line was spoken
## The posture line spoken last (FALL_BACK_LINE or GOING_IN_LINE), "" for none yet. Talk only: not hashed, recorded or saved.
var _posture_said := ""
## Squad id -> the match second this layer first saw the squadron parked on its Move's target (the unpark step; empty while the row is 0).
var _parked_since := {}
## Host squad id -> [the host's living ships when the MERGE was sent, the match second it was sent], for a merge of two squadrons that were each below half strength (the send-home step; empty while the row fleet_sendhome is 0).
var _merge_marks := {}
## Squad id -> [the match second its merge was seen to land, the match second its Retreat was last sent (-1000000.0 for none yet)] (the send-home step).
var _home := {}
## The send-home numbers: half a squadron's size and HOME_LIMIT_S, or a test's own.
var _home_share := 0.5
var _home_limit := HOME_LIMIT_S
## Squad id -> [the match second its Retreat as a broken squadron was last sent, true once it was seen under it, the tick
## it was sent].
var _broken := {}
## Squad id -> the entry of _broken a Retreat of the think now going replaced (put back when the order is dropped).
var _broken_before := {}
## The helper group: {"lane": String, "ids": Array, "point": Vector2}; empty for none.
var _help := {}
## Squad id -> the point (as an order holds it) of the last Move the siege step sent it, or null for an Attack: the
## squadrons to call off when the assault ends.
var _siege_ids := {}
## The last groups, Array of {"ids": Array, "centre": Vector2}.
var groups: Array = []
## Counters by name (see stats()).
var counters := {}
## The longest think and the sum of all thinks, in microseconds (measured, never read by a decision).
var think_us_max := 0
var think_us_sum := 0  # the sum of all think times, in microseconds
## How many thinks took longer than 2 ms (measured wall time, so a busy PC adds to it).
var think_over_2ms := 0
## How many thinks took longer than 2 ms without the time the order queue spent carrying the orders out, the longest of that time in one think, and the time spent on orders in the think now going.
var decide_over_2ms := 0
var send_us_max := 0  # the longest order-carrying time in one think
## How many thinks spent more than 2 ms in end_think (the order-carrying time, _send_us), and the sum of that time over all thinks, in microseconds (for the mean).
var send_over_2ms := 0
var send_us_sum := 0  # the sum of the order-carrying times of all thinks
var _send_us := 0  # the order-carrying time of the think now going
## Our minions' places and the think they were worked out in (see _minion_points).
var _mp: Array = []
var _mp_think := -1  # the think the places were worked out in


## Make the fleet layer of team `t` in world `w`. AdmiralAI makes this once, only while fleet_play is on. `r` is the
## reactions part of the same Admiral (null in a test with no reactions: nothing is then called or filling in).
func _init(w: World, t: int, l: AdmiralLanes, r: AdmiralReactions, p: AdmiralProfile) -> void:
	world = w
	team = t
	lanes = l
	view = l.view
	react = r
	prof = p
	influence = LaneInfluence.new(w, t, l, p)
	posture = AdmiralPosture.new(w, t, l, p)
	outbox = AdmiralOutbox.new(w, t, p)
	_home_share = AiSet.value(t, "sendhome_share", 0.5)
	_home_limit = AiSet.value(t, "sendhome_limit_s", HOME_LIMIT_S)


## One think, called after step 8 of AdmiralAI's list.
func think(ts: TeamState) -> void:
	var t0 := Time.get_ticks_usec()
	_send_us = 0
	thinks += 1
	var now := world.time
	_note_orders(now)
	outbox.begin_think()
	_lines.clear()
	var alarm := ts.defending(now)
	var goal_before := influence.goal
	influence.think(now, alarm, ts.defend_point)
	if influence.goal != goal_before:
		_note_goal()
	var goal_text := goal_line(goal_before, influence.goal)
	if goal_text != "":
		_line(1, goal_text)
	# First, in an alarm too: an assault that is over lets its squadrons go.
	_release_siege(ts, now)
	if alarm:
		# Base defence first: RT5's reaction calls the squadrons within reach; this layer declares no push and orders nobody.
		_bump("alarm_thinks")
	else:
		_play(now)
	# (In an alarm too: a docked squadron waits for nobody.)
	_cancel_broken_refits()
	# The waiting list goes out now (the cap, the delay and the priorities are the outbox's); a squadron whose order was
	# dropped may be ordered again at the next think, not only after the resend gap.
	var s0 := Time.get_ticks_usec()
	var dropped := outbox.end_think()
	_send_us += Time.get_ticks_usec() - s0
	for id: int in dropped:
		_sent.erase(id)
		# (A Retreat home that was dropped is asked for again. A dropped renewal leaves the old one standing: its entry
		# comes back.)
		if _broken.has(id) and float((_broken[id] as Array)[0]) == now:
			if _broken_before.has(id):
				_broken[id] = _broken_before[id]
			else:
				_broken.erase(id)
	if outbox.last_refused > 0:
		_bump("refused", outbox.last_refused)
	# One talk line at most, the lowest rank of the think; none while the base alarm is on (RT5 speaks its own then).
	if not alarm:
		_speak(now)
	_lines.clear()
	var us := Time.get_ticks_usec() - t0
	think_us_sum += us
	think_us_max = maxi(think_us_max, us)
	if us > 2000:
		think_over_2ms += 1
	# The part of the think that was the order queue carrying the orders out (not this layer's own deciding).
	send_us_max = maxi(send_us_max, _send_us)
	send_us_sum += _send_us
	if _send_us > 2000:
		send_over_2ms += 1
	if us - _send_us > 2000:
		decide_over_2ms += 1


## Look at the standing order of every bought squadron of ours that has a ship alive (the start of every think, the alarm's
## included). A standing order of a bought squadron holds no id, only its "tick" (the apply tick, SquadOrders._handle_bought).
## One whose tick changed since the last look and is not among the apply ticks of this layer's own orders
## (AdmiralOutbox.own_ticks) was ordered by something else (RT5's reactions or the stand-in brain): it is marked as just
## ordered, so the resend gap holds it from the fleet's orders. A squadron seen for the first time is only recorded.
func _note_orders(now: float) -> void:
	var ids: Array = world.squads.keys()
	ids.sort()
	for id: int in ids:
		var rec: Squad = world.squads[id]
		if rec.team != team or not SquadOrders.is_bought(rec) or _ships_of(rec).is_empty():
			continue
		var tk := int(rec.order.get("tick", -1)) if not rec.order.is_empty() else -1
		if _seen.has(id) and tk != int(_seen[id]) and tk != -1 and not outbox.own_ticks(id).has(tk):
			_sent[id] = now
		# No order at this look and none at the last one either: a whole think went by without the squadron getting one (an order
		# of this think is only carried out at its end, or 18 ticks later, so the count cannot be taken at the end of the think).
		if tk == -1 and _seen.has(id) and int(_seen[id]) == -1:
			_unordered[id] = true
		else:
			_unordered.erase(id)
		_seen[id] = tk


## The squadrons this layer may order, in id order: our bought squadrons and ships with a ship alive that RT5 has not
## called home and has not sent to fill in.
## On a human Admiral's team (the deputy plays it while the human is away) a squadron whose standing order is a Retreat, the
## pull-back rule's or the human's own, is not free either: a Move from this layer would replace the Retreat, and the rule
## would read that as the Admiral's cancel. A computer team's squadron under a Retreat stays free (its own send-home
## squadrons are left out by _going_home). Nor, while SquadronRules.DEPUTY_LEAVES_ORDERED is true, is one under a
## person's Move, Hold, Attack or Stop free to the deputy, running or waiting behind another order.
func free_squads() -> Array[Squad]:
	var out: Array[Squad] = []
	var ids: Array = world.squads.keys()
	ids.sort()
	for id: int in ids:
		var rec: Squad = world.squads[id]
		if rec.team != team or not SquadOrders.is_bought(rec) or _ships_of(rec).is_empty():
			continue
		if react != null and (react._called.has(rec.id) or react._filler_id == rec.id):
			continue
		if str(world.teams[team].admiral) == "human" and str(rec.order.get("kind", "")) == OrderKinds.RETREAT:
			continue
		if _going_home(rec):
			continue
		# The deputy leaves what the person placed: their Move, Hold, Attack or Stop, running or waiting (the mark "person",
		# which no computer team's order carries).
		if SquadronRules.DEPUTY_LEAVES_ORDERED and Deputy.computer_seat(world, team) == OrderKinds.DEPUTY_SEAT \
				and SquadronThink.person_rules(world, team) and SquadronThink.has_persons_order(rec):
			continue
		out.append(rec)
	return out


## The groups of `recs`: squadrons within fleet_group_join of a squadron of a group join it (squadron-id order, so the same
## match always makes the same groups). Each group is {"ids": Array of squad ids, "centre": Vector2 (the mean of its
## squadrons' places)}.
func make_groups(recs: Array[Squad]) -> Array:
	var join := prof.f("fleet_group_join")
	var sets: Array = []
	for rec: Squad in recs:
		var c := _centre_of(_ships_of(rec))
		var placed := false
		for g: Dictionary in sets:
			for gc: Vector2 in g["cs"]:
				if gc.distance_to(c) <= join:
					(g["ids"] as Array).append(rec.id)
					(g["cs"] as Array).append(c)
					placed = true
					break
			if placed:
				break
		if not placed:
			sets.append({"ids": [rec.id], "cs": [c]})
	var out: Array = []
	for g: Dictionary in sets:
		var sum := Vector2.ZERO
		for gc: Vector2 in g["cs"]:
			sum += gc
		out.append({"ids": g["ids"], "centre": sum / float((g["cs"] as Array).size())})
	return out


## Our side's strength for the posture: every ship of the free squadrons `free` wherever it is (it is ours to bring), and every
## other ship of ours in the fight area around `area`. The helper group that is out now (_help["ids"] as the last think left
## it; none when _help is empty) is not in the fight area: its ships add no power, and are marked so the second loop does not
## count them either. So are the ships of the broken squadrons: those being sent home now (`leaving`) and those on the way.
func own_strength(free: Array[Squad], area: Vector2, leaving: Array = []) -> float:
	var r := prof.f("fleet_area_radius")
	var helping := {}
	for hid: int in _help.get("ids", []):
		helping[hid] = true
	var members := {}
	for id: int in world.squads:
		var gone: Squad = world.squads[id]
		if leaving.has(id) or _broken_home(gone):
			for s: Ship in _ships_of(gone):
				members[s.uid] = true
	var own := 0.0
	for rec: Squad in free:
		var away := helping.has(rec.id)
		for s: Ship in _ships_of(rec):
			members[s.uid] = true
			if not away:
				own += _power(s)
	for s: Ship in view.own_ships():
		if not members.has(s.uid) and s.global_position.distance_to(area) <= r:
			own += _power(s)
	return own


## The play of a quiet think (no base alarm): posture, then retreat or help and attack.
func _play(now: float) -> void:
	var free := free_squads()
	# Broken squadrons go home first: the rest of the play is made without them, the helper group too.
	var broken := _send_broken(free, now)
	if not broken.is_empty():
		free = free.filter(func(rec: Squad) -> bool: return not broken.has(rec.id))
		if not _help.is_empty():
			var helping: Array = (_help["ids"] as Array).filter(func(id: int) -> bool: return not broken.has(id))
			if helping.is_empty():
				_help = {}
			else:
				_help["ids"] = helping
	groups = make_groups(free)
	var goal := influence.goal
	var area: Vector2 = influence.areas[goal] if influence.areas.has(goal) else influence.area_point(goal)
	var own := own_strength(free, area, broken)
	var enemy := posture.enemy_power(area)
	var switches_before := posture.switches
	var state := posture.think(now, own, enemy)
	# The line is about the fleet falling back or going in, so with no free squadron there is nothing to say.
	if posture.switches != switches_before and not free.is_empty():
		_talk_posture(now)
	_bump(state + "_thinks")
	if free.is_empty():
		return
	if state == AdmiralPosture.RETREAT:
		_help = {}
		_retreat(free, now)
		return
	var homed := _send_home(free, now)
	var merged := _merge_short(free, now)
	merged.append_array(homed)
	var left: Array[Squad] = []
	for rec: Squad in free:
		if not merged.has(rec.id):
			left.append(rec)
	var sieging := _siege_bigs(left, now)
	if not sieging.is_empty():
		left = left.filter(func(rec: Squad) -> bool: return not sieging.has(rec.id))
	if not merged.is_empty() or not sieging.is_empty():
		# The helper group is picked from the groups: the squadrons that were just merged, and the siege's, leave them for this think.
		groups = make_groups(left)
	var helpers := _help_think(left, now)
	var rest: Array[Squad] = []
	var jobs: Array[Squad] = []
	for rec: Squad in free:
		if not helpers.has(rec.id) and not _on_unpark_job(rec) and not merged.has(rec.id) and not sieging.has(rec.id):
			rest.append(rec)
		elif SquadronThink.is_unpark_job(rec.order):
			jobs.append(rec)
	_attack(rest, goal, now, jobs)
	_unpark(rest, now)
	_end_jobs_under_turret(jobs, now)
	# The idle count: a free squadron that has had no standing order for a whole think (see _note_orders).
	for rec: Squad in free:
		if _unordered.has(rec.id):
			_bump("unordered_squad_thinks")


## Fall back: every group goes to the nearest turret of ours (the base when none stands); groups with the same place
## are one order.
func _retreat(free: Array[Squad], now: float) -> void:
	var by_point := {}
	var order_of_points: Array = []
	for g: Dictionary in make_groups(free):
		var dest := posture.fall_back_point(g["centre"])
		var key := "%d,%d" % [roundi(dest.x), roundi(dest.y)]
		if not by_point.has(key):
			by_point[key] = {"dest": dest, "ids": []}
			order_of_points.append(key)
		(by_point[key]["ids"] as Array).append_array(g["ids"])
	for key: String in order_of_points:
		var entry: Dictionary = by_point[key]
		var ids: Array = entry["ids"]
		ids.sort()
		_dispatch(AdmiralOutbox.PRI_RETREAT, "retreat", entry["dest"], ids, now,
			"sends %d squadrons back to the nearest turret of ours or the base" % ids.size(), "holding the lane",
			"our fleet is %d%% of the strength in the fight area, under the %d%% line" % [roundi(posture.ratio * 100.0), roundi(prof.f("fleet_retreat_below") * 100.0)])


## Go in: the squadrons `rest` all go to the attack point of the goal lane. The squadrons `jobs`, away on an unpark job, are
## not ordered but count with them for "together", each at the place where its job began (the engine's note unpark_from), so
## that sending one does not call the others back.
func _attack(rest: Array[Squad], goal: String, now: float, jobs: Array[Squad] = []) -> void:
	if rest.is_empty() or goal == "":
		return
	var centres: Array = []
	var strengths: Array = []
	var ids: Array = []
	for rec: Squad in rest + jobs:
		var ships := _ships_of(rec)
		var strength := 0.0
		for s: Ship in ships:
			strength += _power(s)
		var at := _centre_of(ships)
		if rest.has(rec):
			ids.append(rec.id)
		elif int(rec.engine.get("unpark_tick", -1)) == int(rec.order.get("tick", -1)):
			at = rec.engine["unpark_from"]
		centres.append(at)
		strengths.append(strength)
	var together := AdmiralPosture.gathered(centres, strengths, prof.f("fleet_together_dist"))
	var dest := posture.attack_point(goal, influence.front_of(goal), together, view.enemy_turret_points(), _minion_points())
	_dispatch(AdmiralOutbox.PRI_ATTACK, "attack", dest, ids, now,
		"sends %d squadrons to push the %s lane" % [ids.size(), goal], "holding where they are",
		"our fleet is %d%% of the strength in the fight area, over the %d%% line" % [roundi(posture.ratio * 100.0), roundi(prof.f("fleet_return_above") * 100.0)])


## The unpark step (profile row fleet_unpark_s; 0 = off): a free squadron that has stood parked on its Move's target (the centre
## of its ships within react_resend_dist of the point) for fleet_unpark_s seconds or more, while an enemy ship or minion the team
## sees now is within fleet_unpark_reach of its centre, gets a standing Attack order on the nearest of either kind (the lower
## instance id on a tie; TeamView.nearest_seen_enemy_unit). An enemy turret is never the target, and a foe that stands in an
## uncovered turret's reach is passed over (AdmiralPosture.in_reach, as the attack point asks); a squadron ordered less than react_resend_gap_s ago waits. `rest` holds only free squadrons, so one the reactions
## called or sent to fill in is never ordered here.
func _unpark(rest: Array[Squad], now: float) -> void:
	var wait := prof.f("fleet_unpark_s")
	if wait <= 0.0:
		_parked_since.clear()
		return
	var arrived := prof.f("react_resend_dist")
	var gap := prof.f("react_resend_gap_s")
	var reach := prof.f("fleet_unpark_reach")
	var live := {}
	# A foe under an enemy turret is passed over: the goal lane's own question (the chase asks it again, SquadronThink).
	var turrets := view.enemy_turret_points()
	var turret_reach := prof.f("fleet_turret_reach")
	var clear := func(p: Vector2) -> bool: return not AdmiralPosture.in_reach(p, turrets, _minion_points(), turret_reach)
	for rec: Squad in rest:
		var centre := _centre_of(_ships_of(rec))
		if str(rec.order.get("kind", "")) != OrderKinds.MOVE or not (rec.order.get("target") is Vector2i):
			continue
		if centre.distance_to(Vector2(rec.order["target"] as Vector2i)) > arrived:
			continue
		live[rec.id] = true
		if not _parked_since.has(rec.id):
			_parked_since[rec.id] = now
		if now - float(_parked_since[rec.id]) < wait or now - float(_sent.get(rec.id, -1000000.0)) < gap:
			continue
		var foe := view.nearest_seen_enemy_unit(centre, reach, true, true, clear)
		if foe == null:
			continue
		AdmiralLog.of(world).expect(team, "ATTACK", "fleet.unpark", "sends squadron %d at an enemy unit in reach" % rec.id, "standing parked",
			"parked %d s with an enemy ship or minion in reach" % roundi(now - float(_parked_since[rec.id])))
		# The setting marks the job as this step's own: the squadron engine ends its chase (SquadronThink.is_unpark_job).
		outbox.send(AdmiralOutbox.PRI_MOVE, "unpark", OrderKinds.ATTACK, {"unpark": 1}, [rec.id], "unit", foe.uid)
		_sent[rec.id] = now
		_parked_since.erase(rec.id)
		live.erase(rec.id)
		_bump("unpark_orders")
		_bump("unpark_orders_ship" if foe is Ship else "unpark_orders_minion")
	for id: int in _parked_since.keys():
		if not live.has(id):
			_parked_since.erase(id)


## The turret end of an unpark job, asked at this layer's think while the job runs: a target the team sees in the reach of an
## uncovered enemy turret (the attack point's own question, AdmiralPosture.in_reach) ends the job with a Stop order of this
## layer. The order is logged, so a playback without Admiral thinks plays the same Stop. `jobs` are the free squadrons on a job.
## A squadron with a standing goal or a list of waiting orders gets no Stop, which would erase them (a person's orders on a
## deputy-covered team): the other two ends of the job are enough for it.
func _end_jobs_under_turret(jobs: Array[Squad], now: float) -> void:
	if jobs.is_empty():
		return
	var turrets := view.enemy_turret_points()
	var turret_reach := prof.f("fleet_turret_reach")
	for rec: Squad in jobs:
		if not rec.goal.is_empty() or not rec.order_list.is_empty():
			continue
		var foe := world.orders.unit_by_uid(int(rec.order.get("target", 0)))
		if foe == null or not foe.alive or not view.sees_unit(foe) or not AdmiralPosture.in_reach(foe.global_position, turrets, _minion_points(), turret_reach):
			continue
		AdmiralLog.of(world).expect(team, "STOP", "fleet.unpark", "stops squadron %d" % rec.id, "letting it chase on", "its target is in an enemy turret's reach")
		outbox.send(AdmiralOutbox.PRI_MOVE, "unpark_stop", OrderKinds.STOP, {}, [rec.id], "none", 0)
		_sent[rec.id] = now
		_bump("unpark_stops")


## Is squadron `rec` on the job the unpark step gave it (a standing Attack order while the row fleet_unpark_s is above 0)? The attack
## point's Move leaves it alone until the target is gone, or the chase of the step's own job is over (unseen 3 s, or 4,000 from
## where it began: SquadronThink._chase_over, where the squadron engine turns the order into a Stop; the target under an enemy
## turret: _end_jobs_under_turret). A computer Admiral's Attack
## on the mothership is the siege step's, not an unpark job (while TeamState.siege_fleet is on).
func _on_unpark_job(rec: Squad) -> bool:
	if prof.f("fleet_unpark_s") <= 0.0 or str(rec.order.get("kind", "")) != OrderKinds.ATTACK:
		return false
	var ts := world.teams[team]
	return not (ts.siege_fleet and str(ts.admiral) != "human" and _on_mothership(rec))


## Does squadron `rec` stand an Attack on a mothership?
func _on_mothership(rec: Squad) -> bool:
	return str(rec.order.get("kind", "")) == OrderKinds.ATTACK and world.orders.unit_by_uid(int(rec.order.get("target", 0))) is Mothership


# --- the siege --------------------------------------------------------------------------------------------------------

## The siege step (see the top): take every squadron of `left` whose first living ship is a frigate or a capital ship and
## order it at the enemy mothership. Only for a computer Admiral, in the assault phase, while the mothership is not lost
## (TeamState.known_ems). Seen: one Attack for those not already under it and not ordered within the resend gap. Not
## seen: those already under an Attack on it are left to it, the others get a Move to where it is remembered. Returns the
## ids taken, which the helper group and the goal lane leave alone.
func _siege_bigs(left: Array[Squad], now: float) -> Array:
	var taken: Array = []
	var ts := world.teams[team]
	if not ts.siege_fleet or str(ts.admiral) == "human" or ts.siege_lane == "" or ts.siege_phase != "assault":
		return taken
	if view.enabled() and bool(ts.known_ems()["lost"]):
		return taken
	for rec: Squad in left:
		if _ships_of(rec)[0].size_class >= Rules.SIZE_LARGE:
			taken.append(rec.id)
	if taken.is_empty():
		return taken
	var uid := view.enemy_ms_uid_if_seen()
	if uid != 0:
		var gap := prof.f("react_resend_gap_s")
		var need: Array = []
		for id: int in taken:
			var rec: Squad = world.squads[id]
			if _on_mothership(rec):
				_siege_ids[id] = null
			elif now - float(_sent.get(id, -1000000.0)) >= gap:
				need.append(id)
		if not need.is_empty():
			AdmiralLog.of(world).expect(team, "ATTACK", "fleet.siege", "sends %d squadrons of big ships at the enemy mothership" % need.size(), "leaving them on the lane",
				"the assault is on and the team sees the mothership")
			outbox.send(AdmiralOutbox.PRI_ATTACK, "siege", OrderKinds.ATTACK, {}, need, "unit", uid)
			for id: int in need:
				_sent[id] = now
				_siege_ids[id] = null
			_bump("siege_orders")
		return taken
	var away: Array = []
	for id: int in taken:
		if _on_mothership(world.squads[id] as Squad):
			_siege_ids[id] = null
		else:
			away.append(id)
	var dest := view.enemy_ms_pos()
	_dispatch(AdmiralOutbox.PRI_ATTACK, "siege", dest, away, now,
		"sends %d squadrons of big ships to where the enemy mothership is remembered" % away.size(), "leaving them on the lane",
		"the assault is on and the team does not see the mothership", SIEGE_NEAR)
	for id: int in away:
		if float(_sent.get(id, -1000000.0)) == now:
			_siege_ids[id] = Order.point(dest)
	return taken


## When the assault is no longer on: each squadron the siege step still has on it (under an Attack on a mothership, or
## under the step's Move) gets one Move to its own rally point, whatever the resend gap, and the list is emptied. A person
## who has taken the Admiral's seat meanwhile is sent nothing: the squadrons are theirs.
func _release_siege(ts: TeamState, now: float) -> void:
	if str(ts.admiral) == "human":
		_siege_ids.clear()
	if _siege_ids.is_empty() or (ts.siege_lane != "" and ts.siege_phase == "assault"):
		return
	var ids: Array = _siege_ids.keys()
	ids.sort()
	for id: int in ids:
		var rec: Squad = world.squads.get(id) as Squad
		if rec == null or _ships_of(rec).is_empty():
			continue
		var moving: bool = _siege_ids[id] != null and str(rec.order.get("kind", "")) == OrderKinds.MOVE and rec.order.get("target") == _siege_ids[id]
		if not moving and not _on_mothership(rec):
			continue
		AdmiralLog.of(world).expect(team, "MOVE", "fleet.siege_off", "sends squadron %d back to its rally point" % id, "leaving it at the mothership", "the assault is over")
		outbox.send(AdmiralOutbox.PRI_RETREAT, "siege_off", OrderKinds.MOVE, {}, [id], "point", Order.point(Vector2(rec.rally)))
		_sent[id] = now
	_siege_ids.clear()


## The merge step (profile row fleet_merge; 0 = off): of the free squadrons `free`, two of one ship type that have both lost ships
## (a "squadron" record with one ship alive or more, fewer than its maximum, none aboard), stand in one group of make_groups, with no
## enemy ship or minion the team sees now within fleet_unpark_reach of the group's centre (TeamView.nearest_seen_enemy_unit), and
## neither ordered less than react_resend_gap_s ago, are merged: the one with fewer living ships (the lower id is the host on a tie)
## is merged into the other by a Merge order from the Admiral's seat. At most one merge a think, the first pair in squadron-id
## order. A squadron in the helper group of the last think or on an unpark job is left alone. Returns the ids it ordered (the
## donor's and the host's), or an empty Array; _play leaves those squadrons out of this think's other orders.
func _merge_short(free: Array[Squad], now: float) -> Array:
	var ordered: Array = []
	if not prof.on("fleet_merge"):
		return ordered
	var helping: Array = _help.get("ids", [])
	var short: Array[Squad] = []
	for rec: Squad in free:
		var living := _ships_of(rec).size()
		if rec.kind != "squadron" or rec.aboard > 0 or living < 1 or living >= rec.max_members:
			continue
		if helping.has(rec.id) or _on_unpark_job(rec):
			continue
		short.append(rec)
	if short.size() < 2:
		return ordered
	var gap := prof.f("react_resend_gap_s")
	var reach := prof.f("fleet_unpark_reach")
	var no_foe := {}  # group index -> true when no enemy the team sees is within reach of the group's centre
	for i in short.size():
		var a: Squad = short[i]
		if now - float(_sent.get(a.id, -1000000.0)) < gap:
			continue
		for j in range(i + 1, short.size()):
			var b: Squad = short[j]
			if b.hull_id != a.hull_id or now - float(_sent.get(b.id, -1000000.0)) < gap:
				continue
			var gi := -1
			for k in groups.size():
				var gids: Array = (groups[k] as Dictionary)["ids"]
				if gids.has(a.id) and gids.has(b.id):
					gi = k
					break
			if gi < 0:
				continue
			if not no_foe.has(gi):
				no_foe[gi] = view.nearest_seen_enemy_unit((groups[gi] as Dictionary)["centre"] as Vector2, reach) == null
			if not no_foe[gi]:
				continue
			# `a` has the lower id (free is in id order): it is the host unless `b` has more living ships.
			var host: Squad = b if _ships_of(b).size() > _ships_of(a).size() else a
			var donor: Squad = a if host == b else b
			AdmiralLog.of(world).expect(team, "MERGE", "fleet.merge", "merges squadron %d into squadron %d" % [donor.id, host.id], "leaving both short",
				"two squadrons of one ship type lost ships, stand together and no enemy is in reach")
			outbox.send(AdmiralOutbox.PRI_MOVE, "merge", OrderKinds.MERGE, {}, [donor.id], "squadron", host.id)
			_sent[donor.id] = now
			_sent[host.id] = now
			if prof.on("fleet_sendhome") and _below_home_share(host) and _below_home_share(donor):
				_merge_marks[host.id] = [_ships_of(host).size(), now]
			_bump("merge_orders")
			ordered.append(donor.id)
			ordered.append(host.id)
			return ordered
	return ordered


## Is squadron `rec` below the send-home share of its size (half unless a test set another)?
func _below_home_share(rec: Squad) -> bool:
	return float(_ships_of(rec).size()) < float(rec.max_members) * _home_share


## The send-home step (profile row fleet_sendhome; 0 = off): of the merges this layer sent between two squadrons that were each below
## half strength (_merge_marks), the ones that have landed (the host has more living ships than when the MERGE was sent) put the host
## on the way-home list (_home); a squadron on that list that is short, free, not aboard, not on a job of this layer and not already
## under a Retreat is sent home with one Retreat order (PRI_RETREAT), at most once in react_resend_gap_s, so a dropped or refused one is
## sent again. An entry ends when its squadron is gone, full, docked, or HOME_LIMIT_S seconds old. A human Admiral's team is left alone
## (the marks and the list are emptied). Returns the ids it ordered, sorted; _play leaves them out of this think's other orders.
func _send_home(free: Array[Squad], now: float) -> Array:
	var ordered: Array = []
	if not prof.on("fleet_sendhome"):
		return ordered
	if Deputy.computer_seat(world, team) != Rules.ADMIRAL_SEAT:
		_merge_marks.clear()
		_home.clear()
		return ordered
	var host_ids: Array = _merge_marks.keys()
	host_ids.sort()
	for hid: int in host_ids:
		var mark: Array = _merge_marks[hid]
		if float(mark[1]) >= now:
			continue
		_merge_marks.erase(hid)
		var host: Squad = world.squads.get(hid) as Squad
		if host != null and _ships_of(host).size() > int(mark[0]):
			_home[hid] = [now, -1000000.0]
	var free_ids := {}
	for rec: Squad in free:
		free_ids[rec.id] = true
	var helping: Array = _help.get("ids", [])
	var gap := prof.f("react_resend_gap_s")
	var home_ids: Array = _home.keys()
	home_ids.sort()
	for id: int in home_ids:
		var entry: Array = _home[id]
		var rec: Squad = world.squads.get(id) as Squad
		var living := 0 if rec == null else _ships_of(rec).size()
		if rec == null or now - float(entry[0]) >= _home_limit or living < 1 or (free_ids.has(id) and living >= rec.max_members):
			_home.erase(id)
			continue
		if not free_ids.has(id) or rec.kind != "squadron" or rec.aboard > 0 or helping.has(id) or _on_unpark_job(rec):
			continue
		if str(rec.order.get("kind", "")) == OrderKinds.RETREAT or now - float(entry[1]) < gap:
			continue
		ordered.append(id)
	if ordered.is_empty():
		return ordered
	AdmiralLog.of(world).expect(team, "RETREAT", "fleet.sendhome", "sends %d merged squadrons home to refill" % ordered.size(), "leaving them out short of full strength",
		"the squadron this layer merged from two under-half squadrons is still short")
	outbox.send(AdmiralOutbox.PRI_RETREAT, "sendhome", OrderKinds.RETREAT, {}, ordered, "none", 0)
	for id: int in ordered:
		_sent[id] = now
		(_home[id] as Array)[1] = now
	_bump("sendhome_orders")
	return ordered


## The broken-squadron step (see the top): every squadron of `free` that is due gets one Retreat order, one for them all
## (PRI_RETREAT, "broken"). Due: no capital ship, none aboard, not ordered within react_resend_gap_s, and at least half of
## its living ships hurt (HurtRule has a reason to go home, and the ship could get there). Returns the ids it ordered.
func _send_broken(free: Array[Squad], now: float) -> Array:
	var ordered: Array = []
	if Game.variant_for(team, "damage_model") != "on":
		return ordered
	var ids: Array = _broken.keys()
	ids.sort()
	for id: int in ids:
		var held: Squad = world.squads.get(id) as Squad
		# (A docked squadron stays listed: its refit may have to be cancelled.)
		if held == null or (_ships_of(held).is_empty() and held.aboard <= 0):
			_broken.erase(id)
			continue
		var entry: Array = _broken[id]
		var under := str(held.order.get("kind", "")) == OrderKinds.RETREAT
		# (An order from before this send is the old Retreat: a refused renewal leaves it standing.)
		if under and not bool(entry[1]) and int(held.order.get("tick", -1)) >= int(entry[2]):
			entry[1] = true
			_bump("broken_applied")
		elif not under and held.aboard <= 0 and (bool(entry[1]) or now - float(entry[0]) >= _home_limit):
			_broken.erase(id)  # (Out again, or ordered elsewhere: the trip is over.)
	if Deputy.computer_seat(world, team) != Rules.ADMIRAL_SEAT:
		_broken.clear()
		return ordered
	var ts: TeamState = world.teams[team]
	var ms := view.own_ms()
	if ms == null or (ts.siege_lane != "" and ts.siege_phase == "assault"):
		return ordered
	var gap := prof.f("react_resend_gap_s")
	# Reason -> the squadrons it sends (a squadron counts under its first hurt ship's reason).
	var reasons := {}
	for rec: Squad in free:
		# (A capital never docks; one id with a ship aboard would get the whole order refused.)
		if RtsHulls.is_capital(rec.hull_id) or rec.aboard > 0 or now - float(_sent.get(rec.id, -1000000.0)) < gap:
			continue
		var ships := _ships_of(rec)
		var hurt := 0
		var left := ships.size()
		var first := ""
		for s: Ship in ships:
			# (Half is reached, or the ships not looked at cannot reach it: the answer is known.)
			if (hurt > 0 and hurt * 2 >= ships.size()) or (hurt + left) * 2 < ships.size():
				break
			left -= 1
			# (A mended ship has no reason to go: spare it the rest of the questions.)
			if not HurtRule.on(s) or HurtRule.mended(s):
				continue
			var way := HurtRule.way_home(s, ms)
			# (One that cannot get home fights on. A Retreat flies to no bay.)
			if HurtRule.doomed(s, way, -1):
				continue
			var why := HurtRule.why(s, way, -1, false)
			if why != "":
				hurt += 1
				if first == "":
					first = why
		if hurt > 0 and hurt * 2 >= ships.size():
			ordered.append(rec.id)
			reasons[first] = int(reasons.get(first, 0)) + 1
	if ordered.is_empty():
		return ordered
	AdmiralLog.of(world).expect(team, "RETREAT", "fleet.broken", "sends %d broken squadrons home to dock" % ordered.size(), "keeping them on the lane",
		"at least half of their ships are holed, short of crew, or without an engine or a gun")
	outbox.send(AdmiralOutbox.PRI_RETREAT, "broken", OrderKinds.RETREAT, {}, ordered, "none", 0)
	for id: int in ordered:
		_sent[id] = now
		if _broken.has(id):
			_broken_before[id] = _broken[id]
		else:
			_broken_before.erase(id)
		_broken[id] = [now, false, world.tick_count]
	_bump("broken_orders")
	_bump("broken_squads", ordered.size())
	for why: String in reasons:
		_bump("broken_" + why, int(reasons[why]))
	return ordered


## A squadron sent home as broken and docked, whose refit the yard has not begun after BROKEN_REFIT_WAIT_TICKS: the refit
## is cancelled through the queue's own CANCEL, and the squadron launches with the ships it has (DockRefit.tick).
func _cancel_broken_refits() -> void:
	if _broken.is_empty() or Deputy.computer_seat(world, team) != Rules.ADMIRAL_SEAT:
		return
	var ts: TeamState = world.teams[team]
	var prod: Production = ts.production
	var ids: Array = _broken.keys()
	ids.sort()
	for id: int in ids:
		var rec: Squad = world.squads.get(id) as Squad
		if prod == null or rec == null or rec.aboard <= 0 or rec.refit_item == "":
			continue
		var item := prod.find(rec.refit_item)
		if item.is_empty() or bool(item["started"]) or world.tick_count - int(item["queued"]) < BROKEN_REFIT_WAIT_TICKS:
			continue
		outbox.send(AdmiralOutbox.PRI_RETREAT, "refit", OrderKinds.CANCEL, {}, [], "item", rec.refit_item)
		_bump("broken_refits_cancelled")


## Is squadron `rec` on its way home under this layer's Retreat as a broken one: a Retreat standing, and sent less than
## the way-home limit ago or with a ship of it aboard already (half docked is not free)? While the assault is on the limit
## frees nobody: those on the way fly on.
func _broken_home(rec: Squad) -> bool:
	if not _broken.has(rec.id) or str(rec.order.get("kind", "")) != OrderKinds.RETREAT:
		return false
	var ts: TeamState = world.teams[team]
	if ts.siege_lane != "" and ts.siege_phase == "assault":
		return true
	return rec.aboard > 0 or world.time - float((_broken[rec.id] as Array)[0]) < _home_limit


## Is squadron `rec` on its way home under this layer's Retreat: as a broken one (_broken_home), or (profile row
## fleet_sendhome on) on the way-home list, a Retreat standing, and less than HOME_LIMIT_S seconds since its merge was
## seen to land? free_squads leaves such a squadron out.
func _going_home(rec: Squad) -> bool:
	if _broken_home(rec):
		return true
	return prof.on("fleet_sendhome") and _home.has(rec.id) and str(rec.order.get("kind", "")) == OrderKinds.RETREAT and world.time - float((_home[rec.id] as Array)[0]) < _home_limit


# --- help before being asked ------------------------------------------------------------------------------------------

## The need of each lane that has living pilots of ours: lane -> {"need": the enemy strength the team sees around them minus
## theirs (the size count), "centre": the mean place of the pilots there, "human": a human pilot is among them}. Only lanes
## with at least one living pilot appear.
func help_needs() -> Dictionary:
	var by_lane := {}
	for s: Ship in view.own_ships():
		var p := s.profile
		if p == null or p.is_crew or p.role == "admiral":
			continue
		var best := ""
		var best_d := LANE_BAND
		for lane: String in MapLayout.LANE_ORDER:
			var d := Util.dist_to_polyline(s.global_position, influence.lane_pts(lane))
			if d <= best_d:
				best_d = d
				best = lane
		if best == "":
			continue
		if not by_lane.has(best):
			by_lane[best] = {"own": 0.0, "sum": Vector2.ZERO, "n": 0, "human": false}
		var e: Dictionary = by_lane[best]
		e["own"] = float(e["own"]) + _power(s)
		e["sum"] = (e["sum"] as Vector2) + s.global_position
		e["n"] = int(e["n"]) + 1
		e["human"] = bool(e["human"]) or p.is_human
	var out := {}
	var r := prof.f("fleet_area_radius")
	for lane: String in MapLayout.LANE_ORDER:
		if not by_lane.has(lane):
			continue
		var e2: Dictionary = by_lane[lane]
		var centre: Vector2 = (e2["sum"] as Vector2) / float(int(e2["n"]))
		var enemy := float(view.enemy_near(centre, r)) / 1000.0
		out[lane] = {"need": enemy - float(e2["own"]), "centre": centre, "human": bool(e2["human"])}
	return out


## The lane that gets help from `needs` (help_needs()): among the lanes whose need is at least `edge`, the lane in worst
## need (a human pilot's lane wins a tie, then the lane order) when `pilot_first` is false, or the lane of a human pilot
## first (the lane order among them) when it is true. "" when no lane is in need.
static func help_lane(needs: Dictionary, edge: float, pilot_first: bool) -> String:
	var best := ""
	var best_need := -INF
	var best_human := false
	for lane: String in MapLayout.LANE_ORDER:
		if not needs.has(lane):
			continue
		var e: Dictionary = needs[lane]
		var need := float(e["need"])
		if need < edge:
			continue
		var human := bool(e["human"])
		var better := false
		if best == "":
			better = true
		elif pilot_first and human != best_human:
			better = human
		elif need > best_need + 0.000001:
			better = true
		elif absf(need - best_need) <= 0.000001 and human and not best_human:
			better = true
		if better:
			best = lane
			best_need = need
			best_human = human
	return best


## Help for outnumbered pilots (see the top): keep, pick or let go of the helper group, and send it. Returns the set of squad
## ids that are helping now (squad id -> true), which the attack order leaves alone.
@warning_ignore("integer_division")
func _help_think(free: Array[Squad], now: float, given: Dictionary = {}) -> Dictionary:
	# `given` is for a test: the needs to act on in place of the ones read from the pilots.
	var needs := given if not given.is_empty() else help_needs()
	var edge := prof.f("fleet_help_edge")
	var lane := help_lane(needs, edge, prof.on("fleet_help_pilot_first"))
	# A helper group already out stays while its lane's need is still half the edge.
	if not _help.is_empty():
		var held_lane := str(_help["lane"])
		if needs.has(held_lane) and float((needs[held_lane] as Dictionary)["need"]) >= edge * HELP_KEEP:
			lane = held_lane
		elif lane == "" or lane != held_lane:
			_help = {}
	if lane == "":
		_help = {}
		return {}
	var centre: Vector2 = (needs[lane] as Dictionary)["centre"]
	var turrets := view.enemy_turret_points()
	var dest := AdmiralPosture.clear_of_reach(centre, turrets, _minion_points(), prof.f("fleet_turret_reach"), MapLayout.mothership_pos(team))
	var free_ids := {}
	for rec: Squad in free:
		free_ids[rec.id] = true
	# Keep the helper ids that are still free; pick the nearest group when there are none.
	var ids: Array = []
	if not _help.is_empty():
		for id: int in _help["ids"]:
			if free_ids.has(id):
				ids.append(id)
	if ids.is_empty():
		var best_g := {}
		var best_d := INF
		for g: Dictionary in groups:
			var d := (g["centre"] as Vector2).distance_to(dest)
			if d < best_d:
				best_d = d
				best_g = g
		if best_g.is_empty():
			_help = {}
			return {}
		# The nearest group helps, but never more than half of the free squadrons (at least one): the push goes on.
		var near: Array = []
		for id: int in best_g["ids"]:
			var rec: Squad = world.squads.get(id) as Squad
			near.append([_centre_of(_ships_of(rec)).distance_to(dest), id])
		near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
		var most := maxi(1, free.size() / 2)
		for i in mini(near.size(), most):
			ids.append(near[i][1])
		_bump("help_groups")
		_line(2, help_line(lane))
	_help = {"lane": lane, "ids": ids, "point": dest}
	_dispatch(AdmiralOutbox.PRI_HELP, "help", dest, ids, now,
		"sends %d squadrons to help our pilots on the %s lane" % [ids.size(), lane], "keeping them with the fleet",
		"our pilots there are outnumbered by %d points of ships the team sees" % roundi(float((needs[lane] as Dictionary)["need"])))
	var helping := {}
	for id: int in ids:
		helping[id] = true
	return helping


# --- the talk lines ----------------------------------------------------------------------------------------------------------

## The posture switched (called by _play while there is a free squadron): the line for the state now (retreat "Fall back to our
## turrets", attack "Going back in") goes on the think's candidates with rank 0, the first to be spoken. "Going back in" is only
## an answer: it is queued when the last posture line said was the fall back. Returns the text queued, "" for none.
func _talk_posture(_now: float) -> String:
	var text := FALL_BACK_LINE if posture.state == AdmiralPosture.RETREAT else GOING_IN_LINE
	if text == GOING_IN_LINE and _posture_said != FALL_BACK_LINE:
		return ""
	_line(0, text)
	return text


## The goal lane's talk line: "Pushing <lane word>" when the goal lane `now` is not "" and differs from `before` (the first pick from
## "" counts), else "" (no line: a goal that went back to no lane says nothing).
static func goal_line(before: String, now: String) -> String:
	if now != "" and now != before:
		return "Pushing " + lane_word(now)
	return ""


## A lane id in the words the talk lines say: "bottom" for "bot", else the id itself.
static func lane_word(lane: String) -> String:
	return "bottom" if lane == "bot" else lane


## The talk line of a help group sent to lane `lane`.
static func help_line(lane: String) -> String:
	return "Help coming to " + lane_word(lane)


## Write a change of the goal lane to the match log (an `f` line "goal" with the lane, OrderQueue.record_field), so that a
## replay of the computer Admirals (--admiral-replay), which runs no think, can set the same goal lane: the "lane" rally
## (Production.rally_point) reads it. Does nothing when no log is open.
func _note_goal() -> void:
	if world.orders != null:
		world.orders.record_field(team, "goal", influence.goal, "")


## A replay of the computer Admirals calls this for each `f` line "goal" of the match log, on the line's tick, in place of
## the think: the goal lane is set as the log has it. Nothing is decided here.
func replay_goal(lane: String) -> void:
	influence.goal = lane
	influence.goal_since = world.time


## Add a candidate line of rank `rank` (0 posture, 1 goal lane, 2 help) to the think now going.
func _line(rank: int, text: String) -> void:
	_lines.append([rank, text])


## Speak the candidate of the lowest rank of this think (the first one added on a tie), if there is one.
func _speak(now: float) -> void:
	var best: Array = []
	for line: Array in _lines:
		if best.is_empty() or int(line[0]) < int(best[0]):
			best = line
	if not best.is_empty():
		_say(str(best[1]), now)


## Put `text` on the team's own feed (AdmiralLog.feed: only while the profile's decision_log and log_feed are on) unless the last
## line was spoken less than fleet_talk_gap_s ago: then the line is dropped, not queued.
func _say(text: String, now: float) -> void:
	if now - _said_at < prof.f("fleet_talk_gap_s"):
		return
	_said_at = now
	if text == FALL_BACK_LINE or text == GOING_IN_LINE:
		_posture_said = text
	_bump("talk_lines")
	AdmiralLog.feed(world, team, text)


# --- the orders --------------------------------------------------------------------------------------------------------------

## Send a Move of the squadrons `ids` to `dest` unless each already stands that order (within react_resend_dist, or within
## `near` when that is given) or was ordered less than react_resend_gap_s ago. One order names every squadron that needs it.
## `chose`, `over` and `why` are the decision log's words.
func _dispatch(priority: int, which: String, dest: Vector2, ids: Array, now: float, chose: String, over: String, why: String, near: float = -1.0) -> void:
	var tolerance := near if near >= 0.0 else prof.f("react_resend_dist")
	var gap := prof.f("react_resend_gap_s")
	var want := Order.point(dest)
	var need: Array = []
	for id: int in ids:
		var rec: Squad = world.squads.get(id) as Squad
		if rec == null:
			continue
		var cur: Dictionary = rec.order
		if str(cur.get("kind", "")) == OrderKinds.MOVE and cur.get("target") is Vector2i and Vector2(cur["target"] as Vector2i).distance_to(Vector2(want)) <= tolerance:
			continue
		if now - float(_sent.get(id, -1000000.0)) < gap:
			continue
		need.append(id)
	if need.is_empty():
		return
	need.sort()
	AdmiralLog.of(world).expect(team, "MOVE", "fleet." + which, chose, over, why)
	outbox.send(priority, which, OrderKinds.MOVE, {}, need, "point", want)
	for id: int in need:
		_sent[id] = now


# --- small helpers -----------------------------------------------------------------------------------------------------------

## The ships of `rec` that are alive, in the record's order.
func _ships_of(rec: Squad) -> Array[Ship]:
	var out: Array[Ship] = []
	for uid: int in rec.member_uids:
		var u: Variant = world.by_uid.get(uid)
		if u != null and is_instance_valid(u) and (u as Unit).alive and u is Ship:
			out.append(u as Ship)
	return out


## The middle of `ships` (the origin for none).
func _centre_of(ships: Array[Ship]) -> Vector2:
	if ships.is_empty():
		return Vector2.ZERO
	var sum := Vector2.ZERO
	for s: Ship in ships:
		sum += s.global_position
	return sum / float(ships.size())


## One ship's strength, the size count: 1, 2, 3, 4 times 0.4 + 0.6 x its hull.
func _power(s: Ship) -> float:
	return float(1 + Rules.size_index(s.size_class)) * (0.4 + 0.6 * s.hull_frac())


## The places of our living minions, worked out once a think.
func _minion_points() -> Array:
	if _mp_think != thinks:
		_mp_think = thinks
		_mp.clear()
		for m in view.own_minions():
			_mp.append((m as Node2D).global_position)
	return _mp


## Add `n` to counter `name`.
func _bump(name: String, n: int = 1) -> void:
	counters[name] = int(counters.get(name, 0)) + n


## Everything the audit prints, as one Dictionary of numbers: the goal lane's changes, the posture's switches, the thinks, the
## orders the outbox sent and refused, the longest and the mean think in microseconds.
func stats() -> Dictionary:
	var out := counters.duplicate()
	out["thinks"] = thinks
	out["goal_changes"] = influence.changes
	out["posture_switches"] = posture.switches
	for k: String in outbox.stats():
		out["outbox_" + k] = int(outbox.stats()[k])
	out["think_us_max"] = think_us_max
	out["think_over_2ms"] = think_over_2ms
	out["decide_over_2ms"] = decide_over_2ms
	out["send_us_max"] = send_us_max
	out["send_over_2ms"] = send_over_2ms
	out["send_us_mean"] = roundi(float(send_us_sum) / float(maxi(thinks, 1)))
	out["think_us_mean"] = roundi(float(think_us_sum) / float(maxi(thinks, 1)))
	return out
