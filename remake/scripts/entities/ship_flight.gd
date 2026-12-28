class_name ShipFlight
extends RefCounted
## WHAT THIS IS: the "flight model" of a pilot ship (a part of Ship, kept in
## its own file): how the stick and engine buttons turn into turning,
## speeding up, sliding and bumping into asteroids.
##
## HOW IT WORKS: this is a "static library": it keeps no memory of its own.
## Each function is handed the ship and changes the ship's own rotation,
## velocity and flags. The flight is "Newtonian-lite" (ported from v1, the
## first version of the game): like in real space, a ship keeps drifting the
## way it was going until thrust pushes it elsewhere, but with a few helpers
## so it stays easy to fly:
##   - fly() turns the nose toward controls.face_point (slower at high
##     speed), fires the main engine, reverse and side thrusters, handles
##     boost, gently pulls the speed back down to the top speed, and (with
##     flight assist on) damps sideways drift. While a ship is on a torpedo
##     run (Ship.run_locked()) it holds its heading instead: it does not
##     turn, it ignores sideways thrust, and sideways drift is damped whatever
##     the flight assist says; the main engine and the brake still work.
##     A hard turn costs speed on the hulls whose handling row sets turn_cost
##     (all six small ships: the Scout, Fighter, Lance, Light Bomber, Bomber and
##     Heavy Bomber): the part of the steering turn above the
##     free share (turn_free) of the turning speed shrinks the speed each tick.
##     The Fighter's drift (a hull whose handling row has "drift_turn"): when controls.drift asks for it (a human's Shift with W
##     and S let go, or the computer's own rule),
##     at or above "drift_min" of the hull's normal top speed (drift_floor()), the main engine is cut, the velocity is kept (no flight assist, no turn cost) and the
##     nose turns "drift_turn" times as fast, for "drift_drain" energy a second (see _drift_mul()).
##   - move() actually moves the ship with Godot's move_and_slide(), which
##     slides along anything solid instead of passing through it, adds a
##     small bounce, and makes hard crashes hurt (gently). Touching anything
##     solid also cancels a torpedo run that is on (RunGun.cancel()).
## Speeds are in world units per second (1 world unit is about one pixel at
## normal zoom); engine pushes are in world units per second, per second.
##
## WHO USES IT: only Ship.sim_update(), every tick: fly(), then move().
## The numbers it uses (f_max, f_accel, ...) come from ShipStats.


## How far from zero the W and S keys (controls.forward) may be and still count as let go for a drift. The boost itself needs W above
## 0.2, so a drift and a boost never both hold. PlayerController (drift_keys()) and PilotCombat read it.
const DRIFT_W_BAND := 0.2
## A drift needs more energy than this: the flight refuses one at or under it, and the computer neither starts nor holds one.
const DRIFT_MIN_ENERGY := 2.0
## The boost comes by itself after this many seconds of W at top speed in a straight line.
const AUTO_BOOST_SECS := 1.5
## "At top speed": the speed along the nose is at least this share of the top speed.
const AUTO_BOOST_SPEED := 0.98
## "Holds W": controls.forward at this or more (a creep in a fight does not count).
const AUTO_BOOST_W := 0.9
## "A straight line": the nose stays within this (radians) of the heading it had when the run began.
const AUTO_BOOST_TURN := 0.2
## The boost never starts or goes on by itself when this tick's payment would leave less than this share of the battery,
## so a full-grown hit on the shields still fits in it (a DRAFT number for the designer). The key still boosts.
const AUTO_BOOST_ENERGY := 0.35
## After a drift ends no boost works for this many seconds. Nothing pushes the ship when a drift ends.
const DRIFT_NO_BOOST := 0.6


## The slowest speed (world units a second) at which `ship`'s hull can drift: the row's drift_min times the hull's normal top speed
## (Handling.top_speed(): its own, with even energy routing, before tech, gear, parts and buffs). 409.6 for the Fighter.
static func drift_floor(ship: Ship) -> float:
	var row: Dictionary = Handling.row(ship.hull_id)
	return float(row.get("drift_min", 0.0)) * Handling.top_speed(ship.hull_id)


