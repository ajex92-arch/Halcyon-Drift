extends RefCounted
## WHAT THIS IS: the part of the fun probe that counts, FOR EACH TEAM, what the AI week's new rules are meant to
## change, so that two teams of one match under different rules can be told apart (most numbers of FUN_JSON are for
## both teams together). "Pilot's ship" below = the ship of a computer pilot (PilotProfile.is_ai_pilot(): no Admiral,
## no bought ship, no wingman). An escape craft and an abandoned wreck are not looked at.
##
## HOW IT WORKS: it only READS. It rolls no random number, gives no order, writes no field of a ship or a brain and
## asks no rule's class, so it works in a build with or without the new rules. fun_probe.gd hands it every death,
## destroyed turret and hit, and calls tick() each tick: every tick it looks for launches (a new ship's uid on a
## pilot's profile), every EVERY_TICKS ticks at the rest.
##   A MOMENT is the state of the world round one pilot's ship, never the pilot's choice. The ship is smaller than a
## frigate and its seat holds a lane (role top, mid or bot, whatever its brain does now), or it is the jungle pilot's
## while it helps a lane. Two kinds, counted apart:
##     hunt    an enemy ship smaller than a frigate that its team sees is within SEEK of it, AND at its own place or at
##             such an enemy's place the enemy's minions (seen ones) outweigh its own side's by WEIGHT_LIMIT or more;
##     danger  the enemies round it (seen ships within CLOSE_R, seen minions within WEIGH_R) are at least twice its own
##             side in the same two circles (itself counted), AND its shields are below full.
## A moment begins with the first look at which this is so after more than CALM_S without it (or since the launch),
## and ends with the last look at which it was so.
##   results(), one dictionary for each team (it changes nothing; open moments count as they stand):
##     launches, lost, lost_minion   launches; pilots' ships lost; of these with a minion's killing blow. An abandoned
##                                   wreck's end counts in "lost" only, an escape craft's death nowhere.
##     lost_first_20, lost_first_30  lost within 20 / 30 seconds of launch
##     lost_alone                    lost with no other ship of its side within CLOSE_R
##     hunt, danger                  {"n": moments, "s": seconds from first to last look, "lost": ships lost in their
##                                   own moment or up to LOST_S after it, "lost_after": more than that and up to
##                                   AFTER_S after it, "dmg30": the pilot's damage_done in the DMG_S seconds after
##                                   each moment began, summed, "more": moments that began with our ships within
##                                   CLOSE_R (itself counted) at least MORE_BY more than the seen enemy ships there,
##                                   "more_lost": the "lost" of those}
##     dmg_ships                     damage the pilots did to enemy ships (null without the per-hit event)
##     ms_hit_s                      match second of the own mothership's first hull damage, -1 for none
##     ms_minion_5min, ms_minion     percent of its full hull the own mothership lost to minions in the MS_S seconds
##                                   after that, and in all (null without the per-hit event)
##     wave_home_s, wave_home_ships  seconds with WAVE_MIN or more enemy minions within HOME_R of the own mothership's
##                                   hull; the mean number of own pilots' ships within HOME_R then (-1 for none)
##     turrets_lost                  own turrets destroyed on lane sites, by lane
##     squad1_s, squad1_gone_s       first second with a living ship of a bought squadron; the second when that record
##                                   had no living ship, none aboard and no refit (-1 for never)
##
## WHO USES IT: tests/fun_probe.gd ("aiw" in FUN_JSON and the AIW_COST line) and tests/aiw_probe_check.gd.

