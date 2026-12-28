class_name ShipRepair
extends RefCounted
## WHAT THIS IS: what drones have to mend on one ship, and in which order (made only with damage_model "on", for a
## ship with armour, parts or no parts). HOW IT WORKS: whole numbers and ticks. Each drone calls mend() once a tick with its rate in
## percent. The order: a fire first (no ship can burn yet, so there is no such step), then open breaches, a small
## craft's cockpit up to half health (RepairData.COCKPIT_FIRST), engines up to half, guns up to half, armour, then the
## rest of each part. The half-done work stays on the ship.
## WHO USES IT: Ship makes and ticks it; RepairDrone works it; ShipStats and Ship._weapons read the slow-down.

## Step: nothing to do.
const IDLE := 0
## Step: sealing a breach.
const BREACH := 1
## Step: an engine up to half health.
const ENGINE := 2
## Step: a gun up to half health.
const GUN := 3
## Step: an armour section.
const ARMOUR := 4
## Step: the rest of each part.
const REST := 5

## The step of the last work.
var step := IDLE
## _kit_ticks(), kept: size index -> ticks.
static var _kit_ticks_by_size := {}
## The part being brought to half, or -1: the only thing that is slowed.
var part := -1
## Drone places taken this tick (at most the size's per_target ordinary drones and one kit).
var used := 0
## True once a kit drone has taken its place this tick.
var kit_used := false
## Ticks left in which `part` counts as under repair.
var busy := 0
## True when the part under repair changed: the ship works its numbers out again, and clears it.
var dirty := false
## The work done on the breach being sealed, in percent-ticks.
var seal_work := 0
## The part health not yet a whole unit.
var part_acc := 0
## The armour section under repair, or -1.
var arm_sec := -1
## The armour not yet a whole unit.
var arm_acc := 0
## Single ticks of one drone's work that Emergency Repair gave this ship and that are still to be done (rush_tick()).
var rush := 0

## The most of them done in one tick of the ship, so that no tick is dear (a capital's dearest single tick of work, its
## sensor's, was about 80 microseconds): a cast's work is done in 120 ticks.
const RUSH_PER_TICK := 4


## The first part of class `a` or `b` that needs work: under half or offline (`full` false), or under full.
func _first(p: ShipSystems, a: int, b: int, full: bool) -> int:
	if p == null:
		return -1
	for i in p.rows.size():
		var cls := int((p.rows[i] as Dictionary)["cls"])
		if a >= 0 and cls != a and cls != b:
			continue
		var top := int((p.rows[i] as Dictionary)["hp_max"])
		if p.is_offline(i) or (p.hp[i] < top if full else p.hp[i] * 2 < top):
			return i
	return -1


## The armour section under repair: the one being mended until it is whole, then the most worn; -1 for none.
func _armour_pick(a: ArmourSections) -> int:
	if arm_sec >= 0 and arm_sec < a.count and a.a_hp[arm_sec] < a.a_max[arm_sec]:
		return arm_sec
	var best := -1
	for i in a.count:
		if a.a_hp[i] >= a.a_max[i]:
			continue
		if best < 0 or a.a_hp[i] * a.a_max[best] < a.a_hp[best] * a.a_max[i]:
			best = i
	return best


## Does `ship` have anything for a drone beside its hull number?
func needs(ship: Ship) -> bool:
	if ship.air_crew != null and not ship.air_crew.open.is_empty():
		return true
	if _first(ship.parts, -1, -1, true) >= 0:
		return true
	if ship.armour != null:
		for i in ship.armour.count:
			if ship.armour.a_hp[i] < ship.armour.a_max[i]:
				return true
	return false


## A drone's place for this tick; false when the ship has all it may (that drone does nothing at all).
func take(ship: Ship, kit: bool) -> bool:
	if kit:
		if kit_used:
			return false
		kit_used = true
		return true
	if used >= int(Structures.REPAIR_DRONE["per_target"][Rules.size_index(ship.size_class)]):
		return false
	used += 1
	return true


## What the next drone work on `ship` would be: [step, part or -1, armour section or -1].
func next_work(ship: Ship) -> Array[int]:
	var p := ship.parts
	var next := IDLE
	var at := -1
	var sec := -1
	if ship.air_crew != null and not ship.air_crew.open.is_empty():
		next = BREACH
	elif RepairData.COCKPIT_FIRST and p != null and p.cockpit >= 0 and p.hp[p.cockpit] * 2 < int((p.rows[p.cockpit] as Dictionary)["hp_max"]):
		# A small craft dies when its cockpit is out, so it comes first. Mended as an engine is; it slows nothing.
		next = ENGINE
		at = p.cockpit
	else:
		at = _first(p, ShipParts.CLASS_POD, ShipParts.CLASS_POD, false)
		if at >= 0:
			next = ENGINE
		else:
			at = _first(p, ShipParts.CLASS_MAIN, ShipParts.CLASS_LIGHT, false)
			if at >= 0:
				next = GUN
	if next == IDLE and ship.armour != null:
		sec = _armour_pick(ship.armour)
		if sec >= 0:
			next = ARMOUR
	if next == IDLE:
		at = _first(p, ShipParts.CLASS_POD, ShipParts.CLASS_POD, true)
		if at < 0:
			at = _first(p, ShipParts.CLASS_MAIN, ShipParts.CLASS_LIGHT, true)
		if at < 0:
			at = _first(p, -1, -1, true)
		if at >= 0:
			next = REST
	return [next, at, sec]