## The turn multiple of the drift for this tick, with its energy paid, or 0.0 when the ship is not drifting. A drift runs when
## controls.drift asks for it (who writes it: ShipControls) with W and S let go (within DRIFT_W_BAND), on a hull whose handling row has "drift_turn" above 0 (the Fighter),
## at `speed` of at least drift_floor() (a share of the hull's normal top speed), not on a torpedo run (`run`), with the booster working (Ship.can_boost), no
## lockout (Ship.systems_off) and more than DRIFT_MIN_ENERGY energy, paying "drift_drain" energy a second. A replay works the
## ask out from the recorded keys. The multiple is the row's
## "drift_turn" times the larger of the ship's "turn_pct" and "drift_pct" bonuses. Cheap checks come first: most ticks of most
## ships stop at the first line.
static func _drift_mul(ship: Ship, c: ShipControls, dt: float, run: bool, speed: float) -> float:
	# Outside the band the engine (and with W above it the boost) is what flies, so the two costs never meet.
	if not c.drift or run or absf(c.forward) > DRIFT_W_BAND:
		return 0.0
	var row: Dictionary = Handling.row(ship.hull_id)
	var base: float = float(row.get("drift_turn", 0.0))
	if base <= 0.0 or not ship.can_boost or ship.systems_off() or ship.energy.value <= DRIFT_MIN_ENERGY:
		return 0.0
	if speed < drift_floor(ship):
		return 0.0
	if not ship.energy.spend(float(row.get("drift_drain", 0.0)) * dt):
		return 0.0
	# A drive that raises turning and drift does not raise them twice: the drift takes the larger of the two (ship.f_turn
	# already holds the turning bonus).
	var turn_up := maxf(0.0, ship.stats.g("turn_pct"))
	return base * (1.0 + maxf(0.0, ship.stats.g("drift_pct") - turn_up) / ship.stats.mul("turn_pct"))


## Is a boost asked for this tick? The boost key asks, and so does a straight run: W held at top speed, the nose held near the
## heading the run began with, for AUTO_BOOST_SECS, on every ship that can boost. It keeps the run's timer (Ship.straight_t).
## Never on a torpedo run (Ship.run_locked()): there only the key boosts, and a boost that started by itself ends when the run
## starts.
## A ship flown by the velocity rule (a follower in formation, a bought squadron's ship on a Move) never boosts by itself: to close
## up or to go a long way it presses the key (SquadEngine.closes_up() and drive()). A hull with no booster cannot, and falls
## behind a leader that boosts.
static func boost_asked(ship: Ship, c: ShipControls, dt: float) -> bool:
	# Most ticks: W is not held (near) full or the hull cannot boost, so there is no straight run and only the key asks. (boost_rot is
	# not written here: with straight_t at 0 the next tick that gets further writes it before it reads it.)
	if not (c.forward >= AUTO_BOOST_W and ship.can_boost):
		ship.straight_t = 0.0
		return c.boost
	# A run that has not begun starts from this tick's heading.
	if ship.straight_t <= 0.0:
		ship.boost_rot = ship.rotation
	# A computer's ship boosts by itself only where its pilot's own limits allow (PilotFlight.boost_room()).
	var barred: bool = c.auto_ok <= 0 and ship.flown_by_computer
	var straight := not barred and not ship.systems_off() and not ship.run_locked() and ship.drift_wait_t <= 0.0005 \
		and ship.energy.value - ship.f_boost_drain * dt >= AUTO_BOOST_ENERGY * ship.energy.max_value \
		and ship.velocity.dot(Vector2.from_angle(ship.rotation)) >= AUTO_BOOST_SPEED * ship.f_max \
		and absf(Util.ang_diff(ship.boost_rot, ship.rotation)) <= AUTO_BOOST_TURN
	ship.straight_t = ship.straight_t + dt if straight else 0.0
	return c.boost or ship.straight_t >= AUTO_BOOST_SECS - 0.0005