## The part looks at the match (but for launches) every this many ticks.
const EVERY_TICKS := 15
## The seconds one look stands for.
const STEP_S := EVERY_TICKS / 60.0
## How near an enemy ship makes a hunt moment, by our ship's size class (Snub or Fighter size, then Corvette size).
const SEEK := [2600.0, 2000.0]
## Minions are counted round a place within exactly this.
const WEIGH_R := 900.0
## The weight at which a place is heavy.
const WEIGHT_LIMIT := 3
## What each minion type weighs (a type not named here weighs nothing).
const POINTS := {"fighter": 1, "corvette": 2}
## The distance ships are counted within: for "alone", "danger" and "more of us".
const CLOSE_R := 1500.0
## A moment joins a flicker up to this long.
const CALM_S := 5.0
## "Lost": up to this long after a moment's last look.
const LOST_S := 10.0
## "Lost after": up to this long after it.
const AFTER_S := 40.0
## The damage window after a moment's beginning.
const DMG_S := 30.0
## "More of us": own ships less enemy ships, at least.
const MORE_BY := 2
## The first minutes of the mothership's hurt.
const MS_S := 300.0
## "At home": within this of the own mothership's hull.
const HOME_R := 7000.0
## So many enemy minions at home make a wave.
const WAVE_MIN := 8
## The two kinds of moments.
const KINDS := ["hunt", "danger"]
## The killing-blow test shared with the kill book.
const KillsPart := preload("res://tests/lib/fun_probe_kills.gd")

## True when the per-hit event is on (fun_probe sets it); without it the hit numbers are null.
var hooked := false
## Microseconds the part has used (the AIW_COST line; not in FUN_JSON).
var spent_us := 0
## The tick of the next look.
var _next_tick := 0
## One record of numbers for each team.
var _teams: Array = []
## Pilot's ship uid -> {"ship", "hunt": {"last", "more"}, "danger": {"last", "more"}} for the living ones.
var _ships := {}
## PilotProfile -> the uid of the last ship counted as a launch.
var _launched := {}
## Ship uid -> true for the deaths counted.
var _dead := {}
## PilotProfile -> {"last": damage_done at the last look, "open": [[kind, end of window], ...]}.
var _pilots := {}
## The living minions of each team, taken anew at each look.
var _minions: Array = [[], []]
## Weights already worked out in this look: ship uid and team -> weight.
var _weights := {}


## Start both teams' numbers at nothing.
func _init() -> void:
	for t in 2:
		var row := {"launches": 0, "lost": 0, "lost_minion": 0, "lost_first_20": 0, "lost_first_30": 0, "lost_alone": 0,
			"dmg_ships": 0.0, "ms_hit_s": -1.0, "hull_max": 0.0, "ms_5min": 0.0, "ms_all": 0.0, "wave_n": 0, "wave_ships": 0,
			"turrets": {"top": 0, "mid": 0, "bot": 0}, "squad": -1, "squad1_s": -1.0, "squad1_gone_s": -1.0}
		for kind: String in KINDS:
			row[kind] = {"n": 0, "s": 0.0, "lost": 0, "lost_after": 0, "dmg30": 0.0, "more": 0, "more_lost": 0}
		_teams.append(row)


## Called every tick: count the launches, and look at the match when it is time.
func tick(world: World) -> void:
	var from := Time.get_ticks_usec()
	for p: PilotProfile in world.profiles:
		var held: Variant = p.ship
		if held != null and is_instance_valid(held) and p.is_ai_pilot() and p.team <= 1 and _sound(held as Ship):
			_record(held as Ship)
	if world.tick_count >= _next_tick:
		_next_tick = world.tick_count + EVERY_TICKS
		_look(world)
	spent_us += Time.get_ticks_usec() - from


## A unit died (`u`; `d` the killing blow): count a pilot's ship, once.
func on_unit_killed(world: World, u: Unit, d: DamageInfo) -> void:
	var from := Time.get_ticks_usec()
	if u.kind == Unit.K_SHIP and _is_pilots(u as Ship) and not (u as Ship).escape_craft and not _dead.has(u.uid):
		_count_loss(world, u as Ship, d)
	spent_us += Time.get_ticks_usec() - from


## A turret was destroyed: count it to its owner when it stood on a lane site.
func on_turret_destroyed(t: Node) -> void:
	var tu := t as Turret
	if tu == null or tu.team > 1 or tu.node == null or not MapLayout.is_lane_site_kind(tu.node.node_kind):
		return
	var by_lane: Dictionary = _teams[tu.team]["turrets"]
	if by_lane.has(tu.node.lane):
		by_lane[tu.node.lane] += 1


