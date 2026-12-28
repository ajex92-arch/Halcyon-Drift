class_name PlayerController
extends RefCounted
## WHAT THIS IS: turns the human player's keyboard and mouse into orders for
## their ship. It fills in the ship's ShipControls, the same form the AI
## pilots (PilotAI) fill in, so humans and bots fly by the same rules.
##
## HOW IT WORKS: every tick (one small step of game time, 60 a second) the
## ship asks update() to read the keys and mouse and write them into
## ship.controls. The controls:
##   Mouse: aim. The hull turns toward the mouse, and big ships' turrets
##     track it (not while the pointer is on a HUD control, or about to arrive at the ship readout, or the
##     order wheel is open: the aim then keeps its direction and distance from the ship).
##   Hold Ctrl: lock the hull's heading (for example to keep your strongest
##     shield facing a threat) while the turrets keep tracking the mouse.
##   W / S: thrust forward / brake and reverse.
##   A / D (or Q / E): on a ship of the line (a corvette, frigate, destroyer or
##     battlecruiser flying the ships-of-the-line model) they kick the stern: the
##     nose turns left / right while the key is held, and comes back to the mouse
##     when it is let go; on every other ship they strafe (slide) left / right.
##   Shift: boost with W; with W and S let go, the Fighter's drift (drift_keys()).
##   Left click: fire. Right click or G: the hull's special ability. On a
##     Bomber's torpedo run (the hold, and the wait for the release) a right
##     click cancels the run instead; G stays the special.
##     (Space is not a flying key: it centers the camera, see CameraRig.)
##   Arrow keys: shield focus (put more shield on one side). Pressing the
##     side that is already focused goes back to balanced.
##   1-4: energy routing (weapons, shields, thrusters, balanced); not while the X wheel is held, and not in mode 3 (the keys are the
##     command card's hull digits there; a click on the energy readout still works).
##   In mode 3 (the command view or board open) the aim holds like it does for the wheel, and clicks fire nothing.
##   R: repair kit (in mode 3 the key is the command card's Research key; a click on the kit slot still works). F: dock. V: flight assist on/off.
## An Admiral who flies in mode 3 (the command view or the Admiral board open) does not steer: at the end
## of update() CoastController switches the engines off, holds the heading and
## brakes before a rock, a turret, a derelict or a mothership.
## The match recorder: when a match log is open, update() ends by writing down the controls the ship
## will use this tick (a `c` line, only when they changed). In a replay of a recorded match the same
## function puts the recorded controls into the ship instead of reading the keys and the mouse.
## The key names ("thrust_forward" and so on) are set up in Game
## (scripts/autoload/game.gd, _define_actions).
##
## Mouse buttons come from World (World.mouse_fire and World.mouse_special,
## which only count clicks the on-screen buttons didn't take), so clicking a
## HUD button never fires the guns.
##
## WHO USES IT: World makes one for the human pilot's ship when it launches
## (World.launch) and puts it in Ship.controller; Ship.sim_update() calls
## update() each tick. tests/bot_pilot.gd drives it by pressing the keys.

## The game world (for the mouse position, mouse buttons and match time).
var world: World
## Was the special-ability button held down last tick? Used to fire the
## ability only at the moment the button goes down, not every tick it is
## held.
var _special_was := false
## Was the right mouse button held down last tick? Used to find the moment it
## goes down.
var _right_was := false
## True while the right mouse button is held down after a click that cancelled a
## torpedo run: such a click is not read as the special.
var _right_cancel := false
## True while the aim hold in update() is on (the order wheel is open, or the pointer is on a HUD control and the player is not firing).
var _holding := false
## The held aim point as an offset from the ship (world units), while _holding.
var _hold_aim := Vector2.ZERO
## The held face point as an offset from the ship (world units), while _holding.
var _hold_face := Vector2.ZERO
## How many main (battery) guns could turn to the reticle on the last tick (ArcView.cue_tick()
## compares it with this tick's count to start the arcs cue).
var _bearing_prev := 0
## With damage_model on: the press now held does not fire (see update()); it counts again once let go.
var _fire_void := false
## Is the abandon key (J) read? Only with abandon_ship on for the player's team.
var _abandon_key := false
## Set by the deputy's driver around its call of update() while the computer flies this ship (deputy.gd). V's pop-up
## stays away then with the command view or board open, as nothing the keys do reaches the ship.
var brain_flies := false


## World makes this and passes itself in.
func _init(w: World) -> void:
	world = w
	_abandon_key = Game.variant_for(w.human_team, "abandon_ship") == "on"
	if _abandon_key and not InputMap.has_action("abandon"):
		InputMap.add_action("abandon")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_J
		InputMap.action_add_event("abandon", ev)
	# A button already down at the launch belongs to the time before it (see update()).
	_fire_void = w.mouse_fire
	w.fire_let_go = false


