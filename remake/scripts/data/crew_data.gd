class_name CrewData
extends RefCounted
## WHAT THIS IS: the numbers of crew and air (the damage model's second build). DRAFT: the designer decides each one.
## WHO USES IT: ShipCrew, Ship (the glance wear) and the checks. Only with the rule variant damage_model "on".

## Hull id: [crew when full, seconds one breach takes to empty the air, percent of the hull's share of the crew that a
## hit through a breach kills]. A hull not listed has no crew and no air. Crew: small on a corvette, so a loss shows;
## large on a capital, so it dies by degrees. Air: a bigger hull holds more. The third number, 100 = a factor of 1.0:
## a hit that takes a tenth of the full hull through a hole kills a tenth of the full crew, so crew falls about as fast
## as hull. The corvettes have 100 too: a ship dies when its crew is gone, and with less a corvette lived up to 2.3
## times as long as by its hull.
const HULLS := {
	"logistics": [10, 30, 100],
	"support": [10, 30, 100],
	"flak": [30, 40, 100],
	"ion": [30, 40, 100],
	"destroyer": [80, 50, 100],
	"battlecruiser": [150, 60, 100],
}
## Percent of the full crew lost the moment a section opens for the FIRST time: felt at once, and one breach is far from
## fatal. A section that was sealed and is shot open again takes no second loss (else sealing under fire would kill crew
## faster than leaving the hole open).
const BREACH_LOSS_PCT := 5
## Percent of the full crew lost each second once the air is gone: 100 seconds from full to none, time to run home.
const DRAIN_PCT_PER_S := 1
## The work a ship with no crew still does (guns, thrust, turning), as a share of full: it can still limp home to dock.
const WORK_FLOOR := 0.35
## A thin crew and broken engine pods together never take the main thrust under this share of normal (an EMP apart).
const MAIN_FLOOR := 0.10
## The work changes in this many equal steps of crew: the ship's numbers are not worked out again for every death.
const WORK_STEPS := 20
## Repairs by the ship's own crew stop below this share, in percent (field repair is a later build).
const REPAIR_STOP_PCT := 40
## The percent of what the armour curve lets through that a glancing hit still wears: a lone small ship gets through a
## capital's section only after many minutes (about 2,300 Fighter cannon hits on a whole Battlecruiser section, GUESS).
const GLANCE_WEAR_PCT := 25
