class_name WorldHangar
extends RefCounted
## WHAT THIS IS: the hangar desk of the motherships. It launches pilots
## into space, docks them again, starts hyperspace launches to a repair
## bay.
##
## HOW IT WORKS: a pilot is always in one of four states
## (PilotProfile.state): "docked" (inside the mothership), "spooling"
## (waiting for a hyperspace jump), "flying" or "dead".
##   - launch() turns "docked" into "flying", makes the ship and empties the pilot's ledger (PilotProfile.ledger: what was bought has flown).
##   - try_dock() turns "flying" back into "docked" and removes the ship.
##     Docking repairs fully: the ship node goes away, but the pilot keeps
##     owning the hull and its modules for the next launch.
##   - hyperspace_launch() turns "docked" into "spooling". MatchRules.tick()
##     counts the spool down and then calls launch() with the bay.
##
## WHO USES IT: World makes one (World.hangar); World.launch(),
## World.hyperspace_launch() and
## World.try_dock() forward here. Callers: the hangar screen (hangar.gd),
## AI pilots (PilotAI), MatchRules, Ship (docking), main.gd and tests.

## The world (for motherships, teams, bays and the spawner).
var world: World


## Remember the world. World makes this part once.
func _init(w: World) -> void:
	world = w


## Launch docked pilot `p` in the hull they own. Returns the new ship, or
## null if they can't launch (not docked, no hull picked, or nowhere to
## launch from). `at_bay`: for a hyperspace launch, the friendly repair
## bay to appear at (only works while the team owns the Hyperspace Module).
## `at_point`: put the ship on this spot whatever the mothership's state (only a hyperspace jump already begun passes it,
## RedeployFeature.finish).
## `escape`: the ship its captain is abandoning (ShipWreck): the craft keeps its heading and speed.
func launch(p: PilotProfile, at_bay: RepairBay = null, at_point: Vector2 = Vector2.INF, escape: Ship = null) -> Ship:
	# Only a docked pilot who has picked a hull can launch.
	if p.state != "docked" or p.hull_id == "":
		return null
	var ms := world.mothership(p.team)
	var pos: Vector2
	var facing: float
	# Where the ship appears, best choice first. (a) Hyperspace: a random
	# spot 160 world units from the chosen bay, facing where the enemy
	# mothership started (map.mothership_pos).
	if at_point != Vector2.INF:
		pos = at_point
		facing = (world.map.mothership_pos[1 - p.team] - pos).angle() if escape == null else escape.rotation
	elif at_bay != null and is_instance_valid(at_bay) and at_bay.alive and world.teams[p.team].facilities.has("hyperspace"):
		pos = at_bay.global_position + Vector2.from_angle(randf() * TAU) * 160.0
		facing = (world.map.mothership_pos[1 - p.team] - pos).angle()
	# (b) Normally: the pilot's launch point off the mothership's bow,
	# pointing the way the mothership points.
	elif ms != null and ms.available():
		pos = ms.launch_point(p.slot, float(Ships.get_def(p.hull_id)["radius"]))
		facing = ms.rotation
	# (c) While the mothership is offline: a random spot 160 world units
	# from the anchored repair bay nearest to it, or no launch at all.
	else:
		var bay := world.best_bay(p.team, ms.global_position if ms != null else Vector2.ZERO)
		if bay == null:
			return null
		pos = bay.global_position + Vector2.from_angle(randf() * TAU) * 160.0
		facing = (world.map.mothership_pos[1 - p.team] - pos).angle()
	# Make the ship and give it a driver: the keyboard and mouse
	# (PlayerController) for a human, the pilot's AI brain otherwise.
	var s := world.spawner.spawn_pilot_ship(p, pos, facing)
	var dep: Deputy = world.orders.deputy if world.orders != null else null
	var deputy_flies := dep != null and dep.flies_seat and p.role == "admiral"
	if p.is_human and deputy_flies:
		# (The deputy's launch of the human's own seat: a driver that gives the ship back on the human's first flying control.)
		s.controller = dep.drive_launch(s, world.pilot_ai.get(p) as PilotAI)
	else:
		s.controller = PlayerController.new(world) if p.is_human else world.pilot_ai.get(p)
	p.ship = s
	p.state = "flying"
	# The wait a gun carried across the dock: letting go of fire ends it, as before the dock.
	if p.dock_latch:
		p.dock_latch = false
		for m: WeaponMount in s.mounts:
			if m.is_bolt or m.run != null:
				m.out_latch = true
	# Everything the pilot bought while docked has flown now: the ledger forgets it (CS2's flown mark).
	p.ledger.clear()
	if escape != null:
		s.velocity = escape.velocity
		s.escape_craft = true
	# The pilot's wingmen (if any) launch with them and take their places.
	Squads.on_leader_launch(world, p, s, at_point)
	# An admiral flying their own ship has left the admiral's chair.
	if p.role == "admiral":
		world.teams[p.team].admiral_docked = false
	Events.cue.emit("launch", pos)
	return s


