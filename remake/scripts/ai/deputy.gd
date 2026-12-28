class_name Deputy
extends RefCounted
## WHAT THIS IS: the deputy, a computer Admiral that helps a human Admiral. It exists only in a match
## where a human plays the Admiral's seat: it is made on demand (the DEPUTY order, from the card or the
## top strip) and loaded with one of four presets (AdmiralProfileData: balanced, attack, defend, economy).
## Every order it sends carries the seat "deputy" (OrderKinds.DEPUTY_SEAT), so the build list, the alert
## list and the match log can tell its orders from the human's.
##
## HOW IT WORKS: while the human is there (some input in the last 90 seconds) the deputy builds and
## researches: the drone line, repair bays and wards, the research plan with the preset's own steps first,
## and the yard's buying. While the human is there it places no waypoint, declares no siege and flies no
## ship (allows() says no to those steps), and it sends no squadron order. After 90 seconds with no input
## (Absence.away_ticks(): 30 seconds with the switch "order_hold" off; in ticks of the match, so a replay repeats it) it switches itself on with the Balanced preset if it
## was off, and also plays the fleet layer (goals and orders for the bought squadrons; while the base alarm is on it calls home those it may lead, AdmiralReactions.lead_home()), places the waypoint,
## declares and watches sieges and flies the Admiral's own ship on the computer Admiral's triggers (AdmiralField) with
## none of the human seat's credits; a siege the human set keeps its lane and timing and is called off only when it
## is dead. Present or away it never moves the mothership, sends no ping and posts no bounty. The
## human's first input hands the seat back: the fleet layer goes off, the sieges the deputy declared are called off
## (the human's own stay), the Admiral's ship it flies on its own trip is recalled home (a ship the human was flying when they left,
## which the deputy took over, is handed back to the human's own controls at once instead, see THE TAKEOVER), and the deputy goes back to the
## preset the human last chose (or off). At 90 seconds with no input (the tick of the takeover itself, unless "order_hold" is off) it files one "seat_open" event
## for the team (only filed: another player taking the seat is online play, not built). The preset is
## changed only by a DEPUTY order from the human seat. After a mutiny (the team's Admiral is no longer "human": a new
## computer Admiral holds the chair) tick() does nothing, so the deputy never replaces that Admiral. Its Admiral reads the enemy through the team view like the computer Admiral (only what the team sees or has seen, plus the map layout it starts with). Nothing here draws
## a random number or reads the keyboard or mouse.
##
## THE TAKEOVER: when the human goes away while their own ship is flying (the seat reads "flying" and the ship's controller is the
## human's PlayerController), the deputy takes that ship over where it is, in the tick the away switch happens. The ship's driver
## becomes a TakeoverDriver (an inner class below) that holds the human's own PlayerController and the seat's brain (a PilotAI, made
## then if none exists, and given a fresh plan from where the ship is). AdmiralField opens a trip from where the ship is, for the
## trigger that holds (defend, pilots down) or else the word "takeover", and its own recall flies the ship home and docks it. Every tick
## the driver runs the human's PlayerController first, so the raw keys reach the ship's controls and the stopwatch, and only then the
## brain, which overwrites the controls; the stopwatch therefore never sees the brain's output. The human's next input hands the ship
## back in the same tick, mid-flight (position, velocity, heading and held controls kept): a flying control reaches the driver inside
## the ship's own update, so it hands back there and then with that tick's keys already in the controls; an order of the seat is read by
## tick(), which hands back before anything else of the hand-back runs. _end_takeover() is the one function that ends a takeover: the
## ship's controller goes back to the same PlayerController, the takeover state is cleared, and the trip closes with the result word
## "handed_back" (the brain is not recalled). While taken over the ship reads "deputy" (mark()). The takeover and the hand-back are
## written to the match log as field lines (AdmiralField), so a replay repeats them. A taken-over ship is not a PilotAI to the
## slipstream rule, so it stays out of the slipstream like any human ship.
##
## A SHIP THE DEPUTY LAUNCHED (the switch "deputy_hand", on by default; off is the game before it, for older recordings): a
## ship the deputy launches from the hangar gets a TakeoverDriver too (World.launch asks drive_launch()), marked `launched`.
## It goes on as a computer's ship, the slipstream rule included (pilot_of() is the brain behind the driver), until the human
## touches a flying control: then it is theirs in that tick, as in a takeover. An order alone does not give it back: it is
## recalled and docks, the driver still on, and a flying control on the way home still takes it.
## For a launched ship thrust, strafe and boost count as input only once all three have been let go since the launch
## (W/A/S/D also pan a docked Admiral's camera, and a key held from then is no flying control), and boost without thrust
## or strafe does not count (Shift with a right click on the minimap queues an order).
## While a driver flies and the ship is not given back, nothing the human's controller wrote reaches the ship: its
## one-off requests, its flight assist switch, its arcs cue and its held aim point are taken back before the brain runs.
## V with the command view and board closed is a flying control of its own.
##
## WHO USES IT: WorldSetup calls Deputy.install() once the computer Admirals are made; OrderQueue holds the
## object (OrderQueue.deputy), calls tick() once a tick and note_controls() with the human ship's controls;
## AdmiralAI asks allows() before each of its human-seat steps; the Admiral's screens read `preset` and
## `away`; the computer's order makers call computer_seat(); Ship.sim_update() calls the TakeoverDriver's update() through
## Ship.controller while a ship is taken over, and AdmiralField.replay() calls replay_takeover(); tests/deputy_check.gd checks all of it.

