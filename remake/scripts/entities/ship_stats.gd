class_name ShipStats
extends RefCounted
## WHAT THIS IS: the "calculator" of a pilot ship (a part of Ship, kept in
## its own file). It works out the ship's real numbers right now: top speed,
## engine push, turning, boost, rate of fire, damage, reach, hull, shields,
## battery and vision.
##
## HOW IT WORKS: this is a "static library": it keeps no memory of its own.
## recompute() is handed the ship and writes the results into the ship's
## own variables (f_max, f_accel, fire_mult, hull_max, ...). It starts from
## the hull's base numbers (Ships.HULLS, the ship's `def`, and its row of the
## handling table, Handling.TABLE, for the flight numbers) and multiplies in,
## in this order:
##   1. the pilot's gear and the fitted modules, added up in a StatBlock
##      (percent bonuses are fractions: 0.10 means +10%);
##   2. the team's tech upgrades for this size of ship (drive: +8% top speed
##      and +6% engine push per level; armour: +15% hull per level), and for
##      a small craft its pace (Rules.SMALL_CRAFT_PACE, 0.8: top speed and the
##      main, reverse and side pushes 20% lower);
##   3. the energy routing setting (EnergyPool.m());
##   4. buffs: ace (Rules.ACE_SPEED, Rules.ACE_DAMAGE), standing in the
##      team's waypoint (Rules.WAYPOINT_*), a friendly Support ship's aura
##      (+6% turning, +6% damage, +8% reach), being EMP'd (engines at 35%,
##      no boost), and the hull's special while it is active.
## When the hull, shield or battery size changes, the ship keeps the same
## fraction it had (half full stays half full).
##
## WHO USES IT: only Ship.recompute_stats(), which forwards here. Ship runs
## it at launch (with a full repair), every 0.25 s, and on the next tick
## whenever `stats_dirty` is set (gear or module changes, ace, auras, EMP,
## routing changes, specials starting or ending).
##
## THE CAPITAL HANDLING TEST SWITCH: with rule variant capital_handling on (a
## test lever, off by default; the start screen has a button for it), step 3 ends
## by multiplying the main engine push (f_accel) of a size class 3 hull by
## CAPITAL_ACCEL, and its side push (f_strafe), turn rate (f_turn) and kick cap
## (f_kick_cap) by CAPITAL_SIDE. Everything after it (EMP, pods) multiplies on top.

## The switch's factor on a capital ship's main engine push.
const CAPITAL_ACCEL := 1.30
## The switch's factor on a capital ship's side push, turn rate and kick cap.
const CAPITAL_SIDE := 1.10


## Work out the armour points the pilot's gear adds to `ship`'s sections (one
## ArmourSections.gear_a per gear item with a hull resist, added up) and hand them to the
## sections, so a bought or lost item changes the armour value at once (the pool and the
## sections' armour do not move). A ship with no sections, or no gear, adds 0.
static func apply_gear_armour(ship: Ship) -> void:
	if ship.armour == null:
		return
	var points := 0
	if ship.profile != null:
		for g: float in ship.profile.gear_resists():
			points += ArmourSections.gear_a(ship.armour.armour_base, g)
	ship.armour.set_gear(points)


