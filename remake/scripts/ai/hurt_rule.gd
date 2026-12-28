class_name HurtRule
extends RefCounted
## WHAT THIS IS: when a computer pilot's or captain's ship is too broken to carry on: the reason to turn home, whether
## any way home is short enough to live through, and what its guns and engines can still do.
## HOW IT WORKS: static, and it only reads. Every time is in ticks, 60 a second. Only with the rule variant
## damage_model "on" (a ship that dies by function); the test option --ai-set=hurt_rule=0 turns it off for a team.
## WHO USES IT: PilotAI, PilotGoals, PilotTargeting and tests/damage5_check.gd. The numbers are in data/life_data.gd.


## Does the rule hold for `ship`? Every branch of the computer's play that minds damage asks this first.
static func on(ship: Ship) -> bool:
	return ship.by_function and AiSet.value(ship.team, "hurt_rule", 1.0) > 0.0


## The same for a ship a computer pilot flies for itself: not a bought ship's stand-in.
static func minds(ship: Ship) -> bool:
	return on(ship) and ship.profile != null and not ship.profile.is_crew


## The ticks `distance` takes `ship` in a straight line at top speed.
static func way(ship: Ship, distance: float) -> int:
	var speed := ship.f_max_plain if ship.slip else ship.f_max
	return ceili(60.0 * distance / maxf(1.0, speed) - 0.001)


## The ticks of the way to the mothership `ms`.
static func way_home(ship: Ship, ms: Mothership) -> int:
	return way(ship, ship.global_position.distance_to(ms.global_position))


## The ticks of the way to the repair bay `bay`, -1 for none. With a breach: the way into the bay's range, and the
## time its drone takes to seal each breach.
static func way_bay(ship: Ship, bay: RepairBay) -> int:
	if bay == null:
		return -1
	var d := ship.global_position.distance_to(bay.global_position)
	var n := holes(ship)
	if n == 0:
		return way(ship, d)
	var into := maxf(0.0, d - float(Structures.REPAIR_BAY["range"]))
	return way(ship, into) + int(RepairData.SEAL_S[Rules.size_index(ship.size_class)]) * 60 * n


## The open breaches of `ship` (0 for a ship with no crew).
static func holes(ship: Ship) -> int:
	return 0 if ship.air_crew == null else ship.air_crew.open.size()


## The ticks until the crew of `ship` is down to `pct` percent if nothing changes: the air first, then the drain.
## -1 without a breach.
static func until(ship: Ship, pct: int) -> int:
	var n := holes(ship)
	if n == 0:
		return -1
	var crew := ship.air_crew
	var left := maxi(0, crew.alive - crew.full * pct / 100)
	return crew.air / n + left * 100 * ShipCrew.TICKS_PER_S / (crew.full * CrewData.DRAIN_PCT_PER_S)


## A way of `ticks` with the reserve on it (LifeData.WAY_PCT): a ship turns first, and may be holed again.
static func with_reserve(ticks: int) -> int:
	return ticks * LifeData.WAY_PCT / 100


## A breach, and neither way (`way_ms` to the mothership, `way_bay` to a bay, -1 for none), with its reserve, is shorter
## than the crew has left: the ship cannot get home, so it fights on.
static func doomed(ship: Ship, way_ms: int, way_bay_ticks: int) -> bool:
	if holes(ship) == 0:
		return false
	var left := until(ship, 0)
	return with_reserve(way_ms) >= left and (way_bay_ticks < 0 or with_reserve(way_bay_ticks) >= left)


## Why `ship` should be on its way home, the first that holds, "" for none: "leak", "crew", "engine", "guns" or
## "worn". `way_ms` and `way_bay_ticks` are the ways in ticks, `in_jungle` says it is on the jungle's job.
static func why(ship: Ship, way_ms: int, way_bay_ticks: int, in_jungle: bool) -> String:
	var gone := doomed(ship, way_ms, way_bay_ticks)
	# (The way home alone: a bay near by must not delay the leaving, for its drone may be elsewhere on arrival.)
	if holes(ship) > 0 and not gone and with_reserve(way_ms) >= until(ship, LifeData.HOME_CREW_PCT) and not sealing(ship):
		return "leak"
	if not gone and _thin(ship):
		return "crew"
	if engines_out(ship):
		return "engine"
	if guns_out(ship) and (in_jungle or gun_back_in(ship) > way_ms):
		return "guns"
	if _worn(ship, way_ms):
		return "worn"
	return ""


## Is a drone sealing a breach of `ship` while there is still air? (With the air gone the crew drains meanwhile.)
static func sealing(ship: Ship) -> bool:
	return ship.air_crew != null and ship.air_crew.air > 0 and ship.repair != null \
			and ship.repair.step == ShipRepair.BREACH and ship.repair.busy > 0


## Is the crew under the share that sends a ship home?
static func _thin(ship: Ship) -> bool:
	return ship.air_crew != null and ship.air_crew.alive * 100 < ship.air_crew.full * LifeData.HOME_CREW_PCT


## Worn parts (no aimed gun, or no engine, at half health), no hull hit for a while, and a short trip there and back.
static func _worn(ship: Ship, way_ms: int) -> bool:
	if 2 * way_ms > LifeData.WORN_TRIP_S * 60 or ship.world.time - ship.last_hull_damage_time < float(LifeData.QUIET_S):
		return false
	return not gun_ok(ship) or not engine_ok(ship)


## The numbers of the mounts of `ship` that are aimed (every gun that does not aim itself).
static func _aimed(ship: Ship) -> Array[int]:
	var out: Array[int] = []
	for i in ship.mounts.size():
		if ship.mounts[i].mount_type != WeaponMount.AUTO:
			out.append(i)
	return out


