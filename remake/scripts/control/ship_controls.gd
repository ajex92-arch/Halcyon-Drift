class_name ShipControls
extends RefCounted
## WHAT THIS IS: the "control sticks" of one pilot ship: a small form that
## says what the pilot wants the ship to do this tick (a tick is one small
## step of game time, 60 a second). Which way to aim, how hard to thrust,
## whether to fire, and so on.
##
## HOW IT WORKS: every tick a controller fills it in first: PlayerController
## for the human (from keys and mouse) or PilotAI for computer pilots. Then
## the ship reads it in Ship.sim_update() and flies by it. Humans and bots
## use exactly the same form, so they fly by exactly the same rules.
##
## Some fields are "edge" fields: one-off requests for a single moment, like
## a button press (special, cancel_run, focus_request, energy_request, use_kit,
## vent, dock).
## The ship clears them with clear_edges() after reading them, so each
## press acts once. The other fields are held: they keep their value until
## the controller changes them.
##
## WHO USES IT: every Ship owns one (Ship.controls). PlayerController and
## PilotAI write it; Ship reads it (turning, thrust, weapons, requests).

## The world point the guns aim at (and where the aiming reticle is drawn).
var aim_point := Vector2.ZERO
## The world point the hull turns toward. Usually the same as aim_point, but
## a big ship can hold its heading (to keep its shields facing a threat)
## while its turrets aim somewhere else.
var face_point := Vector2.ZERO
## Main engine, from -1 to +1: +1 = full thrust forward, -1 = brake and
## reverse, 0 = engines off.
var forward := 0.0:
	set(v):
		forward = v
		auto_ok = 0
## Side thrusters, from -1 to +1: +1 slides the ship to its left (port side,
## key A), -1 to its right (starboard side, key D).
var strafe := 0.0
## True while the pilot wants to boost (extra speed that costs energy).
var boost := false
## True while the ship should drift (the Fighter's drift, ShipFlight): the main engine is cut and the nose turns faster. The controller
## writes it every tick (PlayerController from the human's keys, PilotCombat by the computer's rule) and clear_edges() puts it back, so a
## controller that stops writing it leaves no ship drifting. A match log does not hold it: a replay works it out from the recorded keys.
var drift := false
## True when a computer pilot's own limits allow a boost on this tick (PilotFlight.boost_room()). Only a computer's
## ship reads it (ShipFlight.boost_asked()). It is a count of ticks (above 0 allows): PilotFlight.travel() sets it,
## clear_edges() counts it down, and a write of `forward` (other steering) ends it at once.
var auto_ok := 0
## True while the pilot wants to fire the guns.
var fire := false
## Edge: true for one tick to use the hull's special ability.
var special := false
## Edge: true for one tick to cancel the Bomber's torpedo run at any moment of
## the hold or the wait for the release: nothing is fired and there is no
## reload. Nothing happens when no run is on.
var cancel_run := false
## Edge: the shield focus wanted (Rules.FOCUS_BALANCED, FOCUS_FRONT, ...),
## or -1 for "no change".
var focus_request := -1
## Edge: the energy routing wanted (Rules.ENERGY_BALANCED, ENERGY_WEAPONS,
## ...), or -1 for "no change".
var energy_request := -1
## Edge: true for one tick to use a repair kit.
var use_kit := false
## Edge: true for one tick to start a Vent (the battery clears faster while the ship
## can only move). Nothing happens in a lockout, in a Vent already running, or with
## nothing to clear.
var vent := false
## Edge: true for one tick to dock at the mothership.
var dock := false
## Edge: true for one tick to start, or stop, leaving a big ship (ShipWreck.press()).
var abandon := false
## Flight assist on (true) or off. When on, the ship damps its sideways
## drift while it isn't strafing or boosting, so it travels the way its
## nose points instead of sliding sideways (Ship._flight).
var assist := true
## True when these controls are those of a ship that coasts (the human Admiral has the command view or the board open). The
## match log's controls line carries it, so a playback reads the recorded player's view and not the watcher's.
var coasting := false
## The uid of the enemy the human has marked as their target (Caps Lock or a middle click: TargetKeys), or -1 for none. A held field,
## not an edge: clear_edges() leaves it. Only the human's HUD writes it and only the HUD reads it (the match log's controls line does
## not carry it), so no simulation code depends on it.
var target_id := -1


## A form of its own with every field of this one. The deputy's driver (deputy.gd) keeps one across the tick of the
## human's own controller while the computer flies the ship, and puts it back with restore(), so that nothing the
## human's keys wrote reaches the ship.
func copy() -> ShipControls:
	var o := ShipControls.new()
	o.restore(self)
	return o


## Take every field from `o`. A field added to this form joins the list here.
func restore(o: ShipControls) -> void:
	aim_point = o.aim_point
	face_point = o.face_point
	forward = o.forward  # before auto_ok: a write of `forward` ends it
	strafe = o.strafe
	boost = o.boost
	drift = o.drift
	auto_ok = o.auto_ok
	fire = o.fire
	special = o.special
	cancel_run = o.cancel_run
	focus_request = o.focus_request
	energy_request = o.energy_request
	use_kit = o.use_kit
	vent = o.vent
	dock = o.dock
	abandon = o.abandon
	assist = o.assist
	coasting = o.coasting
	target_id = o.target_id


## Reset the edge fields after the ship has read them, so each one-off
## request (special, run cancel, shield focus, energy routing, repair kit,
## vent, dock) acts only once. The drift is put back too: its controller writes it again on the next tick.
## Called by Ship.sim_update().
## A NEW one-tick request must also join the line in Ship.sim_update() that says when _requests() is called.
func clear_edges() -> void:
	special = false
	cancel_run = false
	focus_request = -1
	energy_request = -1
	use_kit = false
	vent = false
	dock = false
	abandon = false
	drift = false
	auto_ok = maxi(auto_ok - 1, 0)
