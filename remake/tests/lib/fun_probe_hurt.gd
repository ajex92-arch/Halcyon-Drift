extends RefCounted
## WHAT THIS IS: the fun meter's part for broken ships: what the computer decided because of damage, the trips it
## made for it, and how broken ships died.
## HOW IT WORKS: only with damage_model on for a team (with hurt_rule=0 too, so both can be compared). sample() reads
## every live pilot-hull ship once for each match tick (HurtRule's reads and its brain's state), note_death() the ship
## that died, report() gives the "hurt" value of FUN_JSON. It only reads the game. Every number is kept under
## "<who> t<team> s<size class>"; who is pilot, admiral, bought or wingman.
## WHO USES IT: tests/fun_probe.gd.

## True when the match runs with the damage model on for either team; else nothing is done.
var on := false
## Trips toward a dock or a bay, under "<who> t<team> s<size> <why>" (the 35% rule is "hull", its soft form "soft").
var trips := {}
## Closed "leak" trips, under the trips' keys: how many, the sum of way / crew's time at their start, lived, and ended
## by the drain.
var leaks := {}
## The brains' own counts (PilotAI.hurt_count).
var counts := {}
## Deaths of broken ships, and deaths by minions.
var deaths := {}
## What a team's fleet counted of its broken squadrons, under "t<team>": the fleet's "broken_" counts and, of its orders,
## broken_ok, broken_fail and dropped_retreat.
var fleet := {}
## Ticks without an aimed gun, weak, and with an engine under half.
var ticks := {}
## The trip each ship is on: uid -> {"key", "t0", "bay", "profile"}.
var _open := {}
## Each brain's counts as last read: its instance id -> Dictionary.
var _seen := {}
## The uid of every minion seen, to tell a minion's kill.
var _minions := {}
## The match tick sample() read last.
var _sampled_tick := -1


## Read the switch once, at the start of the match.
func start() -> void:
	on = Game.variant_for(0, "damage_model") == "on" or Game.variant_for(1, "damage_model") == "on"


## Add `n` to `table` under `key`.
func _add(table: Dictionary, key: String, n: int = 1) -> void:
	table[key] = int(table.get(key, 0)) + n


## "<who> t<team> s<size class>" of ship `s`.
func _who(s: Ship) -> String:
	var who := "pilot"
	if s.controller is SquadronBrain:
		# (Asked first: a squadron brain extends the wingman's.)
		who = "bought"
	elif s.controller is WingmanAI:
		who = "wingman"
	elif s.profile.is_crew:
		who = "bought"
	elif s.profile.role == "admiral":
		who = "admiral"
	return "%s t%d s%d" % [who, s.team, Rules.size_index(s.size_class)]


## Close the trip of ship `uid` as `end` ("docked", "mended" or "died"); `drain` says that the crew's drain ended it.
func _close(world: World, uid: int, end: String, drain: bool = false) -> void:
	var t: Dictionary = _open[uid]
	if t.has("share"):
		var sums: Dictionary = leaks.get_or_add(t["key"], {"trips": 0, "share": 0.0, "lived": 0, "drain": 0})
		sums["trips"] += 1
		sums["share"] += float(t["share"])
		if end != "died":
			sums["lived"] += 1
		elif drain:
			sums["drain"] += 1
	var row: Dictionary = trips.get_or_add(t["key"], {"to_bay": 0, "to_home": 0, "docked": 0, "mended": 0, "died": 0, "seconds": 0.0})
	row["to_bay" if t["bay"] else "to_home"] += 1
	row[end] += 1
	row["seconds"] += world.time - float(t["t0"])
	_open.erase(uid)


