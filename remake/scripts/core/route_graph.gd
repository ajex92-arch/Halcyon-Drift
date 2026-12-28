class_name RouteGraph
extends RefCounted
## WHAT THIS IS: the road map that AI ships and drones use to get around
## the asteroids. It is a "graph": a set of dots ("nodes") on the lane
## centre lines, at the bases and along the jungle paths, joined by
## straight links ("edges") that are known to be clear to fly along.
##
## HOW IT WORKS: MapBuilderRoute fills it in when the map is made. Jungle
## dots, and the links into them, are marked "small only": only small
## ships may route through them. Strike craft, and the repair bays and
## wards an admiral drops, ask for small routes; corvettes and bigger
## ships, mining drones and motherships stay on lane and base dots.
## path(from, to, small) answers "how do I get from here to there?":
##   1. Find the nearest dot we may use at each end (nearest()).
##   2. Find the cheapest chain of links between those two dots
##      (node_path()), using "A*" (said "A-star"): a search that always
##      looks next at the dot with the smallest "distance flown so far +
##      straight-line distance still to go", so it heads for the goal and
##      rarely wastes time on detours. Each link costs its length.
##   3. Return the route as points: [from, ...the dots..., to].
## Answers from node_path() are remembered (cached) until a link is added.
## Steering around nearby asteroids on the way is the mover's job; the
## graph only makes sure a route exists.
##
## Size levels: every dot and every link has a level, 0 for strike craft, 1
## corvettes, 2 frigates, 3 capital ships and 4 for the lanes and bases. A ship
## that asks at level L may use a dot or link whose level is L or higher, so a
## level 0 ship may use everything and a level 4 ship only the lanes and bases.
## The "small or not" calls (nearest(), node_path(), costs_to(), entry() and
## path()) are wrappers: small asks at level 0, not small at level 4. The
## matching *_level() calls take the level itself. The map builder still calls
## add_node() and connect_nodes() with a flag, which gives level 0 or level 4.
##
## A pilot's ship asks with its radius (path(from, to, small, radius)). The
## way onto the road map is then not the nearest dot but the cheapest one the
## ship can really fly to (entry()): of the dots within ENTRY_RANGE, the one
## with the smallest "distance to it + cost of the rest of the route" whose
## straight line is clear of every rock by the ship's radius plus
## ENTRY_MARGIN. When there is none, path() answers an empty route and sets
## no_entry, so the pilot gets out of the rocks first instead of flying at a
## dot that rocks hide. costs_to() gives the "cost of the rest of the route".
## A pilot also passes the dots it was stalled at (`banned`): the route goes
## round them for a while, for example through another jungle gate.
##
## WHO USES IT: MapBuilderRoute builds it (add_node(), connect_nodes()); it
## is kept as World.map.route. WorldSetup sets clear_fn and clear_pad_fn.
## path() is asked by AI pilots (PilotFlight, through JungleBigFeature
## .plan_route(), with the ship's radius; and PilotEscape.follow() when an
## escape ends: it plans the rest of the trip from the dot the escape led
## to), minions (World.lane_path_from() joins the lane through it, see
## WorldQueries), mining drones, repair bays, wards and the admiral's command
## desk (AdmiralCommand), these without a radius. PilotEscape also reads pos
## and jungle to choose the dots it aims at. main.gd prints node_count().
## The search's to-do list is a "heap" (RouteGraphHeap, next to this file).

## How far (world units) from a ship a dot may be and still serve as its way
## onto the road map (see entry()).
const ENTRY_RANGE := 2500.0
## The most dots entry() tests for a clear flight, cheapest first. A test is
## one asteroid line query, so this keeps a ship that sits in a pocket from
## costing much.
const ENTRY_TRIES := 12
## How far (world units) beyond its own radius a ship's flight to an entry dot
## must stay from every rock.
const ENTRY_MARGIN := 6.0
## How far (world units) from where a road is going seeing_dot() looks for a dot that sees it.
const SEE_RANGE := 8000.0
## The flight to an entry dot is tested from this far (world units) along the
## line, not from the ship itself: a ship pressed against a rock is inside the
## rock's margin, and its first few units would call every line blocked by
## the very rock it is leaving.
const ENTRY_START := 12.0
## Size level 0: strike craft may use every dot and link.
const LEVEL_STRIKE := 0
## Size level 1: corvettes.
const LEVEL_CORVETTE := 1
## Size level 2: frigates.
const LEVEL_FRIGATE := 2
## Size level 3: capital ships.
const LEVEL_CAPITAL := 3
## Size level 4: the lanes and the bases, which every ship may use.
const LEVEL_LANES := 4

