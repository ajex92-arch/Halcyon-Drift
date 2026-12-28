extends Node
## WHAT THIS IS: the check of BAYFAST1: a repair bay's drone mends a ship that no enemy has hit for 5 seconds much
## faster (RepairData.BAY_CALM_PCT), and nothing else changes. It uses no name of the new rule, so it runs on the base
## too, where the cases about the speed fail and the ones that ask for equality pass.
##
## HOW TO RUN IT: --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=bayfast1_check (main.gd loads it).
##
## HOW TO READ IT: "work" is a ship's health told in seconds of one drone at the old rate (armour sections and parts),
## so a rate of 1 is the old speed and a rate of 10 is ten times it. TRACE lines are a hash of a ship's state at every
## tick of a case: a case that must equal the base prints the same number in both runs. Every case runs a fixed time.

## The damage of the three Fighters of a recorded match, 6 min 15 s in: parts, then armour sections.
const HURT := [
	{"parts": [3576, 4245, 1685, 11528], "arm": [3311, 2089, 3722, 3718]},
	{"parts": [3203, 5002, 2442, 11066], "arm": [2564, 3604, 3840, 1707]},
	{"parts": [10, 3775, 1215, 6414], "arm": [0, 2806, 2990, 2883]},
]
## The full health those numbers were read against.
const PART_TOP := [3840, 5120, 2560, 12288]
const ARM_TOP := 3840 # a Fighter's full armour section, the same reading

var world: World # the match the cases run in
var checks := 0 # cases run
var failures := 0 # cases failed
## Everything a case made; _clear() puts it away.
var _made: Array = []
## An enemy Fighter far away: the shooter of the cases that need one.
var _foe: Ship
var _trace := 0 # the running hash of the traced ship
var _traced: Ship = null # the ship hashed at every tick, or none


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_run.call_deferred()


## Count a case and print it: PASS when `what` is empty, else FAIL with `what`.
func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("bayfast1_check: PASS %s" % case_name)
	else:
		failures += 1
		print("bayfast1_check: FAIL %s: %s" % [case_name, what])


## The cases. The ones that must equal the base come first, so that both builds reach them at the same tick.
func _run() -> void:
	await _ticks(5)
	_foe = _ship("fighter", Vector2(36000.0, 6000.0), "on", 1)
	_made.erase(_foe)
	await _under_fire()
	await _only_bays()
	await _model_off()
	await _worst_calm()
	await _three()
	await _sixth_second()
	await _not_an_enemy()
	await _enemy_stops()
	await _lost_air()
	await _sizes()
	await _bay_hit()
	await _pilot_leaves()
	await _kit_at_bay()
	await _logistics_at_bay()
	await _supply_drone_slow()
	await _five_seconds()
	await _bay_first()
	print("bayfast1_check: %d checks, %d failures" % [checks, failures])
	get_tree().quit()


# --- helpers ------------------------------------------------------------------------

## Wait `n` ticks; no minion lives, and the traced ship is hashed at every one.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
		for m: Minion in world.minions.duplicate():
			if m.alive:
				world.combat.kill_silently(m)
		if _traced != null and is_instance_valid(_traced) and _traced.alive:
			var s := _traced
			var parts := str(s.parts.hp) if s.parts != null else ""
			var arm := str(s.armour.a_hp) if s.armour != null else ""
			_trace = hash([_trace, parts, arm, roundi(s.hull * 1000.0)])


## Start hashing `s` afresh.
func _trace_start(s: Ship) -> void:
	_trace = 0
	_traced = s


## Print the case's hash and stop.
func _trace_print(name: String) -> void:
	print("bayfast1_check: TRACE %s %d" % [name, _trace])
	_traced = null


## A new ship of hull `hid` at `at`, flown by nothing.
func _ship(hid: String, at: Vector2, mode: String = "on", team: int = 0) -> Ship:
	Game.variants["damage_model"] = mode
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	Game.variants["damage_model"] = "on"
	s.controller = null
	s.global_position = at
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	_made.append(s)
	return s


## An anchored repair bay of team 0 at `at` with one drone out.
func _bay(at: Vector2) -> RepairBay:
	var bay := world.spawn_bay(0, at)
	bay.state = "anchored"
	bay.global_position = at
	bay.drones.append(world.spawn_repair_drone(bay, 0, at, RepairDrone.MODE_BAY))
	world.registry.rebuild_hashes()
	_made.append(bay)
	return bay


