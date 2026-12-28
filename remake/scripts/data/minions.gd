class_name Minions
extends RefCounted
## WHAT THIS IS: the numbers for the lane minions. Lane minions. DESIGN.md
## A8. Low-skill bots that spawn at the mothership in waves and push down
## each lane. (A "minion" is a small computer-flown ship; it is not a
## pilot.)
##
## HOW IT WORKS: TYPES holds the three minion types. WAVES says which
## minions make up the wave of each lane (the top and bottom lanes get a
## small wave, the middle lane a bigger one; wave_for() hands one out), and
## FIRST_WAVE and WAVE_INTERVAL say when the waves leave. Minions get a
## little tougher as the match goes on (scaling()). The waves never stop and
## nothing buys minions: buy_cost and CONTROL_CAP are left over from the old
## Fleet Command Module and nothing reads them.
##
## WHO USES IT: MinionDirector sends the waves; Minion reads its type's numbers;
## WorldSpawner applies scaling(); Economy pays the bounty.

## The minion types: type id -> its facts. The ids "fighter", "bomber" and
## "corvette" are keys used all over the game and never change; the labels
## are the names players see: Snub-Fighter, Torpedo Skiff and Patrol Leader
## (weaker versions of the pilots' Fighter, Bomber and corvettes). Fields:
##   label      the name players see
##   size       size class (0 small, 1 medium; see Rules.SIZE_*)
##   hull       hit points
##   shield     shield points: one shared pool (no zones). After 4 s
##              without a hit it refills by a tenth of this number per
##              second
##   speed      top speed [world units per second]; on the lane the whole
##              wave moves at FORMATION_SPEED instead, if that is slower. It is
##              the table speed: a minion flies at it times its pace (below)
##   accel      how fast it can change its velocity [world units per second, per
##              second]. A minion only uses ALONG_ACCEL_MUL of it to speed up or
##              slow down and SIDE_ACCEL_MUL of it to bend its path (see
##              MinionFlight.steer). Also the table number, times the pace
##   pace       (optional) the share of its speed and accel the type flies with.
##              Without it a small craft (size 0) flies at Rules.SMALL_CRAFT_PACE
##              and a bigger one at 1.0 (Rules.craft_pace()); with it, this
##              number is used instead. The Light Bomber has 1.0 so it keeps up
##              with its wave (see pace())
##   turn       how fast it swings its nose [radians per second]
##   radius     size, a circle [world units]
##   vision     how far it sees [world units]
##   aggro      enemies this close [world units] make it stop and fight
##   weapons    its guns (weapon ids from weapons.gd)
##   bounty     credits for the enemy pilot who makes the killing blow
##              (grows over the match: Rules.MINION_BOUNTY_GROWTH)
##   aim_error  `aim_error` is the random aiming error (radians) that makes
##              them low skill. (Each aim lands up to this much x the
##              distance away from the target; bigger = worse aim.)
##   buy_cost   the old Fleet Command price [credits]; nothing reads it now
## Hull, shield and damage are multiplied by scaling() (and by the team's
## Reinforced Waves research) when a minion is made.
const TYPES := {
	"fighter": {"label": "Snub-Fighter", "size": 0, "hull": 55.0, "shield": 30.0, "speed": 480.0, "accel": 500.0,
		"turn": 2.4, "radius": 10.0, "vision": 1100.0, "aggro": 1000.0, "weapons": ["m_bolt"], "bounty": 14.0,
		"aim_error": 0.035, "buy_cost": 35.0},
	"bomber": {"label": "Torpedo Skiff", "size": 0, "hull": 85.0, "shield": 30.0, "speed": 380.0, "accel": 320.0, "pace": 1.0,
		"turn": 1.28, "radius": 15.0, "vision": 1100.0, "aggro": 1200.0, "weapons": ["m_torp"], "bounty": 18.0,
		"aim_error": 0.02, "buy_cost": 50.0},
	"corvette": {"label": "Patrol Leader", "size": 1, "hull": 480.0, "shield": 160.0, "speed": 340.0, "accel": 220.0,
		"turn": 0.8, "radius": 40.0, "vision": 1300.0, "aggro": 1350.0, "weapons": ["m_cannon", "m_pd"], "bounty": 45.0,
		"aim_error": 0.015, "buy_cost": 140.0},
}
## Lane travel pace: the wave moves together at the Patrol Leader's speed
## (every lane's wave has one). (World units per second. A minion walking its
## lane never goes faster than this, so the faster Snub-Fighters stay with
## the Patrol Leader.)
const FORMATION_SPEED := 330.0
## How much of its "accel" a minion may use to speed up or slow down: the change
## of its velocity along its direction of travel in one step is at most this
## share (0.9 = 90%) of accel x the step length. See MinionFlight.steer.
const ALONG_ACCEL_MUL := 0.9
## How much of its "accel" a minion may use to bend its path: the change of its
## velocity at a right angle to its direction of travel in one step is at most
## this share (0.8 = 80%) of accel x the step length. A change that is partly
## along and partly sideways is held to the ellipse between the two limits, so
## no mix of the two is ever more than the full accel. See MinionFlight.steer.
const SIDE_ACCEL_MUL := 0.8
## A minion moving faster than this (world units per second) has a direction of
## travel: it faces the way it flies, and a change of its velocity is split
## into along and sideways. At or below it the whole change counts as along.
const MIN_HEADING_SPEED := 10.0

