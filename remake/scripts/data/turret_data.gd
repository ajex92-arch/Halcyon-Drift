class_name TurretData
extends RefCounted
## WHAT THIS IS: the numbers for the defence turrets. Admiral-built turrets
## at resource node slots. DESIGN.md A9.
##
## HOW IT WORKS: the admiral pays from the team treasury to build a turret
## in a free slot next to a resource node (ResourceNode decides where
## building is allowed). TURRETS holds the two turret types; the constants
## below are the special turret rules: pilots must bring minions to hurt a
## turret properly ("backdoor protection", a damage modifier that is not
## applied while the damage modifiers are removed), turrets punish whoever
## attacks a friendly ship nearby.
##
## WHO USES IT: Turret reads its type and the turret rules; AdmiralCommand
## and the AI admiral (AdmiralBuilder) build turrets; the admiral board
## (AdmiralBoardBuild) shows prices and the blurb() texts; ResourceNode uses
## BUILD_CLEAR_RADIUS and REBUILD_LOCK; CombatScaling applies the backdoor
## rule (while the damage modifiers are kept); the AI pilots (PilotTargeting)
## know about BACKDOOR_RADIUS.

## The turret types: type id -> its facts. Fields:
##   label    the name players see
##   cost     price [credits, from the team treasury]
##   build    how long it takes to build [seconds]; it can't shoot until
##            it is finished
##   hull     hit points (more with Platform Armor research), for a new and
##            a rebuilt turret alike. A turret cannot be repaired (Unit.heal
##            refuses turrets). The tuned number "turret_hull" multiplies it
##            (Turret.full_hull())
##   mend     hit points a second a rebuilt turret repairs (NodePersistFeature;
##            more with Platform Armor, in the same share as the hull). It
##            does not follow the hull: "turret_hull" leaves it as it is
##   shield  shield points: 0 for both types, a turret has no shield (a
##            number above 0 would give it one shared pool, no zones)
##   radius   size, a circle [world units]
##   weapons  its guns (weapon ids from weapons.gd)
##   range    how far away it picks targets [world units] (more with Fire
##            Control research)
##   vision   how far it sees [world units]
##   where    "any" node or only the "inner" and "inhibitor" lane sites (the
##            ones nearer our own mothership, TORP_SITE_KINDS). The rule
##            itself is written in ResourceNode.build_blocker(); no script
##            reads this field at the moment.
##   blurb    what it does, in words for players (read it through blurb())
##   blurb_removed  the same in words that name no damage modifier, shown
##            instead while the damage modifiers are removed (blurb())
## (Torpedo turrets also need Platform Missiles research.)
const TURRETS := {
	"pd": {"label": "PD Turret", "cost": 450.0, "build": 25.0, "hull": 3750.0, "mend": 25.0, "shield": 0.0, "radius": 60.0,
		"weapons": ["turret_pd_gun"], "range": 1500.0, "vision": 1800.0, "where": "any",
		"blurb": "Rapid point-defense fire. Shreds strike craft and shoots down torpedoes; weak against big hulls.",
		"blurb_removed": "Rapid point-defense fire. Shoots down torpedoes."},
	"torp": {"label": "Torpedo Turret", "cost": 750.0, "build": 35.0, "hull": 4500.0, "mend": 30.0, "shield": 0.0, "radius": 70.0,
		"weapons": ["turret_torp"], "range": 2300.0, "vision": 2000.0, "where": "home",
		"blurb": "Homing torpedoes that punish frigates and capital ships. Only at the inner and inhibitor turret sites near our mothership.",
		"blurb_removed": "Homing torpedoes. Only at the inner and inhibitor turret sites near our mothership."},
}
## The kinds of node (MapLayout.NODES) where a torpedo turret may stand: the
## lane turret sites nearer the team's own mothership. A PD turret may stand at
## any node the team can hold.
const TORP_SITE_KINDS := MapLayout.HOME_SITE_KINDS
## Player damage to a turret is multiplied by this when no minion of the
## attacker's team is within BACKDOOR_RADIUS of the turret.
## (x0.3, so a pilot alone does less than a third of the damage. This is
## "backdoor protection": turrets must be attacked together with a minion
## wave.) Used only while the damage modifiers are kept.
const BACKDOOR_MULT := 0.3
## The distance (world units) around a turret in which a friendly minion
## lifts the backdoor protection (while the damage modifiers are kept). The
## AI pilots read it whatever the switch says: they push a turret when their
## minions are within 0.8 of it (PilotTargeting.push_target).
const BACKDOOR_RADIUS := 1800.0
## An enemy ship that damages one of our ships inside turret range becomes
## the turret's priority target for this long.
## (In seconds.)
const AGGRO_WINDOW := 3.0
## No enemy ships within this of a lane node to start building there; a jungle
## node uses TurretSite.JUNGLE_BUILD_RADIUS. (In world units.)
const BUILD_CLEAR_RADIUS := 1500.0
## After a turret dies, nothing can be built at that node for this long, so
## a successful push has a window (playtest: rich late-game admirals rebuilt
## every lost turret at once and no base ever fell).
## (In seconds. In plain words: a team that breaks a turret gets 60 seconds
## to push on before the admiral can put a new one there.)
const REBUILD_LOCK := 60.0


## The text players read for turret type `type` ("pd" or "torp"): its
## "blurb_removed" while the damage modifiers are removed, else its "blurb".
static func blurb(type: String) -> String:
	var t: Dictionary = TURRETS[type]
	if Rules.damage_modifiers_removed() and t.has("blurb_removed"):
		return String(t["blurb_removed"])
	return String(t["blurb"])
