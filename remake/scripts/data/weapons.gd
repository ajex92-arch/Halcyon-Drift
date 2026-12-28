class_name Weapons
extends RefCounted
## WHAT THIS IS: the table of every gun and beam in the game, with its
## numbers: how often it fires, how hard it hits, how far it reaches and so
## on. Weapon definitions. Mounted on hulls (ships.gd), minions, turrets,
## monsters and the mothership.
##
## HOW IT WORKS: WEAPONS is a dictionary (a lookup table): weapon id, such
## as "pd_gun" -> its facts. The other data files name these ids (for
## example a hull's "mounts" list in ships.gd). In the game, each gun on a
## unit is a WeaponMount that reads its facts from here. There are two
## sorts of weapon:
##   - Projectile weapons fire "rounds" (small moving shots) that fly
##     straight (or home in) and hit what they touch.
##   - Beams ("beam": true) are rays that hurt the first thing on their
##     line a little every tick (one small step of the game clock).
##
## Fields:
##   label     the weapon's name (for people reading this table; no script
##             reads it at the moment)
##   kind      bolt | lance | torp | flak | pd | shell | ion  (Rules.KIND_IDS)
##             The kind picks the damage-table row (Rules.DAMAGE; not while
##             the damage modifiers are removed) and some behaviour whatever
##             the switch says: flak bursts, torpedoes can be shot down, only
##             bolt/flak/pd rounds shoot them down.
##   rate      shots per second (projectile weapons)
##   dmg       damage per projectile/pellet before the damage table (what
##             the target takes before its shields and resistances, when the
##             damage modifiers are removed)
##   speed     projectile speed (u/s); life seconds; range = speed * life
##             ("u/s" = world units per second; "life" = how many seconds
##             a round flies before it disappears; flak bursts then)
##   spread    random cone (radians); pellets per shot
##             (each round is turned by a random angle between -spread/2
##             and +spread/2, twice that for guns with more than 2
##             pellets; "pellets" = rounds fired at once, like a shotgun;
##             missing = 1)
##   spray_tight, spray_open, spray_wait, spray_settle
##             a gun with "spray_open" has no dice: its first spray_tight
##             shots of a burst leave exactly along the nose, later shots
##             follow the fixed table WeaponMount.SPRAY, and the spray opens
##             to the full spread at shot spray_open. After spray_wait
##             seconds off the trigger it settles back to tight within
##             spray_settle more seconds. For such a gun "spread" is the
##             width the spray opens to. A gun without "spray_open" keeps
##             its dice
##   radius    projectile hit radius (world units; missing = 3)
##   burst     flak burst radius (area damage on proximity / end of life)
##             (world units: full damage within half of it, half damage at
##             the edge; see Combat.area())
##   torp_hp   torpedo hit points (PD/flak/bolts can shoot it down)
##   homing    torpedo turn rate toward its target (rad/s), 0 = straight
##             ("rad/s" = radians per second; a full turn is about 6.28)
##   windup    seconds the trigger must be held until the bar is full (a
##             "torpedo run": the Bomber's torpedo; missing = the gun fires
##             on the trigger). Letting go before the bar is full cancels the
##             run; letting go after launches. See RunGun
##   ready     (runs only) seconds the torpedoes may wait once the bar is full,
##             while the pilot keeps holding; when they run out the torpedoes
##             leave by themselves
##   reload    (runs only) seconds after a launch before a new run may begin;
##             fire-rate gear shortens it. A run gun's "rate" is not used
##   lanes     (runs only) torpedoes a run sends, side by side, all on the same
##             tick (3: one down the middle and one along each edge of the fan)
##   lane_gap  (runs only) world units between two neighbouring muzzles
##   fan_wide, fan_tight, fan_points
##             (runs only) the fan's half-angle in degrees at 0 points of the
##             Bomber's tightness score (wide) and at fan_points (tight), in a
##             straight line between. See RunFan
##   arm       world units a round must fly before it is armed (missing = 0,
##             armed from the start). A torpedo that touches an enemy, a
##             structure or a rock before that is a dud: no damage, no blast.
##             Only the Bomber's torpedo has one
##   pierce    the share of each hit that skips the target's shields and goes
##             straight to the hull, in whole percent (100 = all of it, 0 =
##             the shields soak the hit first; missing = 0). Every weapon
##             has one, set from the PIERCE_* numbers below. It never
##             depends on what is hit. See Unit.take_hit()
##   blast_size, blast_speed, blast_curve
##             only the three torpedoes and the three flak weapons have
##             them: a blast size (world units), a blast speed (world units
##             per second) and which lookup table of BlastScale to use. A
##             target as big as the blast size takes the whole hit; a smaller
##             and faster one takes a share (see BlastScale). Missing = the
##             weapon is not a blast weapon and every target takes the whole
##             hit
##   energy    energy per shot (beams: per second while firing; the Lance's bolt: once, when it leaves)
##             (taken from a pilot ship's battery; minions, turrets,
##             monsters and the mothership shoot for free)
##   turn      turret slew rate (rad/s) for turret/auto mounts
##             (how fast the gun swings round; missing = 3.0)
##   cuts      true = damages asteroids (capital-class guns only)
##   small_bonus  extra multiplier vs SMALL targets
##             (1.25 = +25% damage against size class 0; missing = 1.0;
##             applied only while the damage modifiers are kept)
##   beam      true for beams (an instant line that hurts the first thing on it): dps,
##             range, on (s), off (s), width. The Lance's bolt is a beam too, but it is
##             one committed hit and a recharge, not a stream: it has "recharge" and
##             "delay" (below) and no dps, on or off
##             dps   damage per second while it hits, before the damage
##                   table (and before shields and resistances)
##             range how long the beam is (world units)
##             on    how long one burst lasts (seconds); 0 = it fires for
##                   as long as the trigger is held
##             off   the rest between bursts (seconds)
##             width how thick the beam is drawn (world units; only looks)
##   recharge, delay, strength   the Lance's bolt (a beam with "recharge"): the bolt leaves
##             "delay" seconds after a fresh press of the trigger (counted in whole ticks),
##             along the nose at that moment, and does "dmg" once, before the damage
##             table. Then the gun recharges for "recharge" seconds (fire-rate gear
##             shortens it) and ignores the trigger until then. "energy" is taken once, when
##             the bolt leaves. "strength" is its strength against armour (a beam without
##             it counts half its dps). See WeaponMount, the bolt path
##   prefer    for auto mounts: "torp_small" (PD), "small" (flak), "large"
##             (what an automatic gun shoots first: "torp_small" = enemy
##             torpedoes and small craft, "small" = small craft, "large" =
##             big targets; see WeaponMountTargeting)
##
## WHO USES IT: WeaponMount reads the firing fields (rate, dmg, speed,
## life, spread, pellets, energy, turn and the beam fields) when it aims
## and fires; Projectiles copies radius, burst, torp_hp, homing,
## small_bonus, pierce, the blast numbers and cuts into each round it spawns;
## WeaponMountTargeting reads "prefer" and "speed" (to aim ahead of a
## moving target); Minion and Derelict read a few numbers too. Ships,
## Minions, TurretData, Jungle and Structures name the weapon ids.

