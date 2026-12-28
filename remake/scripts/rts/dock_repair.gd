class_name DockRepair
extends RefCounted
## WHAT THIS IS: the hook for what a dock does to the ships that come home alive. Today a ship that docks and launches again is a
## new whole ship, so a dock is a free full repair held back by the trip and the minimum stay. This file is the one place a later
## repair rule (the drones' repair design and the damage model) fills in: what a hurt ship costs to put right, how long it takes
## and what it keeps. Every body is empty on purpose and no repair number lives here.
##
## HOW IT WORKS: three static functions with empty bodies. quote() answers what a repair of a docked record would add to its
## refit (ore, ticks, or "blocked"): zeros for now, so a refit costs only the missing ships. on_dock() is called for each ship as it
## docks and returns a snapshot of what the repair rule wants to remember about it ({} for now). apply() is called for each ship
## as it launches again with that snapshot ("does nothing" for now, so the new ship is whole). Only quote() is called today (the
## other two wait for the repair rule, which will call them from DockRefit.dock_ship and DockRefit.relaunch).
##
## WHO USES IT: Production (quote, when the refit item is made).


## What the repair of the ships of `rec` adds to its refit: {"ore": whole credits, "ticks": whole ticks, "blocked": true when
## the dock cannot repair now}. Nothing is added yet.
static func quote(_world: World, _rec: Squad) -> Dictionary:
	return {"ore": 0, "ticks": 0, "blocked": false}


## What the repair rule keeps about `ship` of `rec` as it docks (its hurt parts, say), as a Dictionary. Nothing is kept yet.
static func on_dock(_world: World, _rec: Squad, _ship: Ship) -> Dictionary:
	return {}


## Put the kept `snapshot` of a docked ship into the new `ship` that launches for it (the repair rule's own work). Does nothing
## yet: the ship that launches is a new whole ship.
static func apply(_world: World, _rec: Squad, _ship: Ship, _snapshot: Dictionary) -> void:
	pass