## Once for each match tick: the brains' new counts, the trips, and the time each ship spends broken.
func sample(world: World) -> void:
	if not on or world.tick_count == _sampled_tick:
		return
	_sampled_tick = world.tick_count
	_sample_fleets(world)
	for m: Minion in world.minions:
		_minions[m.uid] = true
	var live := {}
	for s: Ship in world.ships:
		if not s.alive or s.profile == null or not s.by_function:
			continue
		live[s.uid] = true
		var who := _who(s)
		if HurtRule.guns_out(s):
			_add(ticks, who + " no_gun")
		if HurtRule.weak(s):
			_add(ticks, who + " weak")
		if not HurtRule.engine_ok(s):
			_add(ticks, who + " engine_under_half")
		var brain := s.controller as PilotAI
		if brain == null:
			continue
		var seen: Dictionary = _seen.get_or_add(brain.get_instance_id(), {})
		for key: String in brain.hurt_count:
			var more := int(brain.hurt_count[key]) - int(seen.get(key, 0))
			if more > 0:
				_add(counts, who + " " + key, more)
				seen[key] = int(brain.hurt_count[key])
		if brain.state != "retreat":
			if _open.has(s.uid):
				_close(world, s.uid, "mended")
			continue
		if not _open.has(s.uid):
			var why := brain.home_why if brain.home_why != "" else ("soft" if brain.soft_retreat else "hull")
			_open[s.uid] = {"key": who + " " + why, "t0": world.time, "bay": false, "profile": s.profile}
			if why == "leak" and HurtRule.holes(s) > 0:
				# The share of the crew's time that the way takes, to where the ship is going, as the trip starts.
				var way := HurtRule.way_bay(s, brain.trip_bay) if is_instance_valid(brain.trip_bay) \
						else HurtRule.way_home(s, world.mothership(s.team))
				_open[s.uid]["share"] = float(way) / maxf(1.0, float(HurtRule.until(s, 0)))
		var bay := world.best_bay(s.team, brain.goal)
		if bay != null and brain.goal.is_equal_approx(bay.global_position):
			_open[s.uid]["bay"] = true
	for uid: int in _open.keys():
		if not live.has(uid) and (_open[uid]["profile"] as PilotProfile).state == "docked":
			_close(world, uid, "docked")


## The counts of each team's fleet about its broken squadrons (a team without an Admiral or a fleet layer has none).
func _sample_fleets(world: World) -> void:
	for t in 2:
		var ai := world.admiral_ai[t] as AdmiralAI
		if ai == null or ai.fleet == null:
			continue
		var row := {}
		for key: String in ai.fleet.counters:
			if key.begins_with("broken_"):
				row[key] = int(ai.fleet.counters[key])
		for key: String in ["broken_ok", "broken_fail", "dropped_retreat"]:
			if ai.fleet.outbox.counters.has(key):
				row[key] = int(ai.fleet.outbox.counters[key])
		if not row.is_empty():
			fleet["t%d" % t] = row


## A pilot-hull ship died: what was broken, and whether a minion did it.
func note_death(world: World, s: Ship, info: DamageInfo) -> void:
	if not on or s.profile == null or not s.by_function:
		return
	if _open.has(s.uid):
		_add(deaths, _who(s) + " on_trip")
		_close(world, s.uid, "died", info.slow)
	var who := _who(s)
	var engine := "whole"
	if HurtRule.engines_out(s):
		engine = "out"
		_add(deaths, who + " every_engine_out")
	elif HurtRule.tail_hurt(s):
		engine = "hurt"
	if HurtRule.guns_out(s):
		_add(deaths, who + " every_gun_out")
	if HurtRule.holes(s) > 0:
		_add(deaths, who + " hole_open")
	if info.slow:
		_add(deaths, who + " by_drain")
	if s.air_crew != null and not s.air_crew.can_repair():
		_add(deaths, who + " crew_under_40")
	var brain := s.controller as PilotAI
	if brain != null and brain.doomed:
		_add(deaths, who + " doomed")
	if _minions.has(info.source_uid):
		_add(deaths, who + " by_minion_engine_" + engine)
		if s.parts != null and s.parts.booster >= 0 and s.parts.is_offline(s.parts.booster):
			_add(deaths, who + " by_minion_booster_out")


## The "hurt" value of FUN_JSON: seconds, not ticks, for the time spent broken.
func report() -> Dictionary:
	var seconds := {}
	for key: String in ticks:
		seconds[key] = int(ticks[key]) / 60
	var rows := trips.duplicate(true)
	for key: String in rows:
		var row: Dictionary = rows[key]
		row["mean_s"] = snappedf(float(row["seconds"]) / maxi(1, int(row["to_bay"]) + int(row["to_home"])), 0.1)
		row.erase("seconds")
	var leak := {}
	for key: String in leaks:
		var sums: Dictionary = leaks[key]
		leak[key] = {"trips": sums["trips"], "lived": sums["lived"], "drain": sums["drain"],
				"mean_share": snappedf(float(sums["share"]) / maxi(1, int(sums["trips"])), 0.01)}
	return {"trips": rows, "leak": leak, "counts": counts.duplicate(), "deaths": deaths.duplicate(), "seconds": seconds,
			"fleet": fleet.duplicate(true)}
