class_name WreckData
extends RefCounted
## WHAT THIS IS: the numbers of abandon ship and the wreck it leaves (rule variant abandon_ship). Draft numbers.
## HOW IT WORKS: constants only; a tick is 1/60 s.
## WHO USES IT: ShipWreck and the checks.

## The wait from the press to the leaving: 3 s.
const EJECT_TICKS := 180
## How long a wreck lies, by size class: large 30 s, capital 45 s.
const LIE_TICKS := {Rules.SIZE_LARGE: 1800, Rules.SIZE_CAPITAL: 2700}
## A wreck drifts at most this fast and keeps this share each tick: half its speed after 4 s.
const DRIFT_MAX := 60.0
const DRIFT_KEEP := 0.997116
## One more than this many wrecks ends the oldest at once.
const MAX_LYING := 6
## A computer captain leaves at this percent of function or less when hit within CPU_HIT_S seconds, or with a breach open,
## no air and CPU_CREW_S seconds of crew or less; never with a working dock in reach within CPU_DOCK_S seconds.
const CPU_PCT := 25
const CPU_HIT_S := 3.0
const CPU_CREW_S := 10
const CPU_DOCK_S := 4.0