## Let go of the held aim point (see update()). The deputy's driver calls it each tick it keeps the ship, so that on
## the person's first tick the hold starts from the aim the ship has then, not from one of minutes before.
func drop_aim_hold() -> void:
	_holding = false


## Do controls `c` ask for the drift: Shift held with W and S let go (forward within ShipFlight.DRIFT_W_BAND of 0)? The one place the
## human's trigger lives; a replay runs it on the recorded controls, so it drifts as the player did.
static func drift_keys(c: ShipControls) -> bool:
	return c.boost and absf(c.forward) <= ShipFlight.DRIFT_W_BAND


## Read the keyboard and mouse and fill in `ship`'s controls for this tick.
## `_dt` (seconds since the last tick) isn't needed here.
func update(ship: Ship, _dt: float) -> void:
	# A and D are a stern kick, not a strafe, on this ship while its human pilot flies
	# it (ShipLineFlight reads the flag). The Admiral in mode 3 coasts, and the strafe
	# the coast writes is its brake, not a key. Set before the replay branch, so a
	# replayed match reads the recorded strafe the same way.
	ship.kick_keys = ship.f_line and not CoastController.holding(world)
	# A replay of a recorded match flies the ship from the recording: the controls the player's
	# ship used on this tick go in as they were, and no key or mouse is read.
	if world.orders.replay_controls(ship):
		ship.controls.drift = drift_keys(ship.controls)
		ship.kick_keys = ship.f_line and not ship.controls.coasting  # as recorded, whatever the watcher has open
		world.orders.record_controls(ship)
		return
	var c := ship.controls
	# Steps 1-2: engines. Each key gives 0..1, so forward is +1 (W), -1 (S)
	# or 0, and strafe is +1 (A, left), -1 (D, right) or 0.
	c.forward = Input.get_action_strength("thrust_forward") - Input.get_action_strength("thrust_back")
	c.strafe = Input.get_action_strength("strafe_left") - Input.get_action_strength("strafe_right")
	c.boost = Input.is_action_pressed("boost")
	# Step 3: guns. Fire while the left mouse button is held.
	c.fire = world.mouse_fire
	# With damage_model on, a release between two ticks counts: this tick reads the button as up.
	if world.fire_let_go and ship.parts != null and ship.parts.model:
		c.fire = false
	world.fire_let_go = false
	# Step 4: right click and the special ability. While a Bomber's torpedo run
	# is on (the hold or the wait for the release) a right-click press cancels the
	# run instead of using the special, and that click stays a cancel until the
	# button is let go. Outside a run the right click is the special, as always;
	# G is the special at any time. The special acts only on the press itself (the
	# button was up last tick and is down now). The ship clears `special` and
	# `cancel_run` after reading them.
	var right_now := world.mouse_special
	if right_now and not _right_was and ship.run_on() and not ship.rack_out():
		c.cancel_run = true
		_right_cancel = true
	if not right_now:
		_right_cancel = false
	_right_was = right_now
	var special_now := (right_now and not _right_cancel) or Input.is_physical_key_pressed(KEY_G)
	if special_now and not _special_was:
		c.special = true
	_special_was = special_now
	# Step 5: aim at the mouse. With Ctrl held, the hull keeps facing the way
	# it points now (a spot 600 units straight ahead); otherwise it turns to
	# face the mouse too.
	# While the order wheel is open, or the pointer is on a HUD button, or about to arrive at the ship readout (the HUD's
	# _pointer_nears_readout()), and not firing (world.ui_hold), the aim and
	# the face point keep the direction and distance from the ship that they had (not the world point: the ship flies on,
	# and a world point held still would pull the hull round toward it as the ship passes, whatever key is down).
	# (ui_hold is set by the HUD each frame, after the tick, so the hold starts one tick after the pointer enters a
	# control or is on course for the readout, and ends within one tick of the pointer leaving.)
	# In mode 3 (the ship coasts) the aim holds too: the mouse works the command view then, so big ships' turrets stop
	# tracking it.
	if not world.wheel_hold and not world.ui_hold and not CoastController.holding(world):
		_holding = false
		c.aim_point = world.mouse_world()
		if Input.is_physical_key_pressed(KEY_CTRL):
			c.face_point = ship.global_position + Vector2.from_angle(ship.rotation) * 600.0
		else:
			c.face_point = c.aim_point
	else:
		if not _holding:
			_holding = true
			_hold_aim = c.aim_point - ship.global_position
			_hold_face = c.face_point - ship.global_position
		c.aim_point = ship.global_position + _hold_aim
		c.face_point = ship.global_position + _hold_face
	# The arcs cue: when the reticle leaves every main arc of a ship of the line, its wedges show for 1 s.
	if bool(ship.def.get("side_battery", false)):
		_bearing_prev = ArcView.cue_tick(ship, c.aim_point, _bearing_prev)
	# Step 6: shield focus (arrow keys). Pressing the side already focused
	# asks for balanced shields instead.
	var focus_keys := [["shield_front", Rules.FOCUS_FRONT], ["shield_rear", Rules.FOCUS_REAR],
		["shield_left", Rules.FOCUS_LEFT], ["shield_right", Rules.FOCUS_RIGHT]]
	for fk: Array in focus_keys:
		if world.speed.just_pressed(fk[0]):
			c.focus_request = Rules.FOCUS_BALANCED if ship.shields.focus == int(fk[1]) else int(fk[1])
	# Step 7: energy routing (keys 1-4). Not while the X wheel is held (the digits are the wheel's then). In mode 3 the KEYS yield (the
	# digits queue the hulls on the command card then) but a click on the energy readout still works.
	var energy_keys := [["energy_weapons", Rules.ENERGY_WEAPONS], ["energy_shields", Rules.ENERGY_SHIELDS],
		["energy_thrusters", Rules.ENERGY_THRUSTERS], ["energy_balanced", Rules.ENERGY_BALANCED]]
	for ek: Array in energy_keys:
		if world.speed.just_pressed(ek[0]) and not world.wheel_hold and not _key_yields(world, ek[0]):
			c.energy_request = int(ek[1])
	# Step 8: repair kit (R). In mode 3 the key yields (R and the digits are the command card's keys then: Research, the hulls); a click
	# on the kit slot still works.
	if world.speed.just_pressed("use_kit") and not _key_yields(world, "use_kit"):
		c.use_kit = true
	# Step 8b: vent the energy (Z; Shift+Z in key layout C).
	if world.speed.just_pressed("vent"):
		c.vent = true
	# Step 9: dock (F). Ignored for half a second after launch, because the
	# same F press that launched the ship from the hangar must not dock it
	# again straight away.
	if world.speed.just_pressed("dock") and world.time - ship.launched_at > 0.5:
		c.dock = true
	# Step 9b: abandon ship (J). Not in mode 3, where J is the alert key; opening mode 3 while the countdown runs stays aboard.
	if _abandon_key:
		if world.mode3():
			c.abandon = ship.abandon_at > 0
		elif world.speed.just_pressed("abandon"):
			c.abandon = true
	# Step 10: flight assist (V) toggles on the ship itself, with a short
	# pop-up message, and is copied into the controls every tick.
	if world.speed.just_pressed("assist_toggle"):
		ship.assist = not ship.assist
		if not (brain_flies and CoastController.holding(world)):
			Events.toast.emit("Flight assist %s" % ("on" if ship.assist else "off"))
	c.assist = ship.assist
	# With damage_model on, a press that was down at the launch, or is held into mode 3 while a gun waits for a new press,
	# stays void until it is let go: it must not count as the new press.
	if not c.fire:
		_fire_void = false
	elif _fire_void and ship.parts != null and ship.parts.model:
		c.fire = false
	elif CoastController.holding(world) and _gun_waits(ship):
		_fire_void = true
	# Step 11: an Admiral flying in mode 3 (the command view or the board open) coasts (CoastController).
	CoastController.coast(world, ship)
	# Step 11b: the drift keys, read after the coast has had its say.
	c.drift = drift_keys(c)
	c.coasting = CoastController.holding(world)
	# Step 12: the match log (if one is open) writes down the controls as the ship will use them
	# this tick, when they differ from the last line (OrderQueue.record_controls). Nothing here
	# changes the controls or the match.
	world.orders.record_controls(ship)


## With damage_model on: is a bolt gun or the torpedo rack of `ship` out, or still waiting for a new press?
static func _gun_waits(ship: Ship) -> bool:
	if ship.parts == null or not ship.parts.model:
		return false
	for m: WeaponMount in ship.mounts:
		if (m.is_bolt or m.run != null) and (m.out_latch or ship.gun_is_out(m)):
			return true
	return false


## Does the key press of `action` yield to the command card in mode 3 (the command view or the board open)? True only for a real key
## press: a click on the kit slot or the energy readout reaches the action as a tap of WorldSpeed and still works in mode 3. The
## key's latch is read (WorldSpeed.key_tapped), so a press made on a frame without a tick at a slow game speed yields too.
static func _key_yields(world: World, action: String) -> bool:
	return world.mode3() and world.speed.key_tapped(action)