## Steer and thrust for one tick of `dt` seconds, following ship.controls.
## Also sets ship.boosting and the thrust_* values ShipVisual draws.
static func fly(ship: Ship, dt: float) -> void:
	# A corvette, frigate, destroyer or battlecruiser flies as a ship of the
	# line when the build says so (Ship.f_line): ShipLineFlight takes over.
	if ship.f_line:
		ShipLineFlight.fly(ship, dt)
		return
	var c := ship.controls
	# On a torpedo run (Ship.run_locked()) the heading is locked: no turning
	# and no sideways thrust. W and S still speed up and slow down along the
	# line, and sideways drift dies away even with flight assist off, so the
	# ship keeps moving the way its nose points and the torpedo goes where the
	# path line showed.
	# (Asked in this order because most hulls have no run at all.)
	var run := ship.run_mount != null and ship.run_locked()
	var strafe := 0.0 if run else c.strafe
	# Step 1: turn the nose toward face_point. Turning gets slower the
	# closer we are to top speed (turn "bleed"); the Fighter's Snap special
	# turns 1.9x faster while it is on.
	# The velocity is worked on here and written back once, after the last change to it (below).
	var vel := ship.velocity
	var sp0 := vel.length()
	var speed_frac := minf(1.0, sp0 / ship.f_max) if ship.f_max > 0.0 else 0.0
	# The Fighter's drift (0.0 when the ship is not drifting): see _drift_mul(). Its own first line answers 0.0 without the ask.
	var drift := _drift_mul(ship, c, dt, run, sp0) if c.drift else 0.0
	ship.drifting = drift > 0.0
	if drift > 0.0:
		ship.drift_wait_t = DRIFT_NO_BOOST
	var snap := Ship.SPECIAL_SNAP_TURN if (ship.special_t > 0.0 and String(ship.def.get("special", "")) == "snap") else 1.0
	var turn := ship.f_turn * snap * (drift if drift > 0.0 else 1.0) * (1.0 - ship.f_bleed * speed_frac)
	var to_face := c.face_point - ship.global_position
	var rot0 := ship.rotation
	var steer := 0.0
	if not run and to_face.length_squared() > 4.0:
		# Util.ang_diff() and Util.wrap_angle(), written out: this runs for every small ship on every tick.
		var by := to_face.angle() - rot0
		steer = clampf(atan2(sin(by), cos(by)), -turn * dt, turn * dt)
		by = rot0 + steer
		ship.rotation = atan2(sin(by), cos(by))
	# The pull aside of unequal engine pods (a ship with two pods only; see ShipSystems.pull_aside()).
	if not run and ship.parts != null and ship.parts.pod_l >= 0:
		var pull := ship.parts.pull_aside(ship.f_turn, maxf(c.forward, 0.0))
		if pull != 0.0:
			ship.rotation = Util.wrap_angle(ship.rotation + pull * dt)
	# A ship with a torpedo run notes whether the nose turned (more than a hair)
	# this tick: the Bomber's fan only closes while it flies straight (RunFan).
	if ship.run_mount != null:
		ship.turned = absf(Util.wrap_angle(ship.rotation - rot0)) > RunFan.TURN_EPS

	# Step 2: which way is ahead (f) and which way is left ("port"), and
	# are we boosting? Boost needs the button or a straight run (boost_asked()),
	# the ability, mostly-forward thrust and more than 2 energy, and it is paid
	# every tick.
	# The heading is read back from the ship (the engine keeps it in 32 bits). port is not made out of f: f is worked out
	# in 32 bits, sin() in 64. It is Util.port_of() written out.
	var rot := ship.rotation
	var f := Vector2.from_angle(rot)
	var port := Vector2(sin(rot), -cos(rot))
	var asked := boost_asked(ship, c, dt)
	ship.boosting = asked and ship.drift_wait_t <= 0.0005 and ship.can_boost and c.forward > 0.2 and ship.energy.value > 2.0 and not ship.systems_off()
	if ship.boosting and not ship.energy.spend(ship.f_boost_drain * dt):
		ship.boosting = false
	# A boost that could not be paid (or had no booster) starts the straight run again, so it does not flicker.
	if asked and not ship.boosting:
		ship.straight_t = 0.0
	# The wait after a drift counts down after the boost's check, so exactly DRIFT_NO_BOOST goes without one (36 ticks).
	if drift <= 0.0:
		ship.drift_wait_t = maxf(0.0, ship.drift_wait_t - dt)
	var main := ship.f_accel * (ship.f_boost_mul if ship.boosting else 1.0)
	var cap := ship.f_max * (ship.f_boost_cap if ship.boosting else 1.0)

	# Step 3: add up the engine pushes (acc). Forward uses the main engine,
	# backward the weaker reverse thrusters.
	# A hull with a spool time (Ship.f_spool) builds its forward push up over
	# that many seconds and drops it at once when W is let go.
	var push := c.forward
	if ship.f_spool > 0.0:
		ship.throttle = minf(maxf(c.forward, 0.0), ship.throttle + dt / ship.f_spool)
		push = ship.throttle if c.forward > 0.0 else c.forward
	# A drift cuts the main engine: W and S are let go (up to the band), so no push and no reverse.
	if drift > 0.0:
		push = 0.0
	var acc := Vector2.ZERO
	if push > 0.0:
		acc += f * main * push
	elif push < 0.0:
		acc += f * ship.f_reverse * push
	# At or past the cap the main engine can still turn the velocity vector
	# but can't add speed along it (v1 fix: W alone never settles over cap).
	if sp0 >= cap and sp0 > 0.0:
		var along := acc.dot(vel) / sp0
		if along > 0.0:
			acc -= vel / sp0 * along
	acc += port * ship.f_strafe * strafe
	vel += acc * dt

	# Step 4: over the cap? Pull the speed back toward it smoothly (a bit
	# more each tick, faster with a higher cap_rate).
	var sp := vel.length()
	if sp > cap and sp > 0.0:
		var pull := 1.0 - exp(-ship.f_cap_rate * dt)
		vel *= 1.0 + (cap / sp - 1.0) * pull
	# Flight assist damps sideways drift only while not strafing (and not
	# boosting): split the velocity into "along the nose" and "sideways"
	# and shrink the sideways part.
	if (c.assist or run) and absf(strafe) < 0.12 and not ship.boosting and drift == 0.0:
		var fspd := vel.dot(f)
		var lat := vel - f * fspd
		vel = f * fspd + lat * exp(-ship.f_assist * dt)
	# A tiny drag on everything (about 1.8% of the speed per second).
	vel *= exp(-0.018 * dt)
	# A hard turn costs speed on a hull whose handling row sets turn_cost: the steering turn of this
	# tick (a rate, radians per second) above the free share of the turning speed shrinks the speed.
	if ship.f_turn_cost > 0.0 and drift == 0.0:
		var excess := maxf(0.0, absf(steer) / dt - ship.f_turn_free * ship.f_turn)
		if excess > 0.0:
			vel *= exp(-ship.f_turn_cost * excess * dt)
	ship.velocity = vel

	# Step 5: tell ShipVisual which engines are burning (0..1 each).
	ship.thrust_main = c.forward if c.forward > 0.05 else 0.0
	ship.thrust_port = strafe if strafe > 0.05 else 0.0
	ship.thrust_star = -strafe if strafe < -0.05 else 0.0


