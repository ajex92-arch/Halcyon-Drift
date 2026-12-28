extends Node
## WHAT THIS IS: the check of four gaps of the computer pilots: wingmen and bought ships press Vent, a striker chooses
## among the three bombers, a jungler with no camp helps the nearest lane, and the jungle ambush leaves crew ships out.
## It prints one line per failed case, a REACHED line for each group and then "pilots1_check: N failures" (0 means all
## is as it should be). The case numbers are names, not the order.
##
## HOW IT WORKS: it freezes the match, launches real ships and calls the brains' own think functions directly. It calls
## only what the unchanged game has, so this file parses and runs on a game without the four changes and is then red on
## its own FAIL lines. A visibility and a structure's seen mask are set by hand. Each case puts its ships away after it,
## except where cases share ships.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-pilots --no-admiral-ai --seed=7 --map=trace
##   --variant=jungle_scale:on --test=pilots1_check
##
## WHO USES IT: main.gd loads it for --test=pilots1_check; a check list may run it. It moves the match clock and changes
## units of a frozen match that is thrown away.

## How far (world units) the chosen spot must be from every enemy unit.
const QUIET_R := 3600.0
## The bomber ids, written out here (a test may name hulls).
const LIGHT := "bomber_light"
const MEDIUM := "bomber"
const HEAVY := "bomber_heavy"
## The running match (set by setup()).
var world: World
## How many things have gone wrong so far.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Run every group, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	_group_vent()
	_group_bombers()
	_group_jungle()
	_group_ambush()
	_group_followup()
	print("pilots1_check: %d failures" % failures)
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------------------

## Count a failure of case `n` and say what went wrong when `ok` is false.
func _expect(n: int, ok: bool, what: String) -> void:
	if not ok:
		failures += 1
		print("pilots1_check: FAIL case %d %s" % [n, what])


## Print what a group was set up in, and count a failure when it is not as meant.
func _reach(label: String, ok: bool, facts: String) -> void:
	print("pilots1_check: REACHED %s: %s" % [label, facts])
	if not ok:
		failures += 1
		print("pilots1_check: FAIL reached %s: %s" % [label, facts])


## A direction from `from` along which no rock stands within `reach` units, or Vector2.ZERO.
func _clear_dir(from: Vector2, reach: float) -> Vector2:
	for i in 24:
		var d := Vector2.from_angle(float(i) * TAU / 24.0)
		if not world.asteroids.segment_blocked(from, from + d * reach):
			return d
	return Vector2.ZERO


## A point with no enemy ship, turret or minion of a team 1 ship within QUIET_R of it (falls back to the middle).
func _quiet_spot() -> Vector2:
	var pred := func(u: Unit) -> bool: return u.kind == Unit.K_SHIP or u.kind == Unit.K_TURRET or u.kind == Unit.K_MINION
	for gy in range(-8, 9):
		for gx in range(-8, 9):
			var p := Vector2(MapLayout.CX + float(gx) * 1500.0, MapLayout.CY + float(gy) * 1500.0)
			if world.nearest_enemy(p, QUIET_R, 1, pred) == null and _clear_dir(p, 1700.0) != Vector2.ZERO:
				return p
	return Vector2(MapLayout.CX, MapLayout.CY - 1400.0)


## Stand ship `s` still at `at`, facing east, with shields and battery full, not just hit and seen by both teams.
func _stand(s: Ship, at: Vector2) -> void:
	s.controller = null
	s.global_position = at
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	s.shields.fill()
	s.shields.since_hit = 999.0
	s.fill_energy()
	s.visible_mask = 0xFF
	world.registry.rebuild_hashes()


## Launch a ship of hull `hid` for `team` and stand it at `at` (a new pilot with a seat of its own).
func _ship(hid: String, team: int, at: Vector2) -> Ship:
	return _pilot_ship(80 + world.profiles.size(), "mid", hid, team, at)


## Launch a ship of hull `hid` for a new pilot of `team` in seat `seat` with job `role`, and stand it at `at`.
func _pilot_ship(seat: int, role: String, hid: String, team: int, at: Vector2) -> Ship:
	var p := PilotProfile.new("Check %d" % seat, team, seat, false)
	p.role = role
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	_stand(s, at)
	return s


## Put unit `u` away in a far corner and make it dead.
func _put(u: Unit) -> void:
	u.global_position = Vector2(-5000.0, -5000.0)
	u.alive = false
	world.registry.rebuild_hashes()


