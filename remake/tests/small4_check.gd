extends Node
## WHAT THIS IS: the check that a right click on the minimap reads Shift and Ctrl as the same click on the map does: Shift puts the
## Move behind the waiting orders, Ctrl puts it first, no key replaces them all. It also holds what must not change: the map's own
## clicks, the setting "Minimap orders" off, and the left click of an armed verb, which reads no key on the map and none on the
## minimap.
##
## HOW IT WORKS: setup() waits for the command view, then for each case gives one squadron a goal (Defend) with two waiting Moves,
## sends real mouse events through Input (to the map or to the minimap) and reads the squadron's running order and its list. Each
## case prints "small4_check: PASS <name>" or "small4_check: FAIL <name>: <what>"; the last lines are
## "small4_check: <n> checks, <k> failures" and, only when k is 0, "small4_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai
##   --force-hud --seed=7 --map=standard --test=small4_check
##
## WHO USES IT: main.gd loads it for --test=small4_check.

## The window size the clicks are made at.
const WINDOW := Vector2i(1280, 720)
## A viewport point of the map with no panel over it.
const FREE := Vector2(640.0, 330.0)
## The place on the minimap (its own size = 1) the clicks go to: clear of the layer buttons.
const ON_MINIMAP := Vector2(0.3, 0.7)
## The real time the run may take.
const TIMEOUT_MS := 400000

## The running match (set by setup()).
var world: World
## The HUD,
var hud: Hud
## the Admiral's command view
var view: CommandView
## and its overlay, which takes the clicks.
var ov: CommandOverlay
## The squadron the cases give orders to,
var sq: Squad
## and the world point it stands at.
var spot := Vector2.ZERO
## How many checks were made,
var checks := 0
## and how many failed.
var fails := 0
## The real time (milliseconds) at which the run began.
var _t0 := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	_t0 = Time.get_ticks_msec()
	_run()


## A real-time guard.
func _process(_dt: float) -> void:
	if world != null and Time.get_ticks_msec() - _t0 > TIMEOUT_MS:
		print("small4_check: FAIL timeout")
		get_tree().quit()


## Print one PASS or FAIL line for the case `case_name`.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("small4_check: PASS %s" % case_name)
	else:
		fails += 1
		print("small4_check: FAIL %s: %s" % [case_name, detail])


## Let `n` ticks of the World pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait for the HUD and its command view. False when there is none.
func _find_view() -> bool:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing():
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null or hud.minimap == null:
		return false
	view = hud.command_view
	ov = view.overlay
	get_tree().root.size = WINDOW
	return true


