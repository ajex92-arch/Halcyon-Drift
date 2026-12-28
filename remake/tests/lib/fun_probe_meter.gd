extends RefCounted
## WHAT THIS IS: the fun meter's damage-meter part: it reads ShipMeter for the match's pilot ships and
## keeps which ships read 0 or under LOW while their hull was still above 0, and every dead ship's
## reading at its death.
##
## HOW IT WORKS: start() reads the rule variant damage_model; with it off for both teams nothing else
## is done. sample() reads every live ship (once for each match tick, whatever the caller does), note_death() the ship
## that died, and report() gives the "meter" value of FUN_JSON. It only reads the game.
##
## WHO USES IT: tests/fun_probe.gd.

## Every dead ship's meter reading at its death, whole percent: hull id -> Array.
var deaths := {}
## The ships (by uid) that read 0 while their hull was above 0.
var zero := {}
## The ships (by uid) that read under LOW (the "crippled" line) while their hull was above 0.
var low := {}
## The ship deaths by the drain (DamageInfo.slow).
var slow_deaths := 0
## The reading under which a ship counts in `low`: 10 percent.
const LOW := 0.10
## True when the match runs with the damage model on for either team; else nothing is done.
var on := false
## The dead ships that had no meter (no parts), by team number: [team 0, team 1].
var unmetered := [0, 0]
## How many times sample() read the ships (with the damage model on): about 60 for each second of the match.
var samples := 0
## The match tick sample() read last (World.tick_count).
var _sampled_tick := -1


## Read the switch once, at the start of the match.
func start() -> void:
	on = Game.variant_for(0, "damage_model") == "on" or Game.variant_for(1, "damage_model") == "on"


## Once for each match tick, whatever the caller does: note every live ship that reads 0 or under LOW.
func sample(world: World) -> void:
	if not on:
		return
	# A frame on which a slowed World took no tick is not a second sample.
	if world.tick_count == _sampled_tick:
		return
	_sampled_tick = world.tick_count
	samples += 1
	for s: Ship in world.ships:
		if s.alive and s.hull > 0.0:
			var r := ShipMeter.read(s)
			if not r.is_empty() and float(r["function"]) == 0.0:
				zero[s.uid] = true
			if not r.is_empty() and float(r["function"]) < LOW:
				low[s.uid] = true


## A pilot-hull ship died: keep its reading, and count it when `info` says it died slowly (the drain, no hit).
func note_death(s: Ship, info: DamageInfo = null) -> void:
	if not on:
		return
	if info != null and info.slow:
		slow_deaths += 1
	var r := ShipMeter.read(s)
	if r.is_empty():
		if s.team >= 0 and s.team < unmetered.size():
			unmetered[s.team] += 1
		return
	if not deaths.has(s.hull_id):
		deaths[s.hull_id] = []
	(deaths[s.hull_id] as Array).append(roundi(float(r["function"]) * 100.0))


## The "meter" value of FUN_JSON.
func report() -> Dictionary:
	# "sampled" says how often the ships are read.
	return {"sampled": "every match tick", "samples": samples, "at_zero_with_hull": zero.size(), "under_ten_with_hull": low.size(), "deaths_without_meter": unmetered.duplicate(), "deaths": deaths.duplicate(true), "slow_deaths": slow_deaths}
