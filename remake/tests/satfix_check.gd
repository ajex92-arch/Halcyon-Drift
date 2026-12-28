extends Node
## WHAT THIS IS: the check of small repairs that change computer matches. s1: the computer Admiral orders a mothership
## under half hull home also while it is on its way somewhere, and only once. s2 and s3: a gun that sits off the centre
## line of a Flak Frigate or a mothership turns only to its own side (90 degrees either side of straight out), a gun on
## the centre line is unchanged. t1: a gun with a limited swing takes only a torpedo it can turn to. r1 to r4: a
## mothership a pilot has given up is left alone while it is skipped, a new target is not given up for the time another one
## was hidden, a wingman that strayed follows again in the next sortie, and a minion that rocks hold still in a fight gets
## free.
##
## HOW IT WORKS: setup() makes the world quiet; the cases run from the first physics tick. s1 lets the world tick: it sends
## a mothership up the mid lane, sets its hull and lets an AdmiralMothershipMover of its own think once a second. s2, s3
## and t1 stop the world, take the rocks away, stand one enemy Fighter at a chosen place (t1 also torpedoes) and let a gun
## take one update, then read what the gun took. s3 also prints how many guns of each kind can reach a ship off the bow,
## the stern and each beam, with one table line for each team at the start and with all research, and checks that line, the
## number of guns and that no two guns stand closer than 60. It buys the Flagship research one step at a time and checks
## the guns each step adds, and it checks the Admiral board's gun line and the edges of each side gun's half. Its last two
## groups run the guns for many ticks: a Fighter flies round a turning mothership and no round of a side gun may leave past
## the gun's own half, and a side gun turned the far way round must be back at its edge when it first fires. It prints one
## PASS or FAIL line for each case and "satfix_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=satfix_check
##
## WHO USES IT: main.gd loads it for --test=satfix_check (it calls setup()).

const DT := 1.0 / 60.0
## Match time of the s1 cases: after the motherships' engines come online.
const MOVE_TIME := 1300.0
## s3: guns that reach a ship 300 off the mothership's bow / stern / port beam / starboard beam. The earlier game's
## (every gun turns all round), the side rule's on the earlier gun places, and what these gun places must give.
const TABLE_TODAY := {"at the start": "8/6/8/8", "with all research": "20/16/21/21"}
const TABLE_RULE := {"at the start": "0/0/4/4", "with all research": "2/2/12/12"}
const TABLE_WANT := {"at the start": "6/6/7/7", "with all research": "14/14/18/18"}
## s3: how many guns the mothership carries.
const GUNS_WANT := {"at the start": 8, "with all research": 21}
## s3: the guns each research step adds, as weapon and place, in order (the places are written out here, not read from
## Structures). "field" and "level" are what the step sets in TeamState.
const STEPS := [
	{"name": "at the start", "field": "", "level": 0, "guns": [
		["ms_pd", Vector2(490, 0)], ["ms_pd", Vector2(350, 0)], ["ms_pd", Vector2(140, 0)], ["ms_pd", Vector2(-140, 0)],
		["ms_pd", Vector2(-350, 0)], ["ms_pd", Vector2(-490, 0)], ["ms_cannon", Vector2(300, -100)], ["ms_cannon", Vector2(300, 100)]]},
	{"name": "after PD Grid II", "field": "ms_pd", "level": 4, "guns": [
		["ms_pd", Vector2(720, 0)], ["ms_pd", Vector2(280, 0)], ["ms_pd", Vector2(-280, 0)], ["ms_pd", Vector2(-650, 0)]]},
	{"name": "after Flak Batteries", "field": "ms_flak", "level": 4, "guns": [
		["ms_flak", Vector2(210, 0)], ["ms_flak", Vector2(70, 0)], ["ms_flak", Vector2(-70, 0)], ["ms_flak", Vector2(-210, 0)]]},
	{"name": "after Heavy Batteries I", "field": "ms_heavy", "level": 2, "guns": [
		["ms_heavy", Vector2(200, -60)], ["ms_heavy", Vector2(200, 60)]]},
	{"name": "after Heavy Batteries II", "field": "ms_heavy", "level": 4, "guns": [
		["ms_heavy", Vector2(-300, -60)], ["ms_heavy", Vector2(-300, 60)]]},
	{"name": "after Ion Lance", "field": "ms_ion", "level": 1, "guns": [["ms_ion", Vector2(650, 0)]]},
]
## s3 shots: the seconds of the Fighter's flight round the hull, one way and then the other, how far it flies from the
## middle of the hull ahead and abeam, and how fast the mothership turns (radians a second).
const LAP := 24.0
const LAP_AHEAD := 1100.0
const LAP_ABEAM := 600.0
const HULL_TURN := 0.05
## s3: how far past its half (radians) a side gun may shoot: its swing's slack and the angle within which it may fire.
const PAST_MOST := 0.13
## s3 far way round: how far from straight out the barrel starts, and the ship stands on the other side.
const FAR_EDGE := deg_to_rad(90.3)

