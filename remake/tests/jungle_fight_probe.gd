extends Node
## WHAT THIS IS: the jungle fight probe. It watches a whole all-AI match and counts
## how much small-ship time is spent in the jungle (outside every lane and base
## clearing), how much of that time an enemy small ship is close by (a jungle
## fight), how many small ships are killed there, and how long small ships fly right
## beside a pebble (the small rocks of the new map). It only reads the game; it
## never changes the match.
##
## HOW IT WORKS: setup() takes the finished World and starts the clock. Every 0.5
## seconds of match time it looks at every alive small ship that is not in an open
## lane and adds 0.5 s to small_jungle_s; 0.5 s more to fight_jungle_s when an enemy
## small ship is within FIGHT_R; and, when the map has pebbles, 0.5 s to
## near_pebble_s when the ship's hull is within NEAR_PEBBLE of a pebble. A listener
## on Events.unit_killed counts the small ships killed outside an open lane. At
## --secs of match time (or when the match ends sooner) it prints the result and
## quits.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --map=trace --seed=7 --secs=420 --sim-only --test=jungle_fight_probe
## --secs sets the match seconds to watch (default 420).
##
## HOW TO READ THE OUTPUT: one JUNGLE_FIGHT line with a JSON object (secs,
## small_jungle_s, fight_jungle_s, kills_jungle, near_pebble_s, big_jungle_seconds,
## big_jungle_routes; the last two are the game's own usage counters, 0 when
## absent), then RESULT jungle_fight_probe <failures> failures; secs <s>. A run in
## which no small ship ever flew in the jungle fails with "FAIL no small ships".
##
## WHO USES IT: the check list's jf rows, which compare a run on the old map with a
## run on the map with pebbles.

## An enemy small ship within this distance (world units) makes a jungle fight.
const FIGHT_R := 1500.0
## A pebble's surface within this distance (world units) of a ship's centre counts
## as near.
const NEAR_PEBBLE := 60.0
## Seconds between two samples.
const STEP := 0.5

## The running match (set by setup()).
var world: World
## How many match seconds to watch (--secs).
var secs := 420.0
## Small-ship seconds spent in the jungle.
var small_jungle_s := 0.0
## Of those, seconds with an enemy small ship within FIGHT_R.
var fight_jungle_s := 0.0
## Seconds a jungle small ship was beside a pebble.
var near_pebble_s := 0.0
## Small ships killed in the jungle.
var kills_jungle := 0
## The match time of the next sample.
var _next := 0.0
## True once the end line has been printed.
var _done := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	secs = float(Game.opt("secs", 420.0))
	_next = world.time + STEP
	Events.unit_killed.connect(_on_killed)
	Events.match_over.connect(_on_match_over)
	print("jungle_fight_probe: secs=%d" % int(secs))


## Godot calls this every tick: sample every STEP seconds and quit at --secs.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	while world.time >= _next:
		_sample()
		_next += STEP
	if world.time >= secs:
		_finish()
		get_tree().quit()


## The match ended before --secs: print the end line now (main.gd quits).
func _on_match_over(_winner: int, _reason: String) -> void:
	_finish()


## A unit died: count it when it is a small ship outside an open lane.
func _on_killed(unit: Node, _info: RefCounted) -> void:
	if world == null or _done or not is_instance_valid(unit):
		return
	var s := unit as Ship
	if s != null and s.is_small() and not world.map.in_open_lane(s.global_position):
		kills_jungle += 1


## One sample: add STEP seconds to each counter that fits every alive small ship.
func _sample() -> void:
	var from := _pebble_from()
	var small: Array[Ship] = []
	for s: Ship in world.ships:
		if s.alive and s.is_small() and not world.map.in_open_lane(s.global_position):
			small.append(s)
	for s: Ship in small:
		small_jungle_s += STEP
		for o: Ship in world.ships:
			if o.alive and o.is_small() and o.team != s.team and o.global_position.distance_to(s.global_position) <= FIGHT_R:
				fight_jungle_s += STEP
				break
		if from >= 0 and _beside_pebble(s, from):
			near_pebble_s += STEP


## The index of the first pebble, or -1 when the map has none.
func _pebble_from() -> int:
	var f := world.asteroids
	return int(f.get("pebble_from")) if "pebble_from" in f else -1


## Is a pebble's surface within NEAR_PEBBLE of the ship's hull (its centre, less the
## ship's radius)? Looks only at the rocks near the ship.
func _beside_pebble(s: Ship, from: int) -> bool:
	var f := world.asteroids
	var near := PackedInt32Array()
	f.nearby(s.global_position, NEAR_PEBBLE + s.radius + 60.0, near)
	for i in near:
		if i >= from and s.global_position.distance_to(f.pos[i]) - f.rad[i] - s.radius <= NEAR_PEBBLE:
			return true
	return false


## Print the JUNGLE_FIGHT and RESULT lines (once).
func _finish() -> void:
	if _done:
		return
	_done = true
	var out := {
		"secs": int(world.time),
		"small_jungle_s": small_jungle_s,
		"fight_jungle_s": fight_jungle_s,
		"kills_jungle": kills_jungle,
		"near_pebble_s": near_pebble_s,
		"big_jungle_seconds": Game.usage.get("big_jungle_seconds", 0),
		"big_jungle_routes": Game.usage.get("big_jungle_routes", 0),
	}
	print("JUNGLE_FIGHT ", JSON.stringify(out))
	var fails := 0
	if small_jungle_s <= 0.0:
		print("FAIL no small ships")
		fails += 1
	print("RESULT jungle_fight_probe %d failures; secs %d" % [fails, int(world.time)])
