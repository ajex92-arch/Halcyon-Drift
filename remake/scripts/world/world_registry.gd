class_name WorldRegistry
extends RefCounted
## WHAT THIS IS: the World's address book of units. It hands out id
## numbers, keeps the unit lists sorted by kind (ships, minions, turrets,
## ...), and files every unit into the spatial hashes once a tick.
##
## HOW IT WORKS: making a unit always goes the same four steps:
##   1. make the unit's node from its scene file ("instantiate"),
##   2. attach(): give it an id and the world link, and add it to the scene
##      tree (only then does its global_position work),
##   3. the unit's own setup() (this decides its kind),
##   4. index(): put it in World.units and in the list for its kind.
## When a unit dies, remove() takes it out of the lists again. Once a tick,
## rebuild_hashes() files every live unit into the spatial hashes (a
## spatial hash is a grid over the map; each unit is filed under the grid
## square it sits in, so "who is near here?" is quick to answer).
##
## WHO USES IT: World makes one (World.registry). WorldSpawner and
## WorldSetup call attach() and index(); World.next_uid() and
## World.remove_unit() forward here (Combat calls remove_unit() for every
## death); World's tick calls rebuild_hashes(). The lists themselves stay
## on World (World.units, World.ships, ...) because many files read them.

## The world whose lists we keep.
var world: World
## The last id number handed out (0 = none yet).
var last_uid := 0


## Remember the world. World makes this part once.
func _init(w: World) -> void:
	world = w


## A new, unique id number for a unit: 1, 2, 3, ...
func next_uid() -> int:
	last_uid += 1
	return last_uid


## Step 2 of making a unit: give it an id and the world link, and put it
## into the scene tree under World.units_root.
func attach(u: Unit) -> void:
	u.uid = next_uid()
	u.world = world
	world.units_root.add_child(u)


## Step 4 of making a unit: add it to World.units and to its kind's list.
func index(u: Unit) -> void:
	world.units.append(u)
	world.by_uid[u.uid] = u
	# Start hidden if the viewer can't see it (never with No fog on, FogOff). The visibility pass only
	# reaches each team every 0.2 s, and a fresh enemy unit must not pop
	# out of the fog in the meantime.
	if world.viewer_team >= 0 and not FogOff.is_on() and u.team != world.viewer_team and world.vision != null:
		if not world.vision.is_visible(world.viewer_team, u.global_position):
			u.visible = false
	# The list for its kind. (Motherships have none here: WorldSetup puts
	# them in World.motherships. Derelicts are the K_MONSTER kind.)
	match u.kind:
		Unit.K_SHIP:
			world.ships.append(u)
		Unit.K_MINION:
			world.minions.append(u)
		Unit.K_TURRET:
			world.turrets.append(u)
		Unit.K_POST:
			world.posts.append(u)
		Unit.K_BAY:
			world.bays.append(u)
		Unit.K_WARD:
			world.wards.append(u)
		Unit.K_MINING_DRONE:
			world.mining_drones.append(u)
		Unit.K_REPAIR_DRONE:
			world.repair_drones.append(u)
		Unit.K_MONSTER, Unit.K_SNUB:
			world.monsters.append(u)
		Unit.K_PRACTICE_DRONE:
			world.practice_drones.append(u)


