class_name ShipMeter
extends RefCounted
## WHAT THIS IS: the ship function meter: numbers from 0 to 1 that say how much of a ship still
## works, read from its parts (ShipSystems) and its armour sections. It is pure: it reads a ship
## and writes nothing. With damage_model on, a pilot ship that dies by function (Unit.by_function)
## dies when "function" reads 0, and its hull is the picture of it (Ship.follow_meter()).
##
## HOW IT WORKS:
##   - A working part counts whole, a hurt one half, one that is out nothing (a part that climbs
##     back counts nothing until it is online again).
##   - Mobility: the engine or each pod weighs 4, the booster 1 (MOVE_WEIGHTS).
##   - Firepower: a main gun weighs 4, a light gun 2, the sensor 1 (FIRE_WEIGHTS); a gun named in
##     GUN_WEIGHTS (a tail gun) takes that weight in place of its class weight.
##   - Survival: each armour section that stands (not black) counts, a black one does not; on a
##     small craft the cockpit weighs as much as all its sections together. Shields and the hull
##     number do not count.
##   - "function" is the three readings weighted by the hull's job (JOB_WEIGHTS, in percent), times
##     the healthy crew share (the ship's own ShipCrew; 1 for a ship with none).
##   - A small craft that dies by function is never better than its cockpit's health, and 0 with
##     the cockpit out.
##
## WHO USES IT: the test match's report (tests/lib/fun_probe_meter.gd), the checks, the screens (through
## shown()) and Ship.follow_meter().

## DRAFT NUMBERS (the designer decides): the weights of each hull's job, in percent, as
## [mobility, firepower, survival].
const JOB_WEIGHTS := {
	"scout": [55, 15, 30],
	"fighter": [40, 35, 25],
	"lance": [30, 45, 25],
	"bomber": [25, 50, 25],
	"bomber_light": [40, 40, 20],
	"bomber_heavy": [20, 50, 30],
	"logistics": [30, 15, 55],
	"support": [40, 15, 45],
	"flak": [25, 50, 25],
	"ion": [20, 55, 25],
	"destroyer": [20, 45, 35],
	"battlecruiser": [15, 45, 40],
}
## DRAFT: the weight of a part in Mobility, by class.
const MOVE_WEIGHTS := {ShipParts.CLASS_POD: 4, ShipParts.CLASS_BOOSTER: 1}
## DRAFT: the weight of a part in Firepower, by class.
const FIRE_WEIGHTS := {ShipParts.CLASS_MAIN: 4, ShipParts.CLASS_LIGHT: 2, ShipParts.CLASS_SENSOR: 1}
## The switch asks and the full readings made so far: the checks count them; no game rule reads them.
static var switch_asks := 0
static var reads := 0
## DRAFT: a gun whose weapon is named here weighs this in Firepower, in place of its class weight (the
## bombers' tail guns: a Bomber without its torpedo should not read Firepower 50%).
const GUN_WEIGHTS := {"tail_gun": 1}