## Hyperspace launch (needs the Hyperspace Module): docked pilot `p` spools
## up for World.HYPERSPACE_SPOOL seconds (6), then appears at repair bay
## `bay` (MatchRules.tick finishes it). Returns "" or why not (shown to the
## player).
func hyperspace_launch(p: PilotProfile, bay: Unit) -> String:
	# Feature hook (Forward Redeploy): the jump may go to a repair bay or a
	# turret and spools for 4 s (RedeployFeature.start).
	if world.features.has("redeploy"):
		return (world.features["redeploy"] as RedeployFeature).start(p, bay)
	# Check every reason it can't happen, in order.
	if p.state != "docked":
		return "You must be docked at the mothership"
	if not world.teams[p.team].facilities.has("hyperspace"):
		return "Needs the Hyperspace Module"
	if bay == null or not is_instance_valid(bay) or not bay.alive or not (bay as RepairBay).is_anchored():
		return "That repair bay is gone"
	if p.hull_id == "":
		return "Pick a ship first"
	# Start the spool: respawn_t doubles as the spool countdown.
	p.state = "spooling"
	p.respawn_t = World.HYPERSPACE_SPOOL
	p.spool_bay = bay as RepairBay
	return ""


## Dock flying ship `s` at its mothership if it is close enough. Returns
## true if it docked. A human gets a short message when they can't.
## `from_anywhere` (only the Recall feature passes true) skips the distance
## test: the ship docks wherever it is. A bought ship (its profile is a crew)
## never docks: a docked crew would vanish from the fleet and the cap. A pilot's
## wingman is the exception (its crew has a wing seat number): it docks with its leader.
func try_dock(s: Ship, from_anywhere: bool = false) -> bool:
	# Step 0: a bought ship stays out.
	if s.profile != null and s.profile.is_crew and s.profile.slot < Crew.WING_SLOT_FIRST:
		return false
	# The mothership must be working, and the ship within its dock radius
	# of the hull.
	var ms := world.mothership(s.team)
	if ms == null or not ms.available():
		if s.profile.is_human:
			Events.toast.emit("Can't dock: the mothership is offline.")
		return false
	if not from_anywhere and ms.hull_dist(s.global_position) > ms.dock_radius():
		if s.profile.is_human:
			Events.toast.emit("Fly closer to the mothership to dock.")
		return false
	# The pilot keeps the modules and goes back inside. This happens before
	# the ship is removed, so the removal does not count as a death.
	var p := s.profile
	p.modules.assign(s.modules)
	p.state = "docked"
	p.ship = null
	# A gun that was out, or still waits for a new press, keeps that wait across the dock while fire is held.
	p.dock_latch = false
	if s.parts != null and s.parts.model and s.controls.fire:
		for m: WeaponMount in s.mounts:
			if (m.is_bolt or m.run != null) and (m.out_latch or s.gun_is_out(m)):
				p.dock_latch = true
	if p.role == "admiral":
		world.teams[p.team].admiral_docked = true
		# The deputy's trip goes out again only by the deputy's own launch, which says so anew: the person's launch of
		# their seat right after this dock is their own, before the field has looked.
		var dep: Deputy = world.orders.deputy if world.orders != null else null
		if dep != null and p.is_human and Game.variant("deputy_hand") != "off":
			dep.flies_seat = false
	# The ship and its escort and kit drones leave the match quietly (no
	# kill rewards).
	s.alive = false
	for d in s.escort_drones + s.kit_drones:
		if is_instance_valid(d) and d.alive:
			world.combat.kill_silently(d)
	world.remove_unit(s)
	Events.cue.emit("ui", ms.global_position)
	return true