## Rebuild all of `ship`'s worked-out numbers (see HOW IT WORKS). With
## `full_heal`, also fill the hull, shields and battery to the top (used at
## launch).
static func recompute(ship: Ship, full_heal: bool) -> void:
	# The ship's objects we use a lot (these are shared, not copies).
	var stats := ship.stats
	var energy := ship.energy
	var shields := ship.shields
	var def := ship.def
	ship.stats_dirty = false
	ship.stats_t = 0.25

	# Step 1: add up the pilot's gear and the fitted modules.
	stats.clear()
	if ship.profile != null:
		stats.add_dict(ship.profile.gear_stats().v)
	# A ship with no modules has no parts: no fitting record is built. With modules it is built once, and its parts are
	# walked once, for the sums and for the Boost Cell (step 4).
	var boost_cell := false
	if not ship.modules.is_empty():
		boost_cell = Fit.add_stats(stats, ship.fit_build())
	ship.has_escorts = def.has("repair_drones") or stats.g("repair_drones") > 0.0

	# Step 2: the team's tech levels for our size ("small", "medium",
	# "large" or "capital"), and whether we sit in the team's waypoint.
	var t: TeamState = ship.world.teams[ship.team] if ship.world != null else null
	var tier: String = Tech.TIERS[ship.size_class]
	var drive := t.drive_level(tier) if t != null else 0
	var armor := t.armor_level(tier) if t != null else 0
	var thrust := energy.m("thrust")
	# The small craft fly at Rules.SMALL_CRAFT_PACE of their table top speed and
	# pushes (1.0 for every bigger ship). It sits inside both multipliers, so gear,
	# Fighter Drive and the buffs below still multiply on top of it.
	var pace := Rules.craft_pace(ship.size_class)
	var speed_mul := stats.mul("speed_pct") * (1.0 + 0.08 * drive) * thrust * pace
	var accel_mul := stats.mul("accel_pct") * (1.0 + 0.06 * drive) * thrust * pace
	var turn_mul := stats.mul("turn_pct") * energy.m("turn")
	var in_wp := t != null and t.in_waypoint(ship.global_position)
	if ship.ace_t > 0.0:
		speed_mul *= Rules.ACE_SPEED
	if in_wp:
		speed_mul *= Rules.WAYPOINT_SPEED
	if ship.support_t > 0.0:
		turn_mul *= 1.06

	# Step 3: flight numbers, from the hull's row of the handling table.
	# (Strafe uses its own gear bonus instead of the engine-push one, so we
	# divide that one back out.)
	var h := Handling.row(ship.hull_id)
	ship.f_max = float(h["max"]) * speed_mul
	ship.f_accel = float(h["accel"]) * accel_mul
	ship.f_reverse = float(h["reverse"]) * accel_mul
	ship.f_strafe = float(h["strafe"]) * stats.mul("strafe_pct") * accel_mul / stats.mul("accel_pct")
	ship.f_turn = float(h["turn"]) * turn_mul
	ship.f_bleed = float(h["turn_bleed"])
	ship.f_turn_cost = float(h.get("turn_cost", 0.0))
	ship.f_turn_free = float(h.get("turn_free", 1.0))
	ship.f_assist = float(h["assist"])
	ship.f_cap_rate = float(h["cap_rate"])
	ship.f_spool = float(h["spool"])
	# A hull with a "line" entry flies as a ship of the line when the build
	# says so: the reverse and side thrusters are shares of the main engine's
	# push, and the engines swivel (ShipLineFlight).
	ship.f_line = h.has("line") and Rules.big_hull_flight()
	if ship.f_line:
		var line: Dictionary = h["line"]
		var length := float(def["length"])
		ship.f_reverse = ship.f_accel * float(line["reverse_share"])
		ship.f_strafe = ship.f_accel * float(line["strafe_share"]) * stats.mul("strafe_pct") / stats.mul("accel_pct")
		ship.f_swivel_max = float(line["swivel_max"])
		ship.f_brake_split = float(line["brake_split"])
		ship.f_kick_cap = float(line["kick_cap"])
		ship.f_swivel_rate = float(line["swivel_rate"])
		ship.f_eng_arm = float(line["engine_arm"]) * length
		ship.f_side_arm = float(line["side_arm"]) * length
		ship.f_gyr2 = pow(float(line["gyration"]) * length, 2.0)
		ship.f_trim = float(line["trim"])
	# The capital handling test switch (rule variant capital_handling, off in
	# every normal match): a size class 3 hull (the Destroyer and the
	# Battlecruiser), for both teams, gets stronger main engines, side thrust,
	# turning and kick cap. Reverse thrust and top speed stay as they are. It sits
	# here, before the EMP factor and the pods, so those multiply on top of it.
	if ship.size_class == Rules.SIZE_CAPITAL:
		var capital_switch := Game.variant("capital_handling")
		if capital_switch != "" and capital_switch != "off":
			ship.f_accel *= CAPITAL_ACCEL
			ship.f_strafe *= CAPITAL_SIDE
			ship.f_turn *= CAPITAL_SIDE
			if ship.f_line:
				ship.f_kick_cap *= CAPITAL_SIDE

	# Step 4: boost. Hulls built with a booster use their own numbers; any
	# other hull can boost only with a Boost Cell module, which gives
	# 1.4x push (more with boost gear) and up to 12% over top speed.
	var has_boost := bool(h["has_boost"])
	ship.can_boost = (has_boost or boost_cell) and ship.emp_t <= 0.0
	var boost_pct := stats.g("boost_pct")
	ship.f_boost_mul = float(h["boost_mul"]) * (1.0 + 0.5 * boost_pct) if has_boost else 1.0 + 0.4 * (1.0 + boost_pct)
	ship.f_boost_cap = float(h["boost_cap"]) if has_boost else 1.12
	ship.f_boost_drain = float(h["boost_drain"]) * energy.m("boost_cost") / (1.0 + boost_pct)
	# An EMP leaves the engines at 35%.
	if ship.emp_t > 0.0:
		ship.f_accel *= 0.35
		ship.f_reverse *= 0.35
		ship.f_strafe *= 0.35
	# The main push before the pods, for the thin crew's floor below.
	var pods_in := ship.f_accel
	# The engine pods (big hulls with parts): their state sets the main push, the top speed and the
	# turning (reverse and the side thrusters are not pods and keep their numbers).
	if ship.parts != null:
		ship.parts.apply_pods(ship)
		# Field repair: a pod or engine a drone is mending works a little slower.
		if ship.repair != null:
			ship.repair.apply_slow(ship)
	# A thin crew: main thrust, braking, side thrust and turning all do less work; top speed stays. Crew and broken pods
	# together never take the main push under MAIN_FLOOR of what it was (an EMP, already counted, multiplies through).
	if ship.air_crew != null:
		var work := ship.air_crew.work_factor()
		if work < 1.0:
			ship.f_accel = maxf(ship.f_accel * work, pods_in * CrewData.MAIN_FLOOR)
			ship.f_reverse *= work
			ship.f_strafe *= work
			ship.f_turn *= work
			if ship.f_line:
				ship.f_kick_cap *= work
	# The strongest braking: the reverse thrusters, and for a ship of the line
	# the main engines swung right round to push back as well, which takes a
	# while (the AI plans its stops with both numbers).
	ship.f_brake = ship.f_reverse
	ship.f_brake_lag = 0.0
	if ship.f_line:
		ship.f_brake = ShipLineFlight.brake_accel(ship)
		ship.f_brake_lag = ship.f_swivel_max / ship.f_swivel_rate
		if ship.f_brake_split > 0.0:
			ship.f_brake_lag = ShipLineFlight.toe_target(ship) / ship.f_swivel_rate

	# Step 5: guns. Buffs, then the specials that boost them while active:
	# Overcharge (Destroyer) double fire
	# rate (it runs after the 1 s warning). The Broadside's +50% fire rate is not
	# here: it is for the charged side only, so Ship._weapons() hands it to those guns.
	ship.fire_mult = energy.m("fire") * stats.mul("fire_rate_pct")
	ship.dmg_mult = stats.mul("damage_pct")
	if ship.ace_t > 0.0:
		ship.dmg_mult *= Rules.ACE_DAMAGE
	if ship.support_t > 0.0:
		ship.dmg_mult *= 1.06
	ship.range_mult = 1.0 + (t.team_range if t != null else 0.0) + (0.08 if ship.support_t > 0.0 else 0.0)
	if (ship.special_t > 0.0 and String(ship.def.get("special", "")) == "overcharge"):
		ship.fire_mult *= 2.0

	# Step 6: shield refill, crash armour and how well we take repairs.
	ship.regen_mult = energy.m("regen") * stats.mul("shield_regen_pct") * (Rules.WAYPOINT_SHIELD_REGEN if in_wp else 1.0)
	ship.shield_delay_bonus = stats.g("shield_delay")
	ship.collision_resist = clampf(stats.g("collision_resist"), 0.0, 0.9)
	ship.repair_recv = stats.mul("repair_recv_pct")

	# Step 7: defence pools. A bigger or smaller hull keeps the same
	# fraction of hull points; armour resist is capped at 0.75.
	var new_hull_max := float(def["hull"]) * stats.mul("hull_pct") * (1.0 + 0.15 * armor)
	# Fleet Doctrine (DoctrineFeature): +2% max hull and +3% shield refill
	# per finished level; nothing at level 0.
	if t != null and t.doctrine_level > 0:
		new_hull_max *= 1.0 + DoctrineFeature.HULL_PER_LEVEL * float(t.doctrine_level)
		ship.regen_mult *= 1.0 + DoctrineFeature.REGEN_PER_LEVEL * float(t.doctrine_level)
	if absf(new_hull_max - ship.hull_max) > 0.01:
		var frac := ship.hull / ship.hull_max if ship.hull_max > 0.0 else 1.0
		ship.hull_max = new_hull_max
		ship.hull = ship.hull_max * frac
		# The armour pool follows the hull: all the sections together stay 60% of
		# hull_max, and each section keeps its share of armour (a black one stays black).
		if ship.armour != null:
			ship.armour.resize_pool(ship.hull_max)
	if full_heal:
		ship.hull = ship.hull_max
	# A hull with armour sections takes its gear's resist as armour points (below) and
	# not as a cut after the armour; any other hull keeps the cut.
	if def.has("sections"):
		ship.hull_resist = clampf(float(def["hull_resist"]), 0.0, 0.75)
	else:
		ship.hull_resist = clampf(float(def["hull_resist"]) + stats.g("hull_resist"), 0.0, 0.75)
	apply_gear_armour(ship)
	# Shields and battery: resize only when the size really changed.
	var new_shield := float(def["shield"]) * stats.mul("shield_pct")
	if absf(new_shield - shields.max_total) > 0.01:
		shields.set_max(new_shield)
	shields.resist = clampf(float(def["shield_resist"]) + stats.g("shield_resist"), 0.0, 0.75)
	var new_energy := float(def["energy"]) * stats.mul("energy_pct")
	if absf(new_energy - energy.max_value) > 0.01:
		energy.set_max(new_energy)
	energy.regen = float(def["energy_regen"]) * stats.mul("energy_regen_pct")

	# Step 8: vision (a fitted part's flat "vision_add", the Sensor mast, comes before the percents; +20% with the team's Advanced Sensors facility, more
	# inside the waypoint).
	var vis := (float(def["vision"]) + stats.g("vision_add")) * stats.mul("vision_pct")
	if t != null and t.facilities.has("sensors"):
		vis *= 1.2
	if in_wp:
		vis *= Rules.WAYPOINT_VISION
	ship.vision_radius = vis

	# Step 9: at launch, top everything up (and the two main engines fly
	# together).
	if full_heal:
		shields.fill()
		energy.value = energy.max_value
		ship.toe = 0.0
		ship.engine_help = false
		ship.swivel_hold_t = 0.0

	# Step 10: feature hook (Lane Slipstream): a ship running in the
	# slipstream gets a higher top speed and no boost. Ship.slip is false
	# unless --variant=slipstream is on.
	if ship.slip:
		WorldSlipstream.apply(ship)
