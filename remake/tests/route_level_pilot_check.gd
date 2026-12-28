extends Node
## WHAT THIS IS: the route level pilot check (T-130 step 2, slice 3a, part 1: the level functions and plan_route). It asks
## whether a computer pilot's ship asks the road map (RouteGraph) at its own size level on the new map (strike craft 0,
## corvette 1, frigate 2, capital ship 3) and keeps the old small-or-not answer on the standard map.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs every check once, prints a "FAIL rlp ..."
## line for each wrong answer, an "INFO REACHED ..." line, then "route_level_pilot_check: <k> checks, <n> failures" and
## "RESULT route_level_pilot_check <n> failures", and quits. It launches still ships of eight hulls, and reaches the
## new functions (PilotAI.level_of, PilotAI.route_level, JungleBigFeature.new_map_levels and the level argument of
## JungleBigFeature.plan_route) by name, so that the file loads even where one is missing (the missing answer is -99 or
## null and its check fails). Case a: the level of each hull's ship. Case b: the switch. Case c: a brain's route_level.
## Case d (new map only): the levels the pilots ask reach what the road map's levels say they reach (exact dot to exact
## dot). Case e: plan_route on a small graph the test builds itself (three dots A, B, C; the short way A-B is a level 1
## link, the long way goes round through C by lane links): which way each ship flies, with the level left out (e1) and
## given (e2). The count k is fixed per map (EXPECTED_TRACE, EXPECTED_STANDARD) and the run fails when it ran another number.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --seed=7 --test=route_level_pilot_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --test=route_level_pilot_check
## It needs no match time (it ends within seconds).
##
## WHO USES IT: main.gd loads it for --test=route_level_pilot_check (for --test=<name> it loads tests/<name>.gd, adds it
## after the World and calls setup()).

## How many checks the new map's run holds: a 8, b 1, c 2, d 4, e1 4, e2 2, f 8 (the wingmen, slice 3a part 2), g 3 (the jungle gate), h 9 (the jungle pilot's corvette, slice 3a part 3), i 6 (the escape route and the squad guide, slice 3a part 2b).
const EXPECTED_TRACE := 47
## How many checks the standard map's run holds: the same without case d (it needs the new map's graph).
const EXPECTED_STANDARD := 43
## The answer of a function that is not there yet (a level is 0 to 4).
const MISSING := -99
## The hulls case a asks: [hull id, size class].
const HULLS := [["fighter", 0], ["bomber", 0], ["logistics", 1], ["support", 1], ["flak", 2], ["ion", 2], ["destroyer", 3], ["battlecruiser", 3]]
## The nodes whose roads are level 3 on the new map (their copies are found with MapLayout.partner).
const LEVEL3_NODES := ["h_j2", "h_j3"]
## How near (world units) a route dot must be to a position to stand for it.
const DOT_NEAR := 40.0
## Dot A of the graph H (a lane dot).
const H_A := Vector2(0.0, 0.0)
## Dot B of the graph H (a lane dot; A-B is the short way, a level 1 link).
const H_B := Vector2(2000.0, 0.0)
## Dot C of the graph H (a lane dot; A-C and C-B are the long way round, lane links).
const H_C := Vector2(1000.0, 9000.0)

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false
## How many checks have run.
var _checks := 0
## How many checks failed.
var _fails := 0
## How many ships were launched.
var _ships := 0
## How many brains were made.
var _brains := 0
## How many plans (answers that were not null) were read.
var _plans := 0
## How many route dots were found at the positions asked.
var _dots := 0

## How many wing brains case f made (WingmanAI and SquadronBrain brains, and one PilotAI brain for the join test).
var _wings := 0

## How many times f7's wing took the branch of _plan_route that continues a route being flown.
var _joined := 0

## The ship _wing() made last (null when it made none).
var _wing_ship: Ship

## How many brains cases g and h made (two jungle-state brains and seven shopping brains).
var _jbrains := 0

## How many of case g's jungle-state brains asked think_jungle while the opening was on.
var _opening := 0

## 1 when case h's Corvette Facility made the Logistics Corvette unlocked for team 0.
var _unlocked := 0

## The ship _jungle_brain() made last (null when it made none).
var _jship: Ship

## How many brains case i made (five escape brains and one wing brain).
var _ebrains := 0

## How many routes or candidate lists case i read (three candidate lists, three escape routes, two guide routes).
var _eways := 0

## The ship _escape_brain() made last (null when it made none).
var _eship: Ship

## Dot A of the graph J (a lane dot).
const J_A := Vector2(0.0, 0.0)

## Dot D of the graph J (a level 1 dot between A and B: a corvette may use it, a frigate may not).
const J_D := Vector2(500.0, 300.0)

