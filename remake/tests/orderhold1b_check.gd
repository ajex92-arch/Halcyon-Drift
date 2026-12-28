extends Node
## WHAT THIS IS: the check of three wishes: the Deputy takes over after 90 seconds (group t), a double-click on a tag of
## the selection panel jumps the camera there (group c), and mining drones on one spot are drawn side by side (group s).
## HOW IT WORKS: the running match is stopped (no tick runs) and the groups c and s work in it, with real mouse events
## for the clicks; group c runs once for each window size of WINDOWS, because the project stretches its 1280 x 720
## picture and a raw event's places are in the window's pixels. The group t then builds matches of its own and steps them
## by hand. A member that may not be there is reached by get and has_method. It writes no user file.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots
## --no-admiral-ai --force-hud --seed=7 --map=standard --test=orderhold1b_check
## HOW TO READ THE OUTPUT: "orderhold1b_check: FAIL <case> <what>", then "orderhold1b_check: N checks, K failures".
## WHO USES IT: main.gd loads it for --test=orderhold1b_check.

## The window sizes the clicks are made at: the project's own, and one the picture is stretched to (the last one stays).
const WINDOWS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1920, 1080)]
## How many cases are asked for.
const WANT := 32
## The world scene the timer cases build their own matches from.
const WORLD_SCENE := "res://scenes/world/world.tscn"

## The running match (set by setup()).
var world: World
## The HUD (found once it exists).
var hud: Hud
## The Admiral's command view.
var view: CommandView
## Our team.
var team := 0
## How many cases ran and how many failed.
var checks := 0
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## The window size group c runs at now, as the FAIL lines say it.
var _at := ""
## How many presses have reached the tag that is being watched.
var _presses := 0
## The last mouse press as _input() was handed it, and as a tag's gui_input was: what the FAIL lines of c1 rest on.
var _raw_press := {}
var _gui_press := {}
## Open ground well away from the map's middle.
var _ground := Vector2.ZERO


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	_t0 = Time.get_ticks_msec()
	_run()


## A real-time guard.
func _process(_dt: float) -> void:
	if Time.get_ticks_msec() - _t0 > 420000:
		print("orderhold1b_check: FAIL timeout")
		get_tree().quit()


## Note the places of a mouse press as _input() gets them.
func _input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb != null and mb.pressed:
		_raw_press = {"position": mb.position, "global_position": mb.global_position}


## Note the places of a mouse press as a tag's gui_input gets them.
func _on_tag_input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb != null and mb.pressed:
		_gui_press = {"position": mb.position, "global_position": mb.global_position}


## Count one case and print its line when it fails.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("orderhold1b_check: FAIL %s" % what)


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait for the HUD, run the cases, print the total and quit.
func _run() -> void:
	for i in 1200:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null:
			break
		await get_tree().process_frame
	if hud == null or world.human == null:
		print("orderhold1b_check: FAIL no HUD or no human (run with --force-hud)")
		get_tree().quit()
		return
	view = hud.command_view
	team = world.human_team
	get_tree().root.size = WINDOWS[0]
	await _frames(20)
	world.set_physics_process(false)
	_ground = Vector2(9000.0, 8000.0)
	for window in WINDOWS:
		get_tree().root.size = window
		await _frames(20)
		_at = "%dx%d" % [window.x, window.y]
		print("orderhold1b_check: REACHED group c at %s, window pixels per picture unit %.2f" % [_at, get_viewport().get_final_transform().get_scale().x])
		await _click_cases()
	get_tree().root.size = WINDOWS[0]
	await _frames(20)
	await _drone_cases()
	_timer_cases()
	if checks != WANT:
		fails += 1
		print("orderhold1b_check: FAIL count %d cases ran, %d asked" % [checks, WANT])
	print("orderhold1b_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


# --- the double-click on a tag -------------------------------------------------------------------

## A new squadron of two fighters of our team at `at` (they sit still).
func _squad(at: Vector2) -> Squad:
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = team
	s.kind = "squadron"
	s.hull_id = "fighter"
	s.max_members = 3
	s.created_tick = world.tick_count
	world.squads[s.id] = s
	for i in 2:
		var p := Crew.make(world, team, "fighter", s, s.member_uids.size(), -1)
		world.profiles.append(p)
		var sh := world.spawner.spawn_pilot_ship(p, at + Vector2(float(i) * 60.0, 0.0), 0.0)
		sh.controller = null
		sh.velocity = Vector2.ZERO
		p.ship = sh
		p.state = "flying"
		s.member_uids.append(sh.uid)
	return s


## Select exactly these squadrons (and the mothership when `base`), and lay the panel out.
func _select(list: Array, base: bool = false) -> void:
	var ids: Array[int] = []
	for s: Squad in list:
		ids.append(s.id)
	view.overlay.set_selection(ids, base)
	view.sel.refresh()
	await _frames(4)
	view.sel.refresh()
	await _frames(2)


## The visible tag that stands for exactly `ids`, or null.
func _tag(ids: Array) -> SelectionTag:
	for i in view.sel._tags.size():
		if view.sel._tag_ids[i] == ids and view.sel._tags[i].visible:
			return view.sel._tags[i]
	return null


## The point (viewport pixels) `off` from the top left corner of `c`.
func _point(c: Control, off: Vector2) -> Vector2:
	return c.get_global_transform_with_canvas() * off


## The left button down or up at viewport point `p`, as a real mouse does; `twice` marks the second press of a
## double-click; `held` is KEY_SHIFT or KEY_CTRL when the event says that key is down.
func _mouse(p: Vector2, down: bool, twice: bool, held: Key = KEY_NONE) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = down
	ev.double_click = twice
	ev.shift_pressed = held == KEY_SHIFT
	ev.ctrl_pressed = held == KEY_CTRL
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _frames(2)


## Move the pointer to `p`, then press and let go there.
func _click(p: Vector2, twice: bool = false, held: Key = KEY_NONE) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _frames(2)
	await _mouse(p, true, twice, held)
	await _mouse(p, false, false, held)


## The key itself down or up (the panel's tags ask whether Shift is held).
func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)
	await _frames(2)