## Put the damage of HURT[k] on `s`.
func _hurt(s: Ship, k: int) -> void:
	var h: Dictionary = HURT[k]
	for j in (h["parts"] as Array).size():
		var top := int((s.parts.rows[j] as Dictionary)["hp_max"])
		s.parts.hp[j] = int(h["parts"][j]) * top / int(PART_TOP[j])
	for j in (h["arm"] as Array).size():
		s.armour.a_hp[j] = int(h["arm"][j]) * s.armour.a_max[j] / ARM_TOP
	s.parts.dirty = true
	s.follow_meter()


## Long work for a Fighter, none of its parts under half: every armour section gone, every part at `pct` percent.
func _long_work(s: Ship, pct: int) -> void:
	for j in s.parts.rows.size():
		s.parts.hp[j] = int((s.parts.rows[j] as Dictionary)["hp_max"]) * pct / 100
	for j in s.armour.count:
		s.armour.a_hp[j] = 0
	s.parts.dirty = true
	s.follow_meter()


## `s`'s health in seconds of one drone at the old rate.
func _work(s: Ship) -> float:
	var sz := Rules.size_index(s.size_class)
	var out := 0.0
	if s.armour != null:
		for j in s.armour.count:
			out += float(s.armour.a_hp[j]) / float(s.armour.a_max[j]) * float(RepairData.ARMOUR_S[sz])
	if s.parts != null:
		for j in s.parts.rows.size():
			out += float(s.parts.hp[j]) / float(int((s.parts.rows[j] as Dictionary)["hp_max"])) * 2.0 * float(RepairData.PART_S[sz])
	return out


## The work done on `s` in each of the next `n` seconds. `at` maps a tick of the case to a call made then.
func _rates(s: Ship, n: int, at: Dictionary = {}) -> Array:
	var out: Array = []
	var before := _work(s)
	for i in n * 60:
		if at.has(i):
			(at[i] as Callable).call()
		await _ticks(1)
		if i % 60 == 59:
			var now := _work(s)
			out.append(snappedf(now - before, 0.01))
			before = now
	return out


## Is nothing left to mend on `s`, hull included?
func _whole(s: Ship) -> bool:
	return not s.repair.needs(s) and s.hull >= s.hull_max - 0.01


## A hit of `amount` on `target` by the enemy Fighter.
func _enemy_hit(target: Unit, amount: float) -> void:
	var info := DamageInfo.from_unit(_foe, amount, Rules.W_BOLT, target.global_position + Vector2(-100.0, 0.0))
	world.combat.apply_damage(target, info)


## Put everything of a case away.
func _clear() -> void:
	for u: Variant in _made:
		if u != null and is_instance_valid(u) and (u as Unit).alive:
			if u is RepairBay:
				for d: Variant in (u as RepairBay).drones:
					if is_instance_valid(d) and d.alive:
						world.combat.kill_silently(d)
			(u as Unit).global_position = Vector2(-5000.0, -5000.0)
			world.combat.kill_silently(u)
	_made.clear()
	world.registry.rebuild_hashes()
	await _ticks(30)


## Is `v` between `low` and `high`?
func _in(v: float, low: float, high: float) -> bool:
	return v >= low and v <= high


# --- cases that must equal the base ---------------------------------------------------

## The worst Fighter, hit once a second by an enemy: today's numbers to the tick. (The hits are tiny, so that the
## shield takes all of them for the whole case.)
func _under_fire() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_hurt(s, 2)
	_trace_start(s)
	var hits := {}
	for i in range(0, 80 * 60, 60):
		hits[i] = _enemy_hit.bind(s, 0.01)
	var r: Array = await _rates(s, 80, hits)
	_trace_print("under_fire")
	var bad := ""
	for i in range(2, 40):
		if not _in(float(r[i]), 0.9, 1.06):
			bad = "second %d did %s of work, want 1" % [i, str(r[i])]
			break
	if bad == "" and not _whole(s):
		bad = "not whole after 80 s"
	_case("under fire once a second: today's rate", bad)
	await _clear()