## The game world.
var world: World
## The team of the human Admiral (the deputy's team).
var team := 0
## The preset the deputy runs now: "off" or one of AdmiralProfileData.PRESET_NAMES.
var preset := "off"
## The setting the human last chose with a DEPUTY order ("off" until they choose): what the seat goes back to.
var chosen := "off"
## The preset the human last switched on (Balanced until they choose another): what the card's Deputy cell
## switches on again.
var remembered := "balanced"
## True from the moment the human has been away for 90 seconds until their next input.
var away := false
## True once the "seat_open" event of this absence has been filed.
var sent_open := false
## The stopwatch of the human's input.
var absence: Absence
## True while the deputy flies the human's Admiral ship (AdmiralField sets it just before it launches the deputy's ship and
## clears it when the trip ends and at the hand-back; with "deputy_hand" on, a dock of the seat clears it too). World.launch
## reads it to give that ship the pilot brain (with "deputy_hand" on, behind a driver), not a PlayerController.
var flies_seat := false
## True (the default) lets the deputy take the human's flying ship over while the human is away (see THE TAKEOVER). A check that flies the seat's own ship with no input for longer than 90 seconds sets it to false, so the deputy leaves that ship alone; nothing in a played match sets it.
var takeover_enabled := true
## The driver the human's ship has during a takeover (null when no ship is taken over).
var _driver: TakeoverDriver = null
## The ship the takeover flies (null when none).
var _taken_ship: Ship = null
## The field whose trip the takeover opened (null when none).
var _taken_field: AdmiralField = null


## The driver of a ship the deputy took over from the human (not a PlayerController: Deputy.mark reads "deputy" on it, and the slipstream
## rule, which looks for a PilotAI, passes it by). Ship.sim_update() calls update() once a tick through Ship.controller. It holds the human's own
## PlayerController and the seat's brain: the human's controller runs first, so the raw keys reach the ship's controls and the stopwatch
## (through its record_controls call) before anything else writes them; a stopwatch that then counts the human as present gives the ship
## back in the same tick, with this tick's keys already in the controls; otherwise the brain flies and overwrites the controls. The
## stopwatch so never sees the brain's output.
class TakeoverDriver extends RefCounted:
	## The deputy that made this driver.
	var deputy: Deputy
	## The human's own controller, taken off the ship and given back at the hand-back.
	var human: PlayerController
	## The seat's brain that flies the ship while it is taken over.
	var brain: PilotAI
	## The brain's lock target, copied after its update (Ship.homing_target reads `lock_target` from the controller).
	var lock_target: Unit = null
	## True for the driver of a ship the deputy launched: only a flying control of the human gives that ship back, an
	## order does not. False for a ship the deputy took over in flight.
	var launched := false
	## Launched ships only: true once thrust, strafe and boost have all been let go since the launch.
	var armed := false

	## The human's controls `c` as the stopwatch reads them while this driver is on a launched ship: thrust, strafe and
	## boost count only once `armed`, and boost alone never does. Everything else is as it is.
	func flight_input(c: ShipControls) -> ShipControls:
		if c.forward == 0.0 and c.strafe == 0.0 and not c.boost and not CoastController.coasted(deputy.world, c):
			armed = true
		var seen := c.copy()
		if not armed:
			seen.forward = 0.0
			seen.strafe = 0.0
		if seen.forward == 0.0 and seen.strafe == 0.0:
			seen.boost = false
		return seen

	## A computer flies this ship: a boost starts by itself only where its own limits allow (ShipControls.auto_ok).
	func flies_by_computer() -> bool:
		return true

	## One tick of the ship (see the class comment).
	func update(ship: Ship, dt: float) -> void:
		var hand := Game.variant("deputy_hand") != "off"
		var held: ShipControls = ship.controls.copy() if hand else null
		var assist := ship.assist
		var cue := ship.arc_cue_t
		human.brain_flies = hand
		human.update(ship, dt)
		human.brain_flies = false
		if hand and ship.assist != assist and not CoastController.coasted(deputy.world, ship.controls):
			deputy.absence.note_assist()
		if _wanted_back():
			deputy._end_takeover()
			return
		if hand:
			ship.controls.restore(held)
			ship.assist = assist
			ship.arc_cue_t = cue
			human.drop_aim_hold()
		# No stern kick while the brain flies (the human's controller set the flag for the human's keys). As a computer's ship, a
		# ship of the line has no sideways push while it is not braking (ShipLineFlight.fly()).
		ship.kick_keys = false
		brain.update(ship, dt)
		lock_target = brain.lock_target

	## Does the human want this ship now? A ship the deputy launched: a flying control of the human on this very tick (an
	## order alone is none). A ship taken over in flight: any input that leaves the human present.
	func _wanted_back() -> bool:
		var a := deputy.absence
		if launched:
			return a.last_input == deputy.world.tick_count and a.last_why != "order"
		return a.ticks_away() < Absence.away_ticks()