## One hit (Events.damage_applied): pilots' damage to enemy ships, and the motherships' hull.
func on_damage(world: World, target: Node, info: RefCounted, amount: float, hull_dmg: float) -> void:
	var from := Time.get_ticks_usec()
	var u := target as Unit
	var d := info as DamageInfo
	if u != null and d != null and u.kind == Unit.K_SHIP:
		var by := d.source_profile as PilotProfile
		if by != null and by.is_ai_pilot() and by.team <= 1 and by.team != u.team:
			_teams[by.team]["dmg_ships"] += amount
	elif u != null and u.kind == Unit.K_MOTHERSHIP and hull_dmg > 0.0 and u.team <= 1:
		var row: Dictionary = _teams[u.team]
		if float(row["ms_hit_s"]) < 0.0:
			row["ms_hit_s"] = world.time
			row["hull_max"] = (u as Mothership).hull_max
		if d != null and d.source_profile == null and d.source_is_minion:
			row["ms_all"] += hull_dmg
			if world.time - float(row["ms_hit_s"]) <= MS_S:
				row["ms_5min"] += hull_dmg
	spent_us += Time.get_ticks_usec() - from


## The numbers, [team 0, team 1].
func results() -> Array:
	var out: Array = []
	for t in 2:
		var row: Dictionary = _teams[t]
		var full := maxf(1.0, float(row["hull_max"]))
		var wave := int(row["wave_n"])
		var r := {}
		for key: String in ["launches", "lost", "lost_minion", "lost_first_20", "lost_first_30", "lost_alone"]:
			r[key] = int(row[key])
		for kind: String in KINDS:
			var k: Dictionary = (row[kind] as Dictionary).duplicate()
			k["s"] = snappedf(float(k["s"]), 0.1)
			k["dmg30"] = snappedf(float(k["dmg30"]), 0.1)
			r[kind] = k
		r["dmg_ships"] = snappedf(float(row["dmg_ships"]), 0.1) if hooked else null
		r["ms_hit_s"] = snappedf(float(row["ms_hit_s"]), 0.1)
		r["ms_minion_5min"] = snappedf(100.0 * float(row["ms_5min"]) / full, 0.1) if hooked else null
		r["ms_minion"] = snappedf(100.0 * float(row["ms_all"]) / full, 0.1) if hooked else null
		r["wave_home_s"] = snappedf(float(wave) * STEP_S, 0.1)
		r["wave_home_ships"] = snappedf(float(row["wave_ships"]) / float(wave), 0.01) if wave > 0 else -1.0
		r["turrets_lost"] = (row["turrets"] as Dictionary).duplicate()
		r["squad1_s"] = snappedf(float(row["squad1_s"]), 0.1)
		r["squad1_gone_s"] = snappedf(float(row["squad1_gone_s"]), 0.1)
		out.append(r)
	return out


## True for the ship of a computer pilot.
func _is_pilots(s: Ship) -> bool:
	return s.profile != null and s.profile.is_ai_pilot() and s.team <= 1


## True for a ship that is looked at: alive, not an abandoned wreck, not an escape craft, of one of the two teams.
func _sound(s: Ship) -> bool:
	return s.alive and s.wreck == null and not s.escape_craft and s.team <= 1


## The record of pilot's ship `s`, made (and its launch counted) when its uid is new on the profile.
func _record(s: Ship) -> Dictionary:
	if int(_launched.get(s.profile, -1)) != s.uid:
		_launched[s.profile] = s.uid
		_teams[s.team]["launches"] += 1
	if not _ships.has(s.uid):
		_ships[s.uid] = {"ship": s, "hunt": {"last": -1.0, "more": false}, "danger": {"last": -1.0, "more": false}}
	return _ships[s.uid]


