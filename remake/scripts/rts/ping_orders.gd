class_name PingOrders
extends RefCounted
## WHAT THIS IS: the human's pings and answers as orders. A ping is the order kind PING (a mark on
## the map for the team; with `to` set it is an order to a named pilot), an answer is the order kind
## ANSWER ("accept" or "refuse" the newest order waiting for that pilot). They go through the same
## order queue as every other order, so the match log records them and a replay can play them.
##
## HOW IT WORKS: static functions. install() makes the two teams' PingBooks and puts the handler and
## the checker of PING and ANSWER into the match's OrderQueue (as PracticeOrders does for its one
## order), and the computer pilots' hook (PilotPings), in EVERY match. make_ping(), make_answer() and the send functions build and submit the
## records for the human's seat. check() runs at the door and again on the tick the order is carried
## out: it asks the flood limits (Flood) and, for an order to a named pilot, whether the sender may
## order that pilot. It never tests "the seat is the human's own": a computer seat may send too. It
## only reads the book, so a handler that writes nothing leaves every count at zero. handle() writes
## the ping into the book (merging a repeat) or sets the state of the pilot's newest waiting order.
##
## WHO USES IT: WorldSetup (install, in every match), TeamWheel (the send functions), PilotPings
## (reads the book), tests/ping_check.gd.

## Make the two teams' books, put the handler and the checker of PING and ANSWER into `w.orders` and install the computer pilots' hook.
static func install(w: World) -> void:
	w.pings = [PingBook.new(), PingBook.new()]
	var q := w.orders
	q.handlers[OrderKinds.PING] = func(o: Dictionary) -> String: return handle(w, o)
	q.handlers[OrderKinds.ANSWER] = func(o: Dictionary) -> String: return handle(w, o)
	q.checkers[OrderKinds.PING] = func(o: Dictionary) -> String: return check(w, o)
	q.checkers[OrderKinds.ANSWER] = func(o: Dictionary) -> String: return check(w, o)
	# The computer pilots' answer to an order to a named pilot (after the stand-in's hook).
	PilotPings.install(w)


## The record of a ping of kind `what` at world point `point` for the human's seat of `w`. `to` is the
## seat of the pilot it orders, or -1 for a plain ping. The kind "look" is the default and is left out.
static func make_ping(w: World, what: String, point: Vector2, to: int = -1) -> Dictionary:
	var settings := {}
	if what != PingData.KIND_DEFAULT:
		settings["what"] = what
	if to >= 0:
		settings["to"] = to
	return Order.make(OrderKinds.PING, _team(w), _seat(w), w.human != null, settings, [], "point", Order.point(point))


## The record of the answer `answer` ("accept" or "refuse") for the human's seat of `w`.
static func make_answer(w: World, answer: String) -> Dictionary:
	return Order.make(OrderKinds.ANSWER, _team(w), _seat(w), w.human != null, {"answer": answer})


## Submit a ping for the human's seat. Gives back "" (accepted) or the reason it was refused.
static func send_ping(w: World, what: String, point: Vector2, to: int = -1) -> String:
	return w.orders.submit(make_ping(w, what, point, to))


## Submit an answer for the human's seat. Gives back "" or the reason.
static func send_answer(w: World, answer: String) -> String:
	return w.orders.submit(make_answer(w, answer))


## Send what the team wheel's slice `i` sends, at world point `point`, with `to` the pilot it orders
## (-1 for none): a ping, or an answer ("On my way", "Can't"). A dim slice sends nothing and gives
## back the "later stage" text. Returns "" or the reason.
static func send_slice(w: World, i: int, point: Vector2, to: int = -1) -> String:
	var sends := PingData.slice_sends(i)
	if sends == "":
		return OrderKinds.TEXT_UNBUILT
	if sends == PingData.ANSWER_ACCEPT or sends == PingData.ANSWER_REFUSE:
		return send_answer(w, sends)
	# Only the Attack and Defend slices can carry an order to a named pilot.
	return send_ping(w, sends, point, to if (i == PingData.SLICE_ATTACK or i == PingData.SLICE_DEFEND) else -1)


