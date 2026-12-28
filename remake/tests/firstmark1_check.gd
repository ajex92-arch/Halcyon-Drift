extends "res://tests/buildorder1_check.gd"
## WHAT THIS IS: the check of the map mark of a first order: while a row of the build list is picked and its ships have a first
## order, the map and the minimap show where it points.
##
## HOW IT WORKS: it borrows the helpers of the first-order check (buildorder1_check) and runs only its own cases. What was drawn
## is read from first_shown of the map layer and of the minimap ({"from", "to", "dot"}), which the drawing writes: each case
## empties it, lets pictures pass and reads it again. It names the new things only as words, so it loads on a build without
## them. Each case prints "firstmark1_check: PASS <name>" or "firstmark1_check: FAIL <name>: <what>"; the last lines are
## "firstmark1_check: <n> checks, <k> failures" and, only when k is 0, "firstmark1_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai
##   --force-hud --seed=7 --map=standard --test=firstmark1_check
##
## WHO USES IT: main.gd loads it for --test=firstmark1_check.

## The most a picked row may add to the drawing of one picture (milliseconds).
const COST_MS := 0.05


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("firstmark1_check: PASS %s" % case_name)
	else:
		fails += 1
		print("firstmark1_check: FAIL %s: %s" % [case_name, detail])


