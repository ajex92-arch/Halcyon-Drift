class_name MiningDrone
extends Unit
## WHAT THIS IS: a small robot ship that flies to an ore node, cuts ore
## (the game's money) from its rocks, and carries it home to the
## mothership. DESIGN.md A7.
##
## HOW IT WORKS: it is always in one of four moods, kept in `state`:
##   "out"   fly to the chosen node along the route map's big-ship links
##           (the lanes), then to the best rock there. With no rock of 20 ore
##           there it chooses again, but in a human Admiral's team one that
##           was sent there, or that keeps the node as its own, flies to the
##           node's edge and waits;
##   "mine"  sit at the rock and cut ore (mine_rate per second) until the
##           hold is full or the rock runs dry;
##   "home"  fly back to the drop-off point beside the mothership and hand
##           the ore over;
##   "idle"  no node to go to: wait beside the mothership and try again
##           every 3 s.
## Ore pays ONLY when it is delivered (Economy.deliver_ore): 60% to the
## team treasury, 40% split among living pilots, plus an escort bonus for
## pilots who flew near the drone on the trip. Enemy pilots get a bounty
## for shooting it down, and the team remembers where it lost drones, so
## for a while new trips avoid that node (TeamState.note_drone_loss).
##
## `assign` is the node the admiral ordered it to ("" = automatic:
## World.best_node_for_drone() picks the best node each trip). In the team of
## a human Admiral an automatic drone picks once and then stays (`kept`, the
## rule "drone_stay"): it picks anew only after a release, or when its node is
## held by the enemy or gone.
##
## WHO USES IT: TeamState's drone line (TeamDrones: free drones and the ones
## the admiral orders) and WorldSetup (the starting drones) make them
## through World.spawn_mining_drone -> WorldSpawner, which calls setup().
## World calls sim_update() every tick. The DRONE_SEND order calls send_to() or
## release(), which change `assign` (AdmiralCommand carries it out);
## WorldResearch changes hull_max and capacity after research; WorldMining
## counts drones per node (node_id); Economy reads `escorts`; UnitVisual
## draws cargo, capacity, state and rock, and the cargo words ("Ore 120/300",
## cargo_words) by a drone the pointer is over.

## The screen pixels around a drone's middle inside which the pointer counts as being over it
## (cargo_shown).
const CARGO_HOVER_PX := 14.0
## How far from a node's middle a drone that waits there may be (world units).
const WAIT_REACH := MapLayout.NODE_RADIUS + 200.0
## What Help and the drone box say of the drones that stay (DRAFT).
const STAY_WORDS := "A drone without your order stays at the first field it picks."

## The node id the admiral ordered it to, or "" to choose automatically.
var assign := ""
## The node it last picked by itself; a free drone of a human Admiral's team stays there (_go_out()).
var kept := ""
## The id of the node it is flying to or mining now ("" for none).
var node_id := ""
## Which rock of that node it is going to or mining (an index into the
## node's ore lists), or -1 for none yet.
var rock := -1
## Its mood: "out", "mine", "home" or "idle" (see HOW IT WORKS).
var state := "out"
## Ore in the hold right now.
var cargo := 0.0
## The most ore the hold takes: 300 x (1 + the team's mining capacity
## research).
var capacity := 300.0
## How fast it cuts ore, in ore per second.
var mine_rate := 40.0
## Top speed, in world units per second (1 world unit is about one pixel at
## normal zoom).
var speed := 460.0
## How fast it can change its velocity, in world units per second, per
## second.
var accel := 300.0
## The route it is following: points in world positions.
var path := PackedVector2Array()
## Which point of `path` it is flying to (an index).
var path_i := 0
## The pilots who escorted it on this trip: PilotProfile -> true (used as
## a set: only the keys matter). Cleared at each delivery.
var escorts := {}
## Seconds until the next escort check (every 0.5 s).
var escort_t := 0.0
## A reusable list for the asteroid search in Steer.avoid_rocks().
var _rocks := PackedInt32Array()
## A reusable list for searching the spatial hash (World.unit_hash, a grid
## that quickly finds the units near a point).
var _scratch: Array = []