## The tap of the team key: accept the newest order waiting for the human's seat, or, with none
## waiting, send a "Look here" ping at `point`. Returns "" or the reason.
static func send_tap(w: World, point: Vector2) -> String:
	var book := _book(w, _team(w))
	if book != null and book.newest_sent_to(_seat(w), w.tick_count) != null:
		return send_answer(w, PingData.ANSWER_ACCEPT)
	return send_ping(w, PingData.KIND_DEFAULT, point)


## "" when record `o` may be carried out now, else the refusal text. Asked when the order is submitted
## and again when it is carried out. It only reads the team's book.
static func check(w: World, o: Dictionary) -> String:
	var book := _book(w, int(o["team"]))
	if book == null:
		return OrderKinds.TEXT_VALUE
	var seat := int(o["seat"])
	var s: Dictionary = o["settings"]
	var now := int(o["tick"])
	# An answer needs an order waiting for the answering seat.
	if str(o["kind"]) == OrderKinds.ANSWER:
		if book.newest_sent_to(seat, now) == null:
			return OrderKinds.TEXT_VALUE
		return ""
	var what := str(s.get("what", PingData.KIND_DEFAULT))
	var to := int(s.get("to", -1))
	# An order to a named pilot: only the Admiral (or a test) may give it, and the pilot must be
	# a pilot of the sender's own team (not a bought ship's crew).
	if to >= 0:
		if seat != Rules.ADMIRAL_SEAT and seat != OrderKinds.TEST_SEAT:
			return OrderKinds.TEXT_SEAT
		if _pilot_of(w, int(o["team"]), to) == null:
			return OrderKinds.TEXT_GONE_UNIT
	return Flood.refusal(book, seat, what, to, now)


## Carry out record `o` (the queue calls this on the tick after it was submitted). A ping is written
## into the book, a repeat merged into the live ping it repeats. An answer sets the state of the newest
## order waiting for the answering seat. Returns "" or the refusal text.
static func handle(w: World, o: Dictionary) -> String:
	var book := _book(w, int(o["team"]))
	if book == null:
		return OrderKinds.TEXT_VALUE
	var seat := int(o["seat"])
	var now := int(o["tick"])
	var s: Dictionary = o["settings"]
	# An answer: the newest order that waits for this seat.
	if str(o["kind"]) == OrderKinds.ANSWER:
		var waiting := book.newest_sent_to(seat, now)
		if waiting == null:
			return OrderKinds.TEXT_VALUE
		if str(s.get("answer", "")) == PingData.ANSWER_ACCEPT:
			book.set_state(waiting.id, PingData.STATE_ACCEPTED, "")
		else:
			book.set_state(waiting.id, PingData.STATE_REFUSED, "")
		return ""
	# A ping: merge a repeat, else a new record.
	var what := str(s.get("what", PingData.KIND_DEFAULT))
	var to := int(s.get("to", -1))
	var point := Vector2(o["target"])
	var same := Flood.merge_into(book, seat, what, to, now)
	if same != null:
		book.renew(same, now, point)
		return ""
	var p := Ping.new()
	p.id = int(o["id"])
	p.what = what
	p.team = int(o["team"])
	p.seat = seat
	p.point = point
	p.born = now
	p.life = PingData.LIFE_TICKS
	p.to = to
	book.add(p)
	return ""


## The book of team `t`, or null when `t` is not a team or the books are not made.
static func _book(w: World, t: int) -> PingBook:
	if t < 0 or t >= w.pings.size():
		return null
	return w.pings[t] as PingBook


## The pilot profile of team `t` with seat `slot` that is a pilot (not a bought ship's crew), or null.
static func _pilot_of(w: World, t: int, slot: int) -> PilotProfile:
	for p: PilotProfile in w.profiles:
		if p.team == t and p.slot == slot and not p.is_crew and slot != Rules.ADMIRAL_SEAT:
			return p
	return null


## The team of the human's seat (0 when no human plays).
static func _team(w: World) -> int:
	return w.human.team if w.human != null else 0


## The seat of the human (a test seat when no human plays).
static func _seat(w: World) -> int:
	return w.human.slot if w.human != null else OrderKinds.TEST_SEAT