## The percent one kit drone works at on `ship`: the kit's rate at the ship's own repair rate.
static func kit_rate(ship: Ship) -> int:
	return int(round(float(RepairData.KIT_RATE_PCT) * ship.repair_recv))


## The work one kit drone does on `ship` in its life, in percent-ticks: its real ticks at kit_rate().
static func kit_work(ship: Ship) -> int:
	return _kit_ticks(Rules.size_index(ship.size_class)) * kit_rate(ship)


## The ticks a kit drone works on a ship of size `sz`: counted as the drone counts them, once for each size, and kept.
static func _kit_ticks(sz: int) -> int:
	if not _kit_ticks_by_size.has(sz):
		var life := float(Structures.KIT_DRONE["duration"])
		var ticks := 0
		while true:
			life -= 1.0 / 60.0
			if life <= 0.0:
				break
			ticks += 1
		_kit_ticks_by_size[sz] = ticks
	return int(_kit_ticks_by_size[sz])


## One tick of one drone's work at `pct` percent. Returns false when there is nothing to do.
func mend(ship: Ship, pct: int) -> bool:
	var sz := Rules.size_index(ship.size_class)
	var p := ship.parts
	var work := next_work(ship)
	var next := work[0]
	var at := work[1]
	var sec := work[2]
	if next == IDLE:
		return false
	var slowed := at if next == ENGINE or next == GUN else -1
	if slowed != part:
		dirty = true
	step = next
	part = slowed
	busy = RepairData.BUSY_TICKS
	if next == BREACH:
		seal_work += pct
		if seal_work >= int(RepairData.SEAL_S[sz]) * 60 * 100:
			seal_work = 0
			var hole := ship.air_crew.open[0]
			ship.air_crew.seal(hole)
			var most := ship.armour.a_max[hole]
			var patch := mini(most, maxi(most * RepairData.PATCH_PCT / 100, RepairData.PATCH_MIN_POINTS * 256))
			ship.armour.repair_armour(hole, float(patch) / 256.0)
	elif next == ARMOUR:
		arm_sec = sec
		arm_acc += ship.armour.a_max[sec] * pct
		var den := int(RepairData.ARMOUR_S[sz]) * 60 * 100
		var add := arm_acc / den
		arm_acc -= add * den
		ship.armour.repair_armour(sec, float(add) / 256.0)
	else:
		part_acc += int((p.rows[at] as Dictionary)["hp_max"]) * pct
		var half_den := 2 * int(RepairData.PART_S[sz]) * 60 * 100
		var units := part_acc / half_den
		part_acc -= units * half_den
		p.mend(at, units)
		# The slow-down ends in the tick the job is done.
		if part == at and not p.is_offline(at) and p.hp[at] * 2 >= int((p.rows[at] as Dictionary)["hp_max"]):
			part = -1
			dirty = true
	return true


## One tick's share of the work Emergency Repair still owes: single ticks of one drone's work, so that what one job does
## not need goes on to the next, until it is done or nothing is left to mend. Then the hull's picture follows.
func rush_tick(ship: Ship) -> void:
	for i in mini(rush, RUSH_PER_TICK):
		if not mend(ship, 100):
			rush = 0
			break
		rush -= 1
	ship.follow_meter()


## One tick of the ship: the drone places are free again, and the "under repair" mark runs out when no drone works.
func tick() -> void:
	used = 0
	kit_used = false
	if busy > 0:
		busy -= 1
		if busy == 0:
			step = IDLE
			part = -1
			dirty = true


## A pod or engine under repair loses a part of its own share of thrust, top speed and turning (ShipStats, after the
## pods).
func apply_slow(ship: Ship) -> void:
	if ship.parts != null and part >= 0 and int((ship.parts.rows[part] as Dictionary)["cls"]) == ShipParts.CLASS_POD:
		var pods := 0
		for row: Dictionary in ship.parts.rows:
			if int(row["cls"]) == ShipParts.CLASS_POD:
				pods += 1
		var f := 1.0 - (1.0 - float(RepairData.SLOW_ENGINE_PCT) / 100.0) / float(pods)
		ship.f_accel *= f
		ship.f_max *= f
		ship.f_turn *= f


## The pace of mount `mi` while its gun is under repair (WeaponMount.mend_work).
func mount_factor(p: ShipSystems, mi: int) -> float:
	if p != null and part >= 0 and mi >= 0 and mi < p.mount_part.size() and p.mount_part[mi] == part:
		return float(RepairData.SLOW_GUN_PCT) / 100.0
	return 1.0
