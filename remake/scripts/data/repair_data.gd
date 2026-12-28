class_name RepairData
extends RefCounted
## WHAT THIS IS: the numbers of field repair (the damage model's third build). DRAFT: the designer decides each one.
## The seconds are one drone's work at full rate; two drones halve them. Lists are by size class: small, medium,
## large, capital. WHO USES IT: ShipRepair, RepairDrone and the check. Only with the rule variant damage_model "on".

## Seconds to seal one breach: a capital's takes 15, a corvette's 8.
const SEAL_S := [8, 8, 12, 15]
## Seconds ONE drone takes to bring one part from nothing to half: long enough that the most drones a ship can have
## still mend slower than one attacker of its own size wears (the table of 2g).
const PART_S := [12, 30, 60, 175]
## Seconds ONE drone takes to rebuild one armour section from nothing: the same rule.
const ARMOUR_S := [10, 15, 23, 50]
## The hull is mended at this percent of today's drone numbers: the same rule.
const HULL_PCT := [45, 18, 18, 22]
## A REPAIR BAY's drone on a ship that no enemy has hit for BAY_CALM_S seconds does this percent of the work (hole, parts,
## armour, hull): a small craft is whole in seconds. Under fire the numbers above hold, so repairs still never beat an
## attacker. No other drone and no other repair gets it (RepairDrone._bay_pct()).
const BAY_CALM_PCT := [1000, 300, 200, 100]
## The seconds after an enemy's hit before BAY_CALM_PCT holds again (Unit.last_enemy_hit_time: a crash, a hit from our own
## side, a hit of 0 points and lost crew do not count).
const BAY_CALM_S := 5
## Armour given back as a breach closes: this percent of the section, but never less than PATCH_MIN_POINTS (and never
## more than the section holds): one light hit does not reopen it.
const PATCH_PCT := 10
const PATCH_MIN_POINTS := 12
## A repair kit's drone works at this percent of the others: about the ratio of today's hull numbers.
const KIT_RATE_PCT := 60
## A pod or engine under repair keeps this percent of ITS OWN share of thrust, top speed and turning (one of two pods:
## half of the loss). Felt, not crippling.
const SLOW_ENGINE_PCT := 85
## A gun under repair: its pace, percent (a longer reload or recharge, never less damage). Felt, not silenced.
const SLOW_GUN_PCT := 75
## Ticks a part still counts as under repair after the last drone work: half a second, so it does not flicker.
const BUSY_TICKS := 30
## True mends a small craft's cockpit under half up to half before its engine (DRAFT: the designer decides). (A cockpit
## that is out kills the craft, and with false it waits for all the armour.) A static var, so that the check can try both.
static var COCKPIT_FIRST := true
## A computer pilot turns to a repair bay for the cockpit alone only under this percent of its health; once on the way it
## stays until the cockpit is at half, where it works again. Two marks, so that the next hit after a trip does not turn
## the ship back to the bay.
static var COCKPIT_BAY_PCT := 40
## The seconds in which a bought capital ship's crew shuts one breach with no drone (DRAFT: the designer decides). It
## never docks, so a hole would else kill it unless a drone comes. 0 = it does not. The test option --ai-set=crew_seal_s
## gives a team another number. Read by SquadronThink, on the squadron's regular turn only.
const CREW_SEAL_S := 60