## Dot B of the graph J (a lane dot).
const J_B := Vector2(3000.0, 0.0)
## The profile of the ship _ship() made last.
var _last_profile: PilotProfile
## True on the new map: the check's own oracle of which map it runs on.
var _new_map := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run every check, print the result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## Run every case, then print the count, the REACHED line and the verdict.
func _run() -> void:
	_new_map = MapLayout.SYMMETRY == "half_turn"
	_case_a()
	_case_b()
	_case_c()
	if _new_map:
		_case_d()
	_case_e()
	_case_f()
	_case_g()
	_case_h()
	_case_i()
	var expected := EXPECTED_TRACE if _new_map else EXPECTED_STANDARD
	if _checks != expected:
		_fails += 1
		print("FAIL rlp count: ran %d checks, expected %d" % [_checks, expected])
	var want_ships := 51 if _new_map else 48
	if _ships != want_ships or _brains != 2 or (_new_map and _dots <= 0):
		_fails += 1
		print("FAIL rlp reached: ships %d (wanted %d), brains %d (wanted 2), dots %d" % [_ships, want_ships, _brains, _dots])
	print("INFO REACHED map=%s ships=%d brains=%d plans=%d dots=%d" % [_map_name(), _ships, _brains, _plans, _dots])
	print("route_level_pilot_check: %d checks, %d failures" % [_checks, _fails])
	print("RESULT route_level_pilot_check %d failures" % _fails)


