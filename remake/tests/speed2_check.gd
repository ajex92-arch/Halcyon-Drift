extends Node
## WHAT THIS IS: the check that the cheaper tick plays the same match to the last bit. It prints "PASS name" or
## "FAIL name: what" for each case of EXPECTED, then "speed2_check: N checks, K failures".
## HOW IT WORKS: it freezes the match, launches real units, ticks the world by hand and compares each cheaper function
## with a word-for-word copy of the old one, kept here as the judge. "Equal" is ==, to the last bit. New members are
## asked by get, set and call, so on a build without them it prints FAIL lines and still ends.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --seed=7 --cpu-wings --test=speed2_check
##   and again with --variant=damage_model:on
## WHO USES IT: main.gd loads it for --test=speed2_check.

## One tick in seconds.
const DT := 1.0 / 60.0
## Every case, each run exactly once: a missing or a second run is a failure of the check itself.
const EXPECTED: Array[String] = ["a1_filing", "a2_big_rows", "b1_shove_drawn", "b2_shove_moved", "b3_shove_pushed",
	"c1_corridor", "c2_lane_orders", "d1_pose", "e1_team_ids", "e2_room", "f1_slots", "f2_guide_moved", "g1_hulls", "h1_weapons"]

## The running match (set by setup()).
var world: World
## The check's own dice, so that the match's dice are not touched.
var rng := RandomNumberGenerator.new()
## The names of the cases that ran.
var ran: Array[String] = []
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	rng.seed = 1223
	_run.call_deferred()


## Count one case: print "PASS name" when `what` is "", else "FAIL name: what".
func _case(case_name: String, what: String) -> void:
	ran.append(case_name)
	if what == "":
		print("speed2_check: PASS %s" % case_name)
	else:
		failures += 1
		print("speed2_check: FAIL %s: %s" % [case_name, what])


## Run the cases, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_case("a1_filing", _a1())
	_case("d1_pose", _d1())
	_case("a2_big_rows", _a2())
	_case("c1_corridor", _c1())
	_case("c2_lane_orders", _c2())
	var pool := _pool()
	_case("b1_shove_drawn", _b1(pool))
	_case("b2_shove_moved", _b2())
	_case("b3_shove_pushed", _b3())
	_case("e1_team_ids", _e1())
	_case("e2_room", _e2())
	_case("f1_slots", _f1())
	_case("f2_guide_moved", _f2())
	_case("g1_hulls", _g1())
	_case("h1_weapons", _h1())
	for name_wanted in EXPECTED:
		if ran.count(name_wanted) != 1:
			failures += 1
			print("speed2_check: FAIL count: case %s ran %d times" % [name_wanted, ran.count(name_wanted)])
	print("speed2_check: %d checks, %d failures" % [ran.size(), failures])
	if failures == 0:
		print("speed2_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

## Launch a pilot ship of hull `hid` for team 1 with no driver, at `at`.
func _launch(hid: String, at: Vector2) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), 1, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s != null:
		s.controller = null
		s.global_position = at
		s.velocity = Vector2.ZERO
	return s


## The hull with the widest body.
func _widest_hull() -> String:
	var best := "fighter"
	var wide := 0.0
	for hid: String in Ships.HULLS:
		var r := float(Ships.HULLS[hid].get("radius", 0.0))
		if r > wide:
			wide = r
			best = hid
	return best


## A vector of length `len_u` at angle `a`.
func _polar(len_u: float, a: float) -> Vector2:
	return Vector2(cos(a), sin(a)) * len_u


# --- a: the filing -----------------------------------------------------------------

## A fresh, empty grid of the same size as `like`.
func _blank(like: SpatialHash) -> SpatialHash:
	return SpatialHash.new(float(like.cols - 1) * SpatialHash.CELL, float(like.rows - 1) * SpatialHash.CELL)


## The judge: the old WorldRegistry.rebuild_hashes(), word for word, into the three grids given. Returns the big count.
func _old_filing(unit_hash: SpatialHash, big_hash: SpatialHash, ship_hash: SpatialHash) -> int:
	unit_hash.clear()
	big_hash.clear()
	ship_hash.clear()
	var big_count := 0
	for u in world.units:
		if u.alive and u.kind != Unit.K_MOTHERSHIP:
			unit_hash.insert(u)
			if u is Ship:
				ship_hash.insert(u)
			if u.hit_reach() > Projectiles.HASH_PAD:
				big_hash.insert(u)
				big_count += 1
	return big_count


## "" when grid `got` holds what grid `want` holds, cell by cell and in the same order, else what differs.
func _same_grid(what: String, got: SpatialHash, want: SpatialHash) -> String:
	if got.cells != want.cells:
		return "%s cells differ; " % what
	if got.used != want.used:
		return "%s used differs; " % what
	if got.row_lo != want.row_lo:
		return "%s row_lo differs; " % what
	if got.row_hi != want.row_hi:
		return "%s row_hi differs; " % what
	return ""


## The game's filing against the old one on the units as they stand now; "" when equal.
func _filing_equal(uh: SpatialHash, bh: SpatialHash, sh: SpatialHash) -> String:
	world.registry.rebuild_hashes()
	var big := _old_filing(uh, bh, sh)
	var bad := _same_grid("unit", world.unit_hash, uh) + _same_grid("big", world.big_hash, bh) + _same_grid("ship", world.ship_hash, sh)
	if big != world.big_count:
		bad += "big_count %d, want %d" % [world.big_count, big]
	return bad


## 300 ticks of the match; after each, old and new filing of the same places.
func _a1() -> String:
	var uh := _blank(world.unit_hash)
	var bh := _blank(world.big_hash)
	var sh := _blank(world.ship_hash)
	var most_big := 0
	for i in 300:
		world._physics_process(DT)
		var bad := _filing_equal(uh, bh, sh)
		if bad != "":
			return "tick %d: %s" % [i, bad]
		most_big = maxi(most_big, world.big_count)
	print("speed2_check: INFO a1 units %d, ships %d, most big %d" % [world.units.size(), world.ships.size(), most_big])
	return ""