## Count the death of pilot's ship `s`.
func _count_loss(world: World, s: Ship, d: DamageInfo) -> void:
	_dead[s.uid] = true
	var row: Dictionary = _teams[s.team]
	row["lost"] += 1
	if s.wreck != null:
		_ships.erase(s.uid)
		return
	var rec := _record(s)
	var now := world.time
	if d.source_is_minion and d.kind != Rules.W_COLLISION and KillsPart.pilot_of(d) == null:
		row["lost_minion"] += 1
	if now - s.launched_at <= 20.0:
		row["lost_first_20"] += 1
	if now - s.launched_at <= 30.0:
		row["lost_first_30"] += 1
	var alone := true
	for o: Ship in world.ships:
		if o != s and o != null and is_instance_valid(o) and _sound(o) and o.team == s.team \
				and s.global_position.distance_squared_to(o.global_position) <= CLOSE_R * CLOSE_R:
			alone = false
			break
	if alone:
		row["lost_alone"] += 1
	for kind: String in KINDS:
		var m: Dictionary = rec[kind]
		if float(m["last"]) < 0.0:
			continue
		var since := now - float(m["last"])
		if since <= LOST_S:
			row[kind]["lost"] += 1
			if m["more"]:
				row[kind]["more_lost"] += 1
		elif since <= AFTER_S:
			row[kind]["lost_after"] += 1
	_ships.erase(s.uid)


## One look at the match.
func _look(world: World) -> void:
	var now := world.time
	var ships: Array[Ship] = []
	var crews := {}
	for s: Ship in world.ships:
		if s == null or not is_instance_valid(s) or not _sound(s):
			continue
		ships.append(s)
		if s.profile != null and s.profile.is_crew:
			crews[s.profile.squad_id] = int(crews.get(s.profile.squad_id, 0)) + 1
	_minions = [[], []]
	for m: Minion in world.minions:
		if m != null and is_instance_valid(m) and m.alive and m.kind == Unit.K_MINION and m.team <= 1:
			_minions[m.team].append(m)
	_look_damage(world, now)
	for uid: int in _ships.keys():
		var held: Variant = _ships[uid]["ship"]
		if not is_instance_valid(held) or not _sound(held as Ship):
			_ships.erase(uid)
	_weights.clear()
	for s: Ship in ships:
		if _is_pilots(s):
			_look_ship(world, s, ships, now)
	_look_home(world, ships)
	_look_squads(world, crews, now)


## Add what each pilot's damage grew by to every moment window of theirs that is still open.
func _look_damage(world: World, now: float) -> void:
	for p: PilotProfile in world.profiles:
		if not p.is_ai_pilot() or p.team > 1:
			continue
		var held: Variant = _pilots.get(p)
		if held == null:
			_pilots[p] = {"last": p.damage_done, "open": []}
			continue
		var grew := p.damage_done - float(held["last"])
		held["last"] = p.damage_done
		var still: Array = []
		for w: Array in held["open"]:
			if now <= float(w[1]):
				_teams[p.team][w[0]]["dmg30"] += grew
				still.append(w)
		held["open"] = still


## One pilot's ship: is each kind of moment so now.
func _look_ship(world: World, s: Ship, ships: Array[Ship], now: float) -> void:
	var rec := _record(s)
	if s.size_class >= Rules.SIZE_LARGE or not _holds_lane(world, s):
		return
	for kind: String in KINDS:
		if not (_hunt(s, ships) if kind == "hunt" else _danger(s, ships)):
			continue
		var m: Dictionary = rec[kind]
		var count: Dictionary = _teams[s.team][kind]
		if float(m["last"]) < 0.0 or now - float(m["last"]) > CALM_S + STEP_S * 0.5:
			count["n"] += 1
			m["more"] = _more_of_us(s, ships)
			if m["more"]:
				count["more"] += 1
			var held: Variant = _pilots.get(s.profile)
			if held != null:
				held["open"].append([kind, now + DMG_S])
		else:
			count["s"] += now - float(m["last"])
		m["last"] = now


## True when the seat of `s` holds a lane, or it is the jungle pilot's while it helps one.
func _holds_lane(world: World, s: Ship) -> bool:
	var role := s.profile.role
	if role == "top" or role == "mid" or role == "bot":
		return true
	if role != "jungle":
		return false
	var b := world.pilot_ai.get(s.profile) as PilotAI
	return b != null and b.goals != null and b.goals.helping_lane