## Give ship `s` the battery values `hard` and `value`, and clear its Vent edge.
func _load(s: Ship, hard: float, value: float) -> void:
	s.energy.hard = hard
	s.energy.value = value
	s.controls.vent = false


## Make every unit of `list` alive or dead.
func _set_alive(list: Array, on: bool) -> void:
	for u: Unit in list:
		u.alive = on
	world.registry.rebuild_hashes()


# --- R1: Vent ----------------------------------------------------------------------------------

## A new leader pilot of team 1 in seat `seat` with one wingman; the pilot itself is not launched.
func _wing(seat: int) -> Array:
	var pilot := PilotProfile.new("Lead %d" % seat, 1, seat, false)
	pilot.role = "mid"
	pilot.hull_id = "fighter"
	world.profiles.append(pilot)
	var recs := Squads.make_wing(world, pilot, PackedStringArray(["fighter"]))
	return [pilot, recs]


## Cases 1 to 5: a wingman in formation, a wingman going home, a squadron ship, and two controls.
func _group_vent() -> void:
	var at := _quiet_spot()
	# 1: a wingman in formation beside its leader.
	var made := _wing(0)
	var pilot: PilotProfile = made[0]
	world.launch(pilot)
	var crew := Squads.crew_of(world, (made[1] as Array)[0])
	var ship: Ship = null if crew == null else crew.ship
	if ship == null or pilot.ship == null:
		_reach("R1 case 1", false, "no wingman ship or no leader ship")
	else:
		_stand(pilot.ship, at)
		_stand(ship, at + Vector2(150.0, 0.0))
		var b := WingmanAI.new(world, crew)
		b.start(ship)
		_load(ship, 30.0, 30.0)
		var load1 := ship.energy.load_frac()
		b._think(ship)
		_reach("R1 case 1", b.state == "lane" and load1 >= 0.6, "state %s, skill %.2f, load %.2f" % [b.state, b.skill, load1])
		_expect(1, ship.controls.vent, "a loaded wingman in formation did not press Vent")
		_put(pilot.ship)
		_put(ship)
	# 2: a wingman going home (its leader is docked).
	var made2 := _wing(1)
	var crew2 := Squads.crew_of(world, (made2[1] as Array)[0])
	var ship2: Ship = null if crew2 == null else world.launch(crew2)
	if ship2 == null:
		_reach("R1 case 2", false, "no wingman ship")
	else:
		_stand(ship2, at)
		var b2 := WingmanAI.new(world, crew2)
		b2.start(ship2)
		_load(ship2, 30.0, 30.0)
		var load2 := ship2.energy.load_frac()
		b2._think(ship2)
		_reach("R1 case 2", load2 >= 0.6, "state %s, load %.2f" % [b2.state, load2])
		_expect(2, b2.state == "home" and ship2.controls.vent, "a loaded wingman going home did not press Vent (state %s)" % b2.state)
		_put(ship2)
	# 3 to 5: a squadron ship.
	var s := _ship("fighter", 1, at)
	var sb := SquadronBrain.new(world, s.profile)
	sb.sq = Squad.new()
	_load(s, 30.0, 30.0)
	var load3 := s.energy.load_frac()
	sb._think_ship(s)
	_reach("R1 case 3", load3 >= 0.6, "squadron skill %.2f, load %.2f" % [sb.skill, load3])
	_expect(3, s.controls.vent, "a loaded squadron ship did not press Vent")
	_load(s, 10.0, 60.0)
	var load4 := s.energy.load_frac()
	sb._think_ship(s)
	_reach("R1 case 4", load4 < 0.6, "light load %.2f" % load4)
	_expect(4, not s.controls.vent, "a squadron ship with a light load pressed Vent")
	var enemy := _ship("fighter", 0, at + Vector2(1000.0, 0.0))
	_load(s, 30.0, 30.0)
	var load5 := s.energy.load_frac()
	sb._think_ship(s)
	_reach("R1 case 5", load5 >= 0.6, "load %.2f, enemy at %.0f" % [load5, enemy.global_position.distance_to(s.global_position)])
	_expect(5, not s.controls.vent, "a squadron ship pressed Vent with an enemy ship inside the safe range")
	_put(s)
	_put(enemy)


# --- R2: the three bombers ---------------------------------------------------------------------

## A new striker (seat 2, bot lane) of team 0 with `credits` and hull `hull`, and its brain.
func _striker(credits: float, hull: String) -> PilotAI:
	var p := PilotProfile.new("Striker", 0, 2, false)
	p.role = "bot"
	p.hull_id = hull
	p.credits = credits
	world.profiles.append(p)
	return PilotAI.new(world, p)