## One of every hull, minion, turret, post, bay, ward, drone, camp and practice row; a small unit with a long capsule,
## a dead unit and one off the map: the big grid is what hit_reach() says, and all three grids are the old filing's.
func _a2() -> String:
	var spot := Vector2(MapLayout.CX, MapLayout.CY)
	var k := 0
	for hid: String in Ships.HULLS:
		_launch(hid, spot + Vector2(200.0 * float(k), 0.0))
		k += 1
	for t: String in Minions.TYPES:
		world.spawn_minion(0, t, "mid", spot + Vector2(0.0, 300.0))
	k = 0
	for tt: String in TurretData.TURRETS:
		for n in world.nodes:
			if n.free_slot() >= 0:
				world.spawn_turret(0, n, n.free_slot(), tt, true)
				k += 1
				break
	for ps in world.defense_posts.sites:
		if ps.post == null or not is_instance_valid(ps.post) or not ps.post.alive:
			ps.post = world.spawn_post(ps, true)
			break
	world.spawn_bay(0, spot + Vector2(0.0, 600.0))
	world.spawn_ward(0, spot + Vector2(0.0, 900.0))
	world.spawn_mining_drone(0, "")
	world.spawn_repair_drone(world.mothership(0), 0, spot, RepairDrone.MODE_BAY)
	for c: String in Jungle.CAMPS:
		var d := world.spawn_derelict("speed2_" + c, c, spot + Vector2(0.0, -600.0))
		world.spawn_snub(d)
	for row: String in PracticeDrones.ROWS:
		world.spawn_practice_drone(row, spot + Vector2(0.0, -900.0))
	# A small body (twice its radius is under the pad) whose capsule reaches past the pad.
	var capsule := world.spawn_minion(0, "fighter", "mid", spot + Vector2(900.0, 300.0))
	capsule.radius = 20.0
	capsule.spine_len = 120.0
	capsule.hit_r = 10.0
	capsule.spine_off = 0.0
	var dead := world.spawn_minion(0, "corvette", "mid", spot)
	dead.alive = false
	world.spawn_minion(0, "fighter", "mid", Vector2(-5000.0, -5000.0))
	var uh := _blank(world.unit_hash)
	var bh := _blank(world.big_hash)
	var sh := _blank(world.ship_hash)
	var bad := _filing_equal(uh, bh, sh)
	var kinds := {}
	for u: Unit in world.units:
		kinds[u.kind] = int(kinds.get(u.kind, 0)) + 1
		var want: bool = u.alive and u.kind != Unit.K_MOTHERSHIP and u.hit_reach() > Projectiles.HASH_PAD
		var cell_has := false
		for idx in world.big_hash.used:
			if (world.big_hash.cells[idx] as Array).has(u):
				cell_has = true
		if cell_has != want:
			bad += "kind %d radius %.0f hit_r %.0f reach %.0f: in the big grid %s, want %s; " % [u.kind, u.radius, u.hit_r, u.hit_reach(), cell_has, want]
	dead.alive = true
	for kind: int in [Unit.K_SHIP, Unit.K_MINION, Unit.K_TURRET, Unit.K_POST, Unit.K_BAY, Unit.K_WARD, Unit.K_MINING_DRONE, Unit.K_REPAIR_DRONE, Unit.K_MONSTER, Unit.K_SNUB, Unit.K_PRACTICE_DRONE]:
		if not kinds.has(kind):
			bad += "no unit of kind %d in the scene; " % kind
	print("speed2_check: INFO a2 units %d, big %d" % [world.units.size(), world.big_count])
	return bad


# --- b: the ships' shove -----------------------------------------------------------

## The judge: the pilot ships' part of the old WorldSeparation.separate(), word for word.
func _old_shove(scratch: Array) -> void:
	for a in world.ships:
		if not a.alive:
			continue
		var auid := a.uid
		var ar := a.radius
		var pa := a.global_position
		for b: Ship in world.ship_hash.query(pa, ar + Projectiles.BODY_UNIT_RADIUS, scratch):
			if b.uid <= auid or not b.alive:
				continue
			var pb := b.global_position
			var d := pa.distance_to(pb)
			var min_d := ar + b.radius
			if d >= min_d or d < 0.001:
				continue
			var n := (pb - pa) / d
			var ma := ar * ar
			var mb := b.radius * b.radius
			var pen := min_d - d
			a.global_position -= n * pen * mb / (ma + mb)
			b.global_position += n * pen * ma / (ma + mb)
			var rel := (b.velocity - a.velocity).dot(n)
			if rel < 0.0:
				a.velocity += n * rel * 0.5 * mb / (ma + mb)
				b.velocity -= n * rel * 0.5 * ma / (ma + mb)
			pa = a.global_position


## Play one scene: the ships of `picks` are filed at `filed` (the one at index `late` is left out, as if launched after
## the filing), then stand at `now` with `vel` (the one at index `dead` has died since), then are shoved: by the old
## function when `old`, else by the game's. Returns every ship's place and velocity afterwards.
func _shoved(picks: Array[Ship], filed: PackedVector2Array, now: PackedVector2Array, vel: PackedVector2Array, late: int, dead: int, old: bool) -> PackedVector2Array:
	var in_time: Array[Unit] = []
	for i in picks.size():
		picks[i].alive = true
		picks[i].global_position = filed[i]
		picks[i].set("filed_at", Vector2(1.0e12, 1.0e12))
		if i != late:
			in_time.append(picks[i])
	var had_units: Array[Unit] = world.units.duplicate()
	var had_ships: Array[Ship] = world.ships.duplicate()
	world.units.assign(in_time)
	world.registry.rebuild_hashes()
	world.units.assign(had_units)
	world.ships.assign(picks)
	for i in picks.size():
		picks[i].global_position = now[i]
		picks[i].velocity = vel[i]
	if dead >= 0:
		picks[dead].alive = false
	if old:
		_old_shove([])
	else:
		world.separation.minion_t = 1.0e9
		world.separation.separate(DT)
	world.ships.assign(had_ships)
	var out := PackedVector2Array()
	for s in picks:
		out.append(s.global_position)
		out.append(s.velocity)
		s.alive = true
	return out


