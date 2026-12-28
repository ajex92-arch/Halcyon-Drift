class_name Parts
extends RefCounted
## WHAT THIS IS: the table of ship parts, stage A of the parts rework: the eight
## ship modules of today written again as eight part rows, with the same ids,
## the same numbers, the same words and the same price and fit rules. Fit (fit.gd)
## reads this table for a ship's guns, stats, boost and price (Parts.price_for), and
## the tests read it; it stands beside the module list, which the shop and hangar
## screens still use, and a check proves the two agree.
##
## HOW IT WORKS: ROWS is a dictionary (a lookup table): part id -> its facts.
## Stats use the same keys as pilot gear (items.gd). The real price scales with
## the hull's size (PRICE_MUL by size class), and a part may need a minimum hull
## size, exactly as the module list does today.
##
## Each part's fields:
##   label         its name for players
##   price         the base price [credits]; the real price is
##                 price_for(): base x PRICE_MUL for the hull's size
##   blurb         what it does, in words for players
##   stats         stat name -> amount (the keys are explained in items.gd)
##   kind          which kind of slot it fits: "utility" (Weapons, Point defense, Sensor Suite),
##                 "engine" (Engines, the Boost Cell), "armour" (Plating), "shield" (Shield
##                 Booster), "reactor" (Capacitor), and for the Standard rows below:
##                 "engine" (the stock drive row, standard), or "reactor",
##                 "shield" or "armour" (the three Standard core rows)
##   size          the slot size it needs, 1 small .. 4 capital (a slot takes a
##                 part of its size or smaller)
##   tonnage       how much of the hull's tonnage it uses [tonnage points]; 0 for
##                 every row for now
##   max           how many of this part one build may carry; 0 = no limit
## Extra fields some parts have:
##   grants_boost  marks the Boost Cell, which gives boost to hulls without
##                 a booster
##   adds_mount    the weapon id of an extra automatic gun it bolts on
##   min_size      the smallest size class it fits (1 = corvettes and up)
##   weapon        the weapon id (weapons.gd) of a gun part (CS4a slice 2b); no code reads it yet
##   mount_types   the mount types a gun part needs (fixed, turret or auto); Fit.validate reads it against the slot's types
##
## WHO USES IT: tests/parts_table_check.gd, which compares every row, price and fit
## answer of the eight module rows with the module list; data/fit.gd, which
## checks and adds up a build, and through it Ship, ShipStats and PilotProfile (guns,
## stats, boost, value); and tests/fit_check.gd. The shop still uses the module list.
## The row "standard" is the stock drive of every hull; it is not in ORDER.
## The rows "standard_reactor", "standard_shield" and "standard_armour" are the stock
## parts of the three core slots of every hull (ships.gd); like "standard" they add nothing, are not
## in ORDER (so the Parts tab has no card for them) and are never for sale (HIDDEN).

## Every part id, in the order the hangar lists them.
const ORDER := ["plating", "engines", "weapons", "shield_booster", "capacitor", "boost_cell", "pd_module", "sensor_suite"]
## The price multiplier by the hull's size class (small, medium, large,
## capital): a part costs 1.6x on a corvette and 4x on a capital ship.
const PRICE_MUL := [1.0, 1.6, 2.5, 4.0]