## The first hull the striker's shop would look at.
func _first(brain: PilotAI) -> String:
	var list := brain.shopping.wish_list()
	return str(list[0])


## The outer turret site of team `side` on the bot lane.
func _outer(side: int) -> ResourceNode:
	for n: ResourceNode in world.nodes:
		if n.node_kind == "outer" and n.lane == "bot" and n.side == side:
			return n
	return null


## Kill the live turrets of `node` and give them back as a list.
func _fell(node: ResourceNode) -> Array:
	var out: Array = []
	for t: Variant in node.slots:
		if t != null and is_instance_valid(t) and (t as Unit).alive:
			out.append(t)
	_set_alive(out, false)
	return out


## Open (or close) the three bombers for team 0.
func _unlock(light: bool, medium: bool, heavy: bool) -> void:
	var ts := world.teams[0]
	ts.facilities["fighter"] = true
	for row: Array in [["lancetTorps", light], ["fusionBombs", medium], ["improvedBombs", heavy]]:
		if row[1]:
			ts.done[row[0]] = true
		else:
			ts.done.erase(row[0])


## A capital ship of team 1 standing at `at`, seen.
func _capital(at: Vector2) -> Ship:
	return _ship("destroyer", 1, at)


## Cases 6 to 15 and 23 to 27: which bomber a striker asks for.
func _group_bombers() -> void:
	var ts := world.teams[0]
	var had_facility: bool = ts.facilities.has("fighter")
	var had_done: Dictionary = ts.done.duplicate()
	_unlock(true, true, true)
	var ms0 := world.mothership(0)
	var ms1 := world.mothership(1)
	var far := ms1.global_position
	var near := ms0.global_position + (ms1.global_position - ms0.global_position).normalized() * 3000.0
	var mine := _outer(0)
	var theirs := _outer(1)
	var probe := _striker(10000.0, "")
	var facts := "temperament %s, outer turrets %d and %d, enemy lock %.1f, comp call '%s', far %.0f, near %.0f" % [probe.temperament, mine.turret_count(0), theirs.turret_count(1), theirs.rebuild_lock_until, ts.comp_call, far.distance_to(ms0.global_position), near.distance_to(ms0.global_position)]
	_reach("R2", probe.temperament == "striker" and mine.turret_count(0) > 0 and theirs.turret_count(1) > 0 and theirs.rebuild_lock_until <= 0.0 and ts.comp_call == "" and far.distance_to(ms0.global_position) > 12000.0 and near.distance_to(ms0.global_position) < 12000.0, facts)
	# 6: the enemy's outer turret stands.
	var got := _first(_striker(10000.0, ""))
	_expect(6, got == LIGHT, "outer stands: wanted %s, got %s" % [LIGHT, got])
	# 7: the outer fallen, no capital, the enemy mothership seen.
	var lock := theirs.rebuild_lock_until
	theirs.rebuild_lock_until = 1.0
	var fallen := _fell(theirs)
	var seen := ms1.seen_mask
	var vis := ms1.visible_mask
	ms1.seen_mask |= 1
	ms1.visible_mask = 0xFF
	got = _first(_striker(10000.0, ""))
	_expect(7, got == MEDIUM, "outer fallen, nothing heavy: wanted %s, got %s" % [MEDIUM, got])
	ms1.seen_mask = seen
	ms1.visible_mask = vis
	# 8: the outer fallen, a capital seen far.
	var cap := _capital(far)
	got = _first(_striker(10000.0, ""))
	_expect(8, got == HEAVY, "outer fallen, capital seen far: wanted %s, got %s" % [HEAVY, got])
	_put(cap)
	# 25 and 9: a repair bay whose shield we have not seen, then seen.
	var had_defenses := world.teams[1].bay_defenses
	world.teams[1].bay_defenses = false
	var bay := world.spawn_bay(1, ms1.global_position + Vector2(-2000.0, 0.0))
	bay.visible_mask = 0xFF
	bay.seen_mask |= 1
	bay.sim_update(1.0 / 60.0)
	bay.visible_mask = 0
	world.teams[1].bay_defenses = true
	bay._refresh_defenses()
	bay.sim_update(1.0 / 60.0)
	_reach("R2 bay", bay.shields != null, "shields %s" % (bay.shields != null))
	got = _first(_striker(10000.0, ""))
	_expect(25, got == MEDIUM, "a shield never seen: wanted %s, got %s" % [MEDIUM, got])
	bay.visible_mask = 0xFF
	bay.sim_update(1.0 / 60.0)
	got = _first(_striker(10000.0, ""))
	_expect(9, got == HEAVY, "a shield seen on a repair bay: wanted %s, got %s" % [HEAVY, got])
	world.teams[1].bay_defenses = had_defenses
	_put(bay)
	# 10: only the Light Bomber can be paid.
	cap = _capital(far)
	got = _first(_striker(400.0, ""))
	_expect(10, got == LIGHT, "400 credits: wanted %s, got %s" % [LIGHT, got])
	_put(cap)
	theirs.rebuild_lock_until = lock
	_set_alive(fallen, true)
	# 11: only Fusion Bombs done, the outer stands.
	_unlock(false, true, false)
	got = _first(_striker(10000.0, ""))
	_expect(11, got == MEDIUM, "only the Medium unlocked: wanted %s, got %s" % [MEDIUM, got])
	_unlock(true, true, true)
	# 12: a held Medium Bomber is not traded down.
	got = _first(_striker(10000.0, MEDIUM))
	_expect(12, got == MEDIUM, "holding the Medium: wanted %s, got %s" % [MEDIUM, got])
	# 13: our own outer turrets fallen, the enemy's stands.
	var our_fallen := _fell(mine)
	got = _first(_striker(10000.0, ""))
	_expect(13, got == LIGHT, "our outer fallen, theirs stands: wanted %s, got %s" % [LIGHT, got])
	_set_alive(our_fallen, true)
	# 14: the shop itself buys the Heavy Bomber.
	theirs.rebuild_lock_until = 1.0
	fallen = _fell(theirs)
	cap = _capital(far)
	var b14 := _striker(700.0, "")
	b14.shopping.shop()
	_expect(14, b14.profile.hull_id == HEAVY and b14.profile.credits <= 220.0, "shop: wanted %s with at most 220 left, got %s with %.0f" % [HEAVY, b14.profile.hull_id, b14.profile.credits])
	_put(cap)
	theirs.rebuild_lock_until = lock
	_set_alive(fallen, true)
	# 15: another temper.
	var other := PilotProfile.new("Dog", 0, 0, false)
	other.role = "mid"
	other.credits = 10000.0
	world.profiles.append(other)
	var dog := PilotAI.new(world, other)
	var list := dog.shopping.wish_list()
	_expect(15, dog.temperament != "striker" and not list.has(LIGHT) and not list.has(HEAVY), "a %s pilot's list holds a new bomber: %s" % [dog.temperament, str(list)])
	# 23 and 24: the outer stands, a capital seen near, then far.
	cap = _capital(near)
	got = _first(_striker(10000.0, ""))
	_expect(23, got == HEAVY, "capital near: wanted %s, got %s" % [HEAVY, got])
	_put(cap)
	cap = _capital(far)
	got = _first(_striker(10000.0, ""))
	_expect(24, got == LIGHT, "capital far, outer stands: wanted %s, got %s" % [LIGHT, got])
	_put(cap)
	# 26: the trip home and the shop agree, and the choice is kept.
	var t0 := world.time
	theirs.rebuild_lock_until = 1.0
	fallen = _fell(theirs)
	var b26 := _striker(0.0, "fighter")
	var p26 := b26.profile
	var s26 := world.launch(p26)
	_stand(s26, near)
	world.time = Rules.AI_OPENING_MAX + 10.0
	b26.launched_at = -999.0
	cap = _capital(far)
	p26.credits = float(Ships.HULLS[HEAVY]["price"]) + 120.0 - p26.hull_value() * Rules.HULL_TRADE_IN
	_reach("R2 case 26", not world.any_enemy_ship_near(s26.global_position, 2500.0, 0) and far.distance_to(s26.global_position) > 12000.0, "capital %.0f from the ship, credits %.0f" % [far.distance_to(s26.global_position), p26.credits])
	var why := b26.shopping.wants_shopping(s26)
	cap.visible_mask = 0
	b26.shopping.shop()
	_expect(26, why == "hull:" + HEAVY and p26.hull_id == HEAVY, "trip '%s', bought %s" % [why, p26.hull_id])
	_put(cap)
	_put(s26)
	theirs.rebuild_lock_until = lock
	_set_alive(fallen, true)
	# 27: the hold after a purchase.
	var b27 := _striker(10000.0, "")
	world.time = 100.0
	b27.shopping.shop()
	var first: String = b27.profile.hull_id
	cap = _capital(near)
	world.time = 160.0
	var second := _first(b27)
	world.time = 300.0
	var third := _first(b27)
	_expect(27, first == LIGHT and second == LIGHT and third == HEAVY, "hold: bought %s, at 160 s %s, at 300 s %s" % [first, second, third])
	_put(cap)
	world.time = t0
	# Give the team its research and facility back.
	ts.done.clear()
	ts.done.merge(had_done)
	if not had_facility:
		ts.facilities.erase("fighter")


