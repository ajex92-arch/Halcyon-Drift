extends RefCounted
## WHAT THIS IS: the fun probe's reading of how Fighter-hulled units fight and how wingmen and bought crews fly. It is
## on only with --fun-wings and only reads the match.
##
## HOW IT WORKS:
##   - Four classes of Fighter are told apart: "minion" (a fighter minion), "wingman" and "crew" (a ship of a wingman
##     squad or of a bought squadron, by its crew seat), and "pilot" (a computer pilot's Fighter). Each gets its minutes
##     alive, the hits it lands on enemy units and its kills of enemy units. A collision is no hit and no kill.
##   - Wingmen and crews of any hull are also followed on their own: minutes alive, ships lost, trips home (a squad turns
##     to go home), and how often they are near their place: a sample is taken while they are not on a trip home and the
##     squad has a "catching up" flag, and it counts as near while that flag is off.
## It only reads: it never calls WingmanAI._slot or SquadronThink.slot_of (they write the squad's heading), draws no
## random number and writes to no unit, brain or squad.
##
## WHO USES IT: tests/fun_probe.gd makes one, calls start(), tick(), on_damage(), on_unit_killed() and finish(), and
## finish() prints the WINGS_JSON line.

## Helper maths (ratios, rounding).
const FunStats := preload("res://tests/lib/fun_stats.gd")

## True with --fun-wings.
var on := false
## The lines finish() printed.
var lines: Array[String] = []
## The running match (set by start()).
var world: World = null
## Per Fighter class: seconds alive, hits landed and kills.
var fighter := {}
## Per wing kind: seconds alive, ships lost, trips home, and the near samples (seen) and how many were near.
var wing := {}
## The class of every unit seen, by uid (a dead unit's blows still find it).
var _class_by_uid := {}
## Whether each wing ship was on a trip home at its last sample, by uid.
var _home := {}
## The world's tick count at the last sample.
var _last_tick := 0


## Make the empty books.
func _init() -> void:
	for c: String in ["minion", "wingman", "crew", "pilot"]:
		fighter[c] = {"secs": 0.0, "hits": 0, "kills": 0}
	for k: String in ["wingman", "crew"]:
		wing[k] = {"secs": 0.0, "lost": 0, "trips_home": 0, "seen": 0, "near": 0}


## Add `n` to count `key` of Fighter class `c` (nothing when `c` is no class).
func add(c: String, key: String, n: Variant = 1) -> void:
	if fighter.has(c):
		fighter[c][key] += n


## A ship of wing kind `kind` was lost (nothing when `kind` is no wing kind).
func add_lost(kind: String) -> void:
	if wing.has(kind):
		wing[kind]["lost"] += 1


## The Fighter class of a unit with these facts, or "" for none. `kind_id` is the minion type or the hull id.
func class_for(is_minion: bool, kind_id: String, is_crew: bool, slot: int, is_ai: bool) -> String:
	if kind_id != "fighter":
		return ""
	if is_minion:
		return "minion"
	if is_crew:
		return "wingman" if slot >= Crew.WING_SLOT_FIRST else "crew"
	return "pilot" if is_ai else ""


## The Fighter class of unit `u`, or "".
func class_of(u: Unit) -> String:
	if u is Minion:
		return class_for(true, (u as Minion).mtype, false, 0, false)
	if u is Ship and (u as Ship).profile != null:
		var s := u as Ship
		return class_for(false, s.hull_id, Squads.is_crew(s.profile), s.profile.slot, s.profile.is_ai_pilot())
	return ""


## The wing kind of unit `u` ("wingman" or "crew"), or "" when it is not a crew's ship.
func _wing_of(u: Unit) -> String:
	if u is Ship and Squads.is_crew((u as Ship).profile):
		return "wingman" if (u as Ship).profile.slot >= Crew.WING_SLOT_FIRST else "crew"
	return ""


## One sample of a wing ship: `secs` of life, whether it is on a trip home (`home`) and its squad's catching flag (or null).
func add_wing_sample(kind: String, uid: int, secs: float, home: bool, catching: Variant) -> void:
	if not wing.has(kind):
		return
	wing[kind]["secs"] += secs
	if home and not _home.get(uid, false):
		wing[kind]["trips_home"] += 1
	_home[uid] = home
	if not home and typeof(catching) != TYPE_NIL:
		wing[kind]["seen"] += 1
		if not catching:
			wing[kind]["near"] += 1