## Make the deputy of `t`'s human Admiral in world `w`.
func _init(w: World, t: int) -> void:
	world = w
	team = t
	absence = Absence.new(w, t)


## Make the match's deputy when a human plays the Admiral's seat (a no-op in every other match): the object goes
## into the order queue and the DEPUTY order gets its handler. WorldSetup calls this after the computer
## Admirals are made, because the teams' seats are only known then.
static func install(w: World) -> void:
	if w.orders == null or w.human_team < 0 or w.human_team >= w.teams.size():
		return
	if w.teams[w.human_team].admiral != "human":
		return
	var d := Deputy.new(w, w.human_team)
	w.orders.deputy = d
	w.orders.handlers[OrderKinds.DEPUTY] = Callable(d, "apply_order")


## The seat the computer's orders on `team` carry: the deputy's seat on a team with a human Admiral (a computer
## order there can only be the deputy's), else the Admiral's seat.
static func computer_seat(w: World, t: int) -> int:
	if t >= 0 and t < w.teams.size() and w.teams[t].admiral == "human":
		return OrderKinds.DEPUTY_SEAT
	return Rules.ADMIRAL_SEAT


## What the ship's marks say about who is at its controls: "deputy" when `ship` is the human's own profile's and flown by a
## computer driver (the deputy's away trip, its takeover of the human's ship, or its recall after the human is back), else "". The ship keeps the human's profile,
## so it stays YOU; only the word deputy is added (ShipVisual.name_label, Scoreboard.name_tag).
static func mark(ship: Ship) -> String:
	if ship != null and ship.profile != null and ship.profile.is_human and ship.controller != null and not (ship.controller is PlayerController):
		return "deputy"
	return ""


## The computer brain that flies `ship` for the rules that ask for one: its controller when that is a PilotAI, or the
## brain behind the driver of a ship the deputy launched; null for a ship a person flies and for one the deputy took
## over in flight.
static func pilot_of(ship: Ship) -> PilotAI:
	var drv := ship.controller as TakeoverDriver
	if drv != null:
		return drv.brain if drv.launched else null
	return ship.controller as PilotAI


## The controller of a ship the deputy launches for the human's own seat (World.launch): the driver that gives the ship
## back on the human's first flying control, or `brain` itself with the switch "deputy_hand" off.
func drive_launch(ship: Ship, brain: PilotAI) -> Variant:
	var ai := world.admiral_ai[team] as AdmiralAI
	if Game.variant("deputy_hand") == "off" or brain == null or ai == null:
		return brain
	var drv := TakeoverDriver.new()
	drv.deputy = self
	drv.human = PlayerController.new(world)
	drv.brain = brain
	drv.launched = true
	_driver = drv
	_taken_ship = ship
	_taken_field = ai.field
	absence.forget_held()
	return drv


## The word a preset is shown as ("Off", "Balanced", "Attack", ...).
static func word(p_preset: String) -> String:
	return "Off" if p_preset == "off" else p_preset.capitalize()