## Set up a mining drone for team `t` at `at`, ordered to node `assigned`
## ("" = choose automatically), and send it out at once.
## WorldSpawner.spawn_mining_drone() calls this.
func setup(w: World, t: int, at: Vector2, assigned: String) -> void:
	# Step 1: who and what we are; drone armour and mining capacity research
	# make the hull and the hold bigger.
	world = w
	team = t
	kind = Unit.K_MINING_DRONE
	size_class = Rules.SIZE_SMALL
	var d: Dictionary = Structures.MINING_DRONE
	radius = float(d["radius"])
	speed = float(d["speed"])
	accel = float(d["accel"])
	vision_radius = float(d["vision"])
	var ts: TeamState = w.teams[t]
	hull_max = float(d["hp"]) * (1.0 + ts.drone_armor)
	hull = hull_max
	capacity = float(d["capacity"]) * (1.0 + ts.mining_capacity)
	mine_rate = float(d["mine_rate"])
	assign = assigned
	# Step 2: where we start. Drones take no part in physics bumps (layer
	# and mask 0): they move by setting `position`.
	position = at
	collision_layer = 0
	collision_mask = 0
	display_name = "Mining drone"
	# Step 3: off we go.
	_go_out()


## Start a trip out: pick the node (the admiral's, the one it keeps, or the
## best one), and get a route there. With no node to go to, wait ("idle").
func _go_out() -> void:
	state = "out"
	rock = -1
	if assign == "" and (not _stays() or _lost(world.node_by_id(kept))):
		kept = world.best_node_for_drone(team, global_position)
	node_id = assign if assign != "" else kept
	var n := world.node_by_id(node_id)
	if n == null:
		state = "idle"
		path = PackedVector2Array()
		return
	# Big-ship links only for a node in a lane, so drones keep to the lanes;
	# the jungle roads (small ships only) for an ore node in the jungle, which
	# is the only place ore is.
	path = world.map.route.path(global_position, n.global_position, _in_jungle(n))
	path_i = 0


## The words that say how much ore a drone carries, for example "Ore 120/300": the cargo and the
## most the hold takes, rounded to whole ore. The word "Ore" keeps it apart from the X/Y figure of
## an ore node. UnitVisual draws it by the drone.
static func cargo_words(cargo: float, capacity: float) -> String:
	return "Ore %d/%d" % [roundi(cargo), roundi(capacity)]


## Should the cargo words show by a drone? When the drone is selected, or when the pointer (`pointer`,
## a world position) is over it: within the drone's drawn size (`radius` x 1.2) of its middle `at`, or
## within CARGO_HOVER_PX screen pixels of it, whichever is more. `px` is the world units per screen
## pixel, so the reach stays CARGO_HOVER_PX pixels at any zoom.
static func cargo_shown(pointer: Vector2, at: Vector2, px: float, radius: float, selected: bool) -> bool:
	return selected or pointer.distance_to(at) <= maxf(radius * 1.2, CARGO_HOVER_PX * px)


## Send this drone to ore node `target_node` (the DRONE_SEND order calls it):
## the node becomes the one it is ordered to (`assign`) and it goes there
## straight away, whatever it carries. What it does now depends on its mood:
## "out" turns toward the new node; "mine" leaves its rock (a rock is chosen
## again at the new node) and keeps the ore it has; "home" turns round and
## keeps the ore (it hands the ore over on its next trip home, not this one);
## "idle" goes out. At the new node it tops up its hold and delivers on the
## trip home that follows, and every later trip goes to the same node.
func send_to(target_node: String) -> void:
	assign = target_node
	_go_out()