## Where every dot is (index = dot number).
var pos: PackedVector2Array = PackedVector2Array()
## 1 = node lies inside the jungle (small ships only). Kept in step with
## `level`: 1 exactly when the dot's level is below LEVEL_LANES.
var jungle: PackedByteArray = PackedByteArray()
## The size level of every dot (index = dot number): a ship that asks at level
## L may use the dot when this is L or higher. A map builder may raise a dot's
## level after linking by writing level[i] directly (the new map's builder
## does), but then it must also write jungle[i] the same way.
var level: PackedByteArray = PackedByteArray()
## adj[i] = Array of [neighbor:int, small_only:bool, cost:float, level:int]
## (every link from dot i: the dot at the other end, whether it is
## small-ships-only, its length in world units, and its size level; the bool
## is true exactly when the level is below LEVEL_LANES).
var adj: Array = []
## Optional func(a: Vector2, b: Vector2) -> bool: true if a ship can fly
## straight from a to b (World sets it to an asteroid segment test). Used
## to enter/leave the graph at a node we can actually see.
var clear_fn: Callable = Callable()
## Optional func(a: Vector2, b: Vector2, pad: float) -> bool: true if a ship
## can fly straight from a to b keeping `pad` world units from every rock
## (World sets it to an asteroid segment test). Used to pick the dot a ship
## enters the graph at (entry()).
var clear_pad_fn: Callable = Callable()
## True when the last path() call that was given a ship radius found no dot
## the ship can fly to (so its route is empty), as opposed to an empty route
## for want of any way between the dots. PilotFlight reads it right after
## asking.
var no_entry := false
## How often seeing_dot() searched the dots since the map was made (for checks of the cost).
var looked_on := 0
## () -> int: the match's tick, for seeing_dot()'s memory; without it nothing is remembered. WorldSetup sets it.
var tick_fn: Callable = Callable()
## seeing_dot()'s answers of the tick `_seen_tick`: (point, level, pad) -> the dot or -1.
var _seen := {}
## The tick whose answers `_seen` holds.
var _seen_tick := -1
## Remembered node_path() answers: key (from, to, level) -> the dot list.
var _cache := {}
## Remembered costs_to() answers: key (to, level) -> the cost table.
var _cost_cache := {}


## Add a dot at `p` (`in_jungle` = small ships only) and return its number.
## A wrapper: a jungle dot gets level 0, any other dot level 4.
func add_node(p: Vector2, in_jungle: bool) -> int:
	return add_node_level(p, LEVEL_STRIKE if in_jungle else LEVEL_LANES)


## Add a dot at `p` with size level `lv` and return its number. The level is
## clamped into 0 to 4 (silently). A dot below level 4 is a jungle dot.
func add_node_level(p: Vector2, lv: int) -> int:
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	pos.append(p)
	jungle.append(1 if lv < LEVEL_LANES else 0)
	level.append(lv)
	adj.append([])
	return pos.size() - 1


## Link dots `a` and `b` both ways, costing the distance between them.
## `small_only` = only small ships may use this link. Linking a dot to
## itself does nothing. Forgets every remembered route (they may be
## shorter now). A wrapper: a small-only link gets level 0, any other level 4.
func connect_nodes(a: int, b: int, small_only: bool) -> void:
	connect_nodes_level(a, b, LEVEL_STRIKE if small_only else LEVEL_LANES)


## Link dots `a` and `b` both ways with size level `lv` (clamped into 0 to 4,
## silently), costing the distance between them. Linking a dot to itself does
## nothing. Forgets every remembered route. A second link on the same pair adds
## a second pair of entries, as connect_nodes() always did; for the routes it
## acts like the higher of the two levels, because a ship uses any entry whose
## level is high enough.
func connect_nodes_level(a: int, b: int, lv: int) -> void:
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	if a == b:
		return
	var cost := pos[a].distance_to(pos[b])
	(adj[a] as Array).append([b, lv < LEVEL_LANES, cost, lv])
	(adj[b] as Array).append([a, lv < LEVEL_LANES, cost, lv])
	_cache.clear()
	_cost_cache.clear()


## How many dots the graph has.
func node_count() -> int:
	return pos.size()


