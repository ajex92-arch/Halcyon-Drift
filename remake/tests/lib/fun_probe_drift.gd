extends RefCounted
## WHAT THIS IS: the fun probe's reading of how often the computer pilots' Fighters drift, and what comes of it. It is on
## only with --fun-drift and only reads the match.
##
## HOW IT WORKS:
##   - Each drift opens its own window: the drift itself plus HIT_SECS seconds. A hit the Fighter lands on an enemy unit
##     counts for every window open at that moment (an opening-tick hit counts). A collision is no hit.
##   - A window that runs out is "whole"; the share of whole windows with a hit is "followed_share". A death, a dock or
##     the match's end makes the Fighter's open windows "cut": they are left out of the share.
##   - Three numbers stand beside these and change none of them: "followed_after" (whole windows with a hit in the
##     HIT_SECS after the drift ended, whether or not it also hit during it), "deaths_in_window" (deaths with a window
##     open, the drift or the seconds after it; "deaths_in_drift" is the drift alone) and "cut_by_end" (the windows of
##     "cut" that the match's end cut).
##   - "asked" is the pilot's drift request (ship.controls.drift), which the flight may refuse. Where the ship has the
##     flight's own flag ("drifting"), that is read instead and the line says "flown".
##   - Self boosts (only where the ship has "straight_t"): a boost that starts without the pilot's boost request.
## It only reads: no random number and no write to a unit or a brain.
##
## WHO USES IT: tests/fun_probe.gd makes one, calls start(), tick(), on_damage(), on_unit_killed() and finish(), and
## finish() prints the DRIFT_JSON line.

## Helper maths (ratios, rounding).
const FunStats := preload("res://tests/lib/fun_stats.gd")
## Seconds after a drift in which a hit still counts for it.
const HIT_SECS := 2.0

## True with --fun-drift.
var on := false
## True once a watched ship had a "straight_t" (the game has the self-boost rule).
var has_boost_rule := false
## True once a ship had the flight's "drifting" flag.
var has_flown := false
## The lines finish() printed.
var lines: Array[String] = []
## The running match (set by start()).
var world: World = null
## Seconds alive of all computer Fighters together.
var secs := 0.0
## Drifts begun.
var drifts := 0
## Whole windows with a hit.
var followed := 0
## Windows that ran out.
var whole := 0
## Windows cut short by a death, a dock or the match's end.
var cut := 0
## Fighters that died while drifting.
var deaths := 0
## Whole windows with a hit after the drift had ended.
var followed_after := 0
## Fighters that died with a window open.
var window_deaths := 0
## Windows cut by the match's end (they are in `cut` too).
var cut_by_end := 0
## Boosts that started without the pilot asking.
var self_boosts := 0
## The world's tick count at the last sample.
var _last_tick := 0
## Per uid: its open windows, each {"until" (-1 while the drift runs), "hit", "after" (a hit once the drift had ended)}.
var _open := {}
## Per uid: whether it was drifting at the last note.
var _was := {}
## Per uid: whether it was boosting at the last note.
var _boost := {}


## Begin watching match `w`; on only when --fun-drift was given.
func start(w: World) -> void:
	world = w
	_last_tick = w.tick_count
	var v: Variant = Game.opt("fun-drift")
	on = v != null and (str(v) == "true" or str(v) == "on")


## A hit landed by ship `uid` at match time `now`.
func note_hit(uid: int, now: float) -> void:
	for e: Dictionary in _open.get(uid, []):
		if float(e["until"]) < 0.0 or now <= float(e["until"]):
			e["hit"] = true
			if float(e["until"]) >= 0.0:
				e["after"] = true


## Ship `uid` left the match or died: windows that ran out are whole, the others are cut.
func cut_off(uid: int, now: float) -> void:
	close_old(now)
	cut += (_open.get(uid, []) as Array).size()
	_open.erase(uid)
	_was.erase(uid)
	_boost.erase(uid)


## Ship `uid` died at `now`, drifting or not.
func note_death(uid: int, drifting: bool, now: float) -> void:
	note_drift(uid, drifting, now)
	if drifting:
		deaths += 1
	close_old(now)
	if not (_open.get(uid, []) as Array).is_empty():
		window_deaths += 1
	cut_off(uid, now)


