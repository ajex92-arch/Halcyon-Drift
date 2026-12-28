extends Node
## WHAT THIS IS: the trace of part G of costfix1 (a quiet ship's guns, shield and parts made cheaper): it plays a match, does
## the same things to the same ships at the same ticks, and prints one number for everything the guns, the shields and the
## escorts hold, tick by tick. Two runs with the same seed, one of the old code and one of the new, must print the same
## lines. (Two runs, never side by side: the guns' retarget dice are shared by the whole match.)
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=313 --sim-only --test=costfix_trace
##
## HOW TO READ THE OUTPUT: a "costfix_trace: t=<tick> <number>" line every 100 ticks (the number carries every tick before
## it), then "costfix_trace: done <number>, <n> ship ticks" and what was done to the ships.
##
## WHO USES IT: main.gd loads it for --test=costfix_trace.

## Ticks of play that are traced.
const TICKS := 1900

## The running match (set by setup()).
var world: World
## Ticks until the fleets are filled again.
var _fleet_in := 0
## The number carried through every tick.
var _sum := 0
## How many ships were read, over all ticks.
var _read := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	Game.tunables["respawn_base"] = 0.0
	Game.tunables["respawn_per_minute"] = 0.0
	_run.call_deferred()


## Play, meddle, read; print and quit.
func _run() -> void:
	var done := {"hits": 0, "broken zones": 0, "swings": 0, "guns out": 0, "vents": 0, "overloads": 0}
	for tick in TICKS:
		for p: PilotProfile in world.pilot_ai:
			(world.pilot_ai[p] as PilotAI).launched_at = world.time
		_fleet_in -= 1
		if _fleet_in <= 0:
			_fleet_in = 60
			FleetFill.apply(world)
		_meddle(tick, done)
		await get_tree().physics_frame
		_read_ships()
		if tick % 100 == 99:
			print("costfix_trace: t=%d %d" % [tick + 1, _sum])
	print("costfix_trace: done %d, %d ship ticks, %s" % [_sum, _read, str(done)])
	get_tree().quit()


## The same hits, broken zones, focus changes, knocked-out guns, Vents and overloads at the same ticks, on ships picked by
## their place in the list.
func _meddle(tick: int, done: Dictionary) -> void:
	var live: Array = world.ships.filter(func(s: Ship) -> bool: return s.alive)
	if live.is_empty():
		return
	if tick % 7 == 0:
		var s: Ship = live[(tick / 7) % live.size()]
		s.shields.absorb(tick % 4, s.shields.max_total * 0.1)
		s.shields.since_hit = 0.0
		done["hits"] += 1
	if tick % 41 == 3:
		var s: Ship = live[(tick / 41) % live.size()]
		s.shields.absorb((tick / 41) % 4, s.shields.max_total)
		done["broken zones"] += 1
	if tick % 53 == 5:
		var s: Ship = live[(tick / 53 * 3) % live.size()]
		s.shields.set_focus((s.shields.focus + 1) % 5)
		done["swings"] += 1
	if tick % 97 == 11:
		# A gun knocked out: it comes back by itself after 600 + 1,200 ticks, inside the trace for the early ones.
		var s: Ship = live[(tick / 97 * 5) % live.size()]
		if s.parts != null and not s.parts.mount_part.is_empty():
			var part: int = s.parts.mount_part[0]
			if part >= 0 and s.parts.offline[part] == 0:
				s.parts.hp[part] = 0
				s.parts.offline[part] = 1
				s.parts.since[part] = s.parts.tick_n
				done["guns out"] += 1
	if tick % 211 == 17:
		var s: Ship = live[(tick / 211 * 11) % live.size()]
		s.venting = true
		done["vents"] += 1
	if tick % 233 == 19:
		var s: Ship = live[(tick / 233 * 13) % live.size()]
		s.overload_left = 2.0
		done["overloads"] += 1


## Carry every gun's and every shield's state of every ship into the number.
func _read_ships() -> void:
	for s: Ship in world.ships:
		if not s.alive:
			continue
		var row: Array = [s.uid, s.shields.values, s.shields.flash, s.shields.gate_left, s.shields.gate_ready, s.shields.gate_refilled, s.escort_drones.size()]
		for m: WeaponMount in s.mounts:
			row.append(m.angle)
			row.append(m.cd)
			row.append(m.target.uid if m.target != null and is_instance_valid(m.target) else -1)
			row.append(m.target_torp)
			row.append(m.retarget_t)
			row.append(m.burst_mult)
			row.append(m.beam_on)
			row.append(m.beam_off)
		_sum = hash([_sum, row])
		_read += 1