## Run the cases, print the total and quit.
func _run() -> void:
	await get_tree().physics_frame
	spot = world.mothership(0).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.45).round()
	if await _find_view():
		world.teams[0].admiral_docked = true
		await _frames(6)
		await _cases_marks()
	else:
		_check("s0 the command view shows", false, "no command view")
	print("firstmark1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("firstmark1_check: 0 failures")
	get_tree().quit()


## What the map and the minimap drew as a first order in the pictures of the next half second, [map, minimap], each {} for
## none. `hidden`, when given, is kept out of team 0's sight meanwhile.
func _shown(hidden: Ship = null) -> Array:
	var ov := view.overlay
	var mm := _find_minimap(hud)
	if hidden != null:
		hidden.visible_mask &= ~1
	await _frames(2)
	ov.set("first_shown", {})
	mm.set("first_shown", {})
	for i in 30:
		if hidden != null:
			hidden.visible_mask &= ~1
		await get_tree().process_frame
	var on_map: Variant = ov.get("first_shown")
	var on_mini: Variant = mm.get("first_shown")
	return [{} if on_map == null else on_map, {} if on_mini == null else on_mini]


## Is `d` a mark at world point `p` of the shape `dot`, its line starting at our mothership?
func _is_mark(d: Dictionary, p: Vector2, dot: bool) -> bool:
	if d.is_empty():
		return false
	return (d["to"] as Vector2).distance_to(p) <= 12.0 and bool(d["dot"]) == dot and (d["from"] as Vector2).distance_to(world.mothership(0).global_position) <= 12.0


## Do both pictures of `got` show that mark?
func _both(got: Array, p: Vector2, dot: bool) -> bool:
	return _is_mark(got[0], p, dot) and _is_mark(got[1], p, dot)


## Do both pictures of `got` show no first order?
func _none(got: Array) -> bool:
	return (got[0] as Dictionary).is_empty() and (got[1] as Dictionary).is_empty()


## A new waiting row, picked.
func _picked() -> Dictionary:
	var it: Dictionary = await _fresh()
	await _click_row(it)
	return it


## The cases, in order.
func _cases_marks() -> void:
	var ov := view.overlay
	var home: Vector2 = world.mothership(0).global_position
	var other := spot + Vector2(0.0, 800.0)
	# No row picked, and a picked row with no first order.
	var it: Dictionary = await _fresh()
	_first(it, OrderKinds.MOVE, "point", spot)
	var got := await _shown()
	_check("w0 no mark with no row picked", _pick_id() == "" and _none(got), "pick '%s' %s" % [_pick_id(), str(got)])
	it = await _picked()
	got = await _shown()
	_check("w1 no mark with no first order", _pick_id() == str(it["id"]) and _none(got), "pick '%s' %s" % [_pick_id(), str(got)])
	# Move, a new order, Stop.
	var said := _first(it, OrderKinds.MOVE, "point", spot)
	got = await _shown()
	_check("w2 a Move shows its point", said == "" and _both(got, spot, true), "answer '%s' %s" % [said, str(got)])
	print("firstmark1_check: NOTE cost of a picked Move row %.5f ms" % await _cost())
	said = _first(it, OrderKinds.MOVE, "point", other)
	got = await _shown()
	_check("w3 a new order moves the mark", said == "" and _both(got, other, true), "answer '%s' %s" % [said, str(got)])
	said = _first(it, OrderKinds.STOP)
	got = await _shown()
	_check("w4 Stop takes the mark off", said == "" and _none(got), "answer '%s' %s" % [said, str(got)])
	# Attack, Defend (a point and a structure), Escort, Push lane: each a ring.
	var foe := _enemy(home + Vector2(900.0, 0.0))
	said = _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	got = await _shown()
	_check("w5 an Attack rings its target", said == "" and foe.visible_to(0) and _both(got, foe.global_position, false), "answer '%s' seen %s %s" % [said, foe.visible_to(0), str(got)])
	said = _first(it, OrderKinds.DEFEND, "point", other)
	got = await _shown()
	_check("w6 a Defend of a point rings it", said == "" and _both(got, other, false), "answer '%s' %s" % [said, str(got)])
	var post := _structure(0, [Unit.K_TURRET, Unit.K_POST, Unit.K_BAY, Unit.K_WARD])
	said = _first(it, OrderKinds.DEFEND, "unit", post.uid)
	got = await _shown()
	_check("w7 a Defend of a structure rings it", said == "" and _both(got, post.global_position, false), "answer '%s' %s" % [said, str(got)])
	# w16: a goal on a turret, near and far zoom: the ring stands clear of the hull (a tower's legs reach 20.7 of the 18
	# units of its radius, and it is never drawn under 10 pixels).
	var turret := _structure(0, [Unit.K_TURRET])
	said = _first(it, OrderKinds.DEFEND, "unit", turret.uid)
	got = await _shown()
	var lines := load("res://scripts/ui/rts/order_lines.gd") as Script
	var clear: Array = []
	for px: float in [0.5, 4.0, 40.0]:
		var hull := maxf(turret.radius, 10.0 * px) * 20.7 / 18.0
		clear.append((float(lines.call("ring_radius", turret, px)) - hull) / px)
	var now_px := 1.0 / world.camera.zoom.x
	var drawn: float = (float((got[0] as Dictionary).get("r", 0.0)) - maxf(turret.radius, 10.0 * now_px) * 20.7 / 18.0) / now_px
	_check("w16 the ring of a goal on a turret stands clear of its hull, near and far",
			said == "" and drawn >= 6.0 and clear.all(func(c: float) -> bool: return c >= 6.0) and float((got[1] as Dictionary).get("r", 0.0)) > 2.5,
			"answer '%s' clear (pixels) drawn %.1f, at three zooms %s, minimap ring %s" % [said, drawn, str(clear), str((got[1] as Dictionary).get("r", 0.0))])
	var friend := _ships(_spawn(0, 1, spot + Vector2(700.0, 0.0), true))[0]
	said = _first(it, OrderKinds.ESCORT, "unit", friend.uid)
	got = await _shown()
	_check("w8 an Escort rings its charge", said == "" and _both(got, friend.global_position, false), "answer '%s' %s" % [said, str(got)])
	said = _first(it, OrderKinds.PUSH_LANE, "lane", "mid")
	got = await _shown()
	_check("w9 a Push lane rings where the push goes", said == "" and _both(got, GoalPoints.push_point(world, 0, "mid"), false),
			"answer '%s' push %s %s" % [said, str(GoalPoints.push_point(world, 0, "mid")), str(got)])
	var push_cost := await _cost()
	print("firstmark1_check: NOTE a picture that finds the lane's point anew %.5f ms" % await _cost(true))
	# The pick ends.
	ov.clear_selection()
	got = await _shown()
	var idle_cost := await _cost()
	_check("w10 the mark goes when the pick ends", _pick_id() == "" and _none(got), "pick '%s' %s" % [_pick_id(), str(got)])
	print("firstmark1_check: NOTE cost a picture: picked Push lane row %.5f ms, no row picked %.5f ms" % [push_cost, idle_cost])
	_check("c1 a picked row costs under %.2f ms a picture" % COST_MS, push_cost >= 0.0 and push_cost < COST_MS and idle_cost >= 0.0 and idle_cost < COST_MS, "%.5f and %.5f ms" % [push_cost, idle_cost])
	# A unit out of sight, and a dead one: no mark, and never its place.
	it = await _picked()
	var far: Vector2 = world.mothership(1).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.15)
	foe = _enemy(far)
	said = _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	foe.visible_mask |= 1
	var seen_first: bool = foe.visible_to(0)
	got = await _shown(foe)
	_check("w11 an unseen target draws nothing", said == "" and seen_first and not foe.visible_to(0) and str((it.get("first", {}) as Dictionary).get("kind", "")) == OrderKinds.ATTACK and _none(got),
			"answer '%s' seen %s then %s %s" % [said, seen_first, foe.visible_to(0), str(got)])
	foe = _enemy(home + Vector2(900.0, 0.0))
	said = _first(it, OrderKinds.ATTACK, "unit", foe.uid)
	got = await _shown()
	var marked := _both(got, foe.global_position, false)
	world.combat.kill_silently(foe)
	got = await _shown()
	_check("w12 a dead target draws nothing", said == "" and marked and _none(got), "answer '%s' marked %s %s" % [said, marked, str(got)])
	# An order given in the command pause shows at once.
	it = await _picked()
	get_tree().paused = true
	await _frames(2)
	var why := RtsSquadOrders.send_first(ov, OrderKinds.MOVE, "point", Order.point(other))
	got = await _shown()
	var waiting := not it.has("first")
	get_tree().paused = false
	await _ticks(3)
	_check("w13 in the command pause the mark shows at once", why == "" and waiting and _both(got, other, true), "answer '%s' waiting %s %s" % [why, waiting, str(got)])
	# Launched under the pick: the squadron is selected and its own marks take over.
	it = await _picked()
	_first(it, OrderKinds.MOVE, "point", spot)
	got = await _shown()
	var before := _both(got, spot, true)
	world.teams[0].treasury = 5000.0
	var sq := await _launch(it)
	await _frames(3)
	got = await _shown()
	var own: Array = [] if sq == null else OrderLines.marks(world, sq)
	_check("w14 launched under the pick: the squadron's own mark, never both",
			before and sq != null and ov.sel_squads == [sq.id] and _none(got) and own.size() == 1 and (own[0]["p"] as Vector2).distance_to(spot) <= 12.0,
			"before %s sel %s %s own %s" % [before, str(ov.sel_squads), str(got), str(own)])
	# A selected squadron with no row picked draws no first order.
	_human()
	var mine := _deployed()
	world.orders.apply_now(Order.make(OrderKinds.MOVE, 0, Rules.ADMIRAL_SEAT, true, {}, [mine.id], "point", Order.point(spot)))
	var sel: Array[int] = [mine.id]
	ov.set_selection(sel, false)
	got = await _shown()
	_check("w15 a selected squadron draws no first order", _pick_id() == "" and _none(got) and Minimap.order_point(mine) == spot, "pick '%s' %s point %s" % [_pick_id(), str(got), str(Minimap.order_point(mine))])
	ov.clear_selection()