## Take the admiral's order off this drone (the DRONE_SEND order with no node): it finishes the trip it
## is on and chooses its own node for the next one, once more if it keeps one.
func release() -> void:
	assign = ""
	kept = ""


## Is this a drone without an order that stays at node `id`? (DroneBox's Release frees these too.)
func keeps(id: String) -> bool:
	return assign == "" and node_id == id and kept == id and _stays()


## Does this drone keep a node of its own? Only in the team of a human Admiral, and not in a recording made
## before the rule "drone_stay".
func _stays() -> bool:
	return world.teams[team].admiral == "human" and Game.variant("drone_stay") != "off"


## Is node `n` lost to a drone that keeps it: gone, or held by the enemy?
func _lost(n: ResourceNode) -> bool:
	return n == null or n.owner_team() == Rules.enemy_of(team)


## Would it wait at its node while that is dry? A human Admiral's drone does at the node it was sent to, and a
## free one at the node it keeps; neither in a recording made before the rule "drone_stay".
func _holds_node() -> bool:
	return _stays() and (assign == node_id or (assign == "" and kept == node_id))


## Is it waiting at its node now: by it, with no rock there to mine? (AlertRules and DroneBox ask.)
func waits() -> bool:
	var n := world.node_by_id(node_id)
	return alive and state == "out" and rock < 0 and n != null and _holds_node() and n.best_rock(global_position) < 0 and global_position.distance_to(n.global_position) <= WAIT_REACH


## Start the trip home: get a route to the drop-off point beside our
## mothership.
func _go_home() -> void:
	state = "home"
	path = world.map.route.path(global_position, world.drop_off_point(team, global_position), _in_jungle(world.node_by_id(node_id)))
	path_i = 0


## Is ore node `n` (null for none) in the jungle, where only the jungle roads
## lead? Then the trip out and the trip home use them.
func _in_jungle(n: ResourceNode) -> bool:
	return n != null and (n.node_kind == "jungle_team" or n.node_kind == "jungle_shared")


## One tick of `dt` seconds: note escorts, then do whatever our mood says.
## World calls it every tick.
func sim_update(dt: float) -> void:
	if not alive:
		return
	if flash > 0.0:
		flash = maxf(0.0, flash - dt)
	# Step 1: every 0.5 s, note the friendly pilots flying near us.
	escort_t -= dt
	if escort_t <= 0.0:
		escort_t = 0.5
		_note_escorts()
	match state:
		"idle":
			# Wait 700 world units to the left (team 0) or right (team 1) of
			# our mothership's centre, spread up and down by our uid so idle
			# drones don't stack. Every 3 s try to go out again (the time of
			# the last try is kept in the node's "metadata", a little named
			# value Godot lets us store on any node).
			_steer_to(world.mothership(team).global_position + Vector2(-700.0 if team == 0 else 700.0, float(uid % 7 - 3) * 80.0), dt, 200.0)
			if world.time - float(get_meta("idle_t", 0.0)) > 3.0:
				set_meta("idle_t", world.time)
				_go_out()
		"out":
			# The node is gone: choose again.
			var n := world.node_by_id(node_id)
			if n == null:
				_go_out()
				return
			# Choose a rock at the node, if we have none yet.
			if rock < 0:
				rock = n.best_rock(global_position)
				if rock < 0:
					# A person's drone with a node of its own flies on to its edge and waits there for a rock to fill.
					if _holds_node():
						# A kept node the enemy has taken: leave it, when there is another to go to.
						if assign == "" and _lost(n) and world.best_node_for_drone(team, global_position) != node_id:
							_go_out()
							return
						# Brake where the braking ends at the edge.
						if global_position.distance_to(n.global_position) > MapLayout.NODE_RADIUS + velocity.length_squared() / (2.0 * accel):
							_follow(n.global_position, dt)
						else:
							path_i = maxi(0, path.size() - 1)  # the route is done: a rock that fills is flown to directly
							velocity = velocity.move_toward(Vector2.ZERO, accel * dt)
							position += velocity * dt
						return
					# Node is dry; try somewhere else.
					node_id = ""
					_go_out()
					return
			# Close to the rock (its radius + 50): stop and start mining.
			# Otherwise keep flying.
			var target := n.ore_pos[rock]
			if global_position.distance_to(target) < n.ore_r[rock] + 50.0:
				state = "mine"
				velocity = Vector2.ZERO
			else:
				_follow(target, dt)
		"mine":
			# The node or rock is gone: go home with what we have.
			var n := world.node_by_id(node_id)
			if n == null or rock < 0:
				_go_home()
				return
			# Cut ore, slow to a stop (we don't move while mining) and face
			# the rock.
			cargo += n.take_ore(rock, mine_rate * dt)
			velocity = velocity.move_toward(Vector2.ZERO, accel * dt)
			rotation = (n.ore_pos[rock] - global_position).angle()
			# Hold full: go home. Rock dry (under 1 ore): pick another rock
			# here; if none is left, go home with any cargo, or else find a
			# new node.
			if cargo >= capacity - 0.01:
				_go_home()
			elif n.ore[rock] < 1.0:
				rock = n.best_rock(global_position)
				if rock < 0:
					if cargo > 0.0:
						_go_home()
					else:
						_go_out()
				else:
					state = "out"
		"home":
			# Within 140 of the mothership's hull: deliver (only now does the
			# ore pay), forget this trip's escorts and go out again.
			# Otherwise keep flying to the drop-off point.
			var drop := world.drop_off_point(team, global_position)
			if world.drop_off_dist(team, global_position) < 140.0:
				if cargo > 0.0:
					Economy.deliver_ore(world, team, cargo, self)
				cargo = 0.0
				escorts.clear()
				_go_out()
			else:
				_follow(drop, dt)