## Every part: part id -> its facts (the fields are explained above).
const ROWS := {
	"plating": {"label": "Plating", "price": 120.0, "blurb": "+25% hull, -8% acceleration.", "stats": {"hull_pct": 0.25, "accel_pct": -0.08}, "kind": "armour", "size": 1, "tonnage": 0, "max": 0},
	"engines": {"label": "Engines", "price": 130.0, "blurb": "+10% top speed, +8% acceleration.", "stats": {"speed_pct": 0.10, "accel_pct": 0.08}, "kind": "engine", "size": 1, "tonnage": 0, "max": 0},
	"weapons": {"label": "Weapons", "price": 150.0, "blurb": "+18% weapon damage.", "stats": {"damage_pct": 0.18}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0},
	"shield_booster": {"label": "Shield Booster", "price": 140.0, "blurb": "+25% shields, +15% shield regeneration.", "stats": {"shield_pct": 0.25, "shield_regen_pct": 0.15}, "kind": "shield", "size": 1, "tonnage": 0, "max": 0},
	"capacitor": {"label": "Capacitor", "price": 110.0, "blurb": "+40% energy pool, +20% energy recharge.", "stats": {"energy_pct": 0.40, "energy_regen_pct": 0.20}, "kind": "reactor", "size": 1, "tonnage": 0, "max": 0},
	"boost_cell": {"label": "Boost Cell", "price": 110.0, "blurb": "Adds boost (Shift) to ships without it; ships that have it boost harder and longer.", "stats": {"boost_pct": 0.25}, "kind": "engine", "size": 1, "tonnage": 0, "max": 0, "grants_boost": true},
	"pd_module": {"label": "Point defense", "price": 200.0, "blurb": "Adds an automatic point-defense gun. Corvettes and larger only.", "stats": {}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0, "adds_mount": "pd_gun", "min_size": 1},
	"sensor_suite": {"label": "Sensor Suite", "price": 100.0, "blurb": "+25% vision range.", "stats": {"vision_pct": 0.25}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0},
	"interceptor_drive": {"label": "Interceptor drive", "price": 130.0, "blurb": "+12% top speed and acceleration, -10% turn rate.", "stats": {"speed_pct": 0.12, "accel_pct": 0.12, "turn_pct": -0.10}, "kind": "engine", "size": 1, "tonnage": 0, "max": 0},
	"vector_drive": {"label": "Vector drive", "price": 130.0, "blurb": "+15% turn rate and drift, -10% top speed.", "stats": {"turn_pct": 0.15, "drift_pct": 0.15, "speed_pct": -0.10}, "kind": "engine", "size": 1, "tonnage": 0, "max": 0},
	"deep_cells": {"label": "Deep cells", "price": 110.0, "blurb": "+40% energy pool, -15% energy recharge.", "stats": {"energy_pct": 0.40, "energy_regen_pct": -0.15}, "kind": "reactor", "size": 1, "tonnage": 0, "max": 0},
	"hot_core": {"label": "Hot core", "price": 110.0, "blurb": "+30% energy recharge, -20% energy pool.", "stats": {"energy_regen_pct": 0.30, "energy_pct": -0.20}, "kind": "reactor", "size": 1, "tonnage": 0, "max": 0},
	"bulwark_shield": {"label": "Bulwark", "price": 140.0, "blurb": "+30% shields, -20% shield regeneration, shields start refilling 1 second later.", "stats": {"shield_pct": 0.30, "shield_regen_pct": -0.20, "shield_delay": 1.0}, "kind": "shield", "size": 1, "tonnage": 0, "max": 0},
	"rapid_shield": {"label": "Rapid", "price": 140.0, "blurb": "Shields start refilling 2 seconds sooner, -20% shields.", "stats": {"shield_delay": -2.0, "shield_pct": -0.20}, "kind": "shield", "size": 1, "tonnage": 0, "max": 0},
	"heavy_plating": {"label": "Heavy plating", "price": 120.0, "blurb": "+25% hull, -8% acceleration and turn rate.", "stats": {"hull_pct": 0.25, "accel_pct": -0.08, "turn_pct": -0.08}, "kind": "armour", "size": 1, "tonnage": 0, "max": 0},
	"sensor_mast": {"label": "Sensor mast", "price": 100.0, "blurb": "+1,600 vision range.", "stats": {"vision_add": 1600.0}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0},
	"repair_drone_bay": {"label": "Repair drone bay", "price": 150.0, "blurb": "Carries 2 repair drones.", "stats": {"repair_drones": 2.0}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0},
	"command_array": {"label": "Command array", "price": 150.0, "blurb": "Nearby allies get +6% turning, +6% damage and +8% reach.", "stats": {"aura": 1.0}, "kind": "utility", "size": 1, "tonnage": 0, "max": 0},
	"gun_pulse": {"label": "Pulse gun", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 1, "tonnage": 0, "max": 0, "weapon": "scout_gun", "mount_types": ["fixed"]},
	"gun_autocannon": {"label": "Autocannon", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 1, "tonnage": 0, "max": 0, "weapon": "fighter_cannon", "mount_types": ["fixed"]},
	"gun_pd": {"label": "PD gun", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 1, "tonnage": 0, "max": 0, "weapon": "pd_gun", "mount_types": ["auto"]},
	"gun_tail": {"label": "Tail turret", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 1, "tonnage": 0, "max": 0, "weapon": "tail_gun", "mount_types": ["auto"]},
	"gun_bolt": {"label": "Bolt", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 2, "tonnage": 0, "max": 0, "weapon": "lance_beam", "mount_types": ["fixed"]},
	"gun_light_turret": {"label": "Light turret", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 2, "tonnage": 0, "max": 0, "weapon": "light_turret", "mount_types": ["turret"]},
	"gun_flak": {"label": "Flak", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 2, "tonnage": 0, "max": 0, "weapon": "flak_battery", "mount_types": ["turret"]},
	"gun_ion_cannon": {"label": "Ion cannon", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 3, "tonnage": 0, "max": 0, "weapon": "ion_cannon", "mount_types": ["fixed"]},
	"gun_heavy_cannon": {"label": "Heavy cannon", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 3, "tonnage": 0, "max": 0, "weapon": "heavy_cannon", "mount_types": ["turret"]},
	"gun_ion_turret": {"label": "Ion turret", "price": 0.0, "blurb": "", "stats": {}, "kind": "gun", "size": 4, "tonnage": 0, "max": 0, "weapon": "ion_turret", "mount_types": ["turret"]},
	"standard": {"label": "Standard", "price": 0.0, "blurb": "", "stats": {}, "kind": "engine", "size": 1, "tonnage": 0, "max": 0},
	"standard_reactor": {"label": "Standard", "price": 0.0, "blurb": "", "stats": {}, "kind": "reactor", "size": 1, "tonnage": 0, "max": 0},
	"standard_shield": {"label": "Standard", "price": 0.0, "blurb": "", "stats": {}, "kind": "shield", "size": 1, "tonnage": 0, "max": 0},
	"standard_armour": {"label": "Standard", "price": 0.0, "blurb": "", "stats": {}, "kind": "armour", "size": 1, "tonnage": 0, "max": 0},
}