## A Logistics drone and a kit drone on a Fighter nobody hits: as before.
func _only_bays() -> void:
	var at := Vector2(9000.0, 9000.0)
	var carrier := _ship("support", at + Vector2(0.0, 500.0))
	var s := _ship("fighter", at + Vector2(300.0, 500.0))
	_long_work(s, 60)
	var d := world.spawn_repair_drone(carrier, 0, carrier.global_position, RepairDrone.MODE_LOGISTICS)
	_made.append(d)
	_trace_start(s)
	var r: Array = await _rates(s, 8)
	_trace_print("logistics")
	_case("a Logistics drone: the old rate", "" if _in(float(r[4]), 0.9, 1.06) else "rates %s, want 1" % str(r))
	await _clear()
	var k := _ship("fighter", at + Vector2(300.0, 500.0))
	_long_work(k, 60)
	var kit := world.spawn_repair_drone(k, 0, k.global_position, RepairDrone.MODE_KIT)
	kit.lock_target(k)
	k.kit_drones.append(kit)
	_made.append(kit)
	_trace_start(k)
	var q: Array = await _rates(k, 8)
	_trace_print("kit")
	_case("a repair kit: the old rate", "" if _in(float(q[4]), 0.54, 0.64) else "rates %s, want 0.6" % str(q))
	await _clear()


## Damage model off: the bay heals the hull at 8 a second, as before.
func _model_off() -> void:
	var at := Vector2(9000.0, 9000.0)
	Game.variants["damage_model"] = "off"
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0), "off")
	Game.variants["damage_model"] = "off"
	s.hull = 20.0
	_trace_start(s)
	await _ticks(120)
	var a := s.hull
	await _ticks(60)
	var got := s.hull - a
	await _ticks(300)
	_trace_print("model_off")
	Game.variants["damage_model"] = "on"
	_case("damage model off: 8 hull a second", "" if _in(got, 7.8, 8.2) else "healed %s in a second" % str(got))
	await _clear()


# --- cases of the new speed -----------------------------------------------------------

## The worst Fighter of the match, not hit: whole in at most 12 s. The bar is written second by second.
func _worst_calm() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("fighter", at + Vector2(430.0, -110.0))
	_hurt(s, 2)
	var whole_at := -1.0
	# The bar over the ship shows hull_frac(), written again every 6 ticks: count the writes that changed it.
	var frac := s.hull_frac()
	var moved := 0
	print("bayfast1_check: BAR t=0 bar=%d" % roundi(s.hull / s.hull_max * 100.0))
	for i in 90 * 60:
		await _ticks(1)
		if whole_at < 0.0 and s.hull_frac() != frac:
			frac = s.hull_frac()
			moved += 1
		if whole_at < 0.0 and _whole(s):
			whole_at = (i + 1) / 60.0
		if i % 60 == 59 and (whole_at < 0.0 or (i + 1) / 60.0 < whole_at + 1.0):
			print("bayfast1_check: BAR t=%d bar=%d" % [(i + 1) / 60, roundi(s.hull / s.hull_max * 100.0)])
	print("bayfast1_check: worst Fighter whole at %.1f s" % whole_at)
	print("bayfast1_check: BARTIME whole %.1f s, the bar moves %.1f s (%d changes, 0.1 s each) and stands still %.1f s" % [whole_at, moved * 0.1, moved, whole_at - moved * 0.1])
	_case("the worst Fighter, not hit: whole in 12 s", "" if whole_at >= 0.0 and whole_at <= 12.0 else "whole at %.1f s" % whole_at)
	await _clear()


## The three Fighters with one drone: all whole in at most 20 s.
func _three() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var places := [Vector2(390.0, 50.0), Vector2(268.0, -138.0), Vector2(433.0, -111.0)]
	var ships: Array = []
	for k in 3:
		var s := _ship("fighter", at + (places[k] as Vector2))
		_hurt(s, k)
		ships.append(s)
	var whole_at := [-1.0, -1.0, -1.0]
	for i in 150 * 60:
		await _ticks(1)
		for k in 3:
			if float(whole_at[k]) < 0.0 and _whole(ships[k] as Ship):
				whole_at[k] = (i + 1) / 60.0
	var last := 0.0
	var all := true
	for v: float in whole_at:
		last = maxf(last, v)
		all = all and v >= 0.0
	print("bayfast1_check: three Fighters whole at %s s" % str(whole_at))
	_case("three Fighters, one drone: whole in 20 s", "" if all and last <= 20.0 else "whole at %s" % str(whole_at))
	await _clear()