## One more press reached the watched tag.
func _count_press() -> void:
	_presses += 1


## Where the free camera looks.
func _cam() -> Vector2:
	return world.camera.get("_free_pos")


## Put the free camera on the far start point and wait out the double-click time.
func _cam_away() -> void:
	Groups.centre_on(world, Vector2(30000.0, 25000.0))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 700:
		await get_tree().process_frame


## The group c.
func _click_cases() -> void:
	var mid := func(s: Squad) -> Vector2: return RtsSelect.centre_of(world, s)

	# c1: one squadron, a double-click on its tag.
	var one := _squad(_ground)
	await _select([one])
	await _cam_away()
	var t := _tag([one.id])
	print("orderhold1b_check: REACHED c tag of one squadron %s" % str(t != null))
	if t != null:
		var p := _point(t, t.size * 0.5)
		t.gui_input.connect(_on_tag_input)
		await _click(p)
		print("orderhold1b_check: REACHED %s press at picture point %s: _input position %s global %s, the tag's gui_input global %s" % [_at, str(p), str(_raw_press.get("position")), str(_raw_press.get("global_position")), str(_gui_press.get("global_position"))])
		t.gui_input.disconnect(_on_tag_input)
		await _click(p, true)
	_expect(t != null and _cam().distance_to(mid.call(one)) < 200.0, "%s c1 camera %s, the squadron %s" % [_at, str(_cam()), str(mid.call(one))])

	# c5: one click leaves the camera.
	await _cam_away()
	var before := _cam()
	t = _tag([one.id])
	if t != null:
		await _click(_point(t, t.size * 0.5))
	_expect(t != null and _cam().distance_to(before) < 200.0, "%s c5 one click moved the camera to %s" % [_at, str(_cam())])

	# c2: two rows of tags; a second-row tag that a chip covers after the first click.
	var cols := maxi(1, int((view.sel.size.x - 12.0 + 4.0) / 106.0))
	var row: Array = []
	for i in cols + 1:
		row.append(_squad(_ground + Vector2(float(i) * 700.0, 900.0)))
	var low: Squad = row[cols]
	low.order = {"kind": OrderKinds.HOLD, "target_kind": "none", "target": 0, "tick": world.tick_count, "settings": {}}
	low.order_list = [{"kind": OrderKinds.HOLD, "target_kind": "none", "target": 0, "tick": world.tick_count, "settings": {}}]
	await _select(row)
	await _cam_away()
	t = _tag([low.id])
	var second := t != null and t.position.y > 60.0
	var inside := false
	var filed := world.orders.next_id
	if second:
		var p := _point(t, Vector2(t.size.x * 0.5, 11.0))
		await _click(p)
		var chip: Button = view.sel._chips[0]
		inside = chip.visible and (chip.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, chip.size)).has_point(p)
		await _click(p, true)
	print("orderhold1b_check: REACHED c2 second row %s, the point inside a chip %s" % [str(second), str(inside)])
	_expect(second and inside and view.overlay.sel_squads == [low.id] and _cam().distance_to(mid.call(low)) < 200.0 and world.orders.next_id == filed and low.order_list.size() == 1,
		"%s c2 second row %s, in a chip %s, selected %s, camera %s (squadron %s), orders filed %d" % [_at, str(second), str(inside), str(view.overlay.sel_squads), str(_cam()), str(mid.call(low)), world.orders.next_id - filed])

	# c3: a class tag (two squadrons on it, far apart: the camera goes to their mean) and the mothership's tag.
	var many: Array = row.duplicate()
	many.append(one)
	while many.size() < 13:
		many.append(_squad(_ground + Vector2(float(many.size()) * 500.0, -900.0)))
	many.append(_squad(_ground + Vector2(9500.0, -900.0)))
	var first_of: Squad = many[12]
	var second_of: Squad = many[13]
	await _select(many, true)
	await _cam_away()
	t = _tag([first_of.id, second_of.id])
	var mean: Vector2 = (mid.call(first_of) + mid.call(second_of)) * 0.5
	if t != null:
		var p := _point(t, t.size * 0.5)
		await _click(p)
		await _click(p, true)
	_expect(t != null and _cam().distance_to(mean) < 200.0, "%s c3 class tag of two: tag %s, camera %s, their mean %s" % [_at, str(t != null), str(_cam()), str(mean)])
	await _select(many, true)
	await _cam_away()
	t = _tag([-1])
	if t != null:
		var p := _point(t, t.size * 0.5)
		await _click(p)
		await _click(p, true)
	var ms := world.mothership(team).global_position
	_expect(t != null and _cam().distance_to(ms) < 200.0, "%s c3 mothership tag: camera %s, the mothership %s" % [_at, str(_cam()), str(ms)])

	# c6: a quick click on a tag, then a double-click elsewhere in the panel.
	await _select([one, low])
	await _cam_away()
	before = _cam()
	t = _tag([one.id])
	if t != null:
		await _click(_point(t, t.size * 0.5))
		await _click(_point(view.sel, Vector2(20.0, 12.0)), true)
	_expect(t != null and _cam().distance_to(before) < 200.0, "%s c6 the camera jumped to %s" % [_at, str(_cam())])

	# c7: the same place, but the second press comes too late.
	await _select([one, low])
	await _cam_away()
	before = _cam()
	t = _tag([one.id])
	if t != null:
		var p := _point(t, t.size * 0.5)
		await _click(p)
		var t0 := Time.get_ticks_msec()
		while Time.get_ticks_msec() - t0 < 700:
			await get_tree().process_frame
		await _click(p, true)
	_expect(t != null and _cam().distance_to(before) < 200.0, "%s c7 a late second press jumped to %s" % [_at, str(_cam())])

	# c8, c9: a second press with Shift or Ctrl is not eaten: it reaches the tag (Shift takes the tag out).
	for held: Key in [KEY_SHIFT, KEY_CTRL]:
		await _select([one, low])
		await _cam_away()
		before = _cam()
		t = _tag([one.id])
		_presses = 0
		if t != null:
			t.pressed.connect(_count_press)
			var p := _point(t, t.size * 0.5)
			await _click(p)
			if held == KEY_SHIFT:
				await _key(held, true)
			await _click(p, true, held)
			if held == KEY_SHIFT:
				await _key(held, false)
			t.pressed.disconnect(_count_press)
		var left: Array = [] if held == KEY_SHIFT else [one.id]
		_expect(t != null and _cam().distance_to(before) < 200.0 and _presses == 2 and view.overlay.sel_squads == left,
			"%s %s second press with %s: camera %s (was %s), presses on the tag %d, selected %s" % [_at, "c8" if held == KEY_SHIFT else "c9", "Shift" if held == KEY_SHIFT else "Ctrl", str(_cam()), str(before), _presses, str(view.overlay.sel_squads)])

	# c4: the squadron has no living ship between the two clicks.
	await _select([one])
	await _cam_away()
	before = _cam()
	t = _tag([one.id])
	if t != null:
		var p := _point(t, t.size * 0.5)
		await _click(p)
		var gone := RtsSelect.ships_of(world, one)
		for s in gone:
			s.alive = false
		print("orderhold1b_check: REACHED c4 living ships between the clicks %d" % RtsSelect.ships_of(world, one).size())
		await _click(p, true)
		for s in gone:
			s.alive = true
	_expect(t != null and _cam().distance_to(before) < 200.0, "%s c4 the camera jumped to %s with no ship alive" % [_at, str(_cam())])