## True when the world round `s` is that of a hunt moment.
func _hunt(s: Ship, ships: Array[Ship]) -> bool:
	var reach: float = SEEK[s.size_class]
	var here := false
	var here_known := false
	for e: Ship in ships:
		if e.team == s.team or e.size_class >= Rules.SIZE_LARGE \
				or s.global_position.distance_squared_to(e.global_position) > reach * reach or not e.visible_to(s.team):
			continue
		if not here_known:
			here = _weight(s, s.team) >= WEIGHT_LIMIT
			here_known = true
		if here or _weight(e, s.team) >= WEIGHT_LIMIT:
			return true
	return false


## True when the world round `s` is that of a danger moment.
func _danger(s: Ship, ships: Array[Ship]) -> bool:
	if s.shields == null or s.shields.total() >= s.shields.max_total - 0.01:
		return false
	var p := s.global_position
	var own := 0
	var foes := 0
	for o: Ship in ships:
		if p.distance_squared_to(o.global_position) > CLOSE_R * CLOSE_R:
			continue
		if o.team == s.team:
			own += 1
		elif o.visible_to(s.team):
			foes += 1
	for t in 2:
		for m: Minion in _minions[t]:
			if p.distance_squared_to(m.global_position) > WEIGH_R * WEIGH_R:
				continue
			if t == s.team:
				own += 1
			elif m.visible_to(s.team):
				foes += 1
	return foes >= 2 * own


## The weight at the place of ship `at` for `team`: the enemy's seen minion points less its own.
func _weight(at: Ship, team: int) -> int:
	var key := at.uid * 2 + team
	if _weights.has(key):
		return _weights[key]
	var p := at.global_position
	var w := 0
	for t in 2:
		for m: Minion in _minions[t]:
			if p.distance_squared_to(m.global_position) > WEIGH_R * WEIGH_R:
				continue
			if t == team:
				w -= int(POINTS.get(m.mtype, 0))
			elif m.visible_to(team):
				w += int(POINTS.get(m.mtype, 0))
	_weights[key] = w
	return w


## True when our ships within CLOSE_R of `s` (itself counted) are at least MORE_BY more than the seen enemy ships.
func _more_of_us(s: Ship, ships: Array[Ship]) -> bool:
	var n := 0
	for o: Ship in ships:
		if s.global_position.distance_squared_to(o.global_position) > CLOSE_R * CLOSE_R:
			continue
		if o.team == s.team:
			n += 1
		elif o.visible_to(s.team):
			n -= 1
	return n >= MORE_BY


## Each mothership: is an enemy wave at home, and how many own pilots' ships are there with it.
func _look_home(world: World, ships: Array[Ship]) -> void:
	for t in 2:
		var home := world.mothership(t)
		if home == null or not home.alive:
			continue
		var n := 0
		for m: Minion in _minions[1 - t]:
			if home.hull_dist(m.global_position) <= HOME_R:
				n += 1
		if n < WAVE_MIN:
			continue
		_teams[t]["wave_n"] += 1
		for s: Ship in ships:
			if s.team == t and _is_pilots(s) and home.hull_dist(s.global_position) <= HOME_R:
				_teams[t]["wave_ships"] += 1


## Each team's first bought squadron: when it first had a ship, and when it had none left anywhere.
func _look_squads(world: World, crews: Dictionary, now: float) -> void:
	for t in 2:
		var row: Dictionary = _teams[t]
		if int(row["squad"]) < 0:
			var first: Squad = null
			for id: int in world.squads:
				var q := world.squads[id] as Squad
				if q == null or q.team != t or q.kind != "squadron" or int(crews.get(q.id, 0)) == 0:
					continue
				if first == null or q.created_tick < first.created_tick or (q.created_tick == first.created_tick and q.id < first.id):
					first = q
			if first == null:
				continue
			row["squad"] = first.id
			row["squad1_s"] = now
			continue
		if float(row["squad1_gone_s"]) >= 0.0:
			continue
		var rec := world.squads.get(int(row["squad"])) as Squad
		if rec == null or (int(crews.get(rec.id, 0)) == 0 and rec.aboard == 0 and rec.refit_item == ""):
			row["squad1_gone_s"] = now