## An enemy hit in the sixth second: the old rate at once, and fast again 5 seconds after it.
func _sixth_second() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 55)
	for j in s.parts.rows.size():
		s.parts.hp[j] = int((s.parts.rows[j] as Dictionary)["hp_max"]) * 5 / 100
	var r: Array = await _rates(s, 14, {330: _enemy_hit.bind(s, 1.0)})
	var bad := ""
	if not _in(float(r[3]), 8.5, 10.2):
		bad = "before the hit %s" % str(r)
	for i in range(6, 10):
		if not _in(float(r[i]), 0.9, 1.06):
			bad = "second %d after the hit: %s" % [i, str(r)]
	if not _in(float(r[11]), 8.5, 10.2):
		bad = "not fast again 5 s after the hit: %s" % str(r)
	print("bayfast1_check: sixth second, work each second %s" % str(r))
	_case("hit in the sixth second: slow for 5 s, then fast", bad)
	await _clear()


## The rate in the fourth second when `what` happens to a calm Fighter in the third.
func _rate_after(what: Callable) -> float:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	var r: Array = await _rates(s, 4, {150: what.bind(s)})
	await _clear()
	return float(r[3])


## A collision's damage: no attacker.
func _crash(s: Ship) -> void:
	var info := DamageInfo.new()
	info.amount = 5.0
	info.kind = Rules.W_COLLISION
	info.from_pos = s.global_position + Vector2(-40.0, 0.0)
	world.combat.apply_damage(s, info)


## An enemy's hit of 0 points, through combat and straight to the ship.
func _nothing_hit(s: Ship) -> void:
	_enemy_hit(s, 0.0)
	var info := DamageInfo.from_unit(_foe, 0.0, Rules.W_BOLT, s.global_position + Vector2(-100.0, 0.0))
	s.take_hit(info, 0.0)


## A hit by a ship of our own team.
func _friend_hit(s: Ship) -> void:
	var mate := _ship("fighter", Vector2(9000.0, 12000.0))
	var info := DamageInfo.from_unit(mate, 1.0, Rules.W_BOLT, s.global_position + Vector2(-100.0, 0.0))
	world.combat.apply_damage(s, info)


## The three things that are not an enemy's hit.
func _not_an_enemy() -> void:
	for row: Array in [["a crash into a rock or a neighbour", _crash], ["a hit of 0 points", _nothing_hit], ["a hit from our own side", _friend_hit]]:
		var got: float = await _rate_after(row[1] as Callable)
		_case("%s does not stop the fast mending" % row[0], "" if _in(got, 8.5, 10.2) else "rate %s" % str(got))


## An enemy barrage: a team, no attacking ship.
func _barrage(s: Ship) -> void:
	var info := DamageInfo.new()
	info.amount = 1.0
	info.kind = Rules.W_PURE
	info.source_team = 1
	info.from_pos = s.global_position + Vector2(-100.0, 0.0)
	world.combat.apply_damage(s, info)


## A hit by a unit of neither team.
func _neutral_hit(s: Ship) -> void:
	var info := DamageInfo.new()
	info.amount = 1.0
	info.kind = Rules.W_BOLT
	info.source_uid = 999999
	info.source_team = Rules.NEUTRAL
	info.from_pos = s.global_position + Vector2(-100.0, 0.0)
	world.combat.apply_damage(s, info)


## An enemy's hit that the shield takes whole.
func _shield_hit(s: Ship) -> void:
	_enemy_hit(s, 1.0)


## The hits that do bring the old rate.
func _enemy_stops() -> void:
	for row: Array in [["a hit the shield takes whole", _shield_hit], ["an enemy barrage, no ship behind it", _barrage], ["a neutral attacker", _neutral_hit]]:
		var got: float = await _rate_after(row[1] as Callable)
		_case("%s brings the old rate" % row[0], "" if _in(got, 0.9, 1.06) else "rate %s" % str(got))


## A corvette with an open breach loses air; no hit arrives. The drone seals the hole first, at the corvette's 300.
func _lost_air() -> void:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("support", at + Vector2(300.0, 0.0))
	s.armour.a_hp[0] = 0
	s.air_crew.open_breach(0, -1, null, 0)
	var sealed_at := -1.0
	for i in 10 * 60:
		await _ticks(1)
		if sealed_at < 0.0 and s.air_crew.open.is_empty():
			sealed_at = (i + 1) / 60.0
	print("bayfast1_check: a leaking corvette, the hole sealed at %.1f s" % sealed_at)
	_case("lost air does not stop it: a corvette's hole sealed in 4 s", "" if sealed_at >= 0.0 and sealed_at <= 4.0 else "sealed at %.1f" % sealed_at)
	await _clear()