## Move the pointer to viewport point `p`.
func _motion(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## One button down or up at viewport point `p`, with the keys held.
func _button(p: Vector2, down: bool, index: MouseButton, shift: bool, ctrl: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	ev.shift_pressed = shift
	ev.ctrl_pressed = ctrl
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## A click (press and release) at viewport point `p`, then the ticks in which the order is carried out.
func _click(p: Vector2, index: MouseButton, shift: bool = false, ctrl: bool = false) -> void:
	_motion(p)
	_button(p, true, index, shift, ctrl)
	_button(p, false, index, shift, ctrl)
	await _ticks(3)


## The viewport point of the minimap place the clicks go to.
func _mini() -> Vector2:
	return hud.minimap.get_global_transform_with_canvas() * (hud.minimap.size * ON_MINIMAP)


## The viewport point of a click on the map or on the minimap.
func _at(on_minimap: bool) -> Vector2:
	return _mini() if on_minimap else FREE


## Put the camera on world point `p` and let it settle.
func _look(p: Vector2) -> void:
	_motion(FREE)
	Groups.centre_on(world, p)
	var last := Vector2.INF
	for i in 240:
		await get_tree().process_frame
		if world.camera.global_position.distance_to(last) < 0.5:
			break
		last = world.camera.global_position
	await _frames(2)


## Give `sq` one order, carried out at once.
func _order(kind: String, at: Vector2, mode: String) -> void:
	var o := Order.make(kind, 0, Rules.ADMIRAL_SEAT, true, {}, [sq.id] as Array[int], "point", Order.point(at))
	o["mode"] = mode
	var why := world.orders.apply_now(o)
	if why != "":
		print("small4_check: staging refused: %s" % why)


## The case's start: `sq` selected, back at its place, with a goal (Defend), a running Move and two waiting Moves; no verb
## armed, no pending Then.
func _stage() -> void:
	ov.disarm()
	ov.next_mode = "replace"
	var ships := SquadronThink.live_ships(world, sq)
	for i in ships.size():
		# Away from the point the map clicks give (the middle of the view): a Move to where they stand would end at once.
		ships[i].global_position = spot + Vector2(-3000.0, float(i) * 120.0)
		ships[i].velocity = Vector2.ZERO
	_order(OrderKinds.DEFEND, _goal_at(), "replace")
	for p: Vector2 in _staged_at():
		_order(OrderKinds.MOVE, p, "append")
	ov.set_selection([sq.id] as Array[int], false)
	await _look(spot)


## Where the staged goal is,
func _goal_at() -> Vector2:
	return spot + Vector2(0.0, -2500.0)


## and the three staged Moves.
func _staged_at() -> Array[Vector2]:
	return [spot + Vector2(2500.0, 0.0), spot + Vector2(2500.0, 2500.0), spot + Vector2(0.0, 2500.0)]


## The squadron's orders as one text, "goal|running waiting..": the goal is "g" (the staged one), "G" (a new one) or "-"; an
## order is "a", "b" or "c" (the staged Moves) or "new".
func _list() -> String:
	var goal := "-"
	if not sq.goal.is_empty():
		var staged_goal: bool = sq.goal.get("target") is Vector2i and Vector2(sq.goal["target"]).distance_to(_goal_at()) < 2000.0
		goal = "g" if staged_goal else "G"
	var out: PackedStringArray = []
	var all: Array = [] if sq.order.is_empty() else [sq.order]
	all.append_array(sq.order_list)
	for o: Dictionary in all:
		var mark := "new"
		for i in 3:
			if o.get("target") == Order.point(_staged_at()[i]):
				mark = ["a", "b", "c"][i]
		out.append(mark)
	return "%s|%s" % [goal, " ".join(out)]


## How many orders team 0 has sent.
func _sent() -> int:
	var n := 0
	var t: Dictionary = world.orders.counters().get("t0", {})
	for k: String in t:
		n += int(t[k].get("submitted", 0))
	return n


## The right click with a key on the map and on the minimap: what the list holds after each.
func _cases_right() -> void:
	var want := {"plain": "-|new", "shift": "g|a b c new", "ctrl": "g|new a b c"}
	for key: String in ["plain", "shift", "ctrl"]:
		for on_minimap: bool in [false, true]:
			await _stage()
			var before := _list()
			await _click(_at(on_minimap), MOUSE_BUTTON_RIGHT, key == "shift", key == "ctrl")
			_check("%s %s right click" % ["minimap" if on_minimap else "map", key], before == "g|a b c" and _list() == want[key] and ov.next_mode == "replace",
					"was %s, now %s (want %s) next_mode %s" % [before, _list(), want[key], ov.next_mode])
	# A pending Then is not wiped by a plain click on the minimap.
	await _stage()
	ov.next_mode = "append"
	await _click(_mini(), MOUSE_BUTTON_RIGHT)
	_check("minimap plain right click keeps a pending Then", _list() == "g|a b c new" and ov.next_mode == "replace", _list())
	# An attack verb armed (none arms today, the name is the one a later stage will use): the click is a Move, with its key.
	await _stage()
	ov.arm("verb_attack")
	var armed := ov.tool == "verb_attack"
	await _click(_mini(), MOUSE_BUTTON_RIGHT, true)
	_check("minimap Shift right click with an Attack verb armed queues a Move", armed and ov.tool == "" and _list() == "g|a b c new", "armed %s, %s" % [armed, _list()])
	# A map tool or the Move verb armed: the click only puts it away, whatever key is held.
	await _stage()
	var before := _list()
	ov.arm("verb_move")
	await _click(_mini(), MOUSE_BUTTON_RIGHT, true)
	_check("minimap Shift right click only cancels the Move verb", ov.tool == "" and ov.next_mode == "replace" and _list() == before, _list())
	# Nothing selected: nothing is sent and no key stays behind for the next order.
	await _stage()
	before = _list()
	ov.clear_selection()
	var f := _sent()
	await _click(_mini(), MOUSE_BUTTON_RIGHT, true)
	var said := ov.result_text
	await _click(_mini(), MOUSE_BUTTON_RIGHT, false, true)
	_check("minimap Shift or Ctrl with nothing selected sends nothing and leaves no mode", _sent() == f and ov.next_mode == "replace" and said == "Select squadrons first" and _list() == before,
			"sent %d next_mode %s said '%s'" % [_sent() - f, ov.next_mode, said])
	# "Minimap orders" off.
	await _stage()
	before = _list()
	f = _sent()
	Minimap.set_orders(false, false)
	await _click(_mini(), MOUSE_BUTTON_RIGHT)
	await _click(_mini(), MOUSE_BUTTON_RIGHT, true)
	await _click(_mini(), MOUSE_BUTTON_RIGHT, false, true)
	Minimap.set_orders(true, false)
	_check("Minimap orders off sends nothing with any key", _sent() == f and _list() == before and ov.next_mode == "replace" and ov.result_text.contains("off"),
			"sent %d %s next_mode %s said '%s'" % [_sent() - f, _list(), ov.next_mode, ov.result_text])


## The armed verb's left click: it reads no key on the map, so none on the minimap; a pending Then works on both.
func _cases_left() -> void:
	for verb: Array in [["verb_move", "-|new"], ["verb_defend", "G|"]]:
		for key: String in ["shift", "ctrl"]:
			var got: Array = []
			var ok := true
			for on_minimap: bool in [false, true]:
				await _stage()
				ov.arm(str(verb[0]))
				await _click(_at(on_minimap), MOUSE_BUTTON_LEFT, key == "shift", key == "ctrl")
				ok = ok and ov.tool == "" and _list() == verb[1]
				got.append("%s %s" % ["minimap" if on_minimap else "map", _list()])
			_check("%s left click with %s is the same on the map and the minimap" % [verb[0], key], ok, str(got))
	for on_minimap: bool in [false, true]:
		await _stage()
		ov.arm("verb_move")
		ov.next_mode = "append"
		await _click(_at(on_minimap), MOUSE_BUTTON_LEFT)
		_check("%s armed Move left click after Then queues" % ["minimap" if on_minimap else "map"], _list() == "g|a b c new" and ov.next_mode == "replace", _list())


## A picked row of the build list takes the click as its first order; with Shift it is the plain order, said as on the map.
func _cases_build() -> void:
	var production: Production = (world.teams[0] as TeamState).production
	for on_minimap: bool in [false, true]:
		var where := "minimap" if on_minimap else "map"
		ov.disarm()
		ov.next_mode = "replace"
		ov.clear_selection()
		production.items.clear()
		world.teams[0].treasury = 0.0
		var it: Dictionary = production.add_ship("fighter", 3)
		await _look(spot)
		ov.pick_build(str(it["id"]))
		await _frames(2)
		var picked := ov.build_pick == str(it["id"])
		await _click(_at(on_minimap), MOUSE_BUTTON_RIGHT)
		var first := str((it.get("first", {}) as Dictionary).get("kind", ""))
		var said := ov.result_text
		_check("%s plain right click with a build row picked gives its first order" % where, picked and first == OrderKinds.MOVE and not said.contains("("), "picked %s first '%s' said '%s'" % [picked, first, said])
		await _click(_at(on_minimap), MOUSE_BUTTON_RIGHT, true)
		said = ov.result_text
		first = str((it.get("first", {}) as Dictionary).get("kind", ""))
		_check("%s Shift right click with a build row picked replaces the first order and says so" % where, first == OrderKinds.MOVE and said.contains("(replaces the one before)") and ov.next_mode == "replace",
				"first '%s' said '%s' next_mode %s" % [first, said, ov.next_mode])
		ov.drop_pick()


## Set the squadron up, run the three groups of cases, print the total and quit.
func _run() -> void:
	await get_tree().physics_frame
	spot = world.mothership(0).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.45).round()
	if not await _find_view():
		_check("the command view shows", false, "no command view")
	else:
		world.teams[0].admiral = "human"
		world.teams[0].admiral_docked = true
		Minimap.set_orders(true, false)
		var item: Dictionary = (world.teams[0] as TeamState).production.spawn_now("fighter", 3)
		sq = world.squads.get(int(item["squad"])) as Squad
		for s in SquadronThink.live_ships(world, sq):
			s.controller = null
		await _frames(6)
		await _cases_right()
		await _cases_left()
		await _cases_build()
	print("small4_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("small4_check: 0 failures")
	get_tree().quit()