## The running match (set by setup()).
var world: World
## How many checks failed, and how many were made.
var fails := 0
var checks := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Start the cases on the first physics tick.
func _physics_process(_dt: float) -> void:
	if _started or world == null:
		return
	_started = true
	_run()


## Every group, then the result.
func _run() -> void:
	await _fall_back_cases()
	world.set_physics_process(false)
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	_frigate_cases()
	_torpedo_cases()
	_mothership_cases()
	_given_up_cases()
	_hidden_cases()
	_wing_cases()
	_minion_cases()
	print("satfix_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


## Count one case and print its line.
func _check(name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


## Let `n` physics ticks pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


# --- s1: the fall-back of a mothership on its way ----------------------------------------------

## s1a to s1c.
func _fall_back_cases() -> void:
	for team in 2:
		var a := await _advance_and_think(team, 0.4, true)
		var ms := world.mothership(team)
		var home: Vector2 = world.map.mothership_pos[team]
		var speed := ms.move_speed
		ms.move_speed = 2000.0  # the trip home itself is not what is asked about
		for i in 3000:
			if ms.move_target == Vector2.INF:
				break
			await get_tree().physics_frame
		ms.move_speed = speed
		_check("s1a team %d: a mothership at 40 percent hull on its advance gets exactly one order home in 10 thinks and arrives" % team,
			int(a["orders"]) == 1 and a["target"] == home and ms.move_target == Vector2.INF and ms.global_position.distance_to(home) < 100.0,
			"orders %d, target home %s, ends %d from home" % [int(a["orders"]), a["target"] == home, roundi(ms.global_position.distance_to(home))])
	var b := await _advance_and_think(0, 0.6, true)
	_check("s1b: at 60 percent hull it goes on", int(b["orders"]) == 0 and b["target"] == b["spot"], "orders %d, still flying to the advance spot %s" % [int(b["orders"]), b["target"] == b["spot"]])
	var c := await _advance_and_think(0, 0.4, false)
	_check("s1c: with the Admiral out it gets no order", int(c["orders"]) == 0 and c["target"] == c["spot"], "orders %d, still flying to the advance spot %s" % [int(c["orders"]), c["target"] == c["spot"]])
	world.teams[0].admiral_docked = true
	world.mothership(0).hull = world.mothership(0).hull_max


## Put `team`'s mothership a fifth of the way up the mid lane, flying on to the advance spot, at `hull` of its full hull,
## with the Admiral docked or not; then 10 thinks of a mover, a second apart. Returns the orders filed, the place it now
## flies to and the advance spot.
func _advance_and_think(team: int, hull: float, docked: bool) -> Dictionary:
	world.time = MOVE_TIME
	var ms := world.mothership(team)
	var lanes := AdmiralLanes.new(world, team)
	var mover := AdmiralMothershipMover.new(world, team, lanes)
	var spot := lanes.lane_point("mid", 0.35)
	ms.global_position = lanes.lane_point("mid", 0.2)
	ms.move_target = Vector2.INF
	ms.hull = ms.hull_max
	world.teams[team].admiral_docked = true
	world.command.move_mothership(team, spot)
	ms.hull = ms.hull_max * hull
	world.teams[team].admiral_docked = docked
	var id0 := world.orders.next_id
	for i in 10:
		mover.maybe_move()
		await _ticks(60)
	return {"orders": world.orders.next_id - id0, "target": ms.move_target, "spot": spot}


# --- the guns ----------------------------------------------------------------------------------

## Launch a ship of hull `hid` for `team` with no brain, at `at`, facing east.
func _ship(hid: String, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	return s


## Put ship `s` away and make it dead.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-50000.0, -50000.0)
	s.alive = false
	world.registry.rebuild_hashes()


## Does gun `m` take `foe` when the foe stands at `at`? One update of the gun, its choice of target due.
func _takes(m: WeaponMount, foe: Ship, at: Vector2) -> bool:
	foe.global_position = at
	foe.visible_mask |= 1 << m.owner.team
	world.registry.rebuild_hashes()
	m.target = null
	m.target_torp = -1
	m.retarget_t = 0.0
	m.update(DT, Vector2.ZERO, false, 1.0, 1.0, 1.0, null)
	return m.target == foe


## s2: the Flak Frigate's two side guns; the guns on a centre line as before.
func _frigate_cases() -> void:
	var mid := Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	var flak := _ship("flak", 0, mid)
	var foe := _ship("fighter", 1, mid + Vector2(5000.0, 0.0))
	var sides := 0
	for m: WeaponMount in flak.mounts:
		if m.weapon_id != "pd_gun":
			continue
		sides += 1
		var side := signf(m.offset.y)
		var name := "port" if side < 0.0 else "starboard"
		var mp := m.world_pos()
		_check("s2 flak %s gun: takes no target on the far side" % name, not _takes(m, foe, mp + Vector2(0.0, -side * 350.0)))
		_check("s2 flak %s gun: takes one on its own side" % name, _takes(m, foe, mp + Vector2(0.0, side * 350.0)))
		_check("s2 flak %s gun: takes one ahead on its own side" % name, _takes(m, foe, mp + Vector2(300.0, side * 150.0)))
		_check("s2 flak %s gun: takes one astern on its own side" % name, _takes(m, foe, mp + Vector2(-300.0, side * 150.0)))
	var main: WeaponMount = flak.mounts[0]
	_check("s2 flak: two side guns, and the centre gun is unchanged", sides == 2 and main.weapon_id == "flak_battery" and is_equal_approx(main.arc, deg_to_rad(160.0)) and main.face == 0.0, "side guns %d, centre %s arc %.0f" % [sides, main.weapon_id, rad_to_deg(main.arc)])
	_retire(flak)
	var ion := _ship("ion", 0, mid)
	for m: WeaponMount in ion.mounts:
		if m.weapon_id == "pd_gun":
			var mp := m.world_pos()
			_check("s2 ion: the centre point defence gun takes a target on both sides", _takes(m, foe, mp + Vector2(0.0, -350.0)) and _takes(m, foe, mp + Vector2(0.0, 350.0)))
	_retire(ion)
	_retire(foe)


## Put an enemy torpedo of `owner` at rest at `at` and list it, as the tick would; returns its slot.
func _torpedo(at: Vector2, owner: Ship) -> int:
	var i := world.projectiles.spawn(at, Vector2.ZERO, 30.0, 1.0, Rules.W_TORP, Weapons.get_def("torpedo"), owner, null)
	world.projectiles.torps.append(i)
	return i


## t1: a point defence gun with a limited swing (a Destroyer's port gun) takes no torpedo it cannot turn to and goes on to
## its ordinary targets; a torpedo it can turn to comes first, the nearest of them.
func _torpedo_cases() -> void:
	var mid := Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	var d := _ship("destroyer", 0, mid)
	var foe := _ship("fighter", 1, mid + Vector2(5000.0, 0.0))
	var gun: WeaponMount = null
	for m: WeaponMount in d.mounts:
		if m.weapon_id == "pd_gun" and m.offset.y < 0.0:
			gun = m
			break
	var mp := gun.world_pos()
	var own := mp + Vector2(0.0, -gun.reach * 0.4)
	var away := mid + Vector2(5000.0, 0.0)
	_check("t1 control: with no torpedo the Destroyer's port gun takes the Fighter on its own side", _takes(gun, foe, own))
	_torpedo(mp + Vector2(0.0, gun.reach * 0.2), foe)
	var took := _takes(gun, foe, own)
	_check("t1: with a torpedo on its far side it takes the Fighter on its own side", took and gun.target_torp == -1, "fighter %s, torpedo %d" % [took, gun.target_torp])
	var far_own := _torpedo(mp + Vector2(0.0, -gun.reach * 0.85), foe)
	_takes(gun, foe, away)
	_check("t1: with no ship to take, it takes the farther torpedo on its own side, not the nearer one behind it", gun.target_torp == far_own, "torpedo %d, wanted %d" % [gun.target_torp, far_own])
	var near_own := _torpedo(mp + Vector2(0.0, -gun.reach * 0.5), foe)
	took = _takes(gun, foe, own)
	_check("t1: a torpedo on its own side comes before the Fighter", not took and gun.target_torp == near_own, "fighter %s, torpedo %d, wanted %d" % [took, gun.target_torp, near_own])
	var nearest_own := _torpedo(mp + Vector2(0.0, -gun.reach * 0.3), foe)
	_takes(gun, foe, own)
	_check("t1: of two it can turn to, the nearer", gun.target_torp == nearest_own, "torpedo %d, wanted %d" % [gun.target_torp, nearest_own])
	for i: int in world.projectiles.torps:
		world.projectiles.live[i] = 0
	world.projectiles.torps.clear()
	_retire(d)
	_retire(foe)


## s3: the mothership's guns of both teams, at the start and with all the Flagship research, bought one step at a time.
func _mothership_cases() -> void:
	for team in 2:
		var ms := world.mothership(team)
		ms.global_position = world.map.mothership_pos[team]
		var ts: TeamState = world.teams[team]
		var foe := _ship("fighter", 1 - team, Vector2(-50000.0, -50000.0))
		var had := 0
		for step: Dictionary in STEPS:
			if step["field"] != "":
				ts.set(step["field"], step["level"])
				ms.apply_upgrades(ts)
			_places_case(ms, team, step, had)
			had = ms.mounts.size()
			if step["field"] == "":
				_state_cases(ms, ts, foe, team, "at the start")
		_state_cases(ms, ts, foe, team, "with all research")
		_retire(foe)


## Every case of one mothership with the guns it has now.
func _state_cases(ms: Mothership, ts: TeamState, foe: Ship, team: int, when: String) -> void:
	_side_cases(ms, foe, team, when)
	_board_case(ms, ts, team, when)
	_edge_case(ms, foe, team, when)
	_shots_cases(ms, ts, foe, team, when)
	_far_way_case(ms, foe, team, when)


## The guns a step added (those of `ms` from number `had` on) are the table's, weapon and place, in order.
func _places_case(ms: Mothership, team: int, step: Dictionary, had: int) -> void:
	var got: Array = []
	for i in range(had, ms.mounts.size()):
		got.append([ms.mounts[i].weapon_id, ms.mounts[i].offset])
	_check("s3 team %d %s: the guns added are the table's, weapon and place, in order" % [team, step["name"]], got == step["guns"], str(got))


## The Admiral board's gun line says what is aboard.
func _board_case(ms: Mothership, ts: TeamState, team: int, when: String) -> void:
	var n := {}
	for m: WeaponMount in ms.mounts:
		n[m.weapon_id] = int(n.get(m.weapon_id, 0)) + 1
	var want := "Guns: %d point-defense, %d medium cannons, %d flak, %d heavy cannons, %d ion lance" % [int(n.get("ms_pd", 0)), int(n.get("ms_cannon", 0)), int(n.get("ms_flak", 0)), int(n.get("ms_heavy", 0)), int(n.get("ms_ion", 0))]
	var got: String = AdmiralBoardMothership._status_lines(ts, ms)[1]
	_check("s3 team %d %s: the Admiral board's gun line counts the guns aboard" % [team, when], got == want, got)


## The guns of `ms` that stand off the centre line.
func _side_guns(ms: Mothership) -> Array[WeaponMount]:
	var out: Array[WeaponMount] = []
	for m: WeaponMount in ms.mounts:
		if m.offset.y != 0.0:
			out.append(m)
	return out


## Every side gun takes a ship just inside either edge of its own half and none just past it.
func _edge_case(ms: Mothership, foe: Ship, team: int, when: String) -> void:
	var guns := _side_guns(ms)
	var inside := 0
	var past := 0
	for m: WeaponMount in guns:
		var out := Vector2(0.0, signf(m.offset.y) * 500.0).rotated(ms.rotation)
		var mp := m.world_pos()
		for way: float in [-1.0, 1.0]:
			inside += 1 if _takes(m, foe, mp + out.rotated(way * deg_to_rad(89.0))) else 0
			past += 1 if _takes(m, foe, mp + out.rotated(way * deg_to_rad(92.0))) else 0
	_check("s3 team %d %s: each side gun takes a ship 89 degrees either way from straight out, none at 92" % [team, when], not guns.is_empty() and inside == guns.size() * 2 and past == 0, "%d of %d at 89, %d at 92" % [inside, guns.size() * 2, past])


## Take every round and beam line out of the world.
func _clear_rounds() -> void:
	for i: int in world.projectiles.active:
		world.projectiles._kill(i)
	world.projectiles.active.clear()
	world.projectiles.beams.clear()


## Where the Fighter flies `t` seconds into its two laps of the hull, in the hull's own frame: an ellipse, LAP seconds
## one way and LAP seconds back.
func _lap_place(t: float) -> Vector2:
	var a := TAU * (t if t <= LAP else 2.0 * LAP - t) / LAP
	return Vector2(LAP_AHEAD * cos(a), LAP_ABEAM * sin(a))


## A Fighter, kept whole, flies round the turning mothership while its guns fire as they do in a match; no case clears a
## gun's target. Every side gun fires inside its own half and at least one holds the Fighter up to the edge; no round of a
## side gun leaves past its half by more than PAST_MOST and half the width of the gun's spread.
func _shots_cases(ms: Mothership, ts: TeamState, foe: Ship, team: int, when: String) -> void:
	var guns := _side_guns(ms)
	var turned := ms.rotation
	ms.velocity = Vector2.ZERO
	var fired := {}
	var held := {}
	var worst := {}
	var rounds := 0
	var over := 0
	var unmatched := 0
	_clear_rounds()
	var last := ms.global_position + _lap_place(0.0).rotated(turned)
	for tick in range(1, roundi(2.0 * LAP / DT) + 1):
		ms.rotation = turned + HULL_TURN * tick * DT
		var at := ms.global_position + _lap_place(tick * DT).rotated(ms.rotation)
		foe.global_position = at
		foe.velocity = (at - last) / DT
		last = at
		foe.hull = foe.hull_max
		if foe.shields != null:
			foe.shields.fill()
		foe.visible_mask |= 1 << ms.team
		world.registry.rebuild_hashes()
		MothershipGuns.fire(ms, ts, DT)
		for m: WeaponMount in guns:
			if m.target == foe and absf(Util.wrap_angle(m.angle - signf(m.offset.y) * PI * 0.5)) >= PI * 0.5 - 0.05:
				held[m] = true
		for i: int in world.projectiles.active:
			var gun: WeaponMount = null
			for m: WeaponMount in ms.mounts:
				if m.kind == world.projectiles.kind[i] and m.world_pos().distance_to(world.projectiles.pos[i]) < 5.0:
					gun = m
					break
			if gun == null:
				unmatched += 1
				continue
			if gun.offset.y == 0.0:
				continue
			rounds += 1
			var way := Util.wrap_angle(world.projectiles.vel[i].angle() - ms.rotation)
			var past := absf(Util.wrap_angle(way - signf(gun.offset.y) * PI * 0.5)) - PI * 0.5
			# A round leaves within half the spread of the barrel; a gun of more than 2 pellets spreads twice as wide.
			var half_spread := float(gun.def.get("spread", 0.0)) * (1.0 if int(gun.def.get("pellets", 1)) > 2 else 0.5)
			over += 1 if past > PAST_MOST + half_spread else 0
			if past <= 0.0:
				fired[gun] = true
			worst[gun.weapon_id] = maxf(past, float(worst.get(gun.weapon_id, -PI)))
		_clear_rounds()
	ms.rotation = turned
	foe.velocity = Vector2.ZERO
	print("satfix_check: shots team %d %s: %d rounds of side guns, %d of %d side guns fired inside its half, %d held the Fighter at its edge; largest excess past the half (rad, under 0 = never past) %s" % [team, when, rounds, fired.size(), guns.size(), held.size(), worst])
	_check("s3 team %d %s: every side gun fires inside its own half, and one holds the Fighter up to the edge" % [team, when], not guns.is_empty() and fired.size() == guns.size() and not held.is_empty(), "%d of %d fired, %d held" % [fired.size(), guns.size(), held.size()])
	_check("s3 team %d %s: no round of a side gun leaves past its half by more than 0.13 and half its spread" % [team, when], rounds > 0 and over == 0 and unmatched == 0, "%d of %d do, %d rounds of no gun" % [over, rounds, unmatched])


## A side gun set just past one edge, the ship just past the other: however the barrel turns, at its first shot it stands
## at most PAST_MOST past the edge.
func _far_way_case(ms: Mothership, foe: Ship, team: int, when: String) -> void:
	var turns := 0
	var silent := 0
	var other_half := 0
	var worst := -PI
	for m: WeaponMount in _side_guns(ms):
		var out := signf(m.offset.y) * PI * 0.5
		for edge: float in [-1.0, 1.0]:
			_clear_rounds()
			m.angle = Util.wrap_angle(out + edge * FAR_EDGE)
			m.target = null
			m.target_torp = -1
			m.retarget_t = 0.0
			m.cd = 0.0
			foe.global_position = m.world_pos() + Vector2.from_angle(ms.rotation + out - edge * FAR_EDGE) * 500.0
			foe.hull = foe.hull_max
			foe.visible_mask |= 1 << ms.team
			world.registry.rebuild_hashes()
			var across := false
			for tick in 600:
				m.update(DT, Vector2.ZERO, false, 1.0, 1.0, 1.0, null)
				if not world.projectiles.active.is_empty():
					break
				across = across or absf(Util.wrap_angle(m.angle - out)) > PI * 0.75
			turns += 1
			other_half += 1 if across else 0
			if world.projectiles.active.is_empty():
				silent += 1
			else:
				worst = maxf(worst, absf(Util.wrap_angle(m.angle - out)) - PI * 0.5)
	_clear_rounds()
	_check("s3 team %d %s: turned the far way round, a side gun stands at most 0.13 past its edge at its first shot" % [team, when], turns > 0 and silent == 0 and worst <= PAST_MOST, "%d turns (%d through the other half), %d never fired, largest %.4f rad past" % [turns, other_half, silent, worst])


## The guns of `ms` one by one, then how many reach a ship off each end and each beam.
func _side_cases(ms: Mothership, foe: Ship, team: int, when: String) -> void:
	var far_side := 0
	var own_side := 0
	var centre_both := 0
	var sides := 0
	var centres := 0
	var shape := 0
	for m: WeaponMount in ms.mounts:
		var side := signf(m.offset.y)
		var out := Vector2(0.0, 500.0).rotated(ms.rotation)
		var mp := m.world_pos()
		if side == 0.0:
			centres += 1
			centre_both += 1 if _takes(m, foe, mp + out) and _takes(m, foe, mp - out) else 0
			shape += 1 if is_equal_approx(m.arc, PI) and m.face == 0.0 else 0
		else:
			sides += 1
			far_side += 1 if _takes(m, foe, mp - out * side) else 0
			own_side += 1 if _takes(m, foe, mp + out * side) else 0
			shape += 1 if is_equal_approx(m.arc, PI * 0.5) and is_equal_approx(m.face, side * PI * 0.5) else 0
	_check("s3 team %d %s: no side gun takes a target on the far side" % [team, when], far_side == 0, "%d of %d do" % [far_side, sides])
	_check("s3 team %d %s: every side gun takes one on its own side" % [team, when], sides > 0 and own_side == sides, "%d of %d" % [own_side, sides])
	_check("s3 team %d %s: every centre gun takes one on both sides" % [team, when], centre_both == centres, "%d of %d" % [centre_both, centres])
	_check("s3 team %d %s: side guns face outward with 90 degrees either side, centre guns turn all round" % [team, when], shape == ms.mounts.size(), "%d of %d" % [shape, ms.mounts.size()])
	# Local places: x toward the bow, y toward starboard. The hull is 1600 long and 340 wide.
	var places := {"bow 300 off": Vector2(1100, 0), "stern 300 off": Vector2(-1100, 0), "port 300 off": Vector2(0, -470), "starboard 300 off": Vector2(0, 470),
		"bow 800 off": Vector2(1600, 0), "stern 800 off": Vector2(-1600, 0), "port 800 off": Vector2(0, -970), "starboard 800 off": Vector2(0, 970)}
	var reached := {}
	for place: String in places:
		var by_kind := {}
		var n := 0
		for m: WeaponMount in ms.mounts:
			if _takes(m, foe, ms.global_position + (places[place] as Vector2).rotated(ms.rotation)):
				by_kind[m.weapon_id] = int(by_kind.get(m.weapon_id, 0)) + 1
				n += 1
		reached[place] = n
		print("satfix_check: reach team %d %s, %s: %d guns %s" % [team, when, place, n, by_kind])
	_check("s3 team %d %s: each beam is still reached" % [team, when], int(reached["port 300 off"]) > 0 and int(reached["starboard 300 off"]) > 0, str([reached["port 300 off"], reached["starboard 300 off"]]))
	var row := "%d/%d/%d/%d" % [reached["bow 300 off"], reached["stern 300 off"], reached["port 300 off"], reached["starboard 300 off"]]
	print("satfix_check: table team %d %s, bow/stern/port/starboard 300 off: %s with %d guns (today %s, the side rule alone %s)" % [team, when, row, ms.mounts.size(), TABLE_TODAY[when], TABLE_RULE[when]])
	_check("s3 team %d %s: the table line is %s" % [team, when, TABLE_WANT[when]], row == TABLE_WANT[when], row)
	_check("s3 team %d %s: the mothership carries %d guns" % [team, when, GUNS_WANT[when]], ms.mounts.size() == GUNS_WANT[when], str(ms.mounts.size()))
	var near := 0
	for i in ms.mounts.size():
		for j in i:
			near += 1 if ms.mounts[i].offset.distance_to(ms.mounts[j].offset) < 60.0 else 0
	_check("s3 team %d %s: no two guns stand closer than 60" % [team, when], near == 0, "%d pairs do" % near)


# --- the rare ones ----------------------------------------------------------------------------

## Put a rock of `radius` at `at`.
func _rock(at: Vector2, radius: float) -> void:
	world.asteroids._add(at, radius, false, Mulberry.new(1))
	world.asteroids.queries.make_room(world.asteroids.pos.size())


## r1: the enemy mothership a pilot has just given up is not picked again while it is skipped, by the fight's choice of
## a target and by the push.
func _given_up_cases() -> void:
	var ems := world.mothership(1)
	ems.global_position = world.map.mothership_pos[1]
	ems.visible_mask |= 1
	var s := _ship("destroyer", 0, ems.global_position + Vector2(0.0, -770.0))
	world.registry.rebuild_hashes()
	var brain := PilotAI.new(world, s.profile)
	world.time = 2000.0
	var picked := brain.targeting.pick_target(s, 2000.0)
	var pushed := brain.targeting.push_target(s, s.global_position)
	_check("r1 control: a Destroyer at the enemy mothership picks it and pushes it", picked == ems and pushed == ems, "picked %s, pushed %s" % [picked == ems, pushed == ems])
	brain.skip_id = ems.get_instance_id()
	brain.skip_until = world.time + 6.0
	_check("r1: a mothership just given up is not picked again", brain.targeting.pick_target(s, 2000.0) != ems)
	_check("r1: nor pushed again", brain.targeting.push_target(s, s.global_position) != ems)
	world.time += 7.0
	_check("r1: after the skip it is picked again", brain.targeting.pick_target(s, 2000.0) == ems and brain.targeting.push_target(s, s.global_position) == ems)
	_retire(s)


## Let `brain` fight `target` for `calls` ticks, or until it gives a target up.
func _fight(brain: PilotAI, s: Ship, target: Ship, calls: int) -> void:
	brain.target = target
	for i in calls:
		if brain.target == null:
			return
		brain.combat.fight(s)


## r2: the time a target was hidden is not counted against the next one.
func _hidden_cases() -> void:
	var mid := Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	var s := _ship("fighter", 0, mid)
	var a := _ship("fighter", 1, mid + Vector2(2000.0, 0.0))
	var b := _ship("fighter", 1, mid + Vector2(0.0, 2000.0))
	_rock(mid + Vector2(1000.0, 0.0), 150.0)
	_rock(mid + Vector2(0.0, 1000.0), 150.0)
	for u: Ship in [a, b]:
		u.visible_mask |= 1
	world.registry.rebuild_hashes()
	var brain := PilotAI.new(world, s.profile)
	brain.goal = mid + Vector2(-500.0, 0.0)
	_fight(brain, s, a, 120)
	var first := brain.flight.hidden_t
	_fight(brain, s, b, 90)
	_check("r2: a new hidden target is not given up after 1.5 s because another was hidden for 2 s", first > 1.5 and brain.target == b, "first %.2f s, then %.2f s, still on it %s" % [first, brain.flight.hidden_t, brain.target == b])
	_fight(brain, s, b, 200)
	_check("r2 control: a target hidden for over 3 s is given up", brain.target == null and brain.skip_id == b.get_instance_id(), "target %s" % (brain.target != null))
	world.asteroids.alive.fill(0)
	world.asteroids.queries.reset_clear()
	for u: Ship in [s, a, b]:
		_retire(u)


## r3: a wingman marked as strayed, when its leader docks and launches again, and when it launches again itself.
func _wing_cases() -> void:
	var mid := Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	var lead := _ship("fighter", 0, mid)
	var recs := Squads.make_wing(world, lead.profile, PackedStringArray(["fighter"]))
	var rec: Squad = recs[0]
	rec.engine["strayed"] = true
	rec.engine["strag"] = SquadEngine.STRAGGLER_TICKS
	Squads.on_leader_launch(world, lead.profile, lead)
	var crew := Squads.crew_of(world, rec)
	var launched := crew != null and crew.state == "flying"
	_check("r3: a wingman that launches again carries no strayed mark and no straggler count", launched and not rec.engine.has("strayed") and int(rec.engine.get("strag", 0)) == 0, "launched %s, strayed %s, strag %d" % [launched, rec.engine.has("strayed"), int(rec.engine.get("strag", 0))])
	if not launched:
		return
	var s: Ship = crew.ship
	var brain := s.controller as WingmanAI
	s.global_position = mid + Vector2(8000.0, 0.0)
	rec.engine["strayed"] = true
	brain._think(s)
	_check("r3 control: a strayed wingman flies home", brain.mode == "home", "mode %s" % brain.mode)
	lead.profile.state = "docked"
	brain._think(s)
	lead.profile.state = "flying"
	brain._think(s)
	_check("r3: once its leader has docked and launched again it follows again", brain.mode != "home", "mode %s" % brain.mode)
	_retire(s)
	_retire(lead)


## The rock push that undoes what `m`'s own fight steering would do this tick, found by flying one step with no push
## and putting everything back.
func _holding_push(m: Minion, tp: Vector2, reach: float) -> Vector2:
	var v0 := m.velocity
	var r0 := m.rotation
	var pin0 := m._pin_t
	var unpin0 := m._unpin_t
	m._rock_push = Vector2.ZERO
	MinionFlight.combat_move(m, tp, m.position.distance_to(tp), reach, DT)
	var dv := m.velocity - v0
	m.velocity = v0
	m.rotation = r0
	m._pin_t = pin0
	m._unpin_t = unpin0
	return -dv / DT


## r4: a minion that rocks hold still while it fights gets free, as one on its lane does.
func _minion_cases() -> void:
	var lane: String = MapLayout.LANE_ORDER[0]
	var pts := MapLayout.lane_points(lane, 0)
	var start := Util.polyline_at(pts, Util.polyline_length(pts) * 0.4)
	for type_id: String in ["fighter", "bomber", "corvette"]:
		var m := world.spawn_minion(0, type_id, lane, start)
		m.position = start
		m.velocity = Vector2.ZERO
		var tp := start + Vector2(3000.0, 0.0)
		m.aim_pt = tp
		var far := 0.0
		for i in 720:
			m._rock_push = _holding_push(m, tp, 300.0) if m.position.distance_to(start) < 100.0 else Vector2.ZERO
			MinionFlight.combat_move(m, tp, m.position.distance_to(tp), 300.0, DT)
			m.position += m.velocity * DT
			far = maxf(far, m.position.distance_to(start))
		_check("r4 %s: held by rocks in a fight it gets free within 12 s" % type_id, far >= 100.0, "got %d from where it was held" % roundi(far))
		m.alive = false
