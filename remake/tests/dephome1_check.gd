extends Node
## WHAT THIS IS: the check of "the deputy brings the fleet home": while the deputy leads (the person who plays the
## Admiral has given no input for 90 seconds) and enemy big ships stand at the mothership, its Admiral calls the
## squadrons it may lead home, as a computer Admiral does, and nothing more once the person is back.
##
## HOW IT WORKS: one match with a human Admiral (no waves, no computer pilots, no computer Admiral). The alarm is real:
## two enemy destroyers are held at our mothership (kept whole and in sight). The squadrons are bought by hand and put far
## from home when an alarm starts. The order of the run: the alarm with the person there and the deputy off; the alarm
## with the deputy on and the person there; 90 silent seconds; the alarm with the deputy away (who is called, who stays);
## the alarm over; a second alarm in which the person comes back; last, the deputy away under "order_hold" off (the old
## rules of an older recording), which calls nobody. Each case prints "dephome1_check: PASS <name>" or
## "dephome1_check: FAIL <name>: <what>", "reached" lines say what the match really held, and the last lines are
## "dephome1_check: <n> checks, <k> failures" and, only when k is 0, "dephome1_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=pause --no-pilots --no-jungle --no-admiral-ai --seed=7 --map=standard --test=dephome1_check
##
## WHO USES IT: main.gd loads it for --test=dephome1_check; the lead's check list runs it.

## How far from the mothership the enemy destroyers are held, and how far the far squadrons are put (world units).
const FOE_DIST := 3000.0
const FAR := 9500.0
## A Move whose target is this near the defend point, or the rally point, counts as "to" it.
const NEAR := 2000.0

