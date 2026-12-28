extends RefCounted
## WHAT THIS IS: the feature module of the "capital_handling" rule variant, a
## test switch that gives the Destroyer and the Battlecruiser (size class 3)
## stronger handling for both teams: main engine push x1.30, side push, turn
## rate and kick cap x1.10, reverse push and top speed unchanged. Its default
## is "off", today's game. It is a test lever to measure handling, not a rule of
## play, and the match is offline test matches only.
##
## HOW IT WORKS: the numbers themselves are multiplied in ShipStats.recompute,
## which reads Game.variant("capital_handling") for every ship, so a hull's
## numbers follow the switch whenever they are worked out. This module is here
## because FeatureRegistry installs one for every variant that is on (the
## variant is turned on by the start screen's "Capital handling (test)" button,
## which writes it into Game.variants, or by --variant=capital_handling:on). It
## draws no random numbers, makes no units and changes no number itself: on a
## World tick hook it only records, once per hull per match, that a ship of
## the Destroyer or the Battlecruiser was flying, as "capital_handling_" followed by
## the hull id in Game.usage.
##
## WHO USES IT: FeatureRegistry installs it. World's tick_hooks call tick().

## The running match.
var world: World
## The hulls already counted in this match: hull id -> true.
var _counted := {}


## Plug the feature into match `w`.
func install(w: World) -> void:
	world = w
	w.tick_hooks.append(tick)


## The tick hook (World.tick_hooks): the first time a pilot flies a hull the
## switch changes (size class 3, Rules.SIZE_CAPITAL), count that hull once for the
## match.
func tick(_dt: float) -> void:
	for p: PilotProfile in world.profiles:
		if p.state != "flying" or p.ship == null or not is_instance_valid(p.ship):
			continue
		if p.ship.size_class != Rules.SIZE_CAPITAL:
			continue
		var hid: String = p.ship.hull_id
		if not _counted.has(hid):
			_counted[hid] = true
			Game.count_usage("capital_handling_%s" % hid)