## Corvette 300 percent, frigate 200, Battlecruiser 100.
func _sizes() -> void:
	for row: Array in [["support", 3.0], ["flak", 2.0], ["battlecruiser", 1.0]]:
		var at := Vector2(9000.0, 9000.0)
		_bay(at)
		var s := _ship(str(row[0]), at + Vector2(400.0, 0.0))
		for j in s.armour.count:
			s.armour.a_hp[j] = 0
		var r: Array = await _rates(s, 4)
		var want := float(row[1])
		print("bayfast1_check: %s work each second %s" % [row[0], str(r)])
		_case("%s: %d percent" % [row[0], int(want * 100.0)], "" if _in(float(r[2]), want * 0.95, want * 1.02) else "rates %s" % str(r))
		await _clear()


## The bay hit in its hull stands still for 5 seconds, as before; the ship was not hit, so then it is fast.
func _bay_hit() -> void:
	var at := Vector2(9000.0, 9000.0)
	var bay := _bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	var r: Array = await _rates(s, 9, {120: _enemy_hit.bind(bay, 5.0)})
	var bad := ""
	for i in range(3, 6):
		if float(r[i]) != 0.0:
			bad = "the drone worked while the bay was locked: %s" % str(r)
	if not _in(float(r[7]), 8.5, 10.2):
		bad = "after the lock: %s" % str(r)
	_case("the bay's hull hit: nothing for 5 s, then fast", bad)
	await _clear()


## A repair kit's drone of `s`, at work on it.
func _kit(s: Ship) -> void:
	var kit := world.spawn_repair_drone(s, 0, s.global_position, RepairDrone.MODE_KIT)
	kit.lock_target(s)
	s.kit_drones.append(kit)
	_made.append(kit)


## A kit is at work on a Fighter that is at a calm bay: the bay takes it at once, ten times (and the kit's 0.6 more).
func _kit_at_bay() -> void:
	var at := Vector2(9000.0, 9000.0)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	_kit(s)
	await _ticks(30)
	_bay(at)
	var r: Array = await _rates(s, 4)
	print("bayfast1_check: a kit at the bay, work each second %s" % str(r))
	_case("a repair kit at work: the bay takes the ship at once, ten times", "" if _in(float(r[2]), 10.2, 11.0) and _in(float(r[3]), 10.2, 11.0) else "rates %s, want 10.6" % str(r))
	await _clear()


## A Logistics drone is at work on a Fighter that is then at a calm bay: the bay takes its place, ten times.
func _logistics_at_bay() -> void:
	var at := Vector2(9000.0, 9000.0)
	var carrier := _ship("support", at + Vector2(300.0, 500.0))
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	_made.append(world.spawn_repair_drone(carrier, 0, carrier.global_position, RepairDrone.MODE_LOGISTICS))
	await _ticks(150)
	_bay(at)
	var r: Array = await _rates(s, 4)
	print("bayfast1_check: a Logistics drone at the bay, work each second %s" % str(r))
	_case("a Logistics drone at work: the bay takes its place, ten times", "" if _in(float(r[2]), 9.5, 10.2) and _in(float(r[3]), 9.5, 10.2) else "rates %s, want 10" % str(r))
	await _clear()


## The mothership's supply drone is no repair bay: the old rate on a calm ship.
func _supply_drone_slow() -> void:
	var at := Vector2(9000.0, 9000.0)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	var d: SupplyDrone = AdmiralAssetsFeature.SUPPLY_SCENE.instantiate()
	world.registry.attach(d)
	d.setup_supply(world, world.mothership(0), 0, at, at + Vector2(300.0, 0.0))
	world.registry.index(d)
	_made.append(d)
	var r: Array = await _rates(s, 5)
	print("bayfast1_check: the supply drone, work each second %s" % str(r))
	_case("the mothership's supply drone: the old rate", "" if _in(float(r[3]), 0.9, 1.06) else "rates %s, want 1" % str(r))
	await _clear()


## The work in the half second that begins `after` seconds after an enemy's hit, told as a rate.
func _rate_since_hit(after: float) -> float:
	var at := Vector2(9000.0, 9000.0)
	_bay(at)
	var s := _ship("fighter", at + Vector2(300.0, 0.0))
	_long_work(s, 5)
	await _ticks(120)
	_enemy_hit(s, 1.0)
	await _ticks(roundi(after * 60.0))
	var before := _work(s)
	await _ticks(30)
	var got := (_work(s) - before) * 2.0
	await _clear()
	return got