## The time one call of the map's first-order drawing takes (milliseconds, the mean of 200 calls made while the map layer is
## being drawn, at the camera's zoom: the dashes keep their size on screen), or -1 on a build without it. With `anew` the
## kept lane point is dropped before each call.
func _cost(anew: bool = false) -> float:
	var ov := view.overlay
	if ov.get("first_shown") == null:
		return -1.0
	var lines := load("res://scripts/ui/rts/order_lines.gd") as Script
	var out := [-1.0]
	var run := func() -> void:
		var px := 1.0 / maxf(0.0001, world.camera.zoom.x)
		var t := Time.get_ticks_usec()
		for i in 200:
			if anew and ov.has_meta("first_lane_point"):
				ov.remove_meta("first_lane_point")
			lines.call("draw_first", ov, px)
		out[0] = float(Time.get_ticks_usec() - t) / 200.0 / 1000.0
		t = Time.get_ticks_usec()
		for i in 200:
			lines.call("first_line", ov)
		print("firstmark1_check: NOTE one call: drawing %.5f ms, of which finding the point %.5f ms" % [out[0], float(Time.get_ticks_usec() - t) / 200.0 / 1000.0])
	ov.draw.connect(run, CONNECT_ONE_SHOT)
	ov.queue_redraw()
	await _frames(3)
	return out[0]
