class_name PilotChoiceRules
## WHAT THIS IS: the numbers of the choices a computer pilot makes between hulls (PilotShopping.bomber_pick()). All are
## DRAFT numbers for the designer; AI week tunes them.
##
## HOW IT WORKS: plain constants, one table per choice; nothing here runs by itself.
##
## WHO USES IT: PilotShopping.

## Credits a computer pilot keeps back after a hull: shop(), the trip home for a bomber and bomber_pick() all use it.
const SHOP_RESERVE := 120.0

## The striker's three bombers.
const STRIKER := {
	# The ids: the one on the striker's wish list, the cheap early one, the heavy one.
	"medium": "bomber",
	"light": "bomber_light",
	"heavy": "bomber_heavy",
	# Turrets on the enemy's outer site of our lane that still count as standing: the lane is in its early fight.
	"outer_turrets": 1,
	# Enemy capital ships seen now that call for the Heavy Bomber: one is already a target worth its salvo.
	"heavy_capitals": 1,
	# A seen capital this near us (our ship, or our mothership while we are docked) is answered even while the enemy's
	# outer turret stands: the distance at which a strike craft still answers the base alarm.
	"capital_reach": 12000.0,
	# Enemy shielded structures whose shield we have seen that call for the Heavy Bomber (the motherships are not
	# counted: theirs is shielded in every match, so it would decide nothing).
	"heavy_shielded": 1,
	# Match seconds after a bomber is bought in which it is not traded for another bomber (a lost ship ends the hold).
	"hold_seconds": 180.0,
}