## Take unit `u` out of World.units and its kind's list, and free its node
## at the end of the frame (queue_free). A mothership's node is kept (it
## stays in World.motherships).
func remove(u: Unit) -> void:
	# A wreck that was lying left every list when its captain did: only the node is left (and its pilot may fly again).
	if u is Ship and (u as Ship).wreck != null and (u as Ship).wreck.lying:
		world.wrecks.erase(u)
		u.queue_free()
		return
	world.units.erase(u)
	world.by_uid.erase(u.uid)
	match u.kind:
		Unit.K_SHIP:
			world.ships.erase(u)
			# A leaving ship ends its pilot's refused commitment (PilotRun.ship_lost(); nothing with damage_model off).
			var gone := u as Ship
			var brain := gone.controller as PilotAI
			if brain == null and gone.profile != null:
				brain = world.pilot_ai.get(gone.profile) as PilotAI
			if brain != null:
				brain.run.ship_lost()
			# A pilot whose flying ship is removed has died: start their
			# respawn. (Docking sets the pilot to "docked" and clears
			# profile.ship first, so a docked ship never counts as a death.)
			var s := u as Ship
			if s.profile != null and s.profile.ship == s and s.profile.state == "flying":
				world.rules.on_pilot_died(s.profile)
		Unit.K_MINION:
			world.minions.erase(u)
		Unit.K_TURRET:
			world.turrets.erase(u)
		Unit.K_POST:
			world.posts.erase(u)
		Unit.K_BAY:
			world.bays.erase(u)
		Unit.K_WARD:
			world.wards.erase(u)
		Unit.K_MINING_DRONE:
			world.mining_drones.erase(u)
		Unit.K_REPAIR_DRONE:
			world.repair_drones.erase(u)
		Unit.K_MONSTER, Unit.K_SNUB:
			world.monsters.erase(u)
		Unit.K_PRACTICE_DRONE:
			world.practice_drones.erase(u)
	# (A ship that is becoming a wreck keeps its node.)
	if u.kind != Unit.K_MOTHERSHIP and not (u is Ship and (u as Ship).wreck != null):
		u.queue_free()


## Once a tick: empty both spatial hashes and file every live unit (except
## motherships) into World.unit_hash. Units whose hit shape reaches farther
## from the centre than Projectiles.HASH_PAD (60 world units: Unit.hit_reach())
## also go into World.big_hash,
## counted in World.big_count. Pilot ships also go into World.ship_hash, in
## the same order, so its searches list the same ships as unit_hash's.
func rebuild_hashes() -> void:
	var unit_hash := world.unit_hash
	var big_hash := world.big_hash
	var ship_hash := world.ship_hash
	unit_hash.clear()
	big_hash.clear()
	ship_hash.clear()
	var big_count := 0
	# Speed: the grid that holds every unit and the ships' grid are filled here by hand (a call a unit costs too much).
	# This is SpatialHash.insert(), step for step, twice: keep the three alike. Big units still go through insert().
	# The ships' grid takes the same cell number, so it is filled by hand only while the two grids are of one size.
	var ships_by_hand := ship_hash.cols == unit_hash.cols and ship_hash.rows == unit_hash.rows
	var s_cells := ship_hash.cells
	var s_used := ship_hash.used
	var s_lo := ship_hash.row_lo
	var s_hi := ship_hash.row_hi
	var cells := unit_hash.cells
	var used := unit_hash.used
	var row_lo := unit_hash.row_lo
	var row_hi := unit_hash.row_hi
	var cols := unit_hash.cols
	var last_col := cols - 1
	var last_row := unit_hash.rows - 1
	for u in world.units:
		if u.alive and u.kind != Unit.K_MOTHERSHIP:
			var p := u.global_position
			var cx := clampi(int(p.x / SpatialHash.CELL), 0, last_col)
			var cy := clampi(int(p.y / SpatialHash.CELL), 0, last_row)
			var idx := cx + cy * cols
			var cell: Array = cells[idx]
			if cell.is_empty():
				used.append(idx)
				if cx < row_lo[cy]:
					row_lo[cy] = cx
				if cx > row_hi[cy]:
					row_hi[cy] = cx
			cell.append(u)
			if u is Ship:
				if ships_by_hand:
					var own: Array = s_cells[idx]
					if own.is_empty():
						s_used.append(idx)
						if cx < s_lo[cy]:
							s_lo[cy] = cx
						if cx > s_hi[cy]:
							s_hi[cy] = cx
					own.append(u)
				else:
					ship_hash.insert(u)
				(u as Ship).filed_at = p
			# hit_reach() is asked only of a unit that can reach past the pad: a capsule hull, or a body over half the
			# pad wide (a hit circle is never twice its body's radius).
			if (u.hit_r > 0.0 or u.radius * 2.0 > Projectiles.HASH_PAD) and u.hit_reach() > Projectiles.HASH_PAD:
				big_hash.insert(u)
				big_count += 1
	# The three packed lists were copies while they were written: put them back.
	unit_hash.used = used
	unit_hash.row_lo = row_lo
	unit_hash.row_hi = row_hi
	if ships_by_hand:
		ship_hash.used = s_used
		ship_hash.row_lo = s_lo
		ship_hash.row_hi = s_hi
	world.big_count = big_count
