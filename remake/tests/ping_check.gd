extends Node
## WHAT THIS IS: the check of the team pings (PingOrders, PingBook, Flood, PingData): a ping goes
## through the order queue like every other order, lives 20 seconds counted in ticks, is held back
## by the flood limits (and "danger" never is), a repeat is merged, the book changes only through
## the handler, and no minion reads a ping. Part B checks the computer pilots' answers to an order
## (PilotPings), part C the order line the world draws (PingDraw).
##
## HOW IT WORKS: setup() stops the match's own clock (the world is paused, so a check drives it by
## hand: _step() takes whole ticks) and runs every case, then quits. Every ping is sent with
## `world.orders.submit()` and written by the handler on the next tick; no case writes into a book
## itself. The cases use different seats (or wait long enough) so that the flood limits of one case
## never decide another. The match keeps its computer pilots (a check that counts seats must).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --no-jungle --no-admiral-ai --seed=7 --test=ping_check
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <what>" or "FAIL <what> <detail>". The last line
## is "ping_check: N failures"; 0 means every check passed.
##
## WHO USES IT: main.gd loads it for --test=ping_check. It only reads the game it runs in.

## The match the run was launched with (set by setup()).
var world: World
## How many checks failed so far.
var fails := 0


## main.gd calls this once, right after the World is built. Run every case and quit.
func setup(w: World) -> void:
	world = w
	# The check takes the ticks itself (no tick passes unless a case steps the world).
	world.set_physics_process(false)
	_wait_pilots()
	_part_a()
	_part_b()
	_part_c()
	print("ping_check: %d failures" % fails)
	get_tree().quit()


