class_name PilotPings
extends RefCounted
## WHAT THIS IS: how the computer's pilots answer an order to a named pilot (a ping with `to` set, see
## PingOrders). A pilot that is not retreating and is within reach of the ping's point says yes
## and flies to the point until the ping runs out or it must retreat. A pilot that is retreating,
## or too far from the point, says no and gives the reason with its number: "Retreating: pilot N" or
## "Too far: pilot N". The answer is a plain rule, no dice.
##
## HOW IT WORKS: install() puts one hook into the match's pilot think hooks (World.pilot_think_hooks:
## the pilot brain calls each hook at the end of its think, after it chose the job for its state). The
## hook returns at once when the team's book holds no ping at all, so a match nobody pings in does no
## work, draws no random number and stays exactly as it was. It ignores a bought ship's crew (Standin
## owns that brain). For the newest live order to the pilot's seat: a "sent" order is answered
## (retreating: no; out of reach: no; else yes), and an "accepted" one sets the brain's goal to the
## ping's point at every think while the ping lives (a ping's life is counted in ticks), unless the
## brain has to retreat, which drops the order. The hook writes the ping's state with
## PingBook.set_state() and submits no order. The reach is PingData.reach(): 12,000 world units for strike
## craft and 18,000 for bigger ships.
##
## WHO USES IT: PingOrders.install() puts the hook in; PilotAI calls it through World.pilot_think_hooks;
## tests/ping_check.gd checks it.

## Put the hook into the match's pilot think hooks.
static func install(w: World) -> void:
	w.pilot_think_hooks.append(func(ship: Ship, brain: PilotAI) -> void: think(w, ship, brain))


## The hook: answer the order waiting for this pilot, and fly to the point of an order it holds.
static func think(w: World, ship: Ship, brain: PilotAI) -> void:
	# Step 1: nothing to do (and nothing drawn from the random numbers) when nobody pinged.
	var book := w.pings[ship.team] as PingBook
	if book == null or book.is_empty():
		return
	# Step 2: a bought ship's crew is not a pilot: Standin owns that brain.
	var p := brain.profile
	if p == null or p.is_crew:
		return
	# Step 3: the newest live order to this pilot's seat that has not been refused.
	var order := book.newest_order_to(p.slot, w.tick_count)
	if order == null:
		return
	var number := PingData.pilot_number(p)
	var retreating := brain.state == "retreat" or brain.state == "home"
	# Step 4: an order that waits for an answer: no when retreating or out of reach, else yes.
	if order.state == PingData.STATE_SENT:
		if retreating:
			book.set_state(order.id, PingData.STATE_REFUSED, PingData.retreat_text(number))
			return
		if ship.global_position.distance_to(order.point) > PingData.reach(ship.is_small()):
			book.set_state(order.id, PingData.STATE_REFUSED, PingData.far_text(number))
			return
		book.set_state(order.id, PingData.STATE_ACCEPTED, "")
	# Step 5: a held order is dropped when the pilot must retreat; else the pilot flies to its point.
	elif retreating:
		book.set_state(order.id, PingData.STATE_REFUSED, PingData.retreat_text(number))
		return
	brain.goal = order.point