# --- R3: the jungler with no camp --------------------------------------------------------------

## Cases 16 to 19, 28 to 32.
func _group_jungle() -> void:
	var t0 := world.time
	world.time = Rules.AI_OPENING_MAX + 10.0
	world.jungle_director.respawn_all()
	world.registry.rebuild_hashes()
	var camps := world.jungle_director.live_camps()
	var pts := MapLayout.lane_points("bot", 0)
	var pos := Util.polyline_at(pts, Util.polyline_length(pts) * 0.35)
	var ship := _pilot_ship(3, "jungle", "fighter", 0, pos)
	var brain := PilotAI.new(world, ship.profile)
	ship.controller = brain
	_reach("R3", camps.size() > 0 and JungleBigFeature.new_map_levels() and world.map.lane_for(ship.global_position) == "bot", "live camps %d, new map %s, lane %s" % [camps.size(), JungleBigFeature.new_map_levels(), world.map.lane_for(ship.global_position)])
	# 16 and 17: camps down, one think.
	_set_alive(camps, false)
	var unset := Vector2(-99999.0, -99999.0)
	brain.state = "jungle"
	brain.goal = unset
	brain.goals.think_jungle(ship)
	_expect(16, brain.state == "jungle", "camps down: the jungler's state is %s" % brain.state)
	_expect(17, brain.goal != unset and brain.goal.distance_to(ship.global_position) > 200.0 and world.map.lane_for(brain.goal) == "bot" and brain.cover_lane == "", "camps down: goal %s (%.0f from the ship), cover lane '%s'" % [str(brain.goal), brain.goal.distance_to(ship.global_position), brain.cover_lane])
	# 28: its station against a bot laner's.
	var ship2 := _pilot_ship(2, "bot", "fighter", 0, ship.global_position)
	var brain2 := PilotAI.new(world, ship2.profile)
	brain2.goals.think_lane(ship2)
	_expect(28, brain.state == "jungle" and world.map.lane_for(brain.goal) == "bot" and brain.goal.distance_to(brain2.goal) >= 300.0, "stations: state %s, %.0f apart" % [brain.state, brain.goal.distance_to(brain2.goal)])
	_put(ship2)
	# 31: the lane's road (the slipstream).
	var slip := WorldSlipstream.new()
	slip.setup(world, false, false)
	var s_j: float = Util.project_on_polyline(ship.global_position, slip._lines[0]["bot"])["s"]
	slip.fronts[0]["bot"] = s_j + 5000.0
	var third := _pilot_ship(3, "jungle", "fighter", 0, ship.global_position)
	var brain3 := PilotAI.new(world, third.profile)
	third.controller = brain3
	brain3.state = "jungle"
	ship.controller = brain
	var third_slips := slip._qualifies(third)
	_reach("R3 road", not third_slips and world.map.in_open_lane(ship.global_position), "a jungler on its own job slips %s" % third_slips)
	var slips := slip._qualifies(ship)
	_expect(31, brain.state == "jungle" and slips, "road: state %s, slips %s" % [brain.state, slips])
	slip.free()
	# 32: the ambush leaves a helping jungler alone.
	var feat: JungleScaleFeature = world.features.get("jungle_scale")
	var t1 := world.time
	world.time = 1210.0
	feat.past_middle[0] = {"bot": true}
	var exit: Vector2 = (feat.exits["bot"] as Array)[0]
	var prey := _ship("fighter", 1, exit)
	prey.hull = prey.hull_max * 0.3
	var back := ship.global_position
	ship.global_position = exit + Vector2(1000.0, 0.0)
	third.global_position = exit + Vector2(0.0, 1000.0)
	ship.hull = ship.hull_max
	brain.fallback_t = 0.0
	brain3.fallback_t = 0.0
	brain3.state = "jungle"
	var third_hunts: bool = feat.pilot_think(brain3, third)
	_reach("R3 ambush", third_hunts, "a jungler on its own job ambushes %s" % third_hunts)
	var hunts: bool = feat.pilot_think(brain, ship)
	_expect(32, brain.state == "jungle" and not hunts, "ambush: state %s, ambushes %s" % [brain.state, hunts])
	_put(prey)
	_put(third)
	world.time = t1
	ship.global_position = back
	world.registry.rebuild_hashes()
	# 18: camps up again.
	_set_alive(camps, true)
	ship.profile.credits = 0.0
	brain._think(ship)
	_expect(18, brain.state == "jungle" and brain.camp != null, "camps up: state %s, camp %s" % [brain.state, brain.camp != null])
	_put(ship)
	# 19: a frigate does not fly the jungle.
	var frigate := _pilot_ship(3, "jungle", "flak", 0, pos)
	var brain_f := PilotAI.new(world, frigate.profile)
	brain_f.state = "jungle"
	var flies := PilotGoals.flies_jungle(frigate)
	brain_f.goals.think_jungle(frigate)
	_reach("R3 frigate", not flies, "flies the jungle %s" % flies)
	_expect(19, brain_f.state == "lane", "frigate jungler: state %s" % brain_f.state)
	_put(frigate)
	# 29 and 30: a lone pilot and a carrier.
	var carrier: Derelict = null
	for u: Unit in camps:
		if (u as Derelict).ctype == "carrier":
			carrier = u as Derelict
			break
	if carrier == null:
		_reach("R3 carrier", false, "no carrier camp")
		world.time = t0
		return
	_set_alive(camps, false)
	carrier.alive = true
	carrier.visible_mask = 0xFF
	world.registry.rebuild_hashes()
	var from := carrier.global_position + _clear_dir(carrier.global_position, 800.0) * 800.0
	var s29 := _pilot_ship(3, "jungle", "fighter", 0, from)
	var b29 := PilotAI.new(world, s29.profile)
	var allies := b29.senses.allies_near(s29, 2200.0)
	_reach("R3 carrier", allies == 0 and world.jungle_director.live_camps().size() == 1, "allies %d, live camps %d, %.0f from the carrier" % [allies, world.jungle_director.live_camps().size(), from.distance_to(carrier.global_position)])
	b29.state = "jungle"
	b29.goals.think_jungle(s29)
	_expect(29, b29.state == "jungle" and b29.camp == null and b29.target != carrier, "lone carrier: state %s, camp %s, targets the carrier %s" % [b29.state, b29.camp != null, b29.target == carrier])
	_put(s29)
	var s30 := _pilot_ship(3, "jungle", "fighter", 0, from)
	var b30 := PilotAI.new(world, s30.profile)
	carrier.target = s30
	b30.state = "jungle"
	b30.goals.think_jungle(s30)
	_expect(30, b30.target == carrier, "a carrier that shoots at the pilot is not its target")
	carrier.target = null
	_put(s30)
	# 46: a jungler helping a lane beside a laner, only the carrier camp alive: it stays with the lane.
	var mate := _pilot_ship(1, "mid", "fighter", 0, from + Vector2(500.0, 0.0))
	var s46 := _pilot_ship(3, "jungle", "fighter", 0, from)
	var b46 := PilotAI.new(world, s46.profile)
	b46.state = "jungle"
	b46.goals.set_helping(true)
	var near46 := b46.senses.allies_near(s46, 2200.0)
	b46.goals.think_jungle(s46)
	_reach("R3 helper", near46 > 0, "allies %d" % near46)
	_expect(46, b46.camp == null and b46.target != carrier and b46.goals.helping_lane, "a helping jungler beside a laner: camp %s, targets the carrier %s, helping %s" % [b46.camp != null, b46.target == carrier, b46.goals.helping_lane])
	_put(mate)
	_put(s46)
	_set_alive(camps, true)
	world.time = t0