# --- the drones ----------------------------------------------------------------------------------

## A mining drone of team `t` standing at `at`.
func _drone(t: int, at: Vector2) -> MiningDrone:
	var d := world.spawner.spawn_mining_drone(t, "")
	_put(d, at)
	d.visible = true
	return d


## Stand drone `d` at `at`.
func _put(d: MiningDrone, at: Vector2) -> void:
	d.global_position = at
	d.prev_pos = at


## The world place drone `d` was last drawn at (its own place when the painter notes none).
func _drawn(d: MiningDrone) -> Vector2:
	var v: Variant = d.get_node("Visual").get("drawn_at")
	return CameraRig.pos(d) if v == null else v


## How far apart two drones' pictures are to stand, at this zoom.
func _step_of(d: MiningDrone) -> float:
	var px: float = d.get_node("Visual").call("_px")
	return 2.2 * maxf(d.radius * 1.2, 6.0 * px)


## Centre the camera on `at` and let the pictures slide to their places.
func _settle(at: Vector2) -> void:
	Groups.centre_on(world, at)
	await _frames(60)


## The group s.
func _drone_cases() -> void:
	var foe := Rules.enemy_of(team)

	# s1: three own drones on one point.
	var a := _ground + Vector2(0.0, 3000.0)
	var d1 := _drone(team, a)
	var d2 := _drone(team, a)
	var d3 := _drone(team, a)
	await _settle(a)
	var step := _step_of(d1)
	var p1 := _drawn(d1)
	var p2 := _drawn(d2)
	var p3 := _drawn(d3)
	print("orderhold1b_check: REACHED s drones in the world %d, step %.1f" % [world.mining_drones.size(), step])
	_expect(p1.distance_to(a) < 1.0 and p1.distance_to(p2) > step * 0.98 and p1.distance_to(p3) > step * 0.98 and p2.distance_to(p3) > step * 0.98, "s1 drawn at %s %s %s, step %.1f" % [str(p1 - a), str(p2 - a), str(p3 - a), step])

	# s2: one drone 0.9 step to the left of a lower one.
	a = _ground + Vector2(2000.0, 3000.0)
	var e1 := _drone(team, a)
	await _settle(a)
	step = _step_of(e1)
	var e2 := _drone(team, a + Vector2(-0.9 * step, 0.0))
	await _settle(a)
	var apart := _drawn(e1).distance_to(_drawn(e2))
	_expect(absf(apart - step) < step * 0.05, "s2 drawn %.1f apart, step %.1f" % [apart, step])

	# s3: it leaves the stack.
	var b := a + Vector2(0.0, 8.0 * step)
	# How far off its own place the picture stands now (1.9 steps: it stands a step right of the lower one, from 0.9 left).
	var off := _drawn(e2).distance_to(e2.global_position)
	_put(e2, b)
	await _frames(2)
	var soon := _drawn(e2).distance_to(b)
	await _frames(28)
	var late := _drawn(e2).distance_to(b)
	_expect(soon > off * 0.05 and soon < off * 0.95 and late < step * 0.05, "s3 from its own place: %.1f after two frames, %.1f after half a second, %.1f before, step %.1f" % [soon, late, off, step])

	# s4: two drones farther apart than a step.
	a = _ground + Vector2(4000.0, 3000.0)
	var f1 := _drone(team, a)
	var f2 := _drone(team, a + Vector2(3.0 * step, 0.0))
	await _settle(a)
	_expect(_drawn(f1).distance_to(f1.global_position) < 1.0 and _drawn(f2).distance_to(f2.global_position) < 1.0, "s4 drawn off their own places by %s and %s" % [str(_drawn(f1) - f1.global_position), str(_drawn(f2) - f2.global_position)])

	# s5: drawing moves nothing.
	a = _ground + Vector2(6000.0, 3000.0)
	var g1 := _drone(team, a)
	var g2 := _drone(team, a)
	var was := [g1.global_position, g1.velocity, g2.global_position, g2.velocity]
	await _settle(a)
	var now := [g1.global_position, g1.velocity, g2.global_position, g2.velocity]
	_expect(was == now, "s5 the drones were %s and are %s" % [str(was), str(now)])

	# s6: an unseen drone pushes nothing.
	a = _ground + Vector2(8000.0, 3000.0)
	var h1 := _drone(foe, a)
	var h2 := _drone(foe, a)
	h1.visible = false
	await _settle(a)
	_expect(h2.visible and _drawn(h2).distance_to(a) < 1.0, "s6 the seen enemy drone is drawn %s from its place" % str(_drawn(h2) - a))

	# s7: an unseen drone between the lowest one and another takes no slot: the third stands a step to the right.
	a = _ground + Vector2(10000.0, 3000.0)
	var i1 := _drone(foe, a)
	var i2 := _drone(foe, a)
	var i3 := _drone(foe, a)
	i2.visible = false
	await _settle(a)
	step = _step_of(i3)
	var off_by := _drawn(i3) - _drawn(i1)
	_expect(off_by.distance_to(Vector2(step, 0.0)) < step * 0.05, "s7 the third stands %s from the first, step %.1f" % [str(off_by), step])

	# s8: paused, then zoomed from far to near: the neighbours are still one step apart.
	a = _ground + Vector2(2000.0, 6000.0)
	var j1 := _drone(team, a)
	var j2 := _drone(team, a)
	var j3 := _drone(team, a)
	var zoom_was: float = world.camera.target_zoom
	_zoom(0.06)
	await _settle(a)
	var far := _step_of(j1)
	get_tree().paused = true
	_zoom(0.6)
	await _frames(20)
	var near := _step_of(j1)
	var n2 := _drawn(j1).distance_to(_drawn(j2))
	var n3 := _drawn(j1).distance_to(_drawn(j3))
	get_tree().paused = false
	_zoom(zoom_was)
	print("orderhold1b_check: REACHED s8 step far %.1f, near %.1f" % [far, near])
	_expect(far > near * 1.5 and absf(n2 - near) < near * 0.05 and absf(n3 - near) < near * 0.05, "s8 paused and zoomed in: %.1f and %.1f apart, step %.1f (far %.1f)" % [n2, n3, near, far])