## The wave of the top and the bottom lane, in launch order (first listed
## leaves first): 1 Patrol Leader ("corvette"), 3 Snub-Fighters ("fighter")
## and 1 Light Bomber ("bomber"), 5 ships.
const OUTER_WAVE := ["corvette", "fighter", "fighter", "fighter", "bomber"]
## The wave of the middle lane, in launch order: 2 Patrol Leaders, 5
## Snub-Fighters and 4 Light Bombers, 11 ships.
const MID_WAVE := ["corvette", "corvette", "fighter", "fighter", "fighter", "fighter", "fighter", "bomber", "bomber", "bomber", "bomber"]
## Every lane's free wave: lane id (MapLayout.LANE_ORDER) -> its minion types
## in launch order. A team sends 21 minions a wave (5 + 11 + 5). Read it
## through wave_for().
const WAVES := {"top": OUTER_WAVE, "mid": MID_WAVE, "bot": OUTER_WAVE}
## Match time (seconds) when the first free wave leaves: 45 s = 0:45.
const FIRST_WAVE := 45.0
## Seconds between free waves after the first.
const WAVE_INTERVAL := 35.0
## Hull and damage growth per 5 minutes of match time.
## (0.07 = +7% for every full 5 minutes; it also grows their shield.)
const SCALING_PER_5MIN := 0.07
## The old Fleet Command limit on bought minions. Nothing reads it now (the fleet limit
## is RtsHulls.CAP_IN_FORCE); it stays so the fleet_cap rule variant still loads.
const CONTROL_CAP := 30


## The minion types of lane `lane`'s free wave, in launch order, as a new
## list the caller may add to (MinionDirector appends the Escort Wing
## Patrol Leaders). The top and bottom lanes get OUTER_WAVE, the middle lane
## MID_WAVE; a lane id that is not in WAVES gets OUTER_WAVE.
static func wave_for(lane: String) -> Array:
	return (WAVES.get(lane, OUTER_WAVE) as Array).duplicate()


## The old limit on bought minions: CONTROL_CAP (30), unless the fleet_cap variant
## tuned it (FleetCapFeature sets the tuned number "fleet_cap"). Nothing asks
## for it now; it stays so the variant loads.
static func control_cap() -> int:
	return int(Rules.tune("fleet_cap", CONTROL_CAP))


## How much tougher minions made at match time `match_time` (seconds) are:
## 1.0 at the start, then +0.07 for every full 5 minutes (300 s). For
## example 1.14 at 10:00. WorldSpawner multiplies new minions by it.
static func scaling(match_time: float) -> float:
	return 1.0 + SCALING_PER_5MIN * floorf(match_time / 300.0)


## The pace a minion of type `type_id` flies at: the share of its table speed
## and accel it uses. The type's own "pace" field when it has one (the Light
## Bomber: 1.0), else Rules.craft_pace() of its size class (0.8 for the
## Snub-Fighter, 1.0 for the Patrol Leader). Minion.setup multiplies by it.
static func pace(type_id: String) -> float:
	var row: Dictionary = TYPES[type_id]
	if row.has("pace"):
		return float(row["pace"])
	return Rules.craft_pace(int(row["size"]))
