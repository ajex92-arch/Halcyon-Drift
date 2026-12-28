class_name LifeData
extends RefCounted
## WHAT THIS IS: the numbers of death by lost function (the damage model's fourth build). DRAFT: the designer decides
## each one.
## WHO USES IT: Ship (the cockpit's wear and how often the hull's picture is renewed), ShipParts (the cockpit's health),
## the repair and bay rules and the checks. Only with the rule variant damage_model "on".

## The cockpit's health, in thousandths of the hull row's points.
const COCKPIT_PERMILLE := 480
## The percent of the damage that gets through that the cockpit takes: through its own section, or any black one, ...
const COCKPIT_OWN_PCT := 50
## ... and through another section that still holds.
const COCKPIT_HOLDS_PCT := 25
## The hull's picture of the meter is renewed every so many ticks, beside after every hit.
const FOLLOW_TICKS := 6
## Emergency Repair does so many seconds of one drone's work at once on a ship that dies by function.
const EMERGENCY_S := 8
## Under this share of healthy crew a computer pilot goes home to dock, not to a repair bay (with HurtRule on: a holed
## ship still takes a bay that can seal it).
const BAY_CREW_SHARE := 0.85
## With HurtRule on: a ship that has been inside a bay's range this long in sum, without its drone, gives that bay up.
const BAY_WAIT_S := 10
## A computer pilot turns home under this share of healthy crew, in percent: ten above the share that stops a ship's
## own repairs, so it still mends itself on the way. (HurtRule.)
const HOME_CREW_PCT := 50
## The way home is measured straight at top speed: this percent of it is allowed for.
const WAY_PCT := 125
## No hull hit for so many seconds: the fight is over.
const QUIET_S := 10
## The longest trip there and back, in seconds, for worn guns or engines.
const WORN_TRIP_S := 90
## A small craft with a hurt engine or a dead booster gets out when it was hit so many seconds ago or less ...
const TAIL_S := 2
## ... and an enemy minion is this close: a minion's own aggro range.
const TAIL_R := 1000.0