## Nearest node a ship of this kind may use, preferring one in clear line
## of sight. Playtest: the nearest node was often behind a rock wall, and
## ships next to the jungle pressed against it for minutes. So: of the 8
## nearest usable dots, nearest first, return the first one clear_fn says
## we can fly straight to; if none (or there is no clear_fn), the nearest.
## -1 if there are no usable dots. Big ships (`small` false) skip jungle
## dots. A wrapper: small asks at level 0, not small at level 4.
func nearest(p: Vector2, small: bool) -> int:
	return nearest_level(p, LEVEL_STRIKE if small else LEVEL_LANES)


## The same as nearest() for a ship that asks at size level `lv` (clamped into
## 0 to 4, silently): it may use the dots whose level is `lv` or higher.
func nearest_level(p: Vector2, lv: int) -> int:
	var cands := _by_distance(p, clampi(lv, LEVEL_STRIKE, LEVEL_LANES))
	if cands.is_empty():
		return -1
	# Prefer one we can see.
	if clear_fn.is_valid():
		for k in mini(8, cands.size()):
			var i: int = cands[k][1]
			if clear_fn.call(p, pos[i]):
				return i
	return cands[0][1]


## Every dot of level `lv` or higher as [its squared distance from `p`, its number], nearest first.
func _by_distance(p: Vector2, lv: int) -> Array:
	var cands: Array = []
	for i in pos.size():
		if level[i] < lv:
			continue
		cands.append([p.distance_squared_to(pos[i]), i])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	return cands


## The nearest dot of level `lv` or higher that sees `p` with `pad` world units to spare (a ship's radius and a margin),
## looked for when `near` (the dot nearest_level() takes) does not: no farther than SEE_RANGE. -1 when `near` sees `p` so,
## with a `pad` below 0 and when no dot in range does. The answer of a search is remembered until the next tick (ships
## ordered together ask for the same point); each search made is counted in `looked_on`.
func seeing_dot(p: Vector2, lv: int, near: int, pad: float) -> int:
	if near < 0 or pad < 0.0 or not clear_pad_fn.is_valid() or clear_pad_fn.call(p, pos[near], pad):
		return -1
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	var tick := int(tick_fn.call()) if tick_fn.is_valid() else -1
	if tick != _seen_tick:
		_seen.clear()
		_seen_tick = tick
	var key := Vector4(p.x, p.y, float(lv), pad)
	if _seen.has(key):
		return _seen[key]
	looked_on += 1
	var found := -1
	for c: Array in _by_distance(p, lv):
		if float(c[0]) > SEE_RANGE * SEE_RANGE:
			break
		var i: int = c[1]
		if clear_pad_fn.call(p, pos[i], pad):
			found = i
			break
	if tick >= 0:
		_seen[key] = found
	return found


## The dot the road from `from` to `to` ends at for a ship that asks at level `lv`: nearest_level(), and with a `see` of 0 or
## more the dot path_level() takes with it (no road, or one too long by the seeing dot: nearest_level() still).
func end_dot(from: Vector2, to: Vector2, lv: int, see: float) -> int:
	var near := nearest_level(to, lv)
	if see < 0.0:
		return near
	var was := no_entry
	var road := path_level(from, to, lv, 0.0, PackedInt32Array(), see)
	no_entry = was
	return dot_at(road[road.size() - 2]) if road.size() >= 3 else near


## Does the last dot of the road `road` see its end with `pad` world units to spare? False with a `pad` below 0.
func sees_end(road: PackedVector2Array, pad: float) -> bool:
	return pad >= 0.0 and road.size() >= 3 and clear_pad_fn.is_valid() and clear_pad_fn.call(road[road.size() - 1], road[road.size() - 2], pad)


## The length of the road `road`.
static func road_length(road: PackedVector2Array) -> float:
	var sum := 0.0
	for i in range(1, road.size()):
		sum += road[i - 1].distance_to(road[i])
	return sum


## Node indices from a to b (inclusive), or empty if unreachable.
## The A* search described at the top. Big ships (`small` false) may not
## use small-only links or jungle dots. Answers are remembered, except when
## some dots are `banned`: the route then goes round them (a ban never applies
## to the dots `a` and `b`) and is not remembered. A wrapper: small asks at
## level 0, not small at level 4.
func node_path(a: int, b: int, small: bool, banned := PackedInt32Array()) -> PackedInt32Array:
	return node_path_level(a, b, LEVEL_STRIKE if small else LEVEL_LANES, banned)