## Move with collisions. Bumps are light (slide + small bounce); impacts
## faster than Rules.COLLISION_SAFE_SPEED (world units per second) hurt,
## gently. The ship can hit asteroids, structures (motherships, turrets,
## derelicts) and the rocks of ore fields (physics layers 1, 3 and 4). A
## hard crash can destroy the ship: check ship.alive afterwards.
static func move(ship: Ship) -> void:
	var pre := ship.velocity
	ship.move_and_slide()
	var count := ship.get_slide_collision_count()
	# Touching anything solid (a rock, a structure or a wall) ends a torpedo run
	# at once, free, as letting go before the bar is full would.
	if count > 0 and ship.run_mount != null:
		ship.run_mount.run.cancel(ship.controls.fire)
	for i in count:
		# How fast were we going INTO the thing we hit? (The "normal" is
		# the direction pointing straight out of its surface.)
		var col := ship.get_slide_collision(i)
		var n := col.get_normal()
		var impact := -pre.dot(n)
		if impact <= 0.0:
			continue
		# Bounce back a little.
		ship.velocity += n * impact * Rules.COLLISION_BOUNCE
		# A hard crash hurts, at most once every 0.4 s. Bigger hulls hit
		# harder (Rules.COLLISION_SIZE_MULT); crash armour lowers it.
		if impact > Rules.COLLISION_SAFE_SPEED and ship.collide_cd <= 0.0 and ship.world != null:
			ship.collide_cd = 0.4
			var dmg := (impact - Rules.COLLISION_SAFE_SPEED) * Rules.COLLISION_DAMAGE_PER_SPEED
			dmg *= float(Rules.COLLISION_SIZE_MULT[Rules.size_index(ship.size_class)]) * (1.0 - ship.collision_resist)
			# The hit "comes from" the side we crashed on, so the shield on
			# that side takes it.
			var info := DamageInfo.new()
			info.amount = dmg
			info.kind = Rules.W_COLLISION
			info.from_pos = ship.global_position - n * ship.radius * 2.0
			ship.world.combat.apply_damage(ship, info)
			Events.cue.emit("bump", ship.global_position)
			if not ship.alive:
				return