## Set the camera's zoom at once (and the zoom it slides toward).
func _zoom(z: float) -> void:
	world.camera.target_zoom = z
	world.camera.zoom = Vector2(z, z)


# --- the Deputy's clock --------------------------------------------------------------------------

## A quiet match in the seat of a human Admiral, stepped by hand.
func _new_world() -> World:
	Game.options["no-pilots"] = true
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	w.setup("admiral")
	Game.world = w
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## Step `w` by `n` ticks.
func _step(w: World, n: int) -> void:
	for i in n:
		w._physics_process(1.0 / 60.0)


## How many "seat_open" events match `w` has filed for its human's team.
func _opens(w: World) -> int:
	var n := 0
	for rec: Dictionary in w.events_rts.read_from(w.human_team, 0):
		if str(rec.get("kind", "")) == "seat_open":
			n += 1
	return n


## The group t. The numbers are written out: 90 seconds are 5,400 ticks, 30 seconds 1,800.
func _timer_cases() -> void:
	var w := _new_world()
	var d := w.orders.deputy as Deputy
	_step(w, 5399)
	var early := d.away
	var early_opens := _opens(w)
	_step(w, 1)
	print("orderhold1b_check: REACHED t1 tick %d, away %s, seat-open events %d" % [w.tick_count, str(d.away), _opens(w)])
	_expect(not early and d.away, "t1 away at 5,399: %s, at 5,400: %s" % [str(early), str(d.away)])
	# t4: the takeover and the "seat open" event fall on one tick.
	_expect(not early and early_opens == 0 and d.away and _opens(w) == 1, "t4 at 5,399: away %s, seat-open events %d; at 5,400: away %s, events %d" % [str(early), early_opens, str(d.away), _opens(w)])
	_drop(w)

	w = _new_world()
	d = w.orders.deputy as Deputy
	var had := Game.variants.has("order_hold")
	var old: Variant = Game.variants.get("order_hold")
	Game.variants["order_hold"] = "off"
	_step(w, 1799)
	early = d.away
	_step(w, 1)
	_expect(not early and d.away, "t2 order_hold off: away at 1,799: %s, at 1,800: %s" % [str(early), str(d.away)])
	if had:
		Game.variants["order_hold"] = old
	else:
		Game.variants.erase("order_hold")
	_drop(w)

	w = _new_world()
	d = w.orders.deputy as Deputy
	_step(w, 1700)
	w.orders.submit(Order.make(OrderKinds.DRONE, w.human_team, Rules.ADMIRAL_SEAT, true, {"node": ""}))
	var first := -1
	for i in 6000:
		_step(w, 1)
		if d.away:
			first = w.tick_count
			break
	print("orderhold1b_check: REACHED t3 takeover at tick %d" % first)
	_expect(first == 1700 + 1 + 5400, "t3 the takeover came at tick %d, asked %d" % [first, 1700 + 1 + 5400])
	_drop(w)