## The same as node_path() for a ship that asks at size level `lv` (clamped into
## 0 to 4, silently): it may not use a link or a dot (other than `a`) whose
## level is below `lv`.
func node_path_level(a: int, b: int, lv: int, banned := PackedInt32Array()) -> PackedInt32Array:
	if a < 0 or b < 0:
		return PackedInt32Array()
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	# Asked before? (The key packs a, b and the level into one number.)
	var key := (a * 65536 + b) * 8 + lv
	var use_cache := banned.is_empty()
	if use_cache and _cache.has(key):
		return _cache[key]
	# Per dot: g = cheapest known cost from a (INF = not reached yet),
	# came = the dot we reached it from (-1 = none), closed = 1 once its
	# cheapest cost is final.
	var n := pos.size()
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(INF)
	var came := PackedInt32Array()
	came.resize(n)
	came.fill(-1)
	var closed := PackedByteArray()
	closed.resize(n)
	# Binary heap of [f, node].
	# (f = cost so far + straight-line distance to b.)
	var heap: Array = []
	g[a] = 0.0
	RouteGraphHeap.push(heap, pos[a].distance_to(pos[b]), a)
	while not heap.is_empty():
		# Take the most promising dot. Skip it if it was already finished;
		# stop when we reach b.
		var cur: int = RouteGraphHeap.pop(heap)
		if closed[cur] == 1:
			continue
		if cur == b:
			break
		closed[cur] = 1
		# Try every link out of it that this ship may use.
		for e: Array in adj[cur]:
			var nb: int = e[0]
			if closed[nb] == 1:
				continue
			if int(e[3]) < lv:
				continue
			if level[nb] < lv:
				continue
			if nb != b and banned.has(nb):
				continue
			# A cheaper way to reach `nb`: remember it and add it to the heap.
			var ng: float = g[cur] + float(e[2])
			if ng < g[nb]:
				g[nb] = ng
				came[nb] = cur
				RouteGraphHeap.push(heap, ng + pos[nb].distance_to(pos[b]), nb)
	# Never reached b: no route (remembered too).
	var out := PackedInt32Array()
	if a != b and came[b] == -1:
		if use_cache:
			_cache[key] = out
		return out
	# Walk back from b to a along `came`, then turn the list around.
	var c := b
	while c != -1:
		out.append(c)
		if c == a:
			break
		c = came[c]
	out.reverse()
	if use_cache:
		_cache[key] = out
	return out


## The cost of the cheapest chain of links from every dot to dot `b` (index =
## dot number, INF = no way; the cost is the sum of the link lengths, in world
## units). A search from `b` outwards that follows the same rules as
## node_path() (big ships may not use small-only links or jungle dots). It is
## what lets entry() weigh every possible first dot at once. Answers are
## remembered until a link is added. An empty table for no dot (`b` below 0).
## A wrapper: small asks at level 0, not small at level 4.
func costs_to(b: int, small: bool) -> PackedFloat32Array:
	return costs_to_level(b, LEVEL_STRIKE if small else LEVEL_LANES)


## The same as costs_to() for a ship that asks at size level `lv` (clamped into
## 0 to 4, silently): it may not use a link or a dot whose level is below `lv`.
func costs_to_level(b: int, lv: int) -> PackedFloat32Array:
	if b < 0:
		return PackedFloat32Array()
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	var key := b * 8 + lv
	if _cost_cache.has(key):
		return _cost_cache[key]
	# g = cheapest known cost to b (INF = not reached yet); closed = 1 once final.
	var n := pos.size()
	var g := PackedFloat32Array()
	g.resize(n)
	g.fill(INF)
	var closed := PackedByteArray()
	closed.resize(n)
	var heap: Array = []
	g[b] = 0.0
	RouteGraphHeap.push(heap, 0.0, b)
	while not heap.is_empty():
		var cur: int = RouteGraphHeap.pop(heap)
		if closed[cur] == 1:
			continue
		closed[cur] = 1
		for e: Array in adj[cur]:
			var nb: int = e[0]
			if closed[nb] == 1:
				continue
			if int(e[3]) < lv:
				continue
			if level[nb] < lv:
				continue
			var ng: float = g[cur] + float(e[2])
			if ng < g[nb]:
				g[nb] = ng
				RouteGraphHeap.push(heap, ng, nb)
	_cost_cache[key] = g
	return g


## The dot a ship of radius `radius` at `p` should fly to first to join the
## road map on its way to dot `b`, or -1 when there is none. Of the usable
## dots within ENTRY_RANGE, the cheapest first ("distance to the dot" + "cost
## of the rest of the way to b", see costs_to()), the first whose straight
## line is clear of every rock by the radius plus ENTRY_MARGIN (at most
## ENTRY_TRIES are tested). Big ships (`small` false) skip jungle dots, and no
## dot in `banned` is used (PilotFlight bans a dot it was flying to when the
## ship got stalled on the way). Without a clear_pad_fn it is just nearest().
## A wrapper: small asks at level 0, not small at level 4.
func entry(p: Vector2, b: int, small: bool, radius: float, banned := PackedInt32Array()) -> int:
	return entry_level(p, b, LEVEL_STRIKE if small else LEVEL_LANES, radius, banned)