## Begin watching match `w`; on only when --fun-wings was given.
func start(w: World) -> void:
	world = w
	_last_tick = w.tick_count
	var v: Variant = Game.opt("fun-wings")
	on = v != null and (str(v) == "true" or str(v) == "on")


## The class of `u`, worked out once and kept.
func _seen(u: Unit) -> String:
	if not _class_by_uid.has(u.uid):
		_class_by_uid[u.uid] = class_of(u)
	return _class_by_uid[u.uid]


## Sample every living unit for the ticks the world ran since the last call (`dt` = one tick).
func tick(dt: float) -> void:
	var n := 0 if world == null else world.tick_count - _last_tick
	if not on or n <= 0:
		return
	_last_tick = world.tick_count
	var step := dt * n
	var units: Array = []
	units.append_array(world.minions)
	units.append_array(world.ships)
	for u: Unit in units:
		if not u.alive:
			continue
		add(_seen(u), "secs", step)
		var kind := _wing_of(u)
		if kind != "":
			var st := _state(u as Ship)
			add_wing_sample(kind, u.uid, step, st[0], st[1])


## [on a trip home, the catching flag or null]. Reads only.
func _state(s: Ship) -> Array:
	var b: Variant = s.controller
	if b is SquadronBrain:
		var sq: Squad = b.sq
		if sq == null or not sq.engine.has("mode"):
			return [false, null]
		return [str(sq.engine["mode"]) == "retreat", sq.engine.get("catching")]
	if b is WingmanAI:
		var rec: Squad = b.rec
		return [str(b.mode) == "home", null if rec == null else rec.engine.get("catching")]
	return [false, null]


## The class of the unit that dealt blow `d` ("" when unknown).
func _class_from(d: DamageInfo) -> String:
	if d.source != null and is_instance_valid(d.source):
		return _seen(d.source)
	return str(_class_by_uid.get(d.source_uid, ""))


## A hit on `target` (Events.damage_applied).
func on_damage(target: Node, info: RefCounted) -> void:
	var u := target as Unit
	var d := info as DamageInfo
	if on and u != null and d != null and d.kind != Rules.W_COLLISION and u.team != d.source_team:
		_seen(u)
		add(_class_from(d), "hits")


## Unit `u` died from blow `d` (Events.unit_killed).
func on_unit_killed(u: Unit, d: DamageInfo) -> void:
	if not on:
		return
	_seen(u)
	add_lost(_wing_of(u))
	if d.kind != Rules.W_COLLISION and u.team != d.source_team:
		add(_class_from(d), "kills")


## Everything measured: per Fighter class its minutes, hits, kills and both rates per minute; per wing kind its minutes,
## ships lost, trips home, near samples and near share. A rate or share with nothing to divide by is null.
func results() -> Dictionary:
	var by_class := {}
	for c: String in fighter:
		var e: Dictionary = fighter[c]
		var mins := float(e["secs"]) / 60.0
		by_class[c] = {"minutes": snappedf(mins, 0.001), "hits": e["hits"], "kills": e["kills"],
			"hits_per_min": FunStats.snap(FunStats.ratio(float(e["hits"]), mins), 0.001),
			"kills_per_min": FunStats.snap(FunStats.ratio(float(e["kills"]), mins), 0.001)}
	var by_wing := {}
	for k: String in wing:
		var e: Dictionary = wing[k]
		by_wing[k] = {"minutes": snappedf(float(e["secs"]) / 60.0, 0.001), "lost": e["lost"], "trips_home": e["trips_home"],
			"near_samples": e["seen"], "near_share": FunStats.snap(FunStats.ratio(float(e["near"]), float(e["seen"])), 0.001)}
	return {"fighter": by_class, "wing": by_wing,
		"near_note": "Crew near_share weights ships by their squad's shared catching flag. Outside escort the guide is excluded from the distance test."}


## Print the WINGS_JSON line (only when on).
func finish() -> void:
	if on:
		lines.append("WINGS_JSON " + JSON.stringify(results()))
		print(lines.back())