## The running match (set by setup()).
var world: World
## How many checks were made and how many failed.
var checks := 0
var fails := 0
## True once the cases have started.
var _started := false
## The enemy destroyers that hold the alarm on (empty for no alarm).
var _foes: Array = []
## Where they are held, from the mothership.
var _foe_at := Vector2(FOE_DIST, 0.0)


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Start the cases in the first frame.
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every case, then the result.
func _run() -> void:
	var dep: Deputy = world.orders.deputy
	var team := world.human_team
	_check("setup a human Admiral's seat with a deputy", dep != null and str(world.teams[team].admiral) == "human", "admiral %s" % str(world.teams[team].admiral))
	if dep == null:
		_done()
		return
	var ms := world.mothership(team).global_position
	var free := _spawn(team, ms + Vector2(FAR, -1500.0))
	var moved := _spawn(team, ms + Vector2(FAR, 0.0))
	var goal := _spawn(team, ms + Vector2(FAR, 1500.0))
	var going := _spawn(team, ms + Vector2(FAR - 1500.0, 2500.0))
	var all: Array = [free, moved, goal, going]
	await _ticks(5)

	# The person is there, the deputy off: no order to anybody.
	await _alarm(true)
	var before := _marks(all)
	await _ticks(600)
	_check("s1 the person there, the deputy off: nothing is called", _marks(all) == before, "%s, now %s" % [str(before), str(_marks(all))])
	await _alarm(false)

	# The person's orders, then the deputy on while the person is there.
	_order(team, OrderKinds.MOVE, [moved.id], "point", Vector2i(ms + Vector2(FAR, 0.0)))
	_order(team, OrderKinds.DEFEND, [goal.id], "point", Vector2i(ms + Vector2(FAR, 1500.0)))
	_order(team, OrderKinds.DEPUTY, [], "none", 0, {"preset": "balanced"})
	await _alarm(true)
	before = _marks(all)
	await _ticks(600)
	_check("s2 the deputy on, the person there: nothing is called", dep.preset == "balanced" and not dep.away and _marks(all) == before, "preset %s away %s, %s, now %s" % [dep.preset, str(dep.away), str(before), str(_marks(all))])
	await _alarm(false)

	# Ninety silent seconds.
	var waited := 0
	while not dep.away and waited < 6000:
		await _ticks(60)
		waited += 60
	_check("s3 the deputy is away", dep.away, "waited %d ticks, ticks away %d" % [waited, dep.absence.ticks_away()])

	# The alarm with the deputy away.
	await _alarm(true)
	_put(free, ms + Vector2(FAR, -1500.0))
	_put(moved, ms + Vector2(FAR, 0.0))
	_put(goal, ms + Vector2(FAR, 1500.0))
	_put(going, ms + Vector2(FAR - 1500.0, 2500.0))
	free.order = {}
	goal.order = {}
	going.order = {"kind": OrderKinds.RETREAT, "target_kind": "none", "target": 0, "tick": world.tick_count, "settings": {}}
	var ts := world.teams[team] as TeamState
	var point := ts.defend_point
	var t0 := world.tick_count
	var moved_before := _mark(moved)
	var start_dist := _lead(free).distance_to(point)
	print("dephome1_check: reached: alarm %s, away %s, free squadron %d from the defend point, goal squadron %d" % [str(ts.defending(world.time)), str(dep.away), roundi(start_dist), roundi(_lead(goal).distance_to(point))])
	await _ticks(600)
	point = ts.defend_point
	_check("d0 the free squadron gets an order home within 10 s", _home(free, point, t0), "order %s, defend point %s" % [_mark(free), str(point)])
	_check("c1 the free squadron comes home", _lead(free).distance_to(point) < start_dist - 2000.0, "it is %d from the defend point, was %d" % [roundi(_lead(free).distance_to(point)), roundi(start_dist)])
	_check("c2 a squadron with a person's Move stays", _mark(moved) == moved_before and int(moved.order.get("person", 0)) == 1, "%s, was %s" % [_mark(moved), moved_before])
	_check("c3 a squadron with only a goal comes home, the goal kept", _home(goal, point, t0) and str(goal.goal.get("kind", "")) == OrderKinds.DEFEND, "order %s, goal %s" % [_mark(goal), str(goal.goal.get("kind", ""))])
	_check("c4 a squadron that goes home stays", str(going.order.get("kind", "")) == OrderKinds.RETREAT or going.aboard > 0, "order %s aboard %d" % [_mark(going), going.aboard])
	_check("c5 no talk on the feed and the switches stay off", _switches_off(team), _switch_text(team))

	# The alarm is over.
	var over := world.tick_count
	await _alarm(false)
	var rally := Vector2(free.rally)
	_check("c6 alarm over: the free squadron goes back to its gathering point", _home(free, rally, over), "order %s, rally %s" % [_mark(free), str(rally)])
	_check("c7 alarm over: the goal squadron is sent back with its goal kept", _home(goal, Vector2(goal.rally), over) and str(goal.goal.get("kind", "")) == OrderKinds.DEFEND, "order %s, goal %s" % [_mark(goal), str(goal.goal.get("kind", ""))])
	_put(goal, Vector2(goal.rally))
	await _ticks(900)
	_check("c8 the goal squadron takes its goal up again", goal.order.is_empty() and str(goal.goal.get("kind", "")) == OrderKinds.DEFEND, "order %s, goal %s" % [_mark(goal), str(goal.goal.get("kind", ""))])

	# A second alarm, and the person comes back in the middle of it.
	await _alarm(true)
	_put(free, ms + Vector2(FAR, -1500.0))
	free.order = {}
	t0 = world.tick_count
	await _ticks(300)
	point = ts.defend_point
	_check("p1 second alarm: the free squadron is called", dep.away and _home(free, point, t0), "away %s order %s" % [str(dep.away), _mark(free)])
	_order(team, OrderKinds.STOP, [moved.id], "none", 0)
	await _ticks(5)
	_put(free, ms + Vector2(FAR, -1500.0))
	_put(goal, ms + Vector2(FAR, 1500.0))
	free.order = {}
	goal.order = {}
	before = _marks(all)
	# The push moves, so that a call still alive would be sent again.
	_foe_at = Vector2(FOE_DIST, 3200.0)
	await _ticks(900)
	_check("p2 the person is back: nothing more is ordered", not dep.away and ts.defending(world.time) and _marks(all) == before, "away %s alarm %s, %s, now %s" % [str(dep.away), str(ts.defending(world.time)), str(before), str(_marks(all))])
	print("dephome1_check: reached: defend point moved %d in the second alarm" % roundi(point.distance_to(ts.defend_point)))
	await _alarm(false)
	_check("p3 the person is back: no call back when the alarm ends", _marks(all) == before, "%s, now %s" % [str(before), str(_marks(all))])

	# The same staging under the old rules ("order_hold" off, as an older recording plays): away, the alarm on, no call.
	# The fleet layer, only just turned on, may still have orders of its own under way when the alarm starts (decided before
	# the alarm is seen, carried out 18 ticks later, to its own goal), so the case asks for what the call home alone does: an
	# order in its count, or a Move to the defend point.
	Game.variants["order_hold"] = "off"
	waited = 0
	while not dep.away and waited < 6000:
		await _ticks(60)
		waited += 60
	_put(free, ms + Vector2(FAR, -1500.0))
	_put(goal, ms + Vector2(FAR, 1500.0))
	var t_off := world.tick_count
	var calls := _calls(team)
	await _alarm(true)
	print("dephome1_check: reached: order_hold %s, away %s, alarm %s, free squadron %d from the defend point" % [Game.variant("order_hold"), str(dep.away), str(ts.defending(world.time)), roundi(_lead(free).distance_to(ts.defend_point))])
	await _ticks(600)
	var homed: Array = []
	for sq: Squad in all:
		if _home(sq, ts.defend_point, t_off):
			homed.append(sq.id)
	_check("o1 order_hold off: no order home", dep.away and ts.defending(world.time) and _calls(team) == calls and homed.is_empty(), "away %s alarm %s, call-home orders %d then %d, sent to the defend point %s, %s" % [str(dep.away), str(ts.defending(world.time)), calls, _calls(team), str(homed), str(_marks(all))])
	await _alarm(false)
	Game.variants["order_hold"] = "on"
	_done()