## What part `id` costs on hull `hull_id`, in credits: the base price
## times PRICE_MUL for the hull's size, rounded down to a whole number.
## For example Plating on a Destroyer: 120 x 4.0 = 480.
static func price_for(id: String, hull_id: String) -> float:
	var size := Ships.size_of(hull_id)
	return floorf(float(ROWS[id]["price"]) * float(PRICE_MUL[size]))


## "" when the part fits this hull, else the reason.
## (The only rule today: the hull must be at least the part's min_size.)
static func fit_blocker(id: String, hull_id: String) -> String:
	var def: Dictionary = ROWS[id]
	if Ships.size_of(hull_id) < int(def.get("min_size", 0)):
		return "Corvettes and larger only"
	return ""


## The seven old percent parts that are shown dimmed ("Being redesigned") and
## cannot be bought, by anyone, until the new parts replace them. A typed list on
## purpose, not a "has a percent" rule: later parts may carry percents. The
## Point defense part is not in it. A part of these seven that a ship already carries
## is kept and can be sold; it cannot be bought back.
const RETURNING := ["plating", "engines", "weapons", "shield_booster", "capacitor", "boost_cell", "sensor_suite"]
## The note on a dimmed part's card in the hangar's Parts tab.
const RETURNING_NOTE := "Being redesigned"
## What the shop answers when a dimmed part is asked for (a toast): the same words.
const RETURNING_REFUSAL := "Being redesigned"

## The four Standard rows: stock parts that are never sold and never get a card
## until a later stage puts them on sale. for_sale() is false for them.
const HIDDEN := ["standard", "standard_reactor", "standard_shield", "standard_armour"]

## The twenty rows built ahead of their sale (CS4a, slices 1, 2a and 2b: the two engine rows, the five stat parts, the three utility parts and the ten gun parts): in ROWS, so a build can fit them and a check can read them, but not in
## ORDER (no card on the Parts tab) and never for sale, to a person or a computer pilot, until a later slice puts them on sale behind
## its own switch. for_sale() is false for them.
const UNSOLD := ["interceptor_drive", "vector_drive", "deep_cells", "hot_core", "bulwark_shield", "rapid_shield", "heavy_plating", "sensor_mast", "repair_drone_bay", "command_array", "gun_pulse", "gun_autocannon", "gun_pd", "gun_tail", "gun_bolt", "gun_light_turret", "gun_flak", "gun_ion_cannon", "gun_heavy_cannon", "gun_ion_turret"]


## True when part `id` can be bought: every part except the seven in RETURNING
## and the four Standard rows in HIDDEN and the twenty rows in UNSOLD.
## The Parts tab, the shop (PilotProfileShop.module_blocker) and the computer
## pilots (PilotShopping.sale_order) all read only this.
static func for_sale(id: String) -> bool:
	if HIDDEN.has(id) or UNSOLD.has(id):
		return false
	return not RETURNING.has(id)