## The same as entry() for a ship that asks at size level `lv` (clamped into 0
## to 4, silently): it uses only the dots (and, through costs_to_level(), the
## links) whose level is `lv` or higher.
func entry_level(p: Vector2, b: int, lv: int, radius: float, banned := PackedInt32Array()) -> int:
	if b < 0:
		return -1
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	if not clear_pad_fn.is_valid():
		return nearest_level(p, lv)
	# Step 1: every usable dot in range that has a way on to b, with its total
	# cost, cheapest first (equal costs: the lower dot number).
	var costs := costs_to_level(b, lv)
	var cands: Array = []
	for i in pos.size():
		if level[i] < lv or costs[i] == INF or banned.has(i):
			continue
		var d := p.distance_to(pos[i])
		if d <= ENTRY_RANGE:
			cands.append([d + costs[i], i])
	cands.sort_custom(func(x, y): return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	# Step 2: the first one the ship can fly to. The line is tested from
	# ENTRY_START along it (see there).
	var pad := radius + ENTRY_MARGIN
	for k in mini(ENTRY_TRIES, cands.size()):
		var i: int = cands[k][1]
		var d := p.distance_to(pos[i])
		if d <= ENTRY_START or clear_pad_fn.call(p + (pos[i] - p) * (ENTRY_START / d), pos[i], pad):
			return i
	return -1


## The number of the dot at world position `p` (the position of a route
## waypoint), or -1 when no dot is within a unit of it.
func dot_at(p: Vector2) -> int:
	for i in pos.size():
		if pos[i].distance_squared_to(p) < 1.0:
			return i
	return -1


## World-space route from `from` to `to`. Empty if no route exists.
## Otherwise [from, ...the dots' positions..., to]. With a ship `radius` above 0
## the way onto the map is entry() (the cheapest dot the ship can fly to), and
## when there is none the route is empty and no_entry is true; with 0 it is the
## nearest dot, as for minions and drones. The dots in `banned` are not used: not as the way onto the map and not on the
## way (the route goes round them; with every route cut it is empty).
## A wrapper: small asks at level 0, not small at level 4.
func path(from: Vector2, to: Vector2, small: bool, radius: float = 0.0, banned := PackedInt32Array(), see := -1.0) -> PackedVector2Array:
	return path_level(from, to, LEVEL_STRIKE if small else LEVEL_LANES, radius, banned, see)


## The same as path() for a ship that asks at size level `lv` (clamped into 0
## to 4, silently). With a `see` of 0 or more (the room the last leg needs),
## when the dot nearest_level() takes for `to` does not see it so, the road
## ends at the seeing_dot() instead: if the ship has a road to it that is at
## most Rules.MOVE_DOT_MAX_EXTRA longer than the usual road (with no usual
## road, longer than the straight line).
func path_level(from: Vector2, to: Vector2, lv: int, radius: float = 0.0, banned := PackedInt32Array(), see := -1.0) -> PackedVector2Array:
	lv = clampi(lv, LEVEL_STRIKE, LEVEL_LANES)
	var b := nearest_level(to, lv)
	var usual := _road(from, to, b, lv, radius, banned)
	var far := seeing_dot(to, lv, b, see)
	if far < 0:
		return usual
	var usual_no_entry := no_entry
	var road := _road(from, to, far, lv, radius, banned)
	var base := from.distance_to(to) if usual.is_empty() else road_length(usual)
	if not road.is_empty() and road_length(road) - base <= Rules.MOVE_DOT_MAX_EXTRA:
		return road
	no_entry = usual_no_entry
	return usual


## path_level() with the dot `b` as the road's end; sets no_entry.
func _road(from: Vector2, to: Vector2, b: int, lv: int, radius: float, banned: PackedInt32Array) -> PackedVector2Array:
	var a: int
	no_entry = false
	if radius > 0.0:
		a = entry_level(from, b, lv, radius, banned)
		no_entry = a < 0 and b >= 0
	else:
		a = nearest_level(from, lv)
	var ids := node_path_level(a, b, lv, banned)
	var out := PackedVector2Array()
	if ids.is_empty():
		return out
	out.append(from)
	for i in ids:
		out.append(pos[i])
	out.append(to)
	return out