## Whether ship `uid` boosts now, and whether its pilot asks to (`key`).
func note_boost(uid: int, boosting: bool, key: bool) -> void:
	if has_boost_rule and boosting and not key and not _boost.get(uid, false):
		self_boosts += 1
	_boost[uid] = boosting


## True for a computer pilot's Fighter.
func is_mine(u: Unit) -> bool:
	return u is Ship and (u as Ship).hull_id == "fighter" and (u as Ship).profile != null and (u as Ship).profile.is_ai_pilot()


## Whether ship `s` drifts: the flight's flag where the game has it, else the pilot's request.
func flying(s: Ship) -> bool:
	if "drifting" in s:
		has_flown = true
		return bool(s.get("drifting"))
	return s.controls.drift


## Whether ship `uid` drifts at `now`: a new drift opens a window, a drift that ends starts the window's last seconds.
func note_drift(uid: int, drifting: bool, now: float) -> void:
	if not _open.has(uid):
		_open[uid] = []
	if drifting and not _was.get(uid, false):
		drifts += 1
		_open[uid].append({"until": -1.0, "hit": false, "after": false})
	elif not drifting and _was.get(uid, false):
		for e: Dictionary in _open[uid]:
			if float(e["until"]) < 0.0:
				e["until"] = now + HIT_SECS
	_was[uid] = drifting


## Count every window that has run out by `now`.
func close_old(now: float) -> void:
	for uid: int in _open:
		var keep: Array = []
		for e: Dictionary in _open[uid]:
			if float(e["until"]) >= 0.0 and now > float(e["until"]):
				whole += 1
				followed += 1 if e["hit"] else 0
				followed_after += 1 if e["after"] else 0
			else:
				keep.append(e)
		_open[uid] = keep


## Sample every computer Fighter for the ticks the world ran since the last call (`dt` = one tick).
func tick(dt: float) -> void:
	var n := 0 if world == null else world.tick_count - _last_tick
	if not on or n <= 0:
		return
	_last_tick = world.tick_count
	var now := world.time
	var seen := {}
	for s: Ship in world.ships:
		if not s.alive or not is_mine(s):
			continue
		seen[s.uid] = true
		secs += dt * n
		note_drift(s.uid, flying(s), now)
		if "straight_t" in s:
			has_boost_rule = true
			note_boost(s.uid, s.boosting, s.controls.boost)
	close_old(now)
	for uid: int in _open.keys():
		if not seen.has(uid):
			cut_off(uid, now)


## A hit on `target` (Events.damage_applied).
func on_damage(target: Node, info: RefCounted) -> void:
	var u := target as Unit
	var d := info as DamageInfo
	if not on or u == null or d == null or d.kind == Rules.W_COLLISION or u.team == d.source_team:
		return
	if d.source != null and is_instance_valid(d.source) and is_mine(d.source):
		note_drift(d.source_uid, flying(d.source as Ship), world.time)
	note_hit(d.source_uid, world.time)


## Unit `u` died (Events.unit_killed).
func on_unit_killed(u: Unit) -> void:
	if on and is_mine(u):
		note_death(u.uid, flying(u as Ship), world.time)


## Everything measured. A rate or share with nothing to divide by is null; "self_boosts" is null without the rule.
func results() -> Dictionary:
	var mins := secs / 60.0
	var boosts: Variant = null
	if has_boost_rule:
		boosts = self_boosts
	return {"counted": "flown" if has_flown else "asked", "fighter_minutes": snappedf(mins, 0.001), "drifts": drifts,
		"drifts_per_10min": FunStats.snap(FunStats.ratio(10.0 * drifts, mins), 0.001), "followed_by_hit": followed,
		"whole_windows": whole, "cut": cut, "followed_share": FunStats.snap(FunStats.ratio(float(followed), float(whole)), 0.001),
		"deaths_in_drift": deaths, "self_boosts": boosts, "hit_secs": HIT_SECS,
		"followed_after": followed_after, "deaths_in_window": window_deaths, "cut_by_end": cut_by_end}


## Cut the open windows and print the DRIFT_JSON line (only when on).
func finish() -> void:
	if not on:
		return
	close_old(world.time)
	for uid: int in _open.keys():
		cut_by_end += (_open[uid] as Array).size()
		cut_off(uid, world.time)
	lines.append("DRIFT_JSON " + JSON.stringify(results()))
	print(lines.back())