## The 5 seconds: slow still 4 seconds after a hit, fast again 6 seconds after it.
func _five_seconds() -> void:
	var at_4: float = await _rate_since_hit(4.0)
	_case("4 seconds after a hit: still the old rate", "" if _in(at_4, 0.85, 1.15) else "rate %s" % str(at_4))
	var at_6: float = await _rate_since_hit(6.0)
	_case("6 seconds after a hit: fast again", "" if _in(at_6, 8.5, 10.5) else "rate %s" % str(at_6))


## Two Logistics drones are at work on a ship of hull `hid` that is then at a calm bay with `bays` drones: the work
## in each second.
func _two_logistics(hid: String, bays: int) -> Array:
	var at := Vector2(9000.0, 9000.0)
	var carrier := _ship("support", at + Vector2(400.0, 500.0))
	var s := _ship(hid, at + Vector2(400.0, 0.0))
	_long_work(s, 60)
	for i in 2:
		_made.append(world.spawn_repair_drone(carrier, 0, carrier.global_position, RepairDrone.MODE_LOGISTICS))
	await _ticks(150)
	var bay := _bay(at)
	for i in bays - 1:
		bay.drones.append(world.spawn_repair_drone(bay, 0, at, RepairDrone.MODE_BAY))
	var r: Array = await _rates(s, 5)
	await _clear()
	return r


## Every bay drone at work has its place, and the Logistics drones go on in the places that are left.
func _bay_first() -> void:
	var c: Array = await _two_logistics("support", 1)
	print("bayfast1_check: a corvette, two Logistics drones and one bay drone, work each second %s" % str(c))
	_case("a corvette, two Logistics drones: the bay drone and one of them", "" if _in(float(c[2]), 3.7, 4.1) and _in(float(c[3]), 3.7, 4.1) else "rates %s, want 3 + 1" % str(c))
	var f: Array = await _two_logistics("flak", 2)
	print("bayfast1_check: a frigate, two Logistics drones and two bay drones, work each second %s" % str(f))
	_case("a frigate, two of each: both bay drones and one Logistics drone", "" if _in(float(f[2]), 4.7, 5.1) and _in(float(f[3]), 4.7, 5.1) else "rates %s, want 2 + 2 + 1" % str(f))


## A computer pilot with a hurt engine and gun flies to the bay and does not hover there: its retreat ends soon and it
## is gone. (It leaves when its parts are at half again, not only when whole: what it had then is printed.)
func _pilot_leaves() -> void:
	var ms := world.mothership(0).global_position
	var at := ms + (Vector2(20000.0, 20000.0) - ms).normalized() * 6000.0
	var bay := _bay(at)
	Game.variants["damage_model"] = "on"
	var p := PilotProfile.new("Fighter", 0, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	world.pilot_ai[p] = PilotAI.new(world, p)
	var s := world.launch(p)
	s.global_position = at + Vector2(500.0, 0.0)
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	_made.append(s)
	for j in 2:
		s.parts.hp[j] = int((s.parts.rows[j] as Dictionary)["hp_max"]) / 10
	s.parts.dirty = true
	s.follow_meter()
	var brain: PilotAI = world.pilot_ai[p]
	var whole_at := -1.0
	var turned := false
	var left_at := -1.0
	var far_at := -1.0
	for i in 60 * 60:
		await _ticks(1)
		if not s.alive:
			break
		turned = turned or brain.state == "retreat"
		if whole_at < 0.0 and _whole(s):
			whole_at = (i + 1) / 60.0
		if turned and left_at < 0.0 and brain.state != "retreat" and brain.state != "home":
			left_at = (i + 1) / 60.0
			print("bayfast1_check: computer pilot leaves at %.1f s with bar %d, %.0f from the bay" % [left_at, roundi(s.hull / s.hull_max * 100.0), s.global_position.distance_to(bay.global_position)])
		if left_at >= 0.0 and far_at < 0.0 and s.global_position.distance_to(bay.global_position) > 700.0:
			far_at = (i + 1) / 60.0
	print("bayfast1_check: computer pilot turned=%s whole=%.1f left=%.1f far=%.1f" % [str(turned), whole_at, left_at, far_at])
	var ok := turned and left_at >= 0.0 and left_at <= 30.0 and far_at >= 0.0 and far_at <= left_at + 20.0
	_case("a computer pilot at a bay: done soon, and gone", "" if ok else "turned %s left %.1f far %.1f" % [str(turned), left_at, far_at])
	await _clear()