# --- R4: the ambush and crew ships -------------------------------------------------------------

## A hurt, seen enemy ship (team 1) at `at`; `crewed` marks it as a crew ship.
func _hurt(at: Vector2, crewed: bool) -> Ship:
	var s := _ship("fighter", 1, at)
	s.hull = s.hull_max * 0.3
	s.profile.is_crew = crewed
	return s


## Cases 20 to 22.
func _group_ambush() -> void:
	var feat: JungleScaleFeature = world.features.get("jungle_scale")
	if feat == null or (feat.exits["bot"] as Array).is_empty():
		_reach("R4", false, "no jungle_scale module or no exit of the bot lane")
		return
	feat.past_middle[0] = {"bot": true}
	var exit: Vector2 = (feat.exits["bot"] as Array)[0]
	var hunter := _ship("fighter", 0, exit + Vector2(1000.0, 0.0))
	var enemies := 0
	for s: Ship in world.ships:
		if s.alive and s.team == 1:
			enemies += 1
	_reach("R4", feat.grows and exit.distance_to(hunter.global_position) < 8000.0 and enemies == 0, "grows %s, exit %.0f from the jungler, other enemy ships %d" % [feat.grows, exit.distance_to(hunter.global_position), enemies])
	# 20: a hurt crew ship is no prey.
	var crew := _hurt(exit, true)
	var got := feat._target_for(0, hunter)
	_expect(20, got == null, "a hurt crew ship is the ambush's prey")
	_put(crew)
	# 21: a hurt pilot ship is.
	var prey := _hurt(exit, false)
	got = feat._target_for(0, hunter)
	_expect(21, got == prey, "a hurt pilot ship is not the ambush's prey")
	_put(prey)
	# 22: a nearer crew ship does not hide the farther pilot.
	var near_crew := _hurt(exit + Vector2(300.0, 0.0), true)
	var far_pilot := _hurt(exit, false)
	got = feat._target_for(0, hunter)
	_expect(22, got == far_pilot, "with a nearer crew ship the pilot is not the prey")
	_put(near_crew)
	_put(far_pilot)
	_put(hunter)