## Fly along our route toward `final` for one step of `dt` seconds. We aim
## at the route's next point (moving on within 500 of it), and at `final`
## itself once on the last leg, or when there is no route.
func _follow(final: Vector2, dt: float) -> void:
	if path.size() > 0:
		path_i = Steer.advance(path, path_i, global_position, 500.0)
		var tgt := path[path_i] if path_i < path.size() - 1 else final
		_steer_to(tgt, dt, 120.0)
	else:
		_steer_to(final, dt, 120.0)


## Fly toward `target` for one step of `dt` seconds, slowing down within
## `arrive` world units of it, sliding around asteroids, and facing the way
## we fly (when faster than 10 world units per second).
func _steer_to(target: Vector2, dt: float, arrive: float) -> void:
	velocity = Steer.seek(global_position, velocity, target, speed, accel, dt, arrive)
	velocity += Steer.avoid_rocks(world.asteroids, global_position, radius, velocity * 0.3, _rocks) * dt
	position += velocity * dt
	if velocity.length_squared() > 100.0:
		rotation = velocity.angle()


## Remember every friendly pilot whose ship is within Rules.ESCORT_RANGE
## (1,100 world units) of us: they share the escort bonus on delivery. The
## crew of a bought ship is not a pilot and takes no share.
func _note_escorts() -> void:
	for u: Unit in world.unit_hash.query(global_position, Rules.ESCORT_RANGE, _scratch):
		if u is Ship and u.team == team and u.alive and u.global_position.distance_to(global_position) < Rules.ESCORT_RANGE:
			var p: PilotProfile = (u as Ship).profile
			if p != null and not p.is_crew:
				escorts[p] = true


## Combat.kill() calls this when we are shot down: a small explosion, and
## our team remembers that it lost a drone at this node (so new trips avoid
## it for a while).
func on_killed(_info: DamageInfo) -> void:
	world.effects.explosion(global_position, 40.0, Palette.team(team))
	world.teams[team].note_drone_loss(node_id, world.time)