## The state of the gun of mount `i` (a ShipSystems state).
static func _gun_state(ship: Ship, i: int) -> int:
	return ShipSystems.WORKING if ship.parts == null else ship.parts.mount_state(i)


## Every aimed gun is out (a ship with none has nothing to be out).
static func guns_out(ship: Ship) -> bool:
	var guns := _aimed(ship)
	for i in guns:
		if _gun_state(ship, i) != ShipSystems.OFF:
			return false
	return not guns.is_empty()


## Under half of the aimed guns' full strength: working counts 2, hurt 1, out 0.
static func weak(ship: Ship) -> bool:
	var guns := _aimed(ship)
	var sum := 0
	for i in guns:
		sum += 2 - _gun_state(ship, i)
	return sum < guns.size()


## At least one aimed gun at half health or better, or no aimed gun at all.
static func gun_ok(ship: Ship) -> bool:
	var guns := _aimed(ship)
	for i in guns:
		if _gun_state(ship, i) == ShipSystems.WORKING:
			return true
	return guns.is_empty()


## The ticks until the first aimed gun that is out is back online; far beyond any way when the crew is too thin to
## repair it.
static func gun_back_in(ship: Ship) -> int:
	var best := 1 << 30
	if ship.parts == null or (ship.air_crew != null and not ship.air_crew.can_repair()):
		return best
	for i in _aimed(ship):
		if _gun_state(ship, i) == ShipSystems.OFF:
			best = mini(best, ship.parts.back_in(ship.parts.mount_part[i]))
	return best


## The part numbers of the engine or the pods of `ship`.
static func _engines(ship: Ship) -> Array[int]:
	var out: Array[int] = []
	if ship.parts != null:
		for i in ship.parts.count():
			if int((ship.parts.rows[i] as Dictionary)["cls"]) == ShipParts.CLASS_POD:
				out.append(i)
	return out


## Every engine or pod is out.
static func engines_out(ship: Ship) -> bool:
	var pods := _engines(ship)
	for i in pods:
		if not ship.parts.is_offline(i):
			return false
	return not pods.is_empty()


## At least one engine or pod at half health or better, or no such part at all.
static func engine_ok(ship: Ship) -> bool:
	var pods := _engines(ship)
	for i in pods:
		if ship.parts.state(i) == ShipSystems.WORKING:
			return true
	return pods.is_empty()


## Is an engine or an aimed gun under half health, or (while the cockpit is mended first) the cockpit low enough (what a
## bay's one drone can put right on a small ship)? For the cockpit: with `on_trip`, the trip that runs, under half; to
## start a trip, under RepairData.COCKPIT_BAY_PCT percent.
static func bay_hurt(ship: Ship, on_trip: bool = false) -> bool:
	if RepairData.COCKPIT_FIRST and ship.parts != null:
		var at := ship.parts.cockpit
		if ship.parts.state(at) != ShipSystems.WORKING and (on_trip \
				or int(ship.parts.hp[at]) * 100 < int((ship.parts.rows[at] as Dictionary)["hp_max"]) * RepairData.COCKPIT_BAY_PCT):
			return true
	for i in _engines(ship):
		if ship.parts.state(i) != ShipSystems.WORKING:
			return true
	for i in _aimed(ship):
		if _gun_state(ship, i) != ShipSystems.WORKING:
			return true
	return false


## Is spending `kits` repair kits (one after another) worth it now: does their work finish what a drone would do
## next? Never under the crew a ship needs to repair itself. A breach must be sealed, and sealed before the crew falls
## under that share; an engine or a gun must reach half health; armour and the rest only on a ship under frigate size.
static func kit_helps(ship: Ship, kits: int) -> bool:
	if ship.repair == null or kits <= 0 or (ship.air_crew != null and not ship.air_crew.can_repair()):
		return false
	var work := ship.repair.next_work(ship)
	var sz := Rules.size_index(ship.size_class)
	match work[0]:
		ShipRepair.BREACH:
			var left := int(RepairData.SEAL_S[sz]) * 60 * 100 - ship.repair.seal_work
			var rate := ShipRepair.kit_rate(ship)
			return rate > 0 and kits * ShipRepair.kit_work(ship) >= left \
					and (left + rate - 1) / rate < until(ship, CrewData.REPAIR_STOP_PCT)
		ShipRepair.ENGINE, ShipRepair.GUN:
			var at := work[1]
			# A cockpit under half is worth a kit even when one kit cannot bring it to half: the ship dies with it.
			if at == ship.parts.cockpit:
				return true
			var top := int((ship.parts.rows[at] as Dictionary)["hp_max"])
			var den := 2 * int(RepairData.PART_S[sz]) * 60 * 100
			return (ship.repair.part_acc + top * kits * ShipRepair.kit_work(ship)) / den >= (top + 1) / 2 - ship.parts.hp[at]
		ShipRepair.ARMOUR, ShipRepair.REST:
			return ship.size_class < Rules.SIZE_LARGE
	return false


## A hurt tail: an engine under half health, or a dead booster.
static func tail_hurt(ship: Ship) -> bool:
	if ship.parts == null:
		return false
	for i in _engines(ship):
		if ship.parts.state(i) != ShipSystems.WORKING:
			return true
	return ship.parts.booster >= 0 and ship.parts.is_offline(ship.parts.booster)


## Fit to fight again: no breach, half the crew or more, an engine and an aimed gun at half health or better.
static func mended(ship: Ship) -> bool:
	return holes(ship) == 0 and not _thin(ship) and engine_ok(ship) and gun_ok(ship)


## Does `ship` wait at a distance for a gun to come back? Every aimed gun out, and no reason to go home (`why_now`).
static func waits_for_gun(ship: Ship, why_now: String) -> bool:
	return why_now == "" and guns_out(ship)
