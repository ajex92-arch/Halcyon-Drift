extends Node
## WHAT THIS IS: the route fingerprint. It asks the live match's road map
## (World.map.route, the RouteGraph) a fixed list of questions with the old
## "small or not" forms (nearest, node_path, costs_to, entry, path), writes every
## answer into one long text and prints a short hash of that text. Run it before
## and after a change to scripts/core/route_graph.gd: the same hash on the same
## map means no route changed.
##
## HOW IT WORKS: setup() takes the finished World; the first physics tick runs
## everything once, prints and quits. The questions are spread over the whole
## graph: 20 start dots and 20 end dots (dot k * N / 20, and that plus 3), every
## pair of them asked for both a small and a big ship, again with the middle dot
## of each answer banned, the whole cost table for each end dot, and, from a point
## near each start dot, nearest(), entry() and path() with and without a ban. It
## uses only the bool forms, so it runs on a tree with or without the level forms.
## It changes nothing. It needs the pad test (clear_pad_fn) that the world sets,
## so that entry() runs its main branch; without it the test fails.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder
## that holds remake/; --seed=7 so both sides play the same match):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --test=route_fingerprint
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --map=trace --seed=7 --test=route_fingerprint
## It needs no match time (it ends within seconds).
##
## HOW TO READ THE OUTPUT: the line "ROUTE FP <map> dots=<N> links=<L>
## pairs=<P> banned=<B> sha=<hex>" and then "RESULT route_fingerprint <n>
## failures". Two runs agree when their ROUTE FP lines are the same character for
## character.
##
## WHO USES IT: main.gd loads it for --test=route_fingerprint (for --test=<name>
## it loads tests/<name>.gd, adds it after the World and calls setup()). The route
## level build compares its output before and after the change.

## How many start dots and end dots the questions use.
const SPREAD := 20
## The fewest dots a map must have for the fingerprint to mean something.
const MIN_DOTS := 40
## The fewest start and end pairs the run must have asked.
const MIN_PAIRS := 300
## The ship radius for a small ship's entry and path questions (world units).
const RADIUS_SMALL := 12.0
## The ship radius for a big ship's entry and path questions (world units).
const RADIUS_BIG := 44.0

## The running match (set by setup()).
var world: World
## True once the checks have run (they run once).
var _done := false


## remake/scripts/main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Godot calls this every tick. On the first one, run every check, print the
## result and quit.
func _physics_process(_dt: float) -> void:
	if world == null or _done:
		return
	_done = true
	_run()
	get_tree().quit()


## A dot list written as its numbers joined by commas.
func _ids(a: PackedInt32Array) -> String:
	var s := PackedStringArray()
	for i in a:
		s.append(str(i))
	return ",".join(s)


## A cost table written as numbers with three decimals ("INF" for no way).
func _costs(c: PackedFloat32Array) -> String:
	var s := PackedStringArray()
	for v in c:
		s.append("INF" if v == INF else "%.3f" % v)
	return ",".join(s)


## A route written as its points with one decimal each.
func _route(r: PackedVector2Array) -> String:
	var s := PackedStringArray()
	for p in r:
		s.append("%.1f,%.1f" % [p.x, p.y])
	return ";".join(s)


## Ask every question, print the fingerprint and the verdict.
@warning_ignore("integer_division")
func _run() -> void:
	var g: RouteGraph = world.map.route
	var map_name := "trace" if str(Game.opt("map")) == "trace" else "standard"
	var fails: Array[String] = []
	if not g.clear_pad_fn.is_valid():
		print("route_fingerprint: the graph has no clear_pad_fn, so entry() would not run its main branch")
		print("RESULT route_fingerprint 1 failures")
		return
	var n := g.node_count()
	var links := 0
	for a in n:
		for e: Array in g.adj[a]:
			if int(e[0]) > a:
				links += 1
	var starts: Array[int] = []
	var ends: Array[int] = []
	if n > 0:
		for k in SPREAD:
			starts.append((k * n) / SPREAD)
			ends.append(((k * n) / SPREAD + 3) % n)
	var text := PackedStringArray()
	var pairs := 0
	var banned_count := 0
	# The banned list of pair (start k, end k) for each flag, kept for the point questions.
	var banned_of := {}
	# Every pair of a start and an end, small ship then big ship, then each with its middle dot banned.
	for k in starts.size():
		for j in ends.size():
			var a := starts[k]
			var b := ends[j]
			if a == b:
				continue
			pairs += 1
			for small in [true, false]:
				var ans := g.node_path(a, b, small)
				text.append("NP %d %d %s: %s" % [a, b, str(small), _ids(ans)])
				if ans.size() >= 3:
					var ban := PackedInt32Array([ans[ans.size() / 2]])
					var ans2 := g.node_path(a, b, small, ban)
					banned_count += 1
					text.append("NPB %d %d %s %s: %s" % [a, b, str(small), _ids(ban), _ids(ans2)])
					if k == j:
						banned_of["%d,%s" % [k, str(small)]] = ban
	# The cost table of each end dot.
	for j in ends.size():
		for small in [true, false]:
			text.append("CT %d %s: %s" % [ends[j], str(small), _costs(g.costs_to(ends[j], small))])
	# Points near the start dots: nearest, entry, path, with and without a ban.
	for k in starts.size():
		var p := g.pos[starts[k]] + Vector2(37, -23)
		var b := ends[k]
		for small in [true, false]:
			var r := RADIUS_SMALL if small else RADIUS_BIG
			text.append("NE %d %s: %d" % [k, str(small), g.nearest(p, small)])
			text.append("EN %d %s: %d" % [k, str(small), g.entry(p, b, small, r)])
			var rt := g.path(p, g.pos[b], small, r)
			text.append("PA %d %s: %s %s" % [k, str(small), str(g.no_entry), _route(rt)])
			var key := "%d,%s" % [k, str(small)]
			if banned_of.has(key):
				var ban: PackedInt32Array = banned_of[key]
				text.append("ENB %d %s: %d" % [k, str(small), g.entry(p, b, small, r, ban)])
				var rtb := g.path(p, g.pos[b], small, r, ban)
				text.append("PAB %d %s: %s %s" % [k, str(small), str(g.no_entry), _route(rtb)])
	if n < MIN_DOTS:
		fails.append("only %d dots (needs at least %d)" % [n, MIN_DOTS])
	if pairs < MIN_PAIRS:
		fails.append("only %d pairs (needs at least %d)" % [pairs, MIN_PAIRS])
	if banned_count == 0:
		fails.append("no banned question was asked")
	var sha := "\n".join(text).sha256_text()
	print("ROUTE FP %s dots=%d links=%d pairs=%d banned=%d sha=%s" % [map_name, n, links, pairs, banned_count, sha])
	for f in fails:
		print("FAIL route_fingerprint: ", f)
	print("RESULT route_fingerprint %d failures" % fails.size())