## Print a PASS or FAIL line for the check `what` (`ok` = it passed), with a `detail`, and count the failures.
func _check(what: String, ok: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", what, detail if not ok else ""])
	if not ok:
		fails += 1


## Take `ticks` whole ticks of the world.
func _step(ticks: int) -> void:
	for i in ticks:
		world._physics_process(1.0 / 60.0)


## The record of a PING for team 0: `seat` sends kind `what` ("" leaves it out) at point (x, 0), to pilot `to` (-1 for none).
func _rec(seat: int, what: String, x: int, to: int = -1) -> Dictionary:
	var settings := {}
	if what != "":
		settings["what"] = what
	if to >= 0:
		settings["to"] = to
	return Order.make(OrderKinds.PING, 0, seat, true, settings, [], "point", Vector2i(x, 0))


## Submit a PING for team 0 and give back "" or the refusal text.
func _send(seat: int, what: String, x: int, to: int = -1) -> String:
	return world.orders.submit(_rec(seat, what, x, to))


## Team 0's pings sent by `seat` that are in the book now (alive or not), oldest first.
func _of(seat: int) -> Array[Ping]:
	var out: Array[Ping] = []
	for p: Ping in (world.pings[0] as PingBook).pings:
		if p.seat == seat:
			out.append(p)
	return out


## The names of every file under `dir` (res:// path) that starts with "minion", with its path.
func _minion_files(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("minion") and f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_minion_files(dir + "/" + d))
	return out


# --- part A: the ping on the order path -----------------------------------------------------

## Cases (m), (e), (f), then (a), (b), (c), (d): the table, the minions, the book's one writer, the
## life, the limits, the merge and "danger".
func _part_a() -> void:
	_case_m()
	_case_e()
	_case_f()
	_case_l()
	_step(300)
	_case_a()
	_case_b()
	_case_c()
	_case_d()


## Step the world until a computer pilot of team 0 is flying (up to 6,000 ticks), so the cases that need one find it.
func _wait_pilots() -> void:
	var waited := 0
	while _find_brain() == null and waited < 6000:
		_step(30)
		waited += 30


## A computer pilot's brain of team 0 that flies a live ship now (a pilot of seat 0 to 4, not a crew), or null.
func _find_brain() -> PilotAI:
	for prof: PilotProfile in world.pilot_ai.keys():
		if prof.team != 0 or prof.is_crew or prof.slot >= Rules.PILOTS_PER_TEAM:
			continue
		var s := prof.ship
		if s != null and is_instance_valid(s) and s.alive and prof.state == "flying":
			return world.pilot_ai[prof] as PilotAI
	return null


## A pilot of team 0 other than `except` (a seat from 0 to 4, not a crew) that flies a live ship now, or null.
func _find_other_pilot(except: PilotProfile) -> PilotProfile:
	for p: PilotProfile in world.profiles:
		if p == except or p.team != 0 or p.is_crew or p.slot >= Rules.PILOTS_PER_TEAM:
			continue
		var s := p.ship
		if s != null and is_instance_valid(s) and s.alive and p.state == "flying":
			return p
	return null


## (m) The PingData tables: eight slices in the plan's order, the two Need rows dim, the reworded
## labels and refusal texts for the pilot of slot 2 (number 3), and the reach read from PilotGoals.
func _case_m() -> void:
	var want := ["Attack here", "Defend here", "On my way", "Can't (refuse)", "Retreat or regroup", "Need repair", "Need support", "Danger"]
	var got: Array = []
	for i in PingData.SLICES.size():
		got.append(PingData.slice_label(i))
	_check("(m) the table has exactly the 8 slices in the plan's order", got == want, str(got))
	var dim_rows: Array = []
	for i in PingData.SLICES.size():
		if PingData.slice_dim(i):
			dim_rows.append(i)
	_check("(m) exactly rows 6 and 7 (the two Need rows) are dim", dim_rows == [5, 6], str(dim_rows))
	var p := PilotProfile.new("test", 0, 2, false)
	var n := PingData.pilot_number(p)
	_check("(m) the pilot of slot 2 is number 3", n == 3, str(n))
	_check("(m) over that pilot the Attack and Defend labels are reworded", PingData.slice_label(0, n) == "Order pilot 3: attack here" and PingData.slice_label(1, n) == "Order pilot 3: defend here")
	var same := true
	for i in range(2, 8):
		same = same and PingData.slice_label(i, n) == PingData.slice_label(i)
	_check("(m) the other six labels are unchanged by the reword", same)
	_check("(m) the refusal texts for number 3 read exactly", PingData.retreat_text(n) == "Retreating: pilot 3" and PingData.far_text(n) == "Too far: pilot 3")
	_check("(m) each text begins with its REASONS start", PingData.retreat_text(n).begins_with(PingData.RETREAT_START) and PingData.far_text(n).begins_with(PingData.FAR_START))
	_check("(m) the codes of the three texts are room, time and place", OrderKinds.reason_code(PingData.TEXT_HELD) == "room" and OrderKinds.reason_code(PingData.retreat_text(n)) == "time" and OrderKinds.reason_code(PingData.far_text(n)) == "place")
	_check("(m) the Need rows send nothing", PingData.slice_sends(5) == "" and PingData.slice_sends(6) == "" and PingOrders.send_slice(world, 5, Vector2.ZERO) == OrderKinds.TEXT_UNBUILT and PingOrders.send_slice(world, 6, Vector2.ZERO) == OrderKinds.TEXT_UNBUILT)
	_check("(m) the reach is a read of PilotGoals, in world units", PingData.reach(true) == PilotGoals.DEFEND_REACH_SMALL and PingData.reach(false) == PilotGoals.DEFEND_REACH_BIG)
	_check("(m) today's reach is 12,000 and 18,000", PingData.reach(true) == 12000.0 and PingData.reach(false) == 18000.0, "%s %s" % [PingData.reach(true), PingData.reach(false)])
	_check("(m) the flood numbers are 180, 4, 60 ticks and the life 1200", PingData.GAP_TICKS == 180 and PingData.MAX_LIVE == 4 and PingData.MERGE_TICKS == 60 and PingData.LIFE_TICKS == 1200)


## (e) No minion file names the book, `pings` or PingOrders (a source check over every scripts/**/minion*.gd).
func _case_e() -> void:
	var files := _minion_files("res://scripts")
	var bad := PackedStringArray()
	for path in files:
		var text := FileAccess.get_file_as_string(path)
		for word in ["PingBook", "pings", "PingOrders"]:
			if text.contains(word):
				bad.append("%s names %s" % [path, word])
	_check("(e) the scan finds the minion files (at least ten)", files.size() >= 10, str(files.size()))
	_check("(e) no minion file reads a ping", bad.is_empty(), "; ".join(bad))


## (f) The book's list changes only through the handler: with the PING handler replaced by a stub that
## writes nothing (as tests/order_check.gd does), three accepted PING submits leave the book empty.
func _case_f() -> void:
	var q := world.orders
	var real: Callable = q.handlers[OrderKinds.PING]
	q.handlers[OrderKinds.PING] = func(_o: Dictionary) -> String: return ""
	var r1 := _send(3, "", 1)
	var r2 := _send(1, "", 1)
	var r3 := _send(1, "", 1)
	_step(2)
	q.handlers[OrderKinds.PING] = real
	_check("(f) three bare PING submits are accepted with the stub handler", r1 == "" and r2 == "" and r3 == "", "%s|%s|%s" % [r1, r2, r3])
	_check("(f) the book stays empty: only the handler writes it", (world.pings[0] as PingBook).is_empty() and (world.pings[1] as PingBook).is_empty())


## (a) A PING is accepted and is live until born + 1200 ticks, and gone one tick later.
func _case_a() -> void:
	var r := _send(0, "attack", 100)
	_step(1)
	var mine := _of(0)
	_check("(a) a PING is accepted and written", r == "" and mine.size() == 1, "%s %d" % [r, mine.size()])
	if mine.is_empty():
		return
	var born := mine[0].born
	var book := world.pings[0] as PingBook
	_check("(a) it is live at born + 1200", book.live(born + 1200).has(mine[0]))
	_check("(a) it is gone at born + 1201", not book.live(born + 1201).has(mine[0]))
	_check("(a) it is live at born", book.live(born).has(mine[0]))


## (b) The per-seat limit: a second ping soon after the first is refused with the PingData words (code room);
## and four live pings hold the fifth back.
func _case_b() -> void:
	_send(1, "look", 10)
	_step(2)
	var held := _send(1, "attack", 20)
	_check("(b) the second ping 2 ticks later is refused with the held-back words", held == PingData.TEXT_HELD, held)
	_check("(b) the held-back refusal has the code room", OrderKinds.reason_code(held) == "room")
	_check("(b) the refused ping is not in the book", _of(1).size() == 1, str(_of(1).size()))
	# Information only (no pass or fail): does a held-back ping raise an "Order refused" alert for the team?
	_step(1)
	var refused_alert := false
	for a: Dictionary in (world.alerts[0] as AlertList).live(world.tick_count):
		refused_alert = refused_alert or str(a["kind"]) == "order_refused"
	print("ping_check: info: a held-back ping raised an Order refused alert for the team: %s" % str(refused_alert))
	# Four live pings, 181 ticks apart (never merged, never inside the gap), then the fifth is held back.
	var kinds := ["look", "attack", "defend", "retreat"]
	var all_ok := true
	for k in kinds:
		all_ok = all_ok and _send(2, k, 30) == ""
		_step(181)
	_check("(b) four pings 181 ticks apart are all accepted", all_ok and _of(2).size() == 4, str(_of(2).size()))
	var fifth := _send(2, "look", 31)
	_check("(b) the fifth live ping is held back by the live limit", fifth == PingData.TEXT_HELD, fifth)


## (c) A repeat of the same kind from the same seat inside the merge window is merged, tried before the rate
## limit: accepted, the live record's born tick is the second submit's tick, its point the second point, one record.
## Two PINGs with no kind are the same kind and merge too.
func _case_c() -> void:
	_send(3, "attack", 100)
	_step(1)
	var second := _rec(3, "attack", 200)
	var r := world.orders.submit(second)
	_step(1)
	var mine := _of(3)
	_check("(c) the repeat is accepted (the rate limit does not refuse a merge)", r == "", r)
	_check("(c) the book holds one record for the two", mine.size() == 1, str(mine.size()))
	if mine.size() == 1:
		_check("(c) its born tick is the second submit's tick", mine[0].born == int(second["tick"]), "%d vs %d" % [mine[0].born, int(second["tick"])])
		_check("(c) its point is the second point", mine[0].point == Vector2(200, 0), str(mine[0].point))
	_send(4, "", 100)
	_step(1)
	var r4 := _send(4, "", 300)
	_step(1)
	var m4 := _of(4)
	_check("(c) two PINGs with no kind merge as the kind look", r4 == "" and m4.size() == 1 and m4[0].what == PingData.KIND_DEFAULT and m4[0].point == Vector2(300, 0), "%s %d" % [r4, m4.size()])


## (d) "Danger" passes with the seat at the limit, and a repeated danger is not merged.
func _case_d() -> void:
	_send(5, "look", 40)
	_step(2)
	var blocked := _send(5, "attack", 41)
	_check("(d) the seat is at the limit (an attack is held back)", blocked == PingData.TEXT_HELD, blocked)
	var d1 := _send(5, "danger", 42)
	_step(2)
	var d2 := _send(5, "danger", 43)
	_step(2)
	var danger := 0
	for p in _of(5):
		if p.what == PingData.KIND_DANGER:
			danger += 1
	_check("(d) danger passes at the limit and a repeated danger is not merged", d1 == "" and d2 == "" and danger == 2, "%s|%s|%d" % [d1, d2, danger])


# --- part B: the computer pilots answer an order ---------------------------------------------

## (l) With the book empty the hook changes nothing: no pilot's goal, target, state or intent moves and no random number is drawn.
func _case_l() -> void:
	var rows: Array = []
	for prof: PilotProfile in world.pilot_ai.keys():
		var b: PilotAI = world.pilot_ai[prof]
		rows.append([b, b.goal, b.target, b.state, b.intent])
	seed(4242)
	var drawn_before := randi()
	seed(4242)
	var calls := 0
	for prof: PilotProfile in world.pilot_ai.keys():
		var s := prof.ship
		if s != null and is_instance_valid(s) and s.alive:
			for i in 3:
				PilotPings.think(world, s, world.pilot_ai[prof] as PilotAI)
				calls += 1
	var drawn_after := randi()
	var same := true
	for row: Array in rows:
		var b: PilotAI = row[0]
		same = same and b.goal == row[1] and b.target == row[2] and b.state == row[3] and b.intent == row[4]
	_check("(l) the hook was called for the live pilots", calls > 0, str(calls))
	_check("(l) with an empty book no goal, target, state or intent changes", same)
	_check("(l) with an empty book the hook draws no random number", drawn_before == drawn_after)


## Let `ticks` ticks pass for the flood limits by moving the clock (no pilot flies on meanwhile), so a
## pilot case never depends on how the match went in between.
func _wait(ticks: int) -> void:
	world.tick_count += ticks


## An order "attack" from the test seat to the pilot of seat `slot`, pointing at (0, 0): 301 ticks pass first (the flood
## gap), the order is sent, one tick carries it out, and the live order waiting for that pilot comes back (or null).
func _order_to(slot: int) -> Ping:
	_wait(301)
	var rec := Order.make(OrderKinds.PING, 0, OrderKinds.TEST_SEAT, false, {"what": "attack", "to": slot}, [], "point", Vector2i(0, 0))
	var msg := world.orders.submit(rec)
	_step(1)
	if msg != "":
		_check("an order to pilot %d is accepted" % (slot + 1), false, msg)
	return (world.pings[0] as PingBook).newest_sent_to(slot, world.tick_count)


## Cases (g), (h), (i), (j): accept, refuse retreating, refuse too far (the reach pinned in world units), and the
## order dropped when the ping expires or the pilot retreats.
func _part_b() -> void:
	var brain := _find_brain()
	_check("(g) a flying pilot of team 0 exists for the cases", brain != null)
	if brain == null:
		return
	var prof := brain.profile
	var ship := prof.ship
	var slot := prof.slot
	var number := slot + 1
	# The brain must not think on its own while a case runs: only the calls below make it think.
	brain.think_t = 1.0e9
	var marker := Vector2(777.0, 777.0)
	# (g) accept: not retreating and in reach.
	brain.state = "lane"
	ship.global_position = Vector2(11000.0, 0.0)
	var o := _order_to(slot)
	_check("(g) the order is waiting (sent) before the pilot thinks", o != null and o.state == PingData.STATE_SENT)
	if o == null:
		return
	brain.goal = marker
	PilotPings.think(world, ship, brain)
	_check("(g) a pilot that is not retreating and is in reach accepts", o.state == PingData.STATE_ACCEPTED, o.state)
	_check("(g) its goal is the ping point", brain.goal == o.point and o.point == Vector2.ZERO, str(brain.goal))
	# (h) refuse: retreating.
	brain.state = "retreat"
	ship.global_position = Vector2(1000.0, 0.0)
	o = _order_to(slot)
	PilotPings.think(world, ship, brain)
	_check("(h) a retreating pilot refuses", o.state == PingData.STATE_REFUSED, o.state)
	_check("(h) the reason is exactly Retreating: pilot N (N = slot + 1)", o.reason == "Retreating: pilot %d" % number, o.reason)
	_check("(h) its code is time", OrderKinds.reason_code(o.reason) == "time")
	brain.state = "lane"
	# (i) refuse: too far, with the reach in world units: small craft 12,000, big ships 18,000.
	var small_ok := _answer_at(brain, ship, slot, 11999.0)
	var small_far := _answer_at(brain, ship, slot, 12001.0)
	_check("(i) a small craft 11,999 units from the point accepts", small_ok.state == PingData.STATE_ACCEPTED, small_ok.state)
	_check("(i) a small craft 12,001 units away refuses", small_far.state == PingData.STATE_REFUSED, small_far.state)
	_check("(i) the reason is exactly Too far: pilot N and its code is place", small_far.reason == "Too far: pilot %d" % number and OrderKinds.reason_code(small_far.reason) == "place", small_far.reason)
	var saved_class := ship.size_class
	ship.size_class = Rules.SIZE_LARGE
	var big_ok := _answer_at(brain, ship, slot, 17999.0)
	var big_far := _answer_at(brain, ship, slot, 18001.0)
	ship.size_class = saved_class
	_check("(i) a big ship 17,999 units from the point accepts", big_ok.state == PingData.STATE_ACCEPTED, big_ok.state)
	_check("(i) a big ship 18,001 units away refuses", big_far.state == PingData.STATE_REFUSED, big_far.state)
	# (j) held until the ping expires: held at born + 1200 ticks, dropped at born + 1201.
	ship.global_position = Vector2(1000.0, 0.0)
	o = _order_to(slot)
	PilotPings.think(world, ship, brain)
	_check("(j) the order is accepted", o.state == PingData.STATE_ACCEPTED, o.state)
	world.tick_count = o.born + 1200
	brain.goal = marker
	PilotPings.think(world, ship, brain)
	_check("(j) at born + 1200 ticks the order is still held (the goal is the point)", brain.goal == o.point, str(brain.goal))
	world.tick_count = o.born + 1201
	brain.goal = marker
	PilotPings.think(world, ship, brain)
	_check("(j) at born + 1201 ticks the order is dropped (the goal is left alone)", brain.goal == marker, str(brain.goal))
	# (j) dropped when the pilot starts to retreat.
	o = _order_to(slot)
	PilotPings.think(world, ship, brain)
	brain.state = "retreat"
	brain.goal = marker
	PilotPings.think(world, ship, brain)
	_check("(j) an accepted order is dropped when the pilot starts to retreat", o.state == PingData.STATE_REFUSED and brain.goal == marker and o.reason == "Retreating: pilot %d" % number, "%s %s" % [o.state, o.reason])
	brain.state = "lane"


## Put the ship `distance` world units from the ping point (0, 0), send an order to the pilot of seat `slot`, let
## the pilot think once, and give back the ping (its state is the answer).
func _answer_at(brain: PilotAI, ship: Ship, slot: int, distance: float) -> Ping:
	brain.state = "lane"
	ship.global_position = Vector2(distance, 0.0)
	var o := _order_to(slot)
	# The tick in _order_to() moved the ship (its own speed, and on Halcyon Trace the push of the rocks that lie at these
	# places of the map's edge): put it back, so the distance the pilot judges is exactly `distance`.
	ship.global_position = Vector2(distance, 0.0)
	PilotPings.think(world, ship, brain)
	return o



# --- part C: the order line the world draws ---------------------------------------------------

## Case (k): PingDraw lists a line from the ordered pilot's ship to the point for a live order, dotted while "sent" and
## solid once "accepted"; nothing for a refused order, an expired one, an order whose pilot has no live ship and a plain
## ping; and no words, ring or shape entry at all (the look of a ping is not built). A human who flies another ship does not
## move the line's start.
func _part_c() -> void:
	var brain := _find_brain()
	_check("(k) a flying pilot of team 0 exists for the cases", brain != null)
	if brain == null:
		return
	var prof := brain.profile
	var ship := prof.ship
	var slot := prof.slot
	brain.think_t = 1.0e9
	brain.state = "lane"
	ship.global_position = Vector2(1000.0, 0.0)
	var d := PingDraw.new()
	world.add_child(d)
	d.setup(world, 0)
	# (k1) a live order that waits for the pilot: one dotted line from that pilot's ship to the point.
	_wait(1300)
	var o := _order_to(slot)
	var list := d.entries()
	_check("(k) a sent order gives one line entry", o != null and list.size() == 1, str(list.size()))
	if list.size() == 1:
		_check("(k) the line is dotted while the order is sent", bool(list[0]["dotted"]))
		_check("(k) it starts at the ordered pilot's ship and ends at the order's point", list[0]["from"] == ship.global_position and list[0]["to"] == Vector2.ZERO, str(list[0]))
		_check("(k) the entry holds a line only: no words, ring or shape", (list[0] as Dictionary).keys() == ["from", "to", "dotted"], str((list[0] as Dictionary).keys()))
	# (k2) accepted: the same line, solid.
	PilotPings.think(world, ship, brain)
	list = d.entries()
	_check("(k) an accepted order gives one solid line", list.size() == 1 and not bool(list[0]["dotted"]), str(list))
	# (k3) refused: none.
	_wait(1300)
	o = _order_to(slot)
	brain.state = "retreat"
	PilotPings.think(world, ship, brain)
	brain.state = "lane"
	_check("(k) a refused order gives no line", o.state == PingData.STATE_REFUSED and d.entries().is_empty(), "%s %s" % [o.state, str(d.entries())])
	# (k4) expired: still there at born + 1200 ticks, none at born + 1201.
	_wait(1300)
	o = _order_to(slot)
	PilotPings.think(world, ship, brain)
	world.tick_count = o.born + 1200
	var at_end := d.entries().size()
	world.tick_count = o.born + 1201
	_check("(k) an order is drawn through born + 1200 ticks and gone at born + 1201", at_end == 1 and d.entries().is_empty(), "%d %d" % [at_end, d.entries().size()])
	# (k5) the pilot has no live ship: none.
	_wait(1300)
	o = _order_to(slot)
	prof.ship = null
	var none_ship := d.entries().is_empty()
	prof.ship = ship
	_check("(k) an order whose pilot has no live ship gives no line", o != null and none_ship and d.entries().size() == 1, str(d.entries().size()))
	# (k6) a plain ping (no `to`): none.
	_wait(1300)
	var r := _send(5, "attack", 5)
	_step(1)
	_check("(k) a plain ping gives no line (it is in the book)", r == "" and (world.pings[0] as PingBook).live(world.tick_count).size() >= 1 and d.entries().is_empty(), r)
	# (k7) a human who flies another ship: the line still starts at the ordered pilot's ship. The run has no human (it is a spectator run), so the case
	# names one for a moment, a second pilot of the team, whose ship stands somewhere else, and puts the match back at once (no tick passes between).
	var other := _find_other_pilot(prof)
	var waited := 0
	while other == null and waited < 6000:
		_step(30)
		waited += 30
		other = _find_other_pilot(prof)
	var both_live := other != null and ship != null and is_instance_valid(ship) and ship.alive
	_check("(k) setup: a second live pilot of team 0 and the ordered pilot both have live ships", both_live, "stepped %d" % waited)
	if both_live:
		_wait(1300)
		brain.state = "lane"
		ship.global_position = Vector2(1000.0, 0.0)
		other.ship.global_position = Vector2(-1000.0, 0.0)
		o = _order_to(slot)
		var saved_human := world.human
		world.human = other
		var seen := d.entries()
		world.human = saved_human
		_check("(k) with a human flying another ship the line still starts at the ordered pilot's ship", o != null and seen.size() == 1 and seen[0]["from"] == ship.global_position and seen[0]["from"] != other.ship.global_position, str(seen))
	# No ping mark carries a word: neither the draw's source nor the marks' source calls a text command (the marks are drawn
	# by shape calls, which are allowed). Each source must be read (not empty) before it is scanned.
	var bad := PackedStringArray()
	for path in ["res://scripts/ui/rts/ping_draw.gd", "res://scripts/ui/rts/ping_glyphs.gd"]:
		var src := FileAccess.get_file_as_string(path)
		if src.is_empty():
			bad.append("%s is empty or unreadable" % path)
		for word in ["draw_string", "draw_char", "draw_multiline_string"]:
			if src.contains(word):
				bad.append("%s: %s" % [path, word])
	_check("(k) the draw and the marks have no words (no text command; the marks use shape calls)", bad.is_empty(), ",".join(bad))
	d.queue_free()