## 40 ships of all the hulls for the shove cases.
func _pool() -> Array[Ship]:
	var pool: Array[Ship] = []
	var hulls: Array = Ships.HULLS.keys()
	for i in 40:
		var s := _launch(str(hulls[i % hulls.size()]), Vector2(MapLayout.CX + 150.0 * float(i), MapLayout.CY - 2000.0))
		if s != null:
			pool.append(s)
	return pool


## 400 drawn scenes of 2 to 40 ships, moved 0 to 600 since the filing, at times one launched late and one dead; then
## 400 with the small hulls only, moved 0 to 30, so that the narrow search is the one asked (their draws are put back).
func _b1(pool: Array[Ship]) -> String:
	if pool.size() != 40:
		return "only %d ships launched" % pool.size()
	var small: Array[Ship] = []
	for s in pool:
		if s.radius < 40.0:
			small.append(s)
	if small.size() < 10:
		return "only %d small ships" % small.size()
	var pushed := 0
	var pushed_small := 0
	var held_state := 0
	for scene in 800:
		var narrow := scene >= 400
		if scene == 400:
			held_state = rng.state
		var order: Array[Ship] = (small if narrow else pool).duplicate()
		for i in range(order.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var held: Ship = order[i]
			order[i] = order[j]
			order[j] = held
		var n := rng.randi_range(2, order.size())
		var picks: Array[Ship] = order.slice(0, n)
		var centre := Vector2(rng.randf_range(2000.0, 8000.0), rng.randf_range(2000.0, 8000.0))
		var spread := rng.randf_range(20.0, 300.0 if narrow else 900.0)
		var move_top: float = [0.0, 30.0, 600.0][scene % 3]
		if narrow:
			move_top = rng.randf_range(0.0, 30.0)
		var filed := PackedVector2Array()
		var now := PackedVector2Array()
		var vel := PackedVector2Array()
		for i in n:
			var at := centre + _polar(rng.randf() * spread, rng.randf() * TAU)
			now.append(at)
			filed.append(at - _polar(rng.randf() * move_top, rng.randf() * TAU))
			vel.append(_polar(rng.randf() * 600.0, rng.randf() * TAU))
		# Rarely: a ship launched after the filing makes every search wide.
		var late := rng.randi_range(0, n - 1) if not narrow and scene % 25 == 24 else -1
		var dead := rng.randi_range(0, n - 1) if scene % 4 == 3 else -1
		var want := _shoved(picks, filed, now, vel, late, dead, true)
		var got := _shoved(picks, filed, now, vel, late, dead, false)
		if got != want:
			return "scene %d (%d ships, moved up to %.0f, late %d, dead %d) differs" % [scene, n, move_top, late, dead]
		for i in n:
			if want[i * 2] != now[i]:
				if narrow:
					pushed_small += 1
				else:
					pushed += 1
	rng.state = held_state
	print("speed2_check: INFO b1 ships pushed %d in 400 scenes, %d in 400 small ones" % [pushed, pushed_small])
	if pushed > 100 and pushed_small > 100:
		return ""
	return "only %d and %d pushes: the scenes test nothing" % [pushed, pushed_small]


## A ship filed one cell to the left that has flown up to its neighbour since: a search only as wide as the biggest
## ship misses it.
func _b2() -> String:
	var y := 5.0 * SpatialHash.CELL + 160.0
	var a := _launch("fighter", Vector2(1110.0, y))
	var b := _launch("fighter", Vector2(860.0, y))
	var picks: Array[Ship] = [a, b]
	var filed := PackedVector2Array([Vector2(1110.0, y), Vector2(860.0, y)])
	var now := PackedVector2Array([Vector2(1110.0, y), Vector2(1100.0, y)])
	var vel := PackedVector2Array([Vector2.ZERO, Vector2(100.0, 0.0)])
	var want := _shoved(picks, filed, now, vel, -1, -1, true)
	var got := _shoved(picks, filed, now, vel, -1, -1, false)
	if want[0] == now[0]:
		return "the scene makes no push"
	return "" if got == want else "a at %s, want %s; b at %s, want %s" % [got[0], want[0], got[2], want[2]]


## Three standing Fighters: the second shoves the first, which then overlaps the third, filed one cell further on than
## a search as wide as the ships are reaches from where the first stood.
func _b3() -> String:
	var y := 5.0 * SpatialHash.CELL + 160.0
	var picks: Array[Ship] = []
	var now := PackedVector2Array([Vector2(293.0, y), Vector2(291.0, y), Vector2(320.0, y)])
	for at in now:
		picks.append(_launch("fighter", at))
	var vel := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var want := _shoved(picks, now, now, vel, -1, -1, true)
	var got := _shoved(picks, now, now, vel, -1, -1, false)
	if want[0] == now[0] or want[4] == now[2]:
		return "the scene makes no second push (radius %.0f): %s, %s" % [picks[0].radius, want[0], want[4]]
	return "" if got == want else "first at %s, want %s; third at %s, want %s" % [got[0], want[0], got[4], want[4]]


# --- c: the lane walk --------------------------------------------------------------

## The judge: is a minion at `p` inside the corridor, by the old lane part of MinionFlight.lane_move.
func _old_inside(p: Vector2, pts: PackedVector2Array, half: float) -> bool:
	var line := Util.project_on_polyline(p, pts)
	return not (float(line["dist"]) > half)


## Each lane and team, 2,000 points round the corridor's edge (every fourth one exactly on it), from every
## remembered leg.
func _c1() -> String:
	var script: GDScript = load("res://scripts/entities/minion_flight.gd")
	var has := false
	for method: Dictionary in script.get_script_method_list():
		if str(method["name"]) == "_in_corridor":
			has = true
	if not has:
		return "MinionFlight has no _in_corridor"
	var inside_n := 0
	var total := 0
	for team in 2:
		for lane: String in MapLayout.LANE_ORDER:
			var m := world.spawn_minion(team, "fighter", lane, Vector2(MapLayout.CX, MapLayout.CY))
			var pts := m.lane_line
			var half0 := m.lane_half
			for i in 2000:
				var leg := rng.randi_range(0, pts.size() - 2)
				var on := pts[leg].lerp(pts[leg + 1], rng.randf_range(-0.2, 1.2))
				var normal := (pts[leg + 1] - pts[leg]).orthogonal().normalized()
				var p := on + normal * (half0 + rng.randf_range(-60.0, 60.0)) * (1.0 if rng.randf() < 0.5 else -1.0)
				m.lane_half = half0
				if i % 4 == 0:
					m.lane_half = float(Util.project_on_polyline(p, pts)["dist"])
				m.position = p
				var want := _old_inside(p, pts, m.lane_half)
				for start in pts.size() + 1:
					m.set("lane_leg", start)
					var got: bool = script.call("_in_corridor", m)
					total += 1
					if got != want:
						return "team %d lane %s point %s from leg %d: %s, want %s" % [team, lane, p, start, got, want]
				inside_n += 1 if want else 0
			m.lane_half = half0
	print("speed2_check: INFO c1 %d answers, %d of 12000 points inside" % [total, inside_n])
	return "" if inside_n > 1000 and inside_n < 11000 else "only one side of the edge was tried (%d inside)" % inside_n


## The judge: the old MinionFlight.lane_move(), word for word (the three functions it calls are unchanged).
func _old_lane_move(m: Minion, dt: float) -> void:
	var goal: Vector2
	match str(m.order.get("type", "lane")):
		"move", "hold":
			goal = m.order.get("pos", m.position)
		_:
			if m.path.is_empty():
				goal = m.world.mothership(1 - m.team).position
			else:
				m.path_i = Steer.advance(m.path, m.path_i, m.position, 700.0)
				goal = m.path[m.path_i]
				if m.path_i >= m.path.size() - 1:
					var ems := m.world.mothership(1 - m.team)
					if ems != null and ems.alive:
						goal = ems.position
				else:
					var line := Util.project_on_polyline(m.position, m.lane_line)
					if float(line["dist"]) > m.lane_half:
						goal = Util.polyline_at(m.lane_line, float(line["s"]) + MinionFlight.REJOIN_AHEAD)
	var max_s := minf(m.speed, Minions.FORMATION_SPEED)
	var to := goal - m.position
	var d := to.length()
	var want := Vector2.ZERO
	if d >= 1.0:
		want = to / d * (max_s if d > 300.0 else max_s * d / 300.0)
	MinionFlight.steer(m, want, dt)
	MinionFlight.rock_push(m, d > 300.0, dt)
	if m.velocity.length_squared() > Minions.MIN_HEADING_SPEED * Minions.MIN_HEADING_SPEED:
		MinionFlight.face(m, m.velocity.angle(), dt)


## What lane_move may write, read off a minion.
func _walk_state(m: Minion) -> Array:
	return [m.position, m.velocity, m.rotation, m.path_i, m._pin_t, m._unpin_t]


## A move, a hold, an empty, a plain (the order every minion has) and a lane order, inside and outside the corridor,
## on the whole lane line and on a shorter one than the remembered leg.
func _c2() -> String:
	var m := world.spawn_minion(0, "fighter", "mid", Vector2(MapLayout.CX, MapLayout.CY))
	var whole := m.lane_line
	var path := m.path
	for i in 1500:
		var leg := rng.randi_range(0, whole.size() - 2)
		var p := whole[leg].lerp(whole[leg + 1], rng.randf()) + _polar(rng.randf() * 2.0 * m.lane_half, rng.randf() * TAU)
		var spot := p + _polar(rng.randf() * 2000.0, rng.randf() * TAU)
		var order: Dictionary = [{"type": "move", "pos": spot}, {"type": "hold", "pos": spot}, {}, {"type": "lane"}, {"type": "lane", "lane": "mid"}][i % 5]
		var line := whole
		if i % 7 == 6:
			line = whole.slice(0, 2)
		elif i % 11 == 10:
			line = whole.slice(0, 1)
		var at_path := rng.randi_range(0, path.size() - 1) if not path.is_empty() else 0
		var vel := _polar(rng.randf() * 500.0, rng.randf() * TAU)
		var rot := rng.randf_range(-PI, PI)
		var push := _polar(rng.randf() * 300.0, rng.randf() * TAU)
		var results: Array = []
		for old in [true, false]:
			m.position = p
			m.velocity = vel
			m.rotation = rot
			m.path = path
			m.path_i = at_path
			m.lane_line = line
			m.order = order
			m._rock_push = push
			m._pin_t = 0.0
			m._unpin_t = 0.0
			m.set("lane_leg", i % 9)
			if old:
				_old_lane_move(m, 2.0 * DT)
			else:
				MinionFlight.lane_move(m, 2.0 * DT)
			results.append(_walk_state(m))
		if results[0] != results[1]:
			return "try %d order %s: %s, want %s" % [i, order, results[1], results[0]]
	m.lane_line = whole
	m.order = {"type": "lane"}
	return ""


# --- e: the yard's books -----------------------------------------------------------

## The judge: the squadron ids the old SquadronThink.tick_team() walked for `team`.
func _old_ids(team: int) -> Array:
	var ids: Array = []
	for id: Variant in world.squads:
		var rec: Squad = world.squads[id]
		if rec.team == team and rec.brain == SquadronRules.BRAIN_SQUAD:
			ids.append(int(id))
	ids.sort()
	return ids


## "" when both teams' ids from the new lists, taken as tick_team takes them, are the old ones.
func _ids_equal(step: String) -> String:
	var script: GDScript = load("res://scripts/rts/squadron_think.gd")
	for team in 2:
		var got: Array = []
		for id: int in script.call("team_ids", world, team):
			var rec: Squad = world.squads.get(id) as Squad   # (a gone record is skipped, as tick_team does)
			if rec != null and rec.brain == SquadronRules.BRAIN_SQUAD:
				got.append(id)
		if got != _old_ids(team):
			return "%s, team %d: %s, want %s" % [step, team, got, _old_ids(team)]
	return ""


## A hand-made squadron record of `team` under `id`.
func _record(id: int, team: int) -> void:
	var rec := Squad.new()
	rec.id = id
	rec.team = team
	rec.brain = SquadronRules.BRAIN_SQUAD
	world.squads[id] = rec


## The team ids through builds, a cancel, a merge, a refit item, wings, hand-made ids out of order, and one record
## swapped for another across a tick.
func _e1() -> String:
	var script: GDScript = load("res://scripts/rts/squadron_think.gd")
	var has := false
	for method: Dictionary in script.get_script_method_list():
		if str(method["name"]) == "team_ids":
			has = true
	if not has:
		return "SquadronThink has no team_ids"
	var made: Array = []
	for team in 2:
		var prod: Production = world.teams[team].production
		world.teams[team].treasury = 1.0e6
		for n in 2:
			var it := prod.spawn_now("fighter", 2)
			if it.is_empty():
				return "no squadron made for team %d" % team
			made.append(int(it["squad"]))
	var bad := _ids_equal("after the builds")
	var first: Squad = world.squads[made[0]]
	var held: Array = script.call("team_ids", world, 0)
	var held_copy := held.duplicate()
	var prod0: Production = world.teams[0].production
	prod0.items.clear()
	var started := prod0.add_ship("fighter", 2)
	prod0.tick(DT)
	if int(started["squad"]) == 0:
		return "the started item made no record"
	bad += _ids_equal("after a started item")
	if held != held_copy:
		bad += "a list being walked was changed; "
	prod0.cancel(str(started["id"]))
	if world.squads.has(int(started["squad"])):
		return "the cancel left the record"
	bad += _ids_equal("after a cancel")
	SquadOrders._merge(world, {"target": first.id, "subjects": [made[1]]})
	bad += _ids_equal("after a merge")
	first.refit_item = "speed2"
	bad += _ids_equal("with a refit item")
	first.refit_item = ""
	var pilot := PilotProfile.new("Speed2", 1, 20 + world.profiles.size(), false)
	Squads.make_wing(world, pilot, PackedStringArray(["fighter", "fighter"]))
	bad += _ids_equal("after a wing")
	world.tick_count += 1
	_record(900005, 0)
	_record(900001, 0)
	_record(900003, 1)
	bad += _ids_equal("with hand-made ids out of order")
	world.tick_count += 1
	world.squads.erase(900001)
	_record(900007, 0)
	bad += _ids_equal("with a record swapped")
	# Within one tick the count of records cannot show a swap: the maker or eraser raises the counter.
	world.squads.erase(900005)
	_record(900009, 0)
	world.set("squad_changes", int(world.get("squad_changes")) + 1)
	bad += _ids_equal("with a record swapped within a tick")
	var changes := int(world.get("squad_changes"))
	Squads.make_wing(world, pilot, PackedStringArray(["fighter"]))
	if int(world.get("squad_changes")) == changes:
		bad += "make_wing did not raise the counter; "
	for id: int in [900009, 900003, 900007]:
		world.squads.erase(id)
	world.tick_count += 1
	return bad


## The judge for one ore turn: room_for() as it was asked before, afresh for every item of `items` in order, each
## started one reserving its places. Returns "started" or "room" for each.
func _old_room(prod: Production, items: Array) -> Array:
	var out: Array = []
	var reserved := prod.capacity.reserved
	for it: Dictionary in items:
		var fits: bool = prod.capacity.alive() + reserved + int(it["count"]) <= prod.capacity.limit()
		if fits:
			reserved += int(it["count"])
			out.append("started")
		else:
			out.append("room")
	return out


## Five waiting items at a nearly full fleet: the same "why" as asking room_for() afresh for each, and the second
## sees what the first one reserved. The list holds these five alone: the computer Admiral may have Fighter squadrons
## on repeat at the moment the match is frozen, and a squadron of the fill would then be queued again, ahead of them.
func _e2() -> String:
	var prod: Production = world.teams[0].production
	world.teams[0].treasury = 1.0e6
	prod.items.clear()
	prod.repeat.clear()
	var count := RtsHulls.max_count("fighter")
	var guard := 0
	while prod.capacity.limit() - prod.capacity.used() >= 2 * count and guard < 200:
		guard += 1
		if prod.spawn_now("fighter", count).is_empty():
			return "the fleet could not be filled"
	var places := prod.capacity.limit() - prod.capacity.used()
	if places < count or places >= 2 * count:
		return "free places %d, want one item of %d and not two" % [places, count]
	var added: Array = []
	for i in 5:
		added.append(prod.add_ship("fighter", count))
	if prod.items.size() != added.size():
		return "the scene is wrong: the list holds %d items, %d were added" % [prod.items.size(), added.size()]
	var want := _old_room(prod, added)
	prod._ore_turn()
	var got: Array = []
	for it: Dictionary in added:
		got.append("started" if it["started"] else str(it["why"]))
	if want != ["started", "room", "room", "room", "room"]:
		return "the scene is wrong: %s" % [want]
	return "" if got == want else "why %s, want %s" % [got, want]


# --- f: a squadron's slots ---------------------------------------------------------

## The judge: the old SquadronThink.slot_of(), word for word.
func _old_slot_of(rec: Squad, ship: Ship) -> Vector2:
	var w := world
	var e := rec.engine
	var mode := str(e.get("mode", "idle"))
	var uids: Array = e.get("uids", [])
	var idx := maxi(uids.find(ship.uid), 0)
	var sp := float(e.get("spacing", 110.0))
	var shape := int(e.get("shape", 0))
	var anchor: Vector2 = e.get("anchor", ship.global_position)
	if mode == "stop":
		var pts: Dictionary = e.get("stop_pts", {})
		var p: Variant = pts.get(ship.uid)
		return p as Vector2 if p is Vector2 else ship.global_position
	if mode == "attack":
		return ship.global_position
	if mode == "escort":
		var charge := w.orders.unit_by_uid(int(e.get("charge", 0)))
		if charge == null:
			return anchor
		if bool(e.get("pocket", false)):
			if charge is Mothership:
				var ms := charge as Mothership
				return SquadEngine.mothership_slot(ms.global_position, ms.rotation, ms.half_len, ms.beam, idx)
			return SquadEngine.guard_slot(charge.global_position, charge.rotation, charge.radius, float(e.get("cone", 70.0)), idx)
		var hc := SquadEngine.frame_heading(e, w.tick_count, charge.velocity, charge.rotation)
		return SquadEngine.slot_target(charge.global_position, charge.velocity, hc, shape, idx, sp)
	if bool(e.get("anchored", false)):
		return SquadEngine.hold_slot(anchor, float(e.get("heading", 0.0)), shape, idx, sp)
	var guide_uid := int(e.get("guide", -1))
	if ship.uid == guide_uid:
		return anchor
	var gu: Variant = w.by_uid.get(guide_uid)
	if gu == null or not is_instance_valid(gu) or not (gu as Unit).alive:
		return anchor
	var g := gu as Ship
	var hg := SquadEngine.frame_heading(e, w.tick_count, g.velocity, g.rotation)
	return SquadEngine.slot_target(g.global_position, g.velocity, hg, shape, maxi(idx - 1, 0), sp)


## Ask the old and the new slot_of() on two copies of the notes `e`: "" when the point, "hs" and "hs_tick" are equal.
func _slot_equal(rec: Squad, ship: Ship, e: Dictionary) -> String:
	rec.engine = e.duplicate(true)
	var want := _old_slot_of(rec, ship)
	var want_notes := [rec.engine.get("hs"), rec.engine.get("hs_tick")]
	rec.engine = e.duplicate(true)
	var got := SquadronThink.slot_of(world, rec, ship)
	var got_notes := [rec.engine.get("hs"), rec.engine.get("hs_tick")]
	if got != want or got_notes != want_notes:
		return "%s %s, want %s %s" % [got, got_notes, want, want_notes]
	return ""


## A guide, three followers and a ship in no list, flying.
func _flight() -> Array[Ship]:
	var out: Array[Ship] = []
	for i in 5:
		var s := _launch("fighter" if i != 2 else "bomber", Vector2(MapLayout.CX + 400.0 * float(i), MapLayout.CY + 700.0))
		s.velocity = _polar(rng.randf_range(50.0, 500.0), rng.randf() * TAU)
		s.rotation = rng.randf_range(-PI, PI)
		out.append(s)
	return out


## Every mode, shape and index, with the plan's offsets and without them.
func _f1() -> String:
	var ships := _flight()
	var charge := _launch(_widest_hull(), Vector2(MapLayout.CX, MapLayout.CY + 1500.0))
	charge.velocity = Vector2(120.0, -40.0)
	charge.rotation = 0.7
	var rec := Squad.new()
	var uids: Array = [ships[0].uid, ships[1].uid, ships[2].uid, ships[3].uid]
	var asked := 0
	for shape in 5:
		for plan in 8:
			for i in 5:
				var sp := rng.randf_range(40.0, 260.0)
				var e := {"mode": "move", "uids": uids, "spacing": sp, "shape": shape, "anchor": Vector2(rng.randf() * 9000.0, rng.randf() * 9000.0),
					"guide": ships[0].uid, "heading": rng.randf_range(-180.0, 180.0), "hs": rng.randf_range(-PI, PI), "hs_tick": world.tick_count - rng.randi_range(0, 90)}
				if rng.randf() < 0.2:
					e["hs_tick"] = -1
				match plan:
					0:
						e["mode"] = "stop"
						e["stop_pts"] = {ships[i].uid: Vector2(1.0, 2.0)} if i % 2 == 0 else {}
					1:
						e["mode"] = "attack"
					2:
						e["mode"] = "escort"
						e["charge"] = charge.uid
					3:
						e["mode"] = "escort"
						e["charge"] = charge.uid
						e["pocket"] = true
						e["cone"] = rng.randf_range(20.0, 120.0)
					4:
						e["mode"] = "escort"
						e["charge"] = world.mothership(0).uid
						e["pocket"] = i % 2 == 0
					5:
						e["anchored"] = true
					6:
						e["guide"] = 0
				for kept in ["none", "same", "other shape", "other spacing"]:
					var notes := e.duplicate(true)
					if kept != "none":
						# Offsets kept from an earlier use: of this shape and spacing, or of another one.
						var was_shape: int = (shape + 1) % 5 if kept == "other shape" else shape
						var was_sp := sp + 13.0 if kept == "other spacing" else sp
						notes["offs"] = PackedVector2Array([SquadEngine.slot_offset(was_shape, 0, was_sp), SquadEngine.slot_offset(was_shape, 1, was_sp), SquadEngine.slot_offset(was_shape, 2, was_sp)])
						notes["offs_shape"] = was_shape
						notes["offs_sp"] = was_sp
					var bad := _slot_equal(rec, ships[i], notes)
					asked += 1
					if bad != "":
						return "shape %d plan %d ship %d kept %s: %s" % [shape, plan, i, kept, bad]
	print("speed2_check: INFO f1 %d slots asked" % asked)
	return ""


## The guide moved between two questions of one tick: the second answer moves with it, as the old one's does.
func _f2() -> String:
	var ships := _flight()
	var rec := Squad.new()
	var sp := 90.0
	var e := {"mode": "move", "uids": [ships[0].uid, ships[1].uid, ships[2].uid], "spacing": sp, "shape": 0, "guide": ships[0].uid}
	var home := ships[0].global_position
	rec.engine = e.duplicate(true)
	var first := SquadronThink.slot_of(world, rec, ships[1])
	ships[0].global_position = home + Vector2(30.0, 12.0)
	var second := SquadronThink.slot_of(world, rec, ships[1])
	var want := _old_slot_of(rec, ships[1])
	ships[0].global_position = home
	if first == second:
		return "the second answer did not move with the guide"
	return "" if second == want else "%s, want %s" % [second, want]


# --- g: the hulls ahead ------------------------------------------------------------

## The judge: the old PilotFlight.avoid_hulls(), word for word.
func _old_avoid(brain: PilotAI, ship: Ship) -> void:
	var c := ship.controls
	var p := ship.global_position
	var trig := ship.radius + 140.0 + ship.velocity.length() * clampf(1.2 / maxf(ship.f_turn, 0.3), 0.3, 3.0)
	var want := Vector2.ZERO
	var have_want := false
	for t in 2:
		var ms := brain.world.mothership(t)
		if ms == null or not ms.alive:
			continue
		var far := ms.half_len + ms.beam * 0.5 + trig + 1.0
		if p.distance_squared_to(ms.global_position) > far * far:
			continue
		if ms.hull_dist(p) > trig or ms.hull_dist(brain.goal) < 600.0:
			continue
		if not have_want:
			want = c.face_point - p
			if want.length() < 1.0:
				return
			want = want.normalized()
			have_want = true
		var kf := ms.keel_arrow()
		var a := ms.global_position + kf
		var b := ms.global_position - kf
		var n := (p - Util.closest_on_segment(p, a, b)).normalized()
		if want.dot(n) >= 0.25:
			continue
		var tang := Vector2(-n.y, n.x)
		if tang.dot(want) < 0.0:
			tang = -tang
		var dir := (tang + n * 0.5).normalized()
		c.face_point = p + dir * 400.0
		c.forward = maxf(c.forward, 0.6)
		c.strafe = clampf(Util.port_of(ship.rotation).dot(dir) * 1.5, -1.0, 1.0)
		return


## 3,000 places round both motherships at speeds 0 to 1,500: the same face point, forward and strafe.
func _g1() -> String:
	var ships: Array[Ship] = []
	for hid: String in ["scout", "fighter", "bomber_heavy", _widest_hull()]:
		ships.append(_launch(hid, Vector2(MapLayout.CX, MapLayout.CY)))
	var brain := PilotAI.new(world, ships[0].profile)
	var turned := 0
	for i in 3000:
		var ship: Ship = ships[i % ships.size()]
		var ms := world.mothership(i % 2)
		var speed := rng.randf() * 1500.0
		var trig := ship.radius + 140.0 + speed * 3.0
		var spread := ms.half_len + ms.beam * 0.5 + trig + 250.0
		var p := ms.global_position + _polar(rng.randf() * spread, rng.randf() * TAU)
		ship.global_position = p
		ship.velocity = _polar(speed, rng.randf() * TAU)
		ship.rotation = rng.randf_range(-PI, PI)
		brain.goal = ms.global_position + _polar(rng.randf() * 4000.0, rng.randf() * TAU)
		var face := p + _polar(rng.randf() * 800.0, rng.randf() * TAU)
		var results: Array = []
		for old in [true, false]:
			ship.controls.face_point = face
			ship.controls.forward = 0.1
			ship.controls.strafe = 0.0
			# Writing `forward` clears auto_ok, also when the value does not change: seeded and compared.
			ship.controls.auto_ok = 7
			if old:
				_old_avoid(brain, ship)
			else:
				brain.flight.avoid_hulls(ship)
			results.append([ship.controls.face_point, ship.controls.forward, ship.controls.strafe, ship.controls.auto_ok])
		if results[0] != results[1]:
			return "place %d speed %.0f: %s, want %s" % [i, speed, results[1], results[0]]
		if results[0][0] != face:
			turned += 1
	print("speed2_check: INFO g1 the hull turned the ship %d times in 3000" % turned)
	return "" if turned > 100 else "only %d turns: the places test nothing" % turned


# --- h: the guns -------------------------------------------------------------------

## A gun that notes what update() is given, and does nothing else.
class NotingMount extends WeaponMount:
	## One entry for each call of update().
	var log: Array = []

	## A gun of weapon `wid` on `o`.
	func _init(o: Unit, wid: String) -> void:
		super(o, wid)

	## Note what the gun loop hands over.
	func update(dt: float, aim_point: Vector2, trigger: bool, fire_mult: float, dmg_mult: float, range_mult: float, energy: EnergyPool) -> void:
		log.append([dt, aim_point, trigger, fire_mult, dmg_mult, range_mult, energy, hold, out_latch, torp_hp_mult, cd, beam_off, slew_mult])

	## A gun at rest is handed less: note what update() would have been given for it (a trigger up, the owner's own values).
	func rest(dt: float, range_mult: float) -> void:
		var s := owner as Ship
		update(dt, s.controls.aim_point, false, s.fire_mult, s.dmg_mult, range_mult, s.energy)


## The judge: the old Ship._weapons(), word for word (no scenario here has a torpedo run of its own).
func _old_weapons(s: Ship, dt: float) -> void:
	var c := s.controls
	var t: TeamState = world.teams[s.team]
	var off := s.systems_off()
	var held := s.charge_t > 0.0 and s.charge_side != 0
	var volley := s.volley_now
	s.volley_now = false
	var window := s.special_t > 0.0 and s.charge_side != 0 and String(s.def.get("special", "")) == "broadside"
	var slew := s.parts.sensor_slew() if s.parts != null else 1.0
	for mi in s.mounts.size():
		var m: WeaponMount = s.mounts[mi]
		if m.kind == Rules.W_TORP:
			m.torp_hp_mult = 1.0 + t.torp_hp_bonus
		var mult := s.fire_mult
		if s.parts != null:
			m.slew_mult = slew
			m.mend_work = s.repair.mount_factor(s.parts, mi) if s.repair != null and mi < s.base_mounts else 1.0
			var ps := s.parts.mount_state(mi) if mi < s.base_mounts else ShipSystems.WORKING
			if ps == ShipSystems.OFF:
				m.beam_firing = false
				m.beam_on = 0.0
				m.cancel_bolt()
				m.engaged = false
				if s.parts.model and (m.is_bolt or m.run != null):
					m.out_latch = c.fire
				if s.parts.model:
					m.out_tick(dt, c.fire, c.fire and not off)
				continue
			if ps == ShipSystems.DEGRADED:
				mult *= 0.5
		if off and (m.mount_type == WeaponMount.AUTO or m.battery):
			m.beam_firing = false
			continue
		m.out_latch = m.out_latch and c.fire
		var trigger: bool = c.fire and not off and not m.out_latch
		m.hold = false
		if (held or volley or window) and m.mount_type != WeaponMount.FIXED and int(signf(m.offset.y)) == s.charge_side:
			if window:
				mult *= 1.5
			if m.battery and (held or volley):
				m.hold = true
				trigger = false
				if volley:
					m.cd = 0.0
					m.beam_off = 0.0
					trigger = true
		m.update(dt, c.aim_point, trigger, mult, s.dmg_mult, s.range_mult, s.energy)


## Old and new gun loop hand every gun the same, and leave it the same: a small ship and a big one with parts; plain,
## venting, overloaded, a held latch, a Broadside charge, its volley and its window.
func _h1() -> String:
	var big := ""
	for hid: String in Ships.HULLS:
		if str(Ships.HULLS[hid].get("special", "")) == "broadside":
			big = hid
	if big == "":
		return "no hull with a Broadside"
	var wid := str((Ships.HULLS["fighter"]["mounts"][0] as Dictionary)["w"])
	var bad := ""
	for hid: String in ["fighter", big]:
		var s := _launch(hid, Vector2(MapLayout.CX, MapLayout.CY + 2200.0))
		var guns: Array[WeaponMount] = []
		for i in maxi(s.mounts.size(), 4):
			var gun := NotingMount.new(s, wid)
			gun.mount_type = WeaponMount.FIXED if i % 4 == 0 else WeaponMount.AUTO if i % 4 == 1 else s.mounts[i % s.mounts.size()].mount_type
			gun.battery = i % 4 >= 2
			gun.offset = Vector2(0.0, 40.0 if i % 3 != 0 else -40.0)
			if i == 2:
				gun.kind = Rules.W_TORP
			guns.append(gun)
		s.mounts = guns
		s.run_mount = null
		for state: String in ["plain", "vent", "overload", "latch_held", "latch_let_go", "latch_press_again", "charge", "volley", "window"]:
			var results: Array = []
			for old in [true, false]:
				s.venting = state == "vent"
				s.overload_left = 1.0 if state == "overload" else 0.0
				s.charge_t = 1.0 if state == "charge" else 0.0
				s.charge_side = 1 if state in ["charge", "volley", "window"] else 0
				s.volley_now = state == "volley"
				s.special_t = 2.0 if state == "window" else 0.0
				s.controls.fire = state != "latch_let_go" and state != "latch_press_again"
				s.controls.aim_point = Vector2(100.0, 200.0)
				for gun: Variant in guns:
					gun.log.clear()
					gun.out_latch = state.begins_with("latch")
					gun.hold = true
					gun.cd = 0.5
					gun.beam_off = 0.25
					gun.torp_hp_mult = 1.0
				if old:
					_old_weapons(s, DT)
				else:
					s._weapons(DT)
				if state == "latch_press_again":
					s.controls.fire = true
					if old:
						_old_weapons(s, DT)
					else:
						s._weapons(DT)
				var out: Array = [s.volley_now]
				for gun: Variant in guns:
					out.append([gun.log.duplicate(true), gun.out_latch, gun.hold, gun.cd, gun.beam_off, gun.torp_hp_mult])
				results.append(out)
			if results[0] != results[1]:
				bad += "%s %s differs; " % [hid, state]
	return bad


# --- d: the pictures' pose notes ---------------------------------------------------

## After a tick every unit's prev_pos and prev_rot are its place and heading before that tick.
func _d1() -> String:
	var turned := 0
	for i in 120:
		var before := {}
		for u: Unit in world.units:
			before[u] = [u.global_position, u.rotation]
		world._physics_process(DT)
		for u: Unit in world.units:
			if not before.has(u):
				continue
			if u.prev_pos != before[u][0] or u.prev_rot != before[u][1]:
				return "tick %d kind %d: prev %s %f, want %s %f" % [i, u.kind, u.prev_pos, u.prev_rot, before[u][0], before[u][1]]
			if u.rotation != before[u][1]:
				turned += 1
	return "" if turned > 0 else "nothing turned: prev_rot was not tried"