# --- the follow-up: a death, a read, the probe, orders, the log, sight -------------------------

## A striker of team 0 flying a Fighter at `at`, past the opening, with exactly the sum of the trip home for `hull`.
func _flying(at: Vector2, hull: String) -> PilotAI:
	var b := _striker(0.0, "fighter")
	var s := world.launch(b.profile)
	_stand(s, at)
	b.launched_at = -999.0
	b.profile.credits = float(Ships.HULLS[hull]["price"]) + 120.0 - b.profile.hull_value() * Rules.HULL_TRADE_IN
	return b


## Cases 33 to 45.
func _group_followup() -> void:
	var t0 := world.time
	world.time = Rules.AI_OPENING_MAX + 10.0
	var ts := world.teams[0]
	var had_facility: bool = ts.facilities.has("fighter")
	var had_done: Dictionary = ts.done.duplicate()
	_unlock(true, true, true)
	var ms0 := world.mothership(0)
	var near := ms0.global_position + (world.mothership(1).global_position - ms0.global_position).normalized() * 3000.0
	# 33, 34: a Light Bomber call, then a capital arrives. A living pilot keeps the call; a death ends it.
	var b := _flying(near, HEAVY)
	var why := b.shopping.wants_shopping(b.profile.ship)
	var cap := _capital(near)
	var living := _first(b)
	_expect(34, why == "hull:" + LIGHT and living == LIGHT, "a living pilot's kept call: trip '%s', then %s" % [why, living])
	_put(b.profile.ship)
	b.profile.deaths += 1
	b.profile.hull_id = ""
	b.profile.credits = 10000.0
	var after := _first(b)
	_expect(33, after == HEAVY, "after a death: wanted %s, got %s" % [HEAVY, after])
	# 35, 36: a Heavy call the pilot cannot pay for now. A read leaves it; the pilot's own shopping ends it.
	_put(cap)
	cap = _capital(near + (world.mothership(1).global_position - ms0.global_position).normalized() * 6000.0)
	var b35 := _flying(near, HEAVY)
	why = b35.shopping.wants_shopping(b35.profile.ship)
	b35.profile.credits = 0.0
	b35.shopping.wish_list()
	_expect(35, why == "hull:" + HEAVY and b35.shopping.bomber_call == HEAVY, "after a read: trip '%s', the kept call is '%s'" % [why, b35.shopping.bomber_call])
	b35.shopping.shop()
	_expect(36, b35.shopping.bomber_call == "", "after shop(): the kept call is '%s'" % b35.shopping.bomber_call)
	_put(b35.profile.ship)
	_put(cap)
	# 37: the economy probe's "can make the trip" asks the pilot's own sum.
	var b37 := _flying(near, LIGHT)
	var eco: RefCounted = load("res://tests/lib/fun_probe_economy.gd").new()
	var trip := str(eco.call("_trip_item", world, b37, b37.profile, ""))
	why = b37.shopping.wants_shopping(b37.profile.ship)
	_expect(37, why == "hull:" + LIGHT and trip == why, "the probe says '%s', the pilot's trip '%s'" % [trip, why])
	_put(b37.profile.ship)
	# 44, 45: the trip home counts only enemies the team sees.
	var b44 := _flying(near, LIGHT)
	var foe := _ship("fighter", 1, near + Vector2(1500.0, 0.0))
	foe.visible_mask = 0
	why = b44.shopping.wants_shopping(b44.profile.ship)
	_expect(44, why == "hull:" + LIGHT, "only a hidden enemy near: trip '%s'" % why)
	foe.visible_mask = 0xFF
	why = b44.shopping.wants_shopping(b44.profile.ship)
	_expect(45, why == "", "a seen enemy near: trip '%s'" % why)
	_put(foe)
	_put(b44.profile.ship)
	# 38, 39: a helper sent to a bounty keeps the hold point with camps up again, and is a jungler once released.
	world.jungle_director.respawn_all()
	world.registry.rebuild_hashes()
	var camps := world.jungle_director.live_camps()
	_set_alive(camps, false)
	var pts := MapLayout.lane_points("bot", 0)
	var pos := Util.polyline_at(pts, Util.polyline_length(pts) * 0.35)
	var j := _pilot_ship(3, "jungle", "fighter", 0, pos)
	var bj := PilotAI.new(world, j.profile)
	world.pilot_ai[j.profile] = bj
	bj.launched_at = world.time
	bj.state = "jungle"
	bj.goals.think_jungle(j)
	var orders := AdmiralOrdersFeature.new()
	orders.world = world
	var mark := _ship("fighter", 1, pos + Vector2(7000.0, 0.0))
	orders.bounties = [{"team": 0, "target": mark}]
	orders._divert()
	_set_alive(camps, true)
	bj._think(j)
	_expect(38, bj.hold_point != Vector2.INF and bj.goal == bj.hold_point, "a diverted helper: state %s, hold point %s, goal %s" % [bj.state, str(bj.hold_point), str(bj.goal)])
	orders.bounties = []
	orders._divert()
	_expect(39, bj.state == "jungle" and bj.hold_point == Vector2.INF, "a released helper: state %s" % bj.state)
	world.pilot_ai.erase(j.profile)
	_put(mark)
	_put(j)
	# 40: a quiet helper's line in the decision log.
	_set_alive(camps, false)
	var h := _pilot_ship(3, "jungle", "fighter", 0, pos)
	var bh := PilotAI.new(world, h.profile)
	bh.state = "jungle"
	bh.goals.think_jungle(h)
	var said := str(PilotLog.words("jungle|station", PilotLog.facts_of(bh, h, {}))["chose"])
	_expect(40, said == "helps the bottom lane", "the log says '%s'" % said)
	_put(h)
	_set_alive(camps, true)
	# 41 to 43: Vent. Crews and pilots count only enemies their team sees.
	var at := _quiet_spot()
	var made := _wing(4)
	var crew := Squads.crew_of(world, (made[1] as Array)[0])
	var w1 := world.launch(crew)
	_stand(w1, at)
	var enemy := _ship("fighter", 0, at + Vector2(1000.0, 0.0))
	enemy.visible_mask = 0
	var bw := WingmanAI.new(world, crew)
	bw.start(w1)
	_load(w1, 30.0, 30.0)
	bw._think(w1)
	_expect(41, w1.controls.vent, "a wingman did not press Vent with only a hidden enemy inside the safe range")
	enemy.visible_mask = 0xFF
	_load(w1, 30.0, 30.0)
	bw._think(w1)
	_expect(42, not w1.controls.vent, "a wingman pressed Vent with a seen enemy inside the safe range")
	enemy.visible_mask = 0
	var p43 := _ship("fighter", 1, at)
	var b43 := PilotAI.new(world, p43.profile)
	b43.skill = 0.9
	_load(p43, 30.0, 30.0)
	b43.vent.think(p43)
	_expect(43, p43.controls.vent, "a pilot did not press Vent with only a hidden enemy inside the safe range")
	enemy.visible_mask = 0xFF
	p43.controls.vent = false
	_load(p43, 30.0, 30.0)
	b43.vent.think(p43)
	_expect(43, not p43.controls.vent, "a pilot pressed Vent with a seen enemy inside the safe range")
	_put(p43)
	_put(enemy)
	_put(w1)
	world.time = t0
	ts.done.clear()
	ts.done.merge(had_done)
	if not had_facility:
		ts.facilities.erase("fighter")