## The result lines, then quit.
func _done() -> void:
	print("dephome1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("dephome1_check: 0 failures")
	get_tree().quit()


## How many orders the call home of team `t`'s deputy has carried out so far (0 with no Admiral).
func _calls(t: int) -> int:
	var ai := world.admiral_ai[t] as AdmiralAI
	return int(ai.react.counters.get("attack_MOVE_ok", 0)) if ai != null else 0


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("dephome1_check: PASS %s" % case_name)
	else:
		fails += 1
		print("dephome1_check: FAIL %s: %s" % [case_name, detail])


## Let `n` ticks pass, the enemy destroyers held in place, whole and in sight.
func _ticks(n: int) -> void:
	for i in n:
		_hold_foes()
		await get_tree().physics_frame


## Hold every enemy destroyer at its place.
func _hold_foes() -> void:
	var ms := world.mothership(world.human_team).global_position
	for i in _foes.size():
		var s := _foes[i] as Ship
		if not is_instance_valid(s) or not s.alive:
			s = _destroyer()
			_foes[i] = s
		s.controller = null
		s.global_position = ms + _foe_at + Vector2(0.0, 500.0 * float(i))
		s.velocity = Vector2.ZERO
		s.hull = s.hull_max
		s.visible_mask |= 1 << world.human_team


## A new enemy destroyer.
func _destroyer() -> Ship:
	var prod: Production = world.teams[Rules.enemy_of(world.human_team)].production
	var it := prod.spawn_now("destroyer", 1)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	return SquadronThink.live_ships(world, sq)[0]


## Turn the alarm on (two destroyers at the mothership) or off (they go), and wait until the team reads it so.
func _alarm(on: bool) -> void:
	var ts := world.teams[world.human_team] as TeamState
	if on:
		_foe_at = Vector2(FOE_DIST, 0.0)
		_foes = [_destroyer(), _destroyer()]
	else:
		for s: Variant in _foes:
			if is_instance_valid(s) and (s as Ship).alive:
				world.combat.kill_silently(s as Ship)
		_foes = []
	var waited := 0
	while ts.defending(world.time) != on and waited < 1200:
		await _ticks(6)
		waited += 6
	_check("setup the alarm is %s" % ("on" if on else "off"), ts.defending(world.time) == on, "waited %d ticks" % waited)
	# Off: one more think of the deputy's Admiral, for its call back.
	if not on:
		await _ticks(70)


## A squadron of three fighters of team `t` standing at `at`.
func _spawn(t: int, at: Vector2) -> Squad:
	var it: Dictionary = world.teams[t].production.spawn_now("fighter", 3)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	_put(sq, at)
	return sq


## Put the whole squadron by hand at `at`.
func _put(sq: Squad, at: Vector2) -> void:
	var ships := SquadronThink.live_ships(world, sq)
	for i in ships.size():
		ships[i].global_position = at + Vector2(0.0, float(i) * 150.0)
		ships[i].velocity = Vector2.ZERO


## Where the leading ship of `sq` is (INF with no ship).
func _lead(sq: Squad) -> Vector2:
	var ships := SquadronThink.live_ships(world, sq)
	return ships[0].global_position if not ships.is_empty() else Vector2.INF


## One order of the person on team `t`, carried out at once.
func _order(t: int, kind: String, ids: Array, target_kind: String, target: Variant, settings: Dictionary = {}) -> void:
	var why := world.orders.apply_now(Order.make(kind, t, Rules.ADMIRAL_SEAT, true, settings, ids, target_kind, target))
	_check("setup the order %s is taken" % kind, why == "", why)


## The standing order of `sq` as one word: its kind, the tick it was given and its target.
func _mark(sq: Squad) -> String:
	if sq.order.is_empty():
		return "none"
	return "%s@%d:%s" % [str(sq.order.get("kind", "")), int(sq.order.get("tick", -1)), str(sq.order.get("target"))]


## The marks of every squadron of `all`.
func _marks(all: Array) -> Array:
	var out: Array = []
	for sq: Squad in all:
		out.append(_mark(sq))
	return out


## Does `sq` stand under a Move given at or after tick `from` whose target is near `to`?
func _home(sq: Squad, to: Vector2, from: int) -> bool:
	if str(sq.order.get("kind", "")) != OrderKinds.MOVE or int(sq.order.get("tick", -1)) < from or int(sq.order.get("person", 0)) == 1:
		return false
	return SquadronThink.point_of(sq.order.get("target")).distance_to(to) <= NEAR


## The deputy's record, as one line: the switches that must stay off.
func _switch_text(t: int) -> String:
	var ai := world.admiral_ai[t] as AdmiralAI
	if ai == null:
		return "no Admiral"
	var out := PackedStringArray()
	for key: String in ["react_build_blocked", "react_cap_full", "react_under_attack", "react_ship_lost", "log_feed", "fleet_merge", "fleet_sendhome"]:
		out.append("%s=%d" % [key, ai.profile.raw(key)])
	return " ".join(out)


## Are they all off?
func _switches_off(t: int) -> bool:
	var text := _switch_text(t)
	return text != "no Admiral" and not text.contains("=1")