## Once a tick (OrderQueue.run_due): read the human's input, switch the away state, and file the seat-open event.
func tick() -> void:
	# After a mutiny the team's Admiral is "ai" (a new computer Admiral holds the chair): the deputy has no seat to help and
	# must never replace it, so it does nothing from then on.
	if world.teams[team].admiral != "human":
		# (A ship still taken over when the chair passes goes back to the human's own controls.)
		_end_takeover()
		return
	_check_taken()
	absence.read_orders()
	var gone := absence.ticks_away()
	if gone >= Absence.away_ticks():
		if not away:
			_go_away()
		# Away, and the human's own ship is flying: fly it from where it is (a no-op while a takeover is in force).
		_try_takeover()
	elif away:
		_come_back()
	if gone >= Absence.OPEN_TICKS:
		if not sent_open:
			sent_open = true
			if world.events_rts != null:
				world.events_rts.push({"kind": "seat_open", "team": team, "data": {"seat": Rules.ADMIRAL_SEAT, "ticks": gone}})
	else:
		sent_open = false


## The human's flying controls of this tick (OrderQueue.record_controls hands them over). On a ship the deputy launched
## and still flies the stopwatch reads them through the driver (flight_input()); the match log keeps them as they are.
func note_controls(ship: Ship) -> void:
	var c := ship.controls
	if _driver != null and _driver.launched and ship == _taken_ship:
		c = _driver.flight_input(c)
	absence.note_controls(c)


## May the deputy's Admiral do `step` now? The mothership move is the human seat's, never the deputy's; the waypoint, the
## sieges, the Admiral's ship (the field) and the fleet layer play only while the human is away; the rest is allowed.
func allows(step: String) -> bool:
	match step:
		"mover":
			return false
		"waypoint", "siege", "field", "fleet":
			return away
	return true


## The handler of the DEPUTY order (the human seat's): `o` carries the setting "preset", one of the four preset
## names or "off". Returns "" or the refusal text. A team whose Admiral is no longer "human" (a mutiny made a new computer
## Admiral the chair) gets the seat refusal and nothing is changed.
func apply_order(o: Dictionary) -> String:
	if world.teams[team].admiral != "human":
		return OrderKinds.TEXT_SEAT
	var word_in := str((o["settings"] as Dictionary).get("preset", ""))
	if word_in != "off" and not AdmiralProfileData.is_preset(word_in):
		return "Unknown preset"
	# Switched on anew by the person: a repeat they turned off beside the deputy is the deputy's to run again.
	if chosen == "off" and word_in != "off":
		(world.teams[team] as TeamState).production.repeat_barred.clear()
	chosen = word_in
	if word_in != "off":
		remembered = word_in
	_apply(word_in)
	return ""


## Run `p_preset` now: "off" removes the team's computer Admiral, a preset replaces it with a new one built from that
## preset's record (the deputy's own timers are kept). It does nothing once the team's Admiral is no longer "human", so the
## deputy never replaces the Admiral a mutiny made the chair.
func _apply(p_preset: String) -> void:
	if world.teams[team].admiral != "human":
		return
	# The Admiral that goes takes its own holds off the build list with it (replay 1): the person never asked for them, and
	# nobody else would end them. Every way it goes passes here (the person back, the DEPUTY order). Under the old rules (an
	# old recording) they stay, as they did.
	var old := world.admiral_ai[team] as AdmiralAI
	if old != null and Game.variant("order_hold") != "off":
		old.production.release_holds()
	preset = p_preset
	if p_preset == "off":
		world.admiral_ai[team] = null
		return
	# The deputy's Admiral reads the enemy through the team view, every preset.
	var prof := AdmiralProfile.make(p_preset, team)
	prof.set_value("team_view", 1)
	var ai := AdmiralAI.new(world, team, prof)
	ai.deputy = self
	ai.field.deputy_seat = true
	if away:
		ai.set_fleet(true)
	world.admiral_ai[team] = ai


## The human has been away for 90 seconds: switch on with Balanced if off, and play the fleet layer too.
func _go_away() -> void:
	away = true
	if preset == "off":
		_apply("balanced")
	var ai := world.admiral_ai[team] as AdmiralAI
	if ai != null:
		ai.set_fleet(true)