## The readings of `ship`: {"mobility", "firepower", "survival", "function"}, each 0..1, or {} for a ship
## with no parts. `crew_share` is the healthy crew share (the ship's own ShipCrew; 1 for a ship with none); it is held between 0 and 1 and scales "function" only.
static func read(ship: Ship, crew_share: float = 1.0) -> Dictionary:
	if ship == null or ship.parts == null:
		return {}
	reads += 1
	var parts: ShipSystems = ship.parts
	var armour: ArmourSections = ship.armour
	var sections := 0
	if armour != null:
		sections = armour.count
	var got := [0, 0, 0]
	var top := [0, 0, 0]
	# What does not change about a ship's parts is worked out once (_plan_of()); a reading is then only sums.
	if parts.meter_rows.is_empty():
		parts.meter_rows = _plan_of(ship, sections)
	var plan := parts.meter_rows
	var hp := parts.hp
	var offline := parts.offline
	for i in hp.size():
		var slot := plan[i * 3]
		if slot < 0:
			continue
		var weight := plan[i * 3 + 1]
		# A working part counts 2, one under half health 1, one that is out (offline) 0, as ShipSystems.state() sorts them.
		if offline[i] == 0:
			got[slot] += weight * (2 if hp[i] * 2 >= plan[i * 3 + 2] else 1)
		top[slot] += weight * 2
	if sections > 0:
		top[2] += 2 * sections
		var left := armour.a_hp
		for s in sections:
			if left[s] > 0:
				got[2] += 2
	var read_of := [0.0, 0.0, 0.0]
	for k in 3:
		if int(top[k]) > 0:
			read_of[k] = float(got[k]) / float(top[k])
	crew_share = clampf(crew_share, 0.0, 1.0)
	# A crewed ship's healthy crew share scales the whole meter (null with damage_model off).
	if ship.air_crew != null:
		crew_share *= ship.air_crew.share()
	var job: Array = JOB_WEIGHTS[ship.hull_id]
	var whole := 0.0
	for k in 3:
		whole += float(job[k]) * float(read_of[k])
	var share := whole / 100.0 * crew_share
	# A small craft that dies by function: never better than its cockpit, 0 when it is out.
	if ship.by_function and ship.air_crew == null and parts.cockpit >= 0:
		var c := parts.cockpit
		share = minf(share, 0.0 if parts.offline[c] != 0 else float(parts.hp[c]) / float(int((parts.rows[c] as Dictionary)["hp_max"])))
	return {"mobility": read_of[0], "firepower": read_of[1], "survival": read_of[2], "function": share}


## ShipSystems.meter_rows for `ship`, whose armour has `sections` sections: what each part weighs, and in which reading.
static func _plan_of(ship: Ship, sections: int) -> PackedInt32Array:
	var parts: ShipSystems = ship.parts
	var hull_mounts: Array = Ships.get_def(ship.hull_id)["mounts"]
	var out := PackedInt32Array()
	for i in parts.count():
		var row: Dictionary = parts.rows[i]
		var cls := int(row["cls"])
		var slot := -1
		var weight := 0
		if MOVE_WEIGHTS.has(cls):
			slot = 0
			weight = int(MOVE_WEIGHTS[cls])
		elif FIRE_WEIGHTS.has(cls):
			slot = 1
			weight = int(FIRE_WEIGHTS[cls])
			# A gun named in GUN_WEIGHTS (a tail gun) takes that weight; the part row's "mount" is the index
			# in the hull row's mounts, -1 for a part that is no gun.
			var mi := int(row["mount"])
			if mi >= 0 and mi < hull_mounts.size():
				weight = int(GUN_WEIGHTS.get(String((hull_mounts[mi] as Dictionary)["w"]), weight))
		elif cls == ShipParts.CLASS_COCKPIT:
			# The cockpit weighs as much as all the armour sections together.
			slot = 2
			weight = sections
		out.append_array(PackedInt32Array([slot, weight, int(row["hp_max"])]))
	return out


## True when the screens show a meter for `ship` (it has parts and the damage model is on for its team): one switch ask,
## no reading.
static func on_for(ship: Ship) -> bool:
	if ship == null or not is_instance_valid(ship) or ship.parts == null:
		return false
	switch_asks += 1
	return Game.variant_for(ship.team, "damage_model") == "on"


## The readings the screens show for `ship`: {} unless the damage model is on for the ship's team, else read() of it. Every screen asks
## here and never read(): with the switch off the four big hulls still have parts, and no screen may change then.
## The crew's share is multiplied in inside read(): pass no share here.
static func shown(ship: Ship) -> Dictionary:
	return read(ship) if on_for(ship) else {}


## Reading `v` (0..1) as the whole percent a screen shows: 100 only when whole, 0 only when nothing is left.
static func pct(v: float) -> int:
	if v <= 0.0:
		return 0
	if v >= 1.0:
		return 100
	return clampi(roundi(v * 100.0), 1, 99)
