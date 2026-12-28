extends Node
## WHAT THIS IS: the check of the captain of a bought Destroyer or Battlecruiser, which flies as a captain only under
## an Attack order.
## HOW IT WORKS: real ships, real orders, then the controls are read. Enemies have no brain.
## Still 16 cases, but fewer of them fail without the captain (8: C01 to C05, C07, C12, C15; it was 10). The captain
## was cut from Hold (the long turn took a heavy hull off its place), so C06, C13 and C14 no longer ask a crew on Hold
## to turn its ready battery: they are controls, the same with the captains on and off. C09 asks that the ordered
## heading is reached, not that it is kept to the end.
## WHO USES IT: main.gd loads it for --test=crewline_check.

## Farthest from its place while fighting (units); most a nose or course may be off (radians).
const NEAR_PLACE := 450.0
const ANGLE_OK := 0.2

var world: World
var checks := 0
var fails := 0
var _started := false
var _foes: Array = []
## The test place on the mid lane, the lane's direction there and the unit vector to its port.
var _at := Vector2.ZERO
var _d := Vector2.RIGHT
var _x := Vector2.UP


func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


func _run() -> void:
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	var pts := MapLayout.lane_points("mid", 0)
	var on := Util.project_on_polyline(Vector2(8000.0, 15600.0), pts)
	_at = on["point"]
	_d = (Util.polyline_at(pts, float(on["s"]) + 50.0) - _at).normalized()
	_x = Util.port_of(_d.angle())
	await _case_attack()
	await _case_switch()
	await _case_hold()
	await _case_move()
	await _case_formation()
	await _case_unpark()
	_reset()
	print("crewline_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("crewline_check: 0 failures")
	get_tree().quit()


func _case(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("crewline_check: %s %s | %s" % ["PASS" if ok else "FAIL", label, detail])


func _ticks(n: int) -> void:
	for i in n:
		for e: Variant in _foes:
			if is_instance_valid(e):
				(e as Ship).visible_mask |= 1
		await get_tree().physics_frame


func _prod(t: int) -> Production:
	return world.teams[t].production


## Remove every bought ship and record.
func _reset() -> void:
	Game.options.erase("no-crew-captains")
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	for id: int in world.squads.keys():
		world.squads.erase(id)
	_foes.clear()
	for t in 2:
		var p := _prod(t)
		p.items.clear()
		p.repeat.clear()
		p.fx.clear()
		p.standins.clear()
		p.capacity.reserved = 0
		p._cap_blocked = false
		world.teams[t].treasury = 0.0
		world.teams[t].admiral = "ai"


func _put(s: Ship, at: Vector2, rot: float) -> void:
	s.global_position = at
	s.rotation = rot
	s.velocity = Vector2.ZERO


## Buy `count` ships of `hull` for `team`, stood at `at` (150 apart), nose `rot`. Returns the first.
func _buy(team: int, hull: String, at: Vector2, rot: float, count: int = 1) -> Ship:
	var it := _prod(team).spawn_now(hull, count)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	var first: Ship = null
	for i in sq.member_uids.size():
		var s := world.by_uid.get(sq.member_uids[i]) as Ship
		_put(s, at + _x * 150.0 * float(i), rot)
		if first == null:
			first = s
	sq.rally = Vector2i(at)
	return first


func _sq(s: Ship) -> Squad:
	return world.squads.get(s.profile.squad_id) as Squad


## An inert enemy of team 1 at `at`, nose toward `toward`, seen by team 0.
func _foe(hull: String, at: Vector2, toward: Vector2) -> Ship:
	var s := _buy(1, hull, at, (toward - at).angle())
	s.controller = null
	s.visible_mask |= 1
	_foes.append(s)
	return s


## A Battlecruiser `dist` from `s` on its port bow, so that the smaller turn puts it to port.
func _foe_at(s: Ship, dist: float) -> Ship:
	return _foe("battlecruiser", s.global_position + _d.rotated(-PI / 2.0 + 0.5) * dist, s.global_position)


func _order(kind: String, s: Ship, target_kind: String, target: Variant, settings: Dictionary = {}) -> String:
	var r := world.orders.submit(Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, settings, [s.profile.squad_id], target_kind, target))
	await _ticks(2)
	return r


## A bought ship under `kind` at the test place, set on its own place in the shape, nose along the lane.
func _held(hull: String, kind: String, settings: Dictionary = {}) -> Ship:
	_reset()
	var s := _buy(0, hull, _at, _d.angle())
	await _order(kind, s, "point", Vector2i(s.global_position), settings)
	_put(s, SquadronThink.slot_of(world, _sq(s), s), _d.angle())
	return s


## Every port battery gun cooling, so that starboard has more guns ready. The special is held off too: a Broadside
## volley readies the guns of its side and would end the cooling.
func _cool_port(s: Ship) -> void:
	s.special_cd = 1000.0
	for m: WeaponMount in s.mounts:
		if m.battery and m.offset.y < 0.0:
			m.cd = 100.0


## How many battery guns of `side` (+1 starboard, -1 port) of `s` can swing onto the world point `p` now.
func _guns_on(s: Ship, p: Vector2, side: float) -> int:
	var rel := Util.wrap_angle((p - s.global_position).angle() - s.rotation)
	var n := 0
	for m: WeaponMount in s.mounts:
		if m.battery and signf(m.offset.y) == side and m.in_swing(rel, 0.0):
			n += 1
	return n


func _combat(s: Ship) -> PilotCombat:
	return (s.controller as PilotAI).combat


## The captain's side and phase, the nose and the distance from the test place: printed beside a case.
func _how(s: Ship) -> String:
	var c := _combat(s)
	return " (side %.0f, phase %d, nose %.2f, lane %.2f, away %.0f)" % [c._side, c._phase, s.rotation, _d.angle(), s.global_position.distance_to(_at)]


## Attack on a Battlecruiser `dist` away on the port bow, the port battery cooling. Returns [ship, foe].
func _attack(hull: String, dist: float) -> Array:
	var s := _buy(0, hull, _at, _d.angle())
	_cool_port(s)
	var foe := _foe_at(s, dist)
	await _order(OrderKinds.ATTACK, s, "unit", foe.uid)
	await _ticks(6)
	return [s, foe]


func _case_attack() -> void:
	for row: Array in [["C01", "battlecruiser"], ["C02", "destroyer"]]:
		_reset()
		var got: Array = await _attack(row[1], 1400.0)
		await _ticks(2400)
		var foe_at := (got[1] as Ship).global_position
		var stbd := _guns_on(got[0], foe_at, 1.0)
		_case("%s Attack brings the ready battery to bear (%s)" % [row[0], row[1]], stbd > 0, "starboard %d, port %d" % [stbd, _guns_on(got[0], foe_at, -1.0)] + _how(got[0]))
	_reset()
	var s := _buy(0, "battlecruiser", _at, _d.angle())
	_cool_port(s)
	var far := _foe("battlecruiser", _at + _d * 3000.0, _at)
	await _order(OrderKinds.ATTACK, s, "unit", far.uid)
	var slant := 0
	for i in 300:
		await _ticks(2)
		if _combat(s).last_goal_kind == 1:
			slant += 1
	_case("C03 Attack from afar flies the slant", slant > 0, "slant looks %d, gap %.0f" % [slant, _combat(s).last_gap])


func _case_switch() -> void:
	_reset()
	Game.options["no-crew-captains"] = true
	var word := OrderLog.opts_word().contains("no-crew-captains")
	var got: Array = await _attack("battlecruiser", 1400.0)
	await _ticks(900)
	var foe_at := (got[1] as Ship).global_position
	var port := _guns_on(got[0], foe_at, -1.0)
	_case("C04 switched off: the nearer beam, no captain, the header says so", port > 0 and _combat(got[0]).last_gap_tick == -1 and word, "port %d, word %s" % [port, word])
	_reset()
	Game.options["no-crew-captains"] = "0"
	word = OrderLog.opts_word().contains("no-crew-captains")
	got = await _attack("battlecruiser", 1400.0)
	await _ticks(2400)
	var stbd := _guns_on(got[0], (got[1] as Ship).global_position, 1.0)
	_case("C05 a value of 0 keeps the captains, as the header reads it", stbd > 0 and not word, "starboard %d, word %s" % [stbd, word] + _how(got[0]))


## One scene of ships on Hold (one, or three in a row), port batteries cooling, a silent enemy on the port bow of the
## middle one, with the captains on or off (`off`). Run `run_i` starts on a whole multiple of 600 ticks with ids of the
## same remainders, so that the squadrons and brains think on the same ticks in every run. Returns every ship's place
## and nose at every tick ("trace") and the count of ship ticks with a target ("fought").
func _hold_scene(hulls: Array, off: bool, run_i: int) -> Dictionary:
	_reset()
	while world.tick_count % 600 != 0:
		await _ticks(1)
	world.registry.last_uid = 150000 * run_i
	var ships: Array[Ship] = []
	var mid := hulls.size() / 2
	for i in hulls.size():
		ships.append(_buy(0, hulls[i], _at + _d * 700.0 * float(i - mid), _d.angle()))
	if off:
		Game.options["no-crew-captains"] = true
	for s: Ship in ships:
		await _order(OrderKinds.HOLD, s, "point", Vector2i(s.global_position))
	for s: Ship in ships:
		_put(s, SquadronThink.slot_of(world, _sq(s), s), _d.angle())
		_cool_port(s)
	_foe_at(ships[mid], 1200.0).overload_left = 1000.0
	var trace := PackedVector3Array()
	var fought := 0
	for t in 900:
		await _ticks(1)
		for s: Ship in ships:
			trace.append(Vector3(s.global_position.x, s.global_position.y, s.rotation))
			if (s.controller as PilotAI).target != null:
				fought += 1
	return {"trace": trace, "fought": fought}


## The same scene with the captains on and off: the largest difference in place and in nose at any tick, and the
## count of ship ticks with a target in the run with them on.
func _hold_pair(hulls: Array, run_i: int) -> Dictionary:
	var a: Dictionary = await _hold_scene(hulls, false, run_i)
	var b: Dictionary = await _hold_scene(hulls, true, run_i + 1)
	var on: PackedVector3Array = a["trace"]
	var off: PackedVector3Array = b["trace"]
	var place := 0.0
	var nose := 0.0
	for i in on.size():
		place = maxf(place, Vector2(on[i].x - off[i].x, on[i].y - off[i].y).length())
		nose = maxf(nose, absf(Util.ang_diff(on[i].z, off[i].z)))
	return {"place": place, "nose": nose, "fought": int(a["fought"])}


func _case_hold() -> void:
	var alone: Dictionary = await _hold_pair(["battlecruiser"], 1)
	print("crewline_check REACHED hold alone: ticks with a target %d of 900" % alone["fought"])
	_case("C06 Hold alone: the same places and nose with the captains on and off, tick for tick", alone["place"] <= 0.01 and alone["nose"] <= 0.001 and alone["fought"] > 0, "place off %.3f, nose off %.4f" % [alone["place"], alone["nose"]])
	var s: Ship
	var got: Array = []
	for off: bool in [false, true]:
		for dir: Vector2 in [_d, -_x]:
			s = await _held("battlecruiser", OrderKinds.HOLD)
			if off:
				Game.options["no-crew-captains"] = true
			_foe("battlecruiser", s.global_position + dir * 700.0, s.global_position)
			await _ticks(30)
			got.append(_combat(s).get("last_station"))
	var same := not got.has(null) and not got.has(Vector2.ZERO)
	if same:
		same = (got[0] as Vector2).distance_to(got[2]) <= 40.0 and (got[1] as Vector2).distance_to(got[3]) <= 40.0
	_case("C07 the station is the same with the switch on and off, ahead and abeam", same, str(got))
	s = await _held("battlecruiser", OrderKinds.HOLD)
	var home := s.global_position
	_foe_at(s, 900.0)
	var farthest := 0.0
	var fought := 0
	for i in 90:
		await _ticks(10)
		farthest = maxf(farthest, s.global_position.distance_to(home))
		if (s.controller as PilotAI).target != null:
			fought += 1
	print("crewline_check REACHED hold: farthest %.0f, looks with a target %d of 90" % [farthest, fought])
	_case("C08 Hold, enemy close: never far from its place", farthest <= NEAR_PLACE and fought > 0, "farthest %.0f" % farthest)
	var turned := _d.angle() + PI / 2.0
	s = await _held("battlecruiser", OrderKinds.HOLD, {"heading": posmod(roundi(rad_to_deg(turned)), 360)})
	var least := INF
	for i in 900:
		await _ticks(1)
		least = minf(least, absf(Util.ang_diff(s.rotation, turned)))
	_case("C09 Hold with a heading off the start: reached", least <= ANGLE_OK, "least off %.2f, wanted nose %.2f" % [least, turned])
	var quiet: Array[String] = []
	for kind: String in [OrderKinds.RETREAT, OrderKinds.STOP]:
		_reset()
		s = _buy(0, "battlecruiser", _at, _d.angle())
		_foe_at(s, 1200.0)
		await _order(kind, s, "none", 0)
		await _ticks(120)
		if str(_sq(s).order.get("kind", "")) == kind and _combat(s)._side_for == 0 and _combat(s).last_gap_tick == -1:
			quiet.append(kind)
	_case("C11 under Retreat and Stop the captain does nothing", quiet.size() == 2, str(quiet))
	s = await _held("battlecruiser", OrderKinds.HOLD)
	_combat(s)._expo_on = true
	_combat(s)._expo_hold = true
	await _ticks(6)
	_case("C12 no target: the remembered broadside is forgotten", not _combat(s)._expo_on and not _combat(s)._expo_hold)
	s = await _held("flak", OrderKinds.HOLD)
	_foe_at(s, 500.0)
	await _ticks(60)
	_case("C16 a crew's frigate has no captain", int(_sq(s).engine.get("target", 0)) != 0 and _combat(s)._side_for == 0 and _combat(s).last_gap_tick == -1)


func _case_move() -> void:
	_reset()
	var s := _buy(0, "battlecruiser", _at, _d.angle())
	_foe_at(s, 1200.0)
	await _order(OrderKinds.MOVE, s, "point", Vector2i(_at + _d * 6000.0))
	await _ticks(120)
	var worst := 0.0
	for i in 48:
		await _ticks(10)
		worst = maxf(worst, absf(Util.ang_diff(s.velocity.angle(), _d.angle())))
	var went := (s.global_position - _at).dot(_d)
	_case("C10 Move keeps its course past an enemy all the way", went >= 300.0 and worst <= ANGLE_OK and _combat(s).last_gap_tick == -1 and _combat(s)._side_for == 0, "went %.0f, worst off %.2f" % [went, worst])


func _case_formation() -> void:
	var three: Dictionary = await _hold_pair(["battlecruiser", "destroyer", "battlecruiser"], 3)
	print("crewline_check REACHED formation: ship ticks with a target %d of 2700" % three["fought"])
	_case("C13 Hold, three in a row: the same places with the captains on and off, tick for tick", three["place"] <= 0.01 and three["fought"] > 0, "place off %.3f" % three["place"])
	_case("C14 Hold, three in a row: the same noses with the captains on and off, tick for tick", three["nose"] <= 0.001 and three["fought"] > 0, "nose off %.4f" % three["nose"])


## The computer Admiral's unpark step switched on: its Attack order reaches the captain.
func _case_unpark() -> void:
	_reset()
	var s := _buy(0, "battlecruiser", _at, _d.angle())
	_cool_port(s)
	var foe := _foe_at(s, 1400.0)
	var prof := AdmiralProfile.make("standard", 0)
	prof.set_value("fleet_play", 1)
	prof.set_value("fleet_order_delay_ticks", 0)
	prof.set_value("fleet_unpark_s", 30000)
	var fleet := AdmiralFleet.new(world, 0, AdmiralLanes.new(world, 0), null, prof)
	await _order(OrderKinds.MOVE, s, "point", Vector2i(s.global_position))
	fleet.view._ships[foe.get_instance_id()] = {"pos": foe.global_position, "hp": 1000, "si": 0, "seen": world.time, "vis": true}
	var rest: Array[Squad] = [_sq(s)]
	for t: float in [600.0, 640.0]:
		fleet.outbox.begin_think()
		fleet._unpark(rest, t)
		fleet.outbox.end_think()
	var kind := str(_sq(s).order.get("kind", ""))
	await _ticks(2400)
	var stbd := _guns_on(s, foe.global_position, 1.0)
	_case("C15 the unpark Attack reaches the captain", kind == OrderKinds.ATTACK and stbd > 0, "order %s, starboard %d" % [kind, stbd] + _how(s))