# --- shield pierce: how much of a hit skips the shield -----------------------------
# Whole percent of each hit that goes straight to the hull; the rest meets the
# shield zone it hits. Every weapon names one of these in its "pierce" field.

## Beams (the Lance): the shield takes all of it.
const PIERCE_BEAM := 0
## Point defence and flak: small hits and bursts for stopping rounds and strike
## craft; the shield takes all of it.
const PIERCE_BURST := 0
## Ion: it loads the shield and nothing else (see Rules.ION_SHIELD_ONLY), so no
## part of it skips the shield.
const PIERCE_ION := 0
## Light slugs, many small hits a second (the "shield-breakers": pulse guns,
## autocannons, light turrets, minion and monster guns): a tenth skips.
const PIERCE_SLUG_LIGHT := 10
## Middle slugs (the Patrol Leader's cannon, the Dreadnought derelict's gun): a
## fifth skips.
const PIERCE_SLUG_MEDIUM := 20
## Heavy shells, few hits a second but each one hard (the "hull-breakers": the
## Destroyer's and Battlecruiser's heavy cannons, the mothership's cannons): a
## third skips.
const PIERCE_SLUG_HEAVY := 35
## The pilots' torpedo (the Bomber's): all of it skips the shield.
const PIERCE_TORPEDO := 100
## The Light Bomber minion's torpedo and the torpedo turret's: the shield takes
## all of it.
const PIERCE_TORPEDO_SOAKED := 0