## The human is back: the fleet layer goes off, and the deputy goes back to the human's own setting.
func _come_back() -> void:
	# A ship the deputy took over goes back to the human's own controller first, before anything below can replace the AdmiralAI (and
	# its open trip): the ship keeps flying, and the recall below then finds a PlayerController and leaves it alone. A ship the deputy
	# launched keeps its driver: an order alone brings it home.
	if _driver == null or not _driver.launched:
		_end_takeover()
	away = false
	# A siege the deputy declared is called off at once (AdmiralSiege stops running for the team while the human is there);
	# a siege the human set before leaving stays.
	var ts := world.teams[team] as TeamState
	if ts.siege_lane != "" and ts.siege_by == "deputy":
		world.command.set_siege(team, "", "")
	# The Admiral's ship the deputy launched is recalled home: the brain it was launched with docks it, even when the deputy's
	# Admiral is dropped below. A ship the deputy took over from the human was handed back above, and one the human's flying
	# control took was handed back by its driver (its controller is the human's PlayerController again), so the test skips it
	# and it keeps flying. The human's next launch is their own, with a PlayerController.
	var seat := world.admiral_profile[team] as PilotProfile
	if seat != null and seat.state == "flying" and seat.ship != null and not (seat.ship.controller is PlayerController):
		var brain := world.pilot_ai.get(seat) as PilotAI
		if brain != null:
			brain.recalled = true
			brain.home_reason = "recall"
	flies_seat = false
	if chosen == preset:
		var ai := world.admiral_ai[team] as AdmiralAI
		if ai != null:
			ai.set_fleet(false)
	else:
		_apply(chosen)


# --- the takeover ---------------------------------------------------------------------------

## Take the human's flying ship over where it is, when the deputy is away (tick() calls this while the human is away; it does nothing
## while a takeover is in force). Needs the seat flying a ship whose controller is the human's PlayerController and the team's
## AdmiralAI (an away deputy always has one). AdmiralField makes or reuses the brain and opens the trip (and writes the "takeover" line to
## the match log); the ship's driver then becomes a TakeoverDriver. `reason` and `lane` are given only by a replay of the log's
## "takeover" line (AdmiralField.replay, through replay_takeover()); a null `lane` is a live takeover.
func _try_takeover(reason: String = "", lane: Variant = null) -> void:
	if _driver != null or not away or not takeover_enabled:
		return
	var seat := world.admiral_profile[team] as PilotProfile
	var ai := world.admiral_ai[team] as AdmiralAI
	if seat == null or ai == null or seat.state != "flying" or seat.ship == null or not is_instance_valid(seat.ship):
		return
	var ship := seat.ship as Ship
	if not ship.alive or not (ship.controller is PlayerController):
		return
	var brain := ai.field.take_over(world.teams[team] as TeamState, reason, lane)
	if brain == null:
		return
	var drv := TakeoverDriver.new()
	drv.deputy = self
	drv.human = ship.controller as PlayerController
	drv.brain = brain
	ship.controller = drv
	_driver = drv
	_taken_ship = ship
	_taken_field = ai.field


## A replay of the match log calls this for a "takeover" line (AdmiralField.replay): carry the takeover out with the log's own reason
## and lane words, as a live one would (nothing happens when a takeover is already in force).
func replay_takeover(reason: String, lane: String) -> void:
	_try_takeover(reason, lane)


## Forget a takeover whose ship is gone from the seat (docked, shot down, or another ship): the trip is closed by the field's own look at
## the seat, so only the deputy's own state is cleared here (once a tick, before the stopwatch is read).
func _check_taken() -> void:
	if _driver == null:
		return
	var seat := world.admiral_profile[team] as PilotProfile
	if seat == null or seat.state != "flying" or not is_instance_valid(_taken_ship) or seat.ship != _taken_ship or _taken_ship.controller != _driver:
		_driver = null
		_taken_ship = null
		_taken_field = null


## The one function that ends a takeover (the driver calls it on a flying control of the human, _come_back on an order, in this order):
## (1) the ship's controller goes back to the human's own PlayerController, so the ship keeps its place, speed, heading and held
## controls; (2) the takeover state is cleared (the brain is not recalled: the ship is not sent home); (3) the open trip closes with the
## result word "handed_back" through the field (a log line and the FIELD_TRIP print). All three come before any AdmiralAI is replaced.
func _end_takeover() -> void:
	if _driver == null:
		return
	var drv := _driver
	var ship := _taken_ship
	var fld := _taken_field
	if is_instance_valid(ship) and ship.controller == drv:
		ship.controller = drv.human
	_driver = null
	_taken_ship = null
	_taken_field = null
	if fld != null:
		fld.end_handed_back()