## Count one check and print a FAIL line when it does not hold.
func _expect(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
		print("FAIL rlp " + what)


## "trace" on the new map, "standard" on the old one.
func _map_name() -> String:
	return "trace" if _new_map else "standard"


## The level a ship of size class sc should ask at: the size class on the new map; on the standard map 0 for a strike
## craft and 4 for every other ship.
func _want_level(sc: int) -> int:
	if _new_map:
		return sc
	return 0 if sc == 0 else 4


## A still ship of hull hid for a new pilot of team team, or null when it cannot launch. Its profile is kept in
## _last_profile.
func _ship(hid: String, team: int) -> Ship:
	var p := PilotProfile.new("rlp%d" % _ships, team, 40 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	_last_profile = p
	var s := world.launch(p)
	if s == null:
		return null
	_ships += 1
	s.velocity = Vector2.ZERO
	s.controller = null
	return s


## The number of arguments of the method fn of the class script cls, or -1 when the script has no such method.
func _args_of(cls: GDScript, fn: String) -> int:
	for m: Dictionary in cls.get_script_method_list():
		if str(m["name"]) == fn:
			return (m["args"] as Array).size()
	return -1


## PilotAI.level_of(s), asked by name: MISSING while the function is not there.
func _level_of(s: Ship) -> int:
	var cls: GDScript = PilotAI
	if _args_of(cls, "level_of") != 1:
		return MISSING
	return int(cls.call("level_of", s))


## JungleBigFeature.new_map_levels() as 1 or 0, asked by name: MISSING while the function is not there.
func _new_map_levels() -> int:
	var cls: GDScript = JungleBigFeature
	if _args_of(cls, "new_map_levels") != 0:
		return MISSING
	return 1 if bool(cls.call("new_map_levels")) else 0


## The route_level(s) of the brain, asked by name: MISSING while the method is not there.
func _route_level(brain: PilotAI, s: Ship) -> int:
	if not brain.has_method("route_level"):
		return MISSING
	return int(brain.call("route_level", s))


## JungleBigFeature.plan_route for ship s from a to b on route. A level lv below 0 leaves the level out (the call as it
## was before); otherwise the level is the last argument. Returns null while plan_route has no level argument.
func _plan(route: RouteGraph, s: Ship, a: Vector2, b: Vector2, lv: int) -> Variant:
	if lv < 0:
		return JungleBigFeature.plan_route(route, s, a, b)
	var cls: GDScript = JungleBigFeature
	if _args_of(cls, "plan_route") < 7:
		return null
	return cls.call("plan_route", route, s, a, b, true, PackedInt32Array(), lv)


## The graph H: lane dots A, B and C; A-B is a level 1 link (a small gate, the short way, 2,000 long); A-C and C-B are
## lane links (the long way round, about 18,000 long). A ship that may use level 1 links flies A-B; one that may not
## goes round through C.
func _graph_h() -> RouteGraph:
	var g := RouteGraph.new()
	var a := g.add_node_level(H_A, RouteGraph.LEVEL_LANES)
	var b := g.add_node_level(H_B, RouteGraph.LEVEL_LANES)
	var c := g.add_node_level(H_C, RouteGraph.LEVEL_LANES)
	g.connect_nodes_level(a, b, RouteGraph.LEVEL_CORVETTE)
	g.connect_nodes_level(a, c, RouteGraph.LEVEL_LANES)
	g.connect_nodes_level(c, b, RouteGraph.LEVEL_LANES)
	return g


## Which way ship s flies on H from A to B at level lv (-1 = left out): "direct" (through A-B), "round" (through C),
## "empty" (no route), "none" (plan_route has no level argument yet) or "noship".
func _flies(h: RouteGraph, s: Ship, lv: int) -> String:
	if s == null:
		return "noship"
	var r: Variant = _plan(h, s, H_A, H_B, lv)
	if r == null:
		return "none"
	_plans += 1
	var path: PackedVector2Array = r
	if path.is_empty():
		return "empty"
	return "round" if path.has(H_C) else "direct"


## The route dot standing within DOT_NEAR of the position p (the nearest one), or -1.
func _dot_at(route: RouteGraph, p: Vector2) -> int:
	var best := -1
	var bd := DOT_NEAR
	for i in route.pos.size():
		var d := route.pos[i].distance_to(p)
		if d < bd:
			bd = d
			best = i
	if best >= 0:
		_dots += 1
	return best


## Does a ship asking at level lv find a road from dot from_dot to dot to_dot (each 0 or more)?
func _reach(route: RouteGraph, from_dot: int, to_dot: int, lv: int) -> bool:
	if from_dot < 0 or to_dot < 0:
		return false
	return not route.node_path_level(from_dot, to_dot, lv).is_empty()


## The level of a new ship of hull hid (one ship launched), or MISSING - 1 when it cannot launch.
func _level_of_hull(hid: String) -> int:
	var s := _ship(hid, 0)
	if s == null:
		return MISSING - 1
	return _level_of(s)


## Case a: the level of each hull's ship (8 checks).
func _case_a() -> void:
	for row: Array in HULLS:
		var hid: String = row[0]
		var sc: int = row[1]
		var want := _want_level(sc)
		var got: int = _level_of_hull(hid)
		_expect(got == want, "a level_of %s (%s): got %d, wanted %d" % [hid, _map_name(), got, want])


## Case b: the switch (1 check): true on the new map, false on the standard map.
func _case_b() -> void:
	var got := _new_map_levels()
	var want := 1 if _new_map else 0
	_expect(got == want, "b new_map_levels (%s): got %d, wanted %d" % [_map_name(), got, want])


## Case c: a pilot brain's route_level for its ship equals that ship's level (2 checks).
func _case_c() -> void:
	for hid: String in ["logistics", "battlecruiser"]:
		var got := MISSING - 1
		var s := _ship(hid, 0)
		if s != null:
			var brain := PilotAI.new(world, _last_profile)
			_brains += 1
			got = _route_level(brain, s)
		var want := _want_level(int(Ships.HULLS[hid]["size"]))
		_expect(got == want, "c route_level brain %s (%s): got %d, wanted %d" % [hid, _map_name(), got, want])


## Case d (new map only, 4 checks): the levels the pilots ask reach what the road map's levels say they reach, from each
## team's bow dot to exact dots (node_path_level between dot ids, never a path to a position). d1: the corvette's own
## level reaches every camp; d2: the frigate's reaches none; d3: the frigate's and the capital's reach h_j2, h_j3 and
## their copies; d4: the corvette's reaches the inside dot of every gate, the frigate's only the wide ones.
func _case_d() -> void:
	var info: MapInfo = world.map
	var route: RouteGraph = info.route
	var bows: Array = []
	for t in 2:
		var bow: Vector2 = info.mothership_pos[t] + Vector2.from_angle(info.mothership_facing[t]) * MapBuilder.BASE_NODE_OFFSET
		bows.append(_dot_at(route, bow))
	var lc: int = _level_of_hull("logistics")
	var lf: int = _level_of_hull("flak")
	var lk: int = _level_of_hull("destroyer")
	var ok1 := lc == RouteGraph.LEVEL_CORVETTE
	var lost1: Array = []
	var ok2 := lf == RouteGraph.LEVEL_FRIGATE
	var seen2: Array = []
	for c: Dictionary in info.camps:
		var cp: Vector2 = c["pos"]
		var cd := _dot_at(route, cp)
		for t in 2:
			if not _reach(route, int(bows[t]), cd, lc):
				ok1 = false
				lost1.append(str(c["id"]))
			if _reach(route, int(bows[t]), cd, lf):
				ok2 = false
				seen2.append(str(c["id"]))
	_expect(ok1, "d1 corvette level %d reaches every camp (not reached: %s)" % [lc, str(lost1)])
	_expect(ok2, "d2 frigate level %d reaches no camp (reached: %s)" % [lf, str(seen2)])
	var targets: Array = []
	for nd: Dictionary in MapLayout.NODES:
		if not nd.has("gate") or not LEVEL3_NODES.has(str(nd["id"])):
			continue
		var np: Vector2 = nd["pos"]
		targets.append(np)
		var pc := MapLayout.partner(np)
		if pc.distance_to(np) > 1.0:
			targets.append(pc)
	var ok3 := lf == RouteGraph.LEVEL_FRIGATE and lk == RouteGraph.LEVEL_CAPITAL and not targets.is_empty()
	for tp: Vector2 in targets:
		var td := _dot_at(route, tp)
		for t in 2:
			ok3 = ok3 and _reach(route, int(bows[t]), td, lf) and _reach(route, int(bows[t]), td, lk)
	_expect(ok3, "d3 frigate level %d and capital level %d reach h_j2, h_j3 and their copies (%d targets)" % [lf, lk, targets.size()])
	var ok4 := lf == RouteGraph.LEVEL_FRIGATE and lc == RouteGraph.LEVEL_CORVETTE
	var wide_n := 0
	for e: Dictionary in info.entrances:
		var ins: Vector2 = e["inside"]
		var wide := str(e.get("size", "small")) == "large"
		var idot := _dot_at(route, ins)
		if wide:
			wide_n += 1
		for t in 2:
			ok4 = ok4 and _reach(route, int(bows[t]), idot, lc) and _reach(route, int(bows[t]), idot, lf) == wide
	_expect(ok4 and wide_n > 0, "d4 corvette level %d reaches every gate's inside dot, frigate level %d only the wide ones (%d wide)" % [lc, lf, wide_n])


## Case e: plan_route on the graph H (6 checks). e1 (4): the level left out, each ship asks at its own level: a strike
## craft and, on the new map, a corvette fly the short way A-B; a frigate and a capital, and on the standard map a
## corvette, go round. e2 (2): the level given wins on the new map (a strike craft asked at level 2 goes round; a
## capital asked at level 0 flies A-B) and is ignored on the standard map.
func _case_e() -> void:
	var h := _graph_h()
	for row: Array in [["fighter", 0], ["logistics", 1], ["flak", 2], ["destroyer", 3]]:
		var hid: String = row[0]
		var sc: int = row[1]
		var want := "direct" if (sc == 0 or (_new_map and sc == 1)) else "round"
		var got := _flies(h, _ship(hid, 0), -1)
		_expect(got == want, "e1 plan_route %s lv -1 (%s): got %s, wanted %s" % [hid, _map_name(), got, want])
	var got2 := _flies(h, _ship("fighter", 0), 2)
	var want2 := "round" if _new_map else "direct"
	_expect(got2 == want2, "e2 plan_route fighter lv 2 (%s): got %s, wanted %s" % [_map_name(), got2, want2])
	var got3 := _flies(h, _ship("destroyer", 0), 0)
	var want3 := "direct" if _new_map else "round"
	_expect(got3 == want3, "e2 plan_route destroyer lv 0 (%s): got %s, wanted %s" % [_map_name(), got3, want3])


## The offsets from dot A at which case f7 tries to put the wing's ship (each puts it farther from dot B than dot A is); the first with no rock between the ship and dot A is used. Case f7 moves dot A (and its graph H) to three spots in turn: the wing ship's own launch point, team 0's mothership, then the corner (0, 0).
const F7_OFFSETS := [Vector2(-700.0, 0.0), Vector2(-600.0, 300.0), Vector2(-600.0, -300.0), Vector2(-900.0, 0.0), Vector2(-500.0, 500.0), Vector2(-500.0, -500.0)]


## A wing of one under the leader ship lead: a new ship of hull whid (kept in _wing_ship) and a WingmanAI brain for it, with a wing record that
## names the leader (rec) and the leader's ship cached (leader), made by hand so that no wing is launched. Null when the leader or the ship is missing.
func _wing(lead: Ship, whid: String) -> WingmanAI:
	_wing_ship = null
	if lead == null:
		return null
	var s := _ship(whid, 0)
	if s == null:
		return null
	_wing_ship = s
	var r := Squad.new()
	r.team = 0
	r.kind = "wing"
	r.owner_seat = lead.profile.slot
	r.leader_uid = lead.uid
	r.engine = {}
	var b := WingmanAI.new(world, _last_profile)
	b.rec = r
	b.leader = lead
	_wings += 1
	return b


## The route level of brain b for its ship s (asked by name through S3A1's helper), or MISSING - 1 when the brain or the ship is missing.
func _wing_level(b: PilotAI, s: Ship) -> int:
	if b == null or s == null:
		return MISSING - 1
	return _route_level(b, s)


## Which way a planned route goes on the graph H: "empty", "round" (through dot C) or "direct" (A-B).
func _way(path: PackedVector2Array) -> String:
	if path.is_empty():
		return "empty"
	return "round" if path.has(H_C) else "direct"


## Case f (8 checks, the wingmen, slice 3a part 2): what a wing asks the road map and what its route planning does. f1: a strike wing under a
## frigate leader asks 2 on the new map (the leader's level) and its own 0 on the standard map. f2: a corvette wing under a strike leader keeps
## its own level. f3: with the leader docked the wing asks its own level. f4: a straggler (strayed) with a live frigate leader asks the leader's
## level on the new map. f5: a SquadronBrain ship (no wing record) asks its own level, whatever leader is cached. f6: the wing's own
## _plan_route on the graph H plans a new route round the level 1 link (new map). f7: the same for the branch that continues a route being
## flown. f8: PilotFlight.can_join_route on a graph of one level 1 dot: corvette, frigate and strike craft (plain pilots), and a strike craft in a wing
## under a frigate leader (its own level 0, the leader's 2: the brain's level, not the ship's own, must decide).
func _case_f() -> void:
	var saved: RouteGraph = world.map.route
	var fl: Ship = _ship("flak", 0)
	var b1: WingmanAI = _wing(fl, "fighter")
	var s1: Ship = _wing_ship
	var got1 := _wing_level(b1, s1)
	var want1 := 2 if _new_map else 0
	_expect(got1 == want1, "f1 strike wing under frigate leader (%s): got %d, wanted %d" % [_map_name(), got1, want1])
	var ld: Ship = _ship("fighter", 0)
	var b2: WingmanAI = _wing(ld, "logistics")
	var got2 := _wing_level(b2, _wing_ship)
	var want2 := _want_level(1)
	_expect(got2 == want2, "f2 corvette wing under strike leader (%s): got %d, wanted %d" % [_map_name(), got2, want2])
	var dl: Ship = _ship("flak", 0)
	var b3: WingmanAI = _wing(dl, "fighter")
	var s3: Ship = _wing_ship
	if dl != null:
		dl.profile.state = "docked"
	var got3 := _wing_level(b3, s3)
	if dl != null:
		dl.profile.state = "flying"
	var want3 := _want_level(0)
	_expect(got3 == want3, "f3 strike wing, leader docked (%s): got %d, wanted %d" % [_map_name(), got3, want3])
	var b4: WingmanAI = _wing(fl, "fighter")
	if b4 != null:
		b4.rec.engine["strayed"] = true
	var got4 := _wing_level(b4, _wing_ship)
	var want4 := 2 if _new_map else 0
	_expect(got4 == want4, "f4 straggler strike wing, live frigate leader (%s): got %d, wanted %d" % [_map_name(), got4, want4])
	var sbs: Ship = _ship("fighter", 0)
	var got5 := MISSING - 1
	if sbs != null:
		var sb := SquadronBrain.new(world, _last_profile)
		sb.leader = fl
		_wings += 1
		got5 = _route_level(sb, sbs)
	var want5 := _want_level(0)
	_expect(got5 == want5, "f5 squadron brain ship, no wing record (%s): got %d, wanted %d" % [_map_name(), got5, want5])
	var b6: WingmanAI = _wing(fl, "fighter")
	var s6: Ship = _wing_ship
	var way6 := "noship"
	if b6 != null and s6 != null:
		s6.global_position = H_A
		world.map.route = _graph_h()
		b6._plan_route(s6, H_B)
		way6 = _way(b6.path)
		world.map.route = saved
	var want6 := "round" if _new_map else "direct"
	_expect(way6 == want6, "f6 wing plan_route first route on H (%s): got %s, wanted %s" % [_map_name(), way6, want6])
	var b7: WingmanAI = _wing(fl, "fighter")
	var s7: Ship = _wing_ship
	var way7 := "noship"
	if b7 != null and s7 != null:
		way7 = "norock"
		var ms0 := Vector2.ZERO
		if world.map.mothership_pos.size() > 0:
			ms0 = world.map.mothership_pos[0]
		var spots: Array[Vector2] = [s7.global_position, ms0, Vector2.ZERO]
		var n: int = F7_OFFSETS.size()
		for k: int in range(spots.size() * n):
			var o: Vector2 = spots[floori(float(k) / float(n))]
			var off: Vector2 = F7_OFFSETS[k % n]
			s7.global_position = o + H_A + off
			if world.asteroids.segment_hit(s7.global_position, o + H_A, s7.radius + 8.0).is_empty():
				b7.path = PackedVector2Array([o + H_A, o + H_B])
				b7.path_i = 0
				b7.path_goal = o + H_B + Vector2(1500.0, 0.0)
				world.map.route = _graph_h_at(o)
				b7._plan_route(s7, o + H_B)
				world.map.route = saved
				if b7.path_goal == o + H_B and b7.path.size() > 1 and b7.path[0] == o + H_A:
					_joined += 1
				way7 = _way_at(b7.path, o)
				print("INFO f7 spot map=%s spot %d at %s, offset %s" % [_map_name(), floori(float(k) / float(n)), str(o), str(off)])
				break
	var want7 := "round" if _new_map else "direct"
	_expect(way7 == want7, "f7 wing plan_route joined route on H (%s): got %s, wanted %s" % [_map_name(), way7, want7])
	var sc: Ship = _ship("logistics", 0)
	var sf: Ship = _ship("flak", 0)
	var sk: Ship = _ship("fighter", 0)
	var got8 := "noship"
	if sc != null and sf != null and sk != null:
		var pb := PilotAI.new(world, _last_profile)
		_wings += 1
		var g := RouteGraph.new()
		g.add_node_level(H_A, RouteGraph.LEVEL_CORVETTE)
		world.map.route = g
		var wing8 := "nowing"
		if b1 != null and s1 != null:
			wing8 = str(b1.flight.can_join_route(s1, H_B))
		got8 = "corvette=%s frigate=%s strike=%s wingstrike=%s" % [str(pb.flight.can_join_route(sc, H_B)), str(pb.flight.can_join_route(sf, H_B)), str(pb.flight.can_join_route(sk, H_B)), wing8]
		world.map.route = saved
	var want8 := "corvette=true frigate=false strike=true wingstrike=false" if _new_map else "corvette=false frigate=false strike=true wingstrike=true"
	_expect(got8 == want8, "f8 can_join_route on a one-dot level 1 graph (%s): got %s, wanted %s" % [_map_name(), got8, want8])
	world.map.route = saved
	if _wings != 8 or _joined != 1:
		_fails += 1
		print("FAIL rlp reached f: wings %d (wanted 8), joined %d (wanted 1)" % [_wings, _joined])
	print("INFO REACHED f map=%s wings=%d joined=%d" % [_map_name(), _wings, _joined])


## The graph H moved by o: lane dots o + A, o + B and o + C with the links and levels of _graph_h() (case f7 builds it where its ship has no rock
## between itself and dot A).
func _graph_h_at(o: Vector2) -> RouteGraph:
	var g := RouteGraph.new()
	var a := g.add_node_level(o + H_A, RouteGraph.LEVEL_LANES)
	var b := g.add_node_level(o + H_B, RouteGraph.LEVEL_LANES)
	var c := g.add_node_level(o + H_C, RouteGraph.LEVEL_LANES)
	g.connect_nodes_level(a, b, RouteGraph.LEVEL_CORVETTE)
	g.connect_nodes_level(a, c, RouteGraph.LEVEL_LANES)
	g.connect_nodes_level(c, b, RouteGraph.LEVEL_LANES)
	return g


## Which way a planned route goes on the graph H moved by o: "empty", "round" (through dot o + C) or "direct" (A-B).
func _way_at(path: PackedVector2Array, o: Vector2) -> String:
	if path.is_empty():
		return "empty"
	return "round" if path.has(o + H_C) else "direct"


## Case g (3 checks, the jungle gate, slice 3a part 3): which ships fly the jungle. g1: PilotGoals.flies_jungle (asked by name) for a strike
## craft, a corvette, a frigate and a capital ship: on the new map strike craft and corvettes fly the jungle, on the standard map only strike
## craft. g2: a jungle pilot in a corvette keeps the jungle state after one think_jungle on the new map and is sent to its lane on the standard
## map. g3: a jungle pilot in a frigate is sent to its lane on both maps.
func _case_g() -> void:
	var ships: Array[Ship] = []
	var got1 := ""
	for hid: String in ["fighter", "logistics", "flak", "destroyer"]:
		var s: Ship = _ship(hid, 0)
		ships.append(s)
		got1 += ("" if got1 == "" else " ") + ("%s=%s" % [hid, _flies_jungle(s)])
	var want1 := "fighter=true logistics=true flak=false destroyer=false" if _new_map else "fighter=true logistics=false flak=false destroyer=false"
	_expect(got1 == want1, "g1 flies_jungle (%s): got %s, wanted %s" % [_map_name(), got1, want1])
	var got2 := _jungle_state(ships[1])
	var want2 := "jungle" if _new_map else "lane"
	_expect(got2 == want2, "g2 think_jungle corvette (%s): got %s, wanted %s" % [_map_name(), got2, want2])
	var got3 := _jungle_state(ships[2])
	_expect(got3 == "lane", "g3 think_jungle frigate (%s): got %s, wanted lane" % [_map_name(), got3])


## PilotGoals.flies_jungle(s) as "true" or "false", asked by name: "missing" while the function is not there, "noship" without a ship.
func _flies_jungle(s: Ship) -> String:
	if s == null:
		return "noship"
	var cls: GDScript = PilotGoals
	if _args_of(cls, "flies_jungle") != 1:
		return "missing"
	return str(bool(cls.call("flies_jungle", s)))


## The state a jungle pilot's brain for ship s holds after one think_jungle: a new PilotAI brain for the ship's own profile (its role set to
## "jungle" first, so the brain gets the jungle temperament) in the state "jungle". "jungle" when it stays, "lane" when think_jungle sends it to
## its lane, "noship" without a ship. Counts the brain (_jbrains) and whether the opening was on (_opening).
func _jungle_state(s: Ship) -> String:
	if s == null or s.profile == null:
		return "noship"
	s.profile.role = "jungle"
	var b := PilotAI.new(world, s.profile)
	_jbrains += 1
	if b.goals.opening_active():
		_opening += 1
	b.state = "jungle"
	b.goals.think_jungle(s)
	return b.state


## A new PilotAI brain for a new ship of hull hid (kept in _jship), its profile given the role, the monster kills and the credits first (the role
## before the brain is made: it picks the temperament). Null when the ship cannot launch.
func _jungle_brain(hid: String, kills: int, credits: float, role: String) -> PilotAI:
	_jship = _ship(hid, 0)
	if _jship == null:
		return null
	_last_profile.role = role
	_last_profile.monster_kills = kills
	_last_profile.credits = credits
	var b := PilotAI.new(world, _last_profile)
	_jbrains += 1
	return b


## The first hull of brain b's wish list (PilotShopping.wish_list), "empty" for an empty list, "noship" without a brain.
func _first_wish(b: PilotAI) -> String:
	if b == null:
		return "noship"
	var list: Array = b.shopping.wish_list()
	return "empty" if list.is_empty() else str(list[0])


## PilotShopping.jungle_corvette(ts), asked by name: "none" for "", "missing" while the function is not there.
func _jungle_corvette(ts: TeamState) -> String:
	var cls: GDScript = PilotShopping
	if _args_of(cls, "jungle_corvette") != 1:
		return "missing"
	var h := str(cls.call("jungle_corvette", ts))
	return "none" if h == "" else h


## Case h (9 checks, the jungle pilot's corvette, slice 3a part 3): team 0's Corvette Facility is set for this case and the
## Admiral's fleet call cleared, both put back after it. h1: a jungle pilot with a monster kill and the credits has the corvette first on its
## wish list on the new map (on the standard map the list as before, the lance first). h2: no monster kill and h3: too few credits: the lance
## stays first. h4: PilotShopping.jungle_corvette (asked by name) answers the Logistics Corvette with the facility and none without it. h5: a
## jungle pilot that flies the corvette keeps it first with no kill and no credits (new map). h6: wants_shopping sends a jungle pilot home for
## the corvette (new map; never on the standard map); the ship is put at its launch point first, and h6s checks that no enemy ship is within 2,500
## of it (a test-setup check). h7: a pilot whose role is not "jungle" keeps its own list. h8: shop() at the mothership
## buys the corvette (new map; never on the standard map).
func _case_h() -> void:
	var ts: TeamState = world.teams[0]
	var had_fac := ts.facilities.has("corvette")
	var saved_call := ts.comp_call
	ts.comp_call = ""
	ts.facilities["corvette"] = true
	if ts.ship_unlocked("logistics"):
		_unlocked += 1
	var want_first := "logistics" if _new_map else "lance"
	var got1 := _first_wish(_jungle_brain("fighter", 1, 700.0, "jungle"))
	_expect(got1 == want_first, "h1 jungle pilot wish list first, kill and credits (%s): got %s, wanted %s" % [_map_name(), got1, want_first])
	var got2 := _first_wish(_jungle_brain("fighter", 0, 700.0, "jungle"))
	_expect(got2 == "lance", "h2 jungle pilot wish list first, no kill (%s): got %s, wanted lance" % [_map_name(), got2])
	var got3 := _first_wish(_jungle_brain("fighter", 1, 0.0, "jungle"))
	_expect(got3 == "lance", "h3 jungle pilot wish list first, no credits (%s): got %s, wanted lance" % [_map_name(), got3])
	var with_fac := _jungle_corvette(ts)
	ts.facilities.erase("corvette")
	var without_fac := _jungle_corvette(ts)
	ts.facilities["corvette"] = true
	var got4 := "with=%s without=%s" % [with_fac, without_fac]
	_expect(got4 == "with=logistics without=none", "h4 jungle_corvette (%s): got %s, wanted with=logistics without=none" % [_map_name(), got4])
	var got5 := _first_wish(_jungle_brain("logistics", 0, 0.0, "jungle"))
	_expect(got5 == want_first, "h5 jungle pilot in the corvette keeps it first (%s): got %s, wanted %s" % [_map_name(), got5, want_first])
	var b6: PilotAI = _jungle_brain("fighter", 1, 700.0, "jungle")
	var got6 := "noship"
	var near6 := false
	if b6 != null and _jship != null:
		var ms6 := world.mothership(0)
		if ms6 != null:
			_jship.global_position = ms6.launch_point(_last_profile.slot, _jship.radius)
		near6 = world.any_enemy_ship_near(_jship.global_position, 2500.0, _jship.team)
		b6.opening_done = true
		b6.launched_at = world.time - 200.0
		got6 = b6.shopping.wants_shopping(_jship)
	_expect(not near6, "h6s setup (%s): an enemy ship is within 2500 of the launch point, a test-setup failure, not a game failure" % _map_name())
	var ok6: bool = (got6 == "hull:logistics") if _new_map else (got6 != "hull:logistics" and got6 != "noship")
	_expect(ok6, "h6 wants_shopping jungle pilot (%s): got [%s], wanted %s" % [_map_name(), got6, "[hull:logistics]" if _new_map else "not [hull:logistics]"])
	var got7 := _first_wish(_jungle_brain("fighter", 1, 700.0, "mid"))
	_expect(got7 == "fighter", "h7 pilot of role mid wish list first (%s): got %s, wanted fighter" % [_map_name(), got7])
	var p8 := PilotProfile.new("rlpshop", 0, 40 + world.profiles.size(), false)
	p8.hull_id = "fighter"
	p8.role = "jungle"
	p8.monster_kills = 1
	p8.credits = 700.0
	var b8 := PilotAI.new(world, p8)
	_jbrains += 1
	b8.shopping.shop()
	var ok8: bool = (p8.hull_id == "logistics") if _new_map else (p8.hull_id != "logistics")
	_expect(ok8, "h8 shop jungle pilot hull (%s): got %s, wanted %s" % [_map_name(), p8.hull_id, "logistics" if _new_map else "not logistics"])
	if not had_fac:
		ts.facilities.erase("corvette")
	ts.comp_call = saved_call
	if _jbrains != 9 or _opening != 2 or _unlocked != 1:
		_fails += 1
		print("FAIL rlp reached gh: brains %d (wanted 9), opening %d (wanted 2), unlocked %d (wanted 1)" % [_jbrains, _opening, _unlocked])
	print("INFO REACHED gh map=%s brains=%d opening=%d unlocked=%d" % [_map_name(), _jbrains, _opening, _unlocked])


## Case i (6 checks, the escape route and the squad guide, slice 3a part 2b): the graph J (lane dots A and B, a level 1 dot D) and the graph H.
## i1: PilotEscape._candidates on J (the dots a way out of the rocks may lead to) holds the level 1 dot D for a corvette on the new map only, for
## a frigate never, for a strike craft always. i2: _publish_route on H for a corvette pilot (the route on from the escape's dot) flies A-B on
## the new map and round on the standard map. i3: the same for a strike craft in a wing under a frigate leader: round on the new map (the
## wing's level, the leader's 2), A-B on the standard map. i4: follow() at the end of an escape plans the route on H for a corvette pilot as in
## i2. i5: DockRefit.plan_route on H for a corvette guide (a squad retreating home) flies A-B on the new map; i6: a frigate guide goes round on
## both maps.
func _case_i() -> void:
	var saved: RouteGraph = world.map.route
	var j := RouteGraph.new()
	var ja := j.add_node_level(J_A, RouteGraph.LEVEL_LANES)
	var jd := j.add_node_level(J_D, RouteGraph.LEVEL_CORVETTE)
	var jb := j.add_node_level(J_B, RouteGraph.LEVEL_LANES)
	j.connect_nodes_level(ja, jd, RouteGraph.LEVEL_CORVETTE)
	j.connect_nodes_level(jd, jb, RouteGraph.LEVEL_CORVETTE)
	j.connect_nodes_level(ja, jb, RouteGraph.LEVEL_LANES)
	var got1 := ""
	for hid: String in ["logistics", "flak", "fighter"]:
		world.map.route = j
		got1 += ("" if got1 == "" else " ") + ("%s=%s" % [hid, _sees_d(hid)])
		world.map.route = saved
	var want1 := "logistics=yes flak=no fighter=yes" if _new_map else "logistics=no flak=no fighter=yes"
	_expect(got1 == want1, "i1 escape candidates hold the level 1 dot (%s): got %s, wanted %s" % [_map_name(), got1, want1])
	var want2 := "direct" if _new_map else "round"
	var b2: PilotAI = _escape_brain("logistics")
	var got2 := _publish_way(b2, _eship, saved)
	_expect(got2 == want2, "i2 escape route on from its dot, corvette (%s): got %s, wanted %s" % [_map_name(), got2, want2])
	var fl: Ship = _ship("flak", 0)
	var b3: WingmanAI = _wing(fl, "fighter")
	if b3 != null:
		_ebrains += 1
	var got3 := _publish_way(b3, _wing_ship, saved)
	var want3 := "round" if _new_map else "direct"
	_expect(got3 == want3, "i3 escape route on from its dot, strike wing under frigate leader (%s): got %s, wanted %s" % [_map_name(), got3, want3])
	var b4: PilotAI = _escape_brain("logistics")
	var got4 := _follow_way(b4, _eship, saved)
	_expect(got4 == want2, "i4 escape end route, corvette (%s): got %s, wanted %s" % [_map_name(), got4, want2])
	var got5 := _guide_way("logistics", saved)
	_expect(got5 == want2, "i5 squad guide retreat route, corvette (%s): got %s, wanted %s" % [_map_name(), got5, want2])
	var got6 := _guide_way("flak", saved)
	_expect(got6 == "round", "i6 squad guide retreat route, frigate (%s): got %s, wanted round" % [_map_name(), got6])
	world.map.route = saved
	if _ebrains != 6 or _eways != 8:
		_fails += 1
		print("FAIL rlp reached i: brains %d (wanted 6), ways %d (wanted 8)" % [_ebrains, _eways])
	print("INFO REACHED i map=%s brains=%d ways=%d" % [_map_name(), _ebrains, _eways])


## A new PilotAI brain for a new ship of hull hid (kept in _eship). Null when the ship cannot launch.
func _escape_brain(hid: String) -> PilotAI:
	_eship = _ship(hid, 0)
	if _eship == null:
		return null
	var b := PilotAI.new(world, _last_profile)
	_ebrains += 1
	return b


## Does the escape of a new pilot in a ship of hull hid list the level 1 dot D among its candidates on the graph J (set by the caller)? "yes",
## "no" or "noship". The ship stands 700 left of dot A; the goal is dot B.
func _sees_d(hid: String) -> String:
	var b := _escape_brain(hid)
	if b == null or _eship == null:
		return "noship"
	_eship.global_position = J_A + Vector2(-700.0, 0.0)
	var c: PackedVector2Array = b.flight.escape._candidates(_eship, J_B)
	_eways += 1
	return "yes" if c.has(J_D) else "no"


## The way of the route the escape of brain b for ship s publishes on the graph H (its waypoint 300 left of dot A, its dot A, its goal dot B),
## read from the brain's path; the match's graph `back` is put back after it. "noship" without a brain or a ship.
func _publish_way(b: PilotAI, s: Ship, back: RouteGraph) -> String:
	if b == null or s == null:
		return "noship"
	var esc: PilotEscape = b.flight.escape
	world.map.route = _graph_h()
	esc._path = PackedVector2Array([H_A + Vector2(-300.0, 0.0)])
	esc._dot = H_A
	esc._goal = H_B
	esc._publish_route(s)
	world.map.route = back
	_eways += 1
	return _way(b.path)


## The way of the route follow() plans for brain b's ship s on the graph H when an escape has flown all its waypoints (its dot A, its goal dot
## B); "held" when follow() kept the controls; the match's graph `back` is put back after it. "noship" without a brain or a ship.
func _follow_way(b: PilotAI, s: Ship, back: RouteGraph) -> String:
	if b == null or s == null:
		return "noship"
	var esc: PilotEscape = b.flight.escape
	world.map.route = _graph_h()
	esc._path = PackedVector2Array([s.global_position + Vector2(5000.0, 0.0)])
	esc._path_i = 1
	esc._time_left = 1.0
	esc._dot = H_A
	esc._goal = H_B
	var held := esc.follow(s)
	world.map.route = back
	_eways += 1
	if held:
		return "held"
	return _way(b.path)


## The way of the retreat route DockRefit.plan_route plans on the graph H for a new guide ship of hull hid (300 left of dot A) to dot B, read
## from the record's engine notes; the match's graph `back` is put back after it. "noship" when the ship cannot launch.
func _guide_way(hid: String, back: RouteGraph) -> String:
	var g: Ship = _ship(hid, 0)
	if g == null:
		return "noship"
	g.global_position = H_A + Vector2(-300.0, 0.0)
	var r := Squad.new()
	r.team = 0
	r.engine = {}
	world.map.route = _graph_h()
	DockRefit.plan_route(world, r, g, H_B)
	world.map.route = back
	_eways += 1
	var pts: Array = r.engine.get("route", [])
	var pv := PackedVector2Array()
	for p: Vector2 in pts:
		pv.append(p)
	return _way(pv)