## Every weapon: weapon id -> its facts (the fields are explained above).
const WEAPONS := {
	# --- pilot ships ---------------------------------------------------------------
	# scout_gun: Scout. fighter_cannon: Fighter. lance_beam: Lance Fighter.
	# torpedo and tail_gun (its rear gunner): Bomber. light_turret: Logistics and Support Corvettes.
	# flak_battery: Flak Frigate. flak_auto: Destroyer and Battlecruiser.
	# pd_gun: Flak Frigate, Ion Frigate, Destroyer, Battlecruiser and the PD
	# Module. ion_cannon: Ion Frigate (it fires in bursts: 2 s on, 4 s off).
	# heavy_cannon: Destroyer and Battlecruiser. ion_turret: Battlecruiser.
	"scout_gun": {"label": "Pulse gun", "kind": "bolt", "rate": 4.0, "dmg": 4.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1150.0, "life": 0.6, "spread": 0.05, "radius": 2.6, "pellets": 1, "energy": 2.5, "spray_tight": 2, "spray_open": 6, "spray_wait": 0.3, "spray_settle": 0.4},
	"fighter_cannon": {"label": "Twin autocannon", "kind": "bolt", "rate": 6.5, "dmg": 5.5, "pierce": PIERCE_SLUG_LIGHT, "speed": 1200.0, "life": 0.65, "spread": 0.035, "radius": 3.2, "pellets": 1, "energy": 2.0, "small_bonus": 1.25, "spray_tight": 2, "spray_open": 8, "spray_wait": 0.3, "spray_settle": 0.4},
	"lance_beam": {"label": "Lance bolt", "kind": "lance", "beam": true, "dmg": 63.0, "delay": 0.1, "recharge": 1.5, "strength": 17.0, "pierce": PIERCE_BEAM, "range": 800.0, "width": 3.0, "energy": 22.0},
	"torpedo": {"label": "Fusion torpedo", "kind": "torp", "rate": 1.0, "dmg": 100.0, "pierce": PIERCE_TORPEDO, "blast_size": 65, "blast_speed": 400, "blast_curve": 0, "speed": 520.0, "life": 2.3, "spread": 0.0, "radius": 6.0, "pellets": 1, "energy": 15.0, "torp_hp": 20.0, "homing": 0.0, "windup": 1.5, "ready": 1.5, "reload": 1.0, "lanes": 3, "lane_gap": 12.0, "fan_wide": 18.0, "fan_tight": 3.0, "fan_points": 360, "arm": 200.0},
	"tail_gun": {"label": "Tail gun", "kind": "bolt", "rate": 5.0, "dmg": 3.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1300.0, "life": 0.45, "spread": 0.07, "radius": 2.4, "pellets": 1, "energy": 0.0, "turn": 4.0, "prefer": "small"},
	# lancet: Light Bomber. heavy_salvo: Heavy Bomber (both built ahead of their sale, CS5 slice 1; copies of the torpedo row with their own lanes).
	"lancet": {"label": "Lancet", "kind": "torp", "rate": 1.0, "dmg": 90.0, "pierce": PIERCE_TORPEDO, "blast_size": 65, "blast_speed": 400, "blast_curve": 0, "speed": 640.0, "life": 2.0, "spread": 0.0, "radius": 6.0, "pellets": 1, "energy": 12.0, "torp_hp": 16.0, "homing": 0.0, "windup": 0.9, "ready": 1.2, "reload": 1.0, "lanes": 1, "lane_gap": 12.0, "fan_wide": 18.0, "fan_tight": 3.0, "fan_points": 360, "arm": 200.0},
	"heavy_salvo": {"label": "Heavy salvo", "kind": "torp", "rate": 1.0, "dmg": 80.0, "pierce": PIERCE_TORPEDO, "blast_size": 65, "blast_speed": 400, "blast_curve": 0, "speed": 480.0, "life": 2.6, "spread": 0.0, "radius": 6.0, "pellets": 1, "energy": 25.0, "torp_hp": 24.0, "homing": 0.0, "windup": 2.2, "ready": 1.5, "reload": 1.6, "lanes": 5, "lane_gap": 12.0, "fan_wide": 24.0, "fan_tight": 6.0, "fan_points": 360, "arm": 200.0},
	"light_turret": {"label": "Light turret", "kind": "bolt", "rate": 3.0, "dmg": 7.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1050.0, "life": 0.7, "spread": 0.04, "radius": 3.0, "pellets": 1, "energy": 3.0, "turn": 3.0},
	"flak_battery": {"label": "Flak battery", "kind": "flak", "rate": 1.3, "dmg": 8.0, "pierce": PIERCE_BURST, "blast_size": 16, "blast_speed": 600, "blast_curve": 1, "speed": 900.0, "life": 0.8, "spread": 0.22, "radius": 3.4, "pellets": 6, "burst": 75.0, "energy": 6.0, "turn": 1.6},
	"flak_auto": {"label": "Flak mount", "kind": "flak", "rate": 0.9, "dmg": 7.0, "pierce": PIERCE_BURST, "blast_size": 16, "blast_speed": 600, "blast_curve": 1, "speed": 900.0, "life": 0.75, "spread": 0.22, "radius": 3.4, "pellets": 5, "burst": 70.0, "energy": 0.0, "turn": 2.0, "prefer": "small"},
	"pd_gun": {"label": "Point defense", "kind": "pd", "rate": 7.0, "dmg": 3.5, "pierce": PIERCE_BURST, "speed": 1600.0, "life": 0.32, "spread": 0.05, "radius": 2.5, "pellets": 1, "energy": 0.0, "turn": 5.0, "prefer": "torp_small"},
	"ion_cannon": {"label": "Ion cannon", "kind": "ion", "beam": true, "dps": 95.0, "pierce": PIERCE_ION, "range": 1700.0, "on": 2.0, "off": 4.0, "width": 6.0, "energy": 15.0},
	"heavy_cannon": {"label": "Heavy cannon", "kind": "shell", "rate": 0.7, "dmg": 50.0, "pierce": PIERCE_SLUG_HEAVY, "speed": 820.0, "life": 1.829, "spread": 0.015, "radius": 6.0, "pellets": 1, "energy": 8.0, "turn": 0.9, "cuts": true},
	"ion_turret": {"label": "Ion turret", "kind": "ion", "beam": true, "dps": 80.0, "pierce": PIERCE_ION, "range": 1600.0, "on": 2.5, "off": 4.5, "width": 6.0, "energy": 12.0, "turn": 0.8, "cuts": true},

	# --- minions ------------------------------------------------------------------------
	# m_bolt: the Snub-Fighter's gun. m_torp: the Light Bomber's torpedo.
	# m_cannon and m_pd: the Patrol Leader's guns.
	"m_bolt": {"label": "Snub-Fighter gun", "kind": "bolt", "rate": 1.75, "dmg": 12.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1050.0, "life": 0.6, "spread": 0.1, "radius": 2.6, "pellets": 1, "energy": 0.0},
	"m_torp": {"label": "Skiff torpedo", "kind": "torp", "rate": 0.4, "dmg": 28.0, "pierce": PIERCE_TORPEDO_SOAKED, "blast_size": 50, "blast_speed": 300, "blast_curve": 0, "speed": 480.0, "life": 2.2, "spread": 0.02, "radius": 6.0, "pellets": 1, "energy": 0.0, "torp_hp": 12.0},
	"m_cannon": {"label": "Patrol cannon", "kind": "bolt", "rate": 1.0, "dmg": 18.0, "pierce": PIERCE_SLUG_MEDIUM, "speed": 1000.0, "life": 1.25, "spread": 0.03, "radius": 4.0, "pellets": 1, "energy": 0.0, "turn": 1.5},
	"m_pd": {"label": "Patrol PD", "kind": "pd", "rate": 5.0, "dmg": 3.0, "pierce": PIERCE_BURST, "speed": 1600.0, "life": 0.3, "spread": 0.06, "radius": 2.5, "pellets": 1, "energy": 0.0, "turn": 5.0, "prefer": "torp_small"},

	# --- turrets, bays, monsters ------------------------------------------------------------
	# turret_pd_gun: PD turret (its round counts as "strength" 18 against armour, though it
	# does 9 damage: it wears thick armour down). turret_torp: torpedo turret (its torpedoes
	# home in at 0.6 rad/s). bay_pd: a repair bay with Bay Defenses.
	# monster_gun: the derelict monsters. snub_gun: snub fighters.
	"turret_pd_gun": {"label": "PD turret", "kind": "pd", "rate": 6.0, "dmg": 9.0, "strength": 18.0, "pierce": PIERCE_BURST, "speed": 1700.0, "life": 0.9, "spread": 0.03, "radius": 3.0, "pellets": 1, "energy": 0.0, "turn": 3.0, "prefer": "torp_small"},
	"turret_torp": {"label": "Torpedo turret", "kind": "torp", "rate": 0.45, "dmg": 110.0, "pierce": PIERCE_TORPEDO_SOAKED, "blast_size": 65, "blast_speed": 350, "blast_curve": 0, "speed": 560.0, "life": 4.2, "spread": 0.0, "radius": 8.0, "pellets": 1, "energy": 0.0, "torp_hp": 40.0, "homing": 0.6, "turn": 2.0},
	"bay_pd": {"label": "Bay PD", "kind": "pd", "rate": 6.0, "dmg": 4.0, "pierce": PIERCE_BURST, "speed": 1600.0, "life": 0.44, "spread": 0.05, "radius": 2.5, "pellets": 1, "energy": 0.0, "turn": 5.0, "prefer": "torp_small"},
	"monster_gun": {"label": "Derelict gun", "kind": "bolt", "rate": 1.2, "dmg": 6.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1000.0, "life": 0.9, "spread": 0.05, "radius": 3.5, "pellets": 1, "energy": 0.0, "turn": 2.0},
	"snub_gun": {"label": "Snub gun", "kind": "bolt", "rate": 2.5, "dmg": 4.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1050.0, "life": 0.6, "spread": 0.08, "radius": 2.6, "pellets": 1, "energy": 0.0},
	# battleship_gun and dreadnought_gun (fork teamfights_jungle): the big
	# derelicts of the "salvage_core" and "epic" variants (Jungle.CAMPS
	# "battleship" and "dreadnought"). Nothing uses them while those are off.
	"battleship_gun": {"label": "Battleship gun", "kind": "bolt", "rate": 2.0, "dmg": 12.0, "pierce": PIERCE_SLUG_LIGHT, "speed": 1000.0, "life": 1.0, "spread": 0.05, "radius": 3.8, "pellets": 1, "energy": 0.0, "turn": 2.0},
	"dreadnought_gun": {"label": "Dreadnought gun", "kind": "bolt", "rate": 3.0, "dmg": 15.0, "pierce": PIERCE_SLUG_MEDIUM, "speed": 1200.0, "life": 1.0, "spread": 0.05, "radius": 4.2, "pellets": 1, "energy": 0.0, "turn": 2.0},

	# --- mothership ---------------------------------------------------------------------------
	# ms_pd and ms_cannon: the mothership's starting guns. ms_heavy, ms_flak
	# and ms_ion (the Ion Lance) are added by Flagship research; PD Grid II
	# adds more ms_pd (the gun spots are in Structures.MOTHERSHIP).
	"ms_pd": {"label": "Mothership PD", "kind": "pd", "rate": 6.0, "dmg": 8.5, "pierce": PIERCE_BURST, "speed": 1600.0, "life": 1.0, "spread": 0.04, "radius": 2.8, "pellets": 1, "energy": 0.0, "turn": 4.0, "prefer": "torp_small"},
	"ms_cannon": {"label": "Mothership cannon", "kind": "shell", "rate": 0.5, "dmg": 10.0, "pierce": PIERCE_SLUG_HEAVY, "speed": 900.0, "life": 2.2, "spread": 0.01, "radius": 5.0, "pellets": 1, "energy": 0.0, "turn": 1.0, "cuts": true, "prefer": "large"},
	"ms_heavy": {"label": "Heavy battery", "kind": "shell", "rate": 0.5, "dmg": 10.0, "pierce": PIERCE_SLUG_HEAVY, "speed": 900.0, "life": 2.5, "spread": 0.01, "radius": 7.0, "pellets": 1, "energy": 0.0, "turn": 0.8, "cuts": true, "prefer": "large"},
	"ms_flak": {"label": "Flak battery", "kind": "flak", "rate": 1.0, "dmg": 6.0, "pierce": PIERCE_BURST, "blast_size": 16, "blast_speed": 600, "blast_curve": 1, "speed": 900.0, "life": 1.5, "spread": 0.22, "radius": 3.4, "pellets": 6, "burst": 80.0, "energy": 0.0, "turn": 2.0, "prefer": "small"},
	"ms_ion": {"label": "Ion lance", "kind": "ion", "beam": true, "dps": 30.0, "pierce": PIERCE_ION, "range": 2600.0, "on": 3.0, "off": 5.0, "width": 10.0, "energy": 0.0, "turn": 0.5, "cuts": true, "prefer": "large"},
}


## The facts of weapon `id` (its entry in WEAPONS). WeaponMount and Minion
## use it.
static func get_def(id: String) -> Dictionary:
	return WEAPONS[id]


## The weapon kind of `def` as a number (Rules.W_BOLT, W_TORP, ...), looked
## up from its "kind" name. WeaponMount uses it.
static func kind_id(def: Dictionary) -> int:
	return int(Rules.KIND_IDS[def["kind"]])


## Effective reach of a weapon (projectiles: speed * life).
## In world units: a beam's "range", or how far a round flies before it
## disappears. (Range bonuses are applied later, by WeaponMount.)
static func reach(def: Dictionary) -> float:
	if def.get("beam", false):
		return float(def["range"])
	return float(def["speed"]) * float(def["life"])
