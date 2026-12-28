extends Node
## WHAT THIS IS: the check of five small repairs of the Admiral's screens: the order chips stay inside the selection panel (c),
## Up, Down and the drag of the build list move the row you see (p), an ended alert is dimmed (a), a miss between the minimap's
## three buttons does nothing (m) and the key label of the order cards is 10 pixels (b).
## HOW IT WORKS: it waits for the HUD and the command view and runs the groups b, a, m, p, c once, each case on its own state.
## A click is a real mouse event at the control's place. The minion waves are stopped. Each group prints one REACHED line with
## numbers read from the match. It writes no user file.
## Later cases: d1 and d2 two drags in one command pause, x1 to x3 the x of a build list row (the list moves under a held
## button, a drone stack clicked again), g1 to g4 a dragged stack, two Ups in one pause, the rim round the minimap's buttons
## and the Down button of the last row, w1 the x of a cut chip.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-admiral-ai
##   --force-hud --seed=7 --test=uifix3b_check
## OUTPUT: "uifix3b_check: FAIL <case> <what>", "uifix3b_check REACHED <group>: ..." and, last, "uifix3b_check: N checks, K failures".
## WHO USES IT: main.gd loads it for --test=uifix3b_check.

## How many cases run.
const EXPECTED := 29
## The real-time guard (milliseconds).
const TIMEOUT_MS := 300000
## The window size every case is run at.
const WINDOW := Vector2i(1280, 720)

## The running match (set by setup()).
var world: World
## The HUD (found once it exists).
var hud: Hud
## The Admiral's command view.
var view: CommandView
## Our team.
var team := 0
## How many cases ran.
var checks := 0
## How many cases failed.
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## Open ground between our mothership and the middle of the map.
var ground := Vector2.ZERO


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
		print("uifix3b_check: FAIL timeout")
		get_tree().quit()


## Count one case; print a FAIL line with `what` (it starts with the case's id) when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("uifix3b_check: FAIL " + what)


## Wait for the HUD, run the cases, print the total and quit.
func _run() -> void:
	for i in 1200:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null:
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null or world.human_role != "admiral":
		print("uifix3b_check: FAIL no command view (run with --role=admiral --force-hud)")
		get_tree().quit()
		return
	view = hud.command_view
	team = world.human_team
	get_tree().root.size = WINDOW
	for i in 1200:
		if view.is_showing() and view.prod != null and view.prod.visible:
			break
		await get_tree().process_frame
	ground = world.mothership(team).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.5).round()
	view.refresh()
	await _frames(6)
	await _card_group()
	await _alert_group()
	await _minimap_group()
	await _list_group()
	await _chip_group()
	if checks != EXPECTED:
		fails += 1
		print("uifix3b_check: FAIL count: %d cases ran, %d wanted" % [checks, EXPECTED])
	print("uifix3b_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## Wait `n` ticks of the World.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


# --- the mouse ------------------------------------------------------------------------------------

## Move the mouse to the HUD point `p` as a real mouse does (with the left button held when `held`).
func _mouse_to(p: Vector2, held: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	if held:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)
	await _frames(2)


## One mouse button down or up at HUD point `p`, then two frames.
func _button(index: MouseButton, down: bool, p: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	await _frames(2)


## A click (press and release) at HUD point `p`.
func _press(p: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	await _mouse_to(p)
	await _button(index, true, p)
	await _button(index, false, p)


## A click in the middle of control `c`.
func _press_on(c: Control) -> void:
	await _press(c.get_global_rect().get_center())


# --- b: the key label of the order cards -----------------------------------------------------------

## b1 and b2: every shown cell, on every page, under every home layout.
func _card_group() -> void:
	var over := KeyMap.overrides()
	var picks := KeyMap.choices()
	var card := view.card
	view.overlay.clear_selection()
	var small := ""
	var moved := ""
	var cells := 0
	var keyed := 0
	var widths: Array = []
	var was_page := card.page
	for preset: String in KeyMap.preset_group("home_layout")["presets"]:
		KeyMap.set_preset("home_layout", preset)
		view.layout(view.get_viewport_rect().size)
		card.close_list()
		card.relayout()
		widths.append(card.size.x)
		for page: String in CardPages.PAGES:
			card.set_page(page)
			card.refresh()
			var shown: Array = []
			shown.append_array(card._grid)
			shown.append_array(card._extra)
			for c: CardCell in shown:
				if not c.visible:
					continue
				cells += 1
				var where := "%s/%s/%s" % [preset, page, c._name.text]
				var left := 15.0 if (c._mark.visible or c._lock.visible) else 2.0
				var name_at := Vector2(0.0 if c.slim else 2.0, 11.0)
				var name_size := Vector2(c.size.x if c.slim else c.size.x - 4.0, 13.0)
				if c._name.position != name_at or c._name.size.x != name_size.x:
					moved += " %s name %s %s" % [where, str(c._name.position), str(c._name.size)]
				if not c.slim and c._sub.position != Vector2(left, c.size.y - 17.0):
					moved += " %s price %s" % [where, str(c._sub.position)]
				var words := c._key.text
				if words == "":
					continue
				keyed += 1
				var fs := c._key.get_theme_font_size("font_size")
				var wide := c._key.get_theme_font("font").get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
				if fs != 10 or wide > c._key.size.x:
					small += " %s '%s' size %d, %.0f in %.0f px;" % [where, words, fs, wide, c._key.size.x]
	KeyMap.replace_state(over, picks)
	view.layout(view.get_viewport_rect().size)
	card.relayout()
	card.set_page(was_page)
	card.refresh()
	await _frames(2)
	_expect(keyed > 0 and small == "", "b1 the key label is 10 pixels and whole:%s" % small)
	_expect(cells > 0 and moved == "", "b2 the name and the price stand where they did:%s" % moved)
	print("uifix3b_check REACHED b: card widths %s, cells %d, with a key %d" % [str(widths), cells, keyed])


# --- a: an ended alert in the drop-down ------------------------------------------------------------

## Raise a "turret lost" alert at cell `at` and return it ({} when none was made).
func _raise(at: Vector2i) -> Dictionary:
	world.events_rts.push({"kind": "turret_lost", "team": team, "pos": at, "data": {}})
	for a: Dictionary in (world.alerts[team] as AlertList).live(world.tick_count):
		if a["pos"] is Vector2i and a["pos"] == at:
			return a
		if a["pos"] is Vector2 and (a["pos"] as Vector2) == Vector2(at):
			return a
	return {}


## The visible drop-down row that shows `alert`, or null.
func _drop_row(feed: AlertFeed, alert: Dictionary) -> AlertFeed.AlertRow:
	for r: AlertFeed.AlertRow in feed._drop:
		if r.visible and is_same(r.alert, alert):
			return r
	return null


## a1, a2, a3: the rows of the "+N older" list.
func _alert_group() -> void:
	var feed: AlertFeed = view.alert_feed
	var list := world.alerts[team] as AlertList
	feed.set_process(false)
	var ended := _raise(Vector2i(3000, 3000))
	if not ended.is_empty():
		ended["expires"] = world.tick_count
	var live: Array = []
	for i in RtsUiCalls.ALERT_ROWS + 2:
		live.append(_raise(Vector2i(2000 + i * 4000, 9000 + (i % 2) * 6000)))
	feed.refresh()
	await _frames(2)
	await _press_on(feed._older)
	feed.refresh()
	var row := _drop_row(feed, ended)
	_expect(not ended.is_empty() and feed._open and row != null and is_equal_approx(row.modulate.a, 0.5), "a1 an ended alert is dimmed in the list (open %s, row %s, alpha %.2f)" % [feed._open, row != null, row.modulate.a if row != null else -1.0])
	var older := 0
	var bright := 0
	var tick := world.tick_count
	for a: Dictionary in live:
		var r := _drop_row(feed, a)
		if r == null or a.is_empty():
			continue
		var life := float((AlertList.KINDS["turret_lost"] as Dictionary)["life"])
		if float(int(a["expires"]) - tick) > AlertFeed.DIM_LAST * life:
			older += 1
			bright += int(is_equal_approx(r.modulate.a, 1.0))
	_expect(older > 0 and bright == older, "a2 a live alert behind +N older is not dimmed (%d of %d at 1.0)" % [bright, older])
	var five := 0
	var full := 0
	for r: AlertFeed.AlertRow in feed._rows:
		if r.visible:
			five += 1
			full += int(is_equal_approx(r.modulate.a, 1.0))
	_expect(five == feed.row_cap() and full == five and is_equal_approx(feed._older.modulate.a, 1.0) and is_equal_approx(feed.modulate.a, 1.0), "a3 the rows and the header are as before (%d of %d rows at 1.0)" % [full, five])
	print("uifix3b_check REACHED a: live %d, ended in the recent list %d, older rows seen %d, tick %d" % [list.live(tick).size(), int(list.recent.has(ended)), older, tick])
	feed.toggle_older()
	feed.set_process(true)
	await _mouse_to(Vector2(640.0, 300.0))


# --- m: the minimap's three buttons ----------------------------------------------------------------

## The HUD point of spot `base` (the 300-pixel picture) of the minimap, at the size in force.
func _mm_point(mm: Minimap, base: Vector2) -> Vector2:
	return mm.get_global_rect().position + base * mm.size_scale()


## Put the free camera at `at` and return where its goal stands.
func _camera_to(at: Vector2) -> Vector2:
	world.camera.free = true
	world.camera._free_pos = at
	return world.camera._free_pos


## m1 to m5: the gaps and the rim round Fleet, Alerts and Lines.
func _minimap_group() -> void:
	var mm := hud.minimap
	var ov := view.overlay
	var start := Vector2(20000.0, 15000.0)
	# The spot in the gap between Fleet and Alerts, and the one just below the rectangle round the three buttons.
	var gap := Vector2(2.0 + Minimap.CHIP_W + Minimap.CHIP_GAP * 0.5, 2.0 + Minimap.CHIP_H * 0.5)
	var below := Vector2(gap.x, 2.0 + Minimap.CHIP_H + Minimap.CHIP_GAP + 1.0)
	var pct := Game.minimap_pct
	var said := ""
	var still := true
	for p: int in [100, 80]:
		Game.minimap_pct = p
		mm.apply_size()
		await _frames(4)
		var was := _camera_to(start)
		await _press(_mm_point(mm, gap))
		var moved := world.camera._free_pos.distance_to(was)
		said += " %d%%: moved %.0f" % [p, moved]
		still = still and moved < 1.0 and mm.chip_at(gap * mm.size_scale()) == -1
	Game.minimap_pct = pct
	mm.apply_size()
	await _frames(4)
	_expect(still, "m1 a left press in the gap leaves the camera:%s" % said)
	# m2: with a turret tool armed.
	(world.teams[team] as TeamState).treasury = 100000.0
	ov.disarm()
	ov.arm("turret")
	ov.say("", true)
	var since: int = world.orders.next_id
	await _press(_mm_point(mm, gap))
	var placed: int = world.orders.next_id - since
	var words := ov.result_text
	var armed_left := ov.tool
	await _press(_mm_point(mm, gap), MOUSE_BUTTON_RIGHT)
	_expect(placed == 0 and words == "" and armed_left == "turret" and ov.tool == "turret", "m2 with a turret tool armed: a left press files %d and says '%s', tool '%s' then after a right press '%s'" % [placed, words, armed_left, ov.tool])
	ov.disarm()
	# m3: no tool, a squadron selected.
	var s := _squad(2, ground + Vector2(0.0, 2500.0))
	_select(s)
	since = world.orders.next_id
	await _press(_mm_point(mm, gap), MOUSE_BUTTON_RIGHT)
	var filed: int = world.orders.next_id - since
	_expect(ov.tool == "" and filed == 0, "m3 a right press in the gap gives no Move (%d orders)" % filed)
	# m4: just below the rectangle the minimap works.
	var was4 := _camera_to(start)
	await _press(_mm_point(mm, below))
	var moved4 := world.camera._free_pos.distance_to(was4)
	_expect(moved4 > 1000.0, "m4 a press just below the rectangle moves the camera (%.0f)" % moved4)
	# m5: each button still works.
	var toggled := 0
	for i in 3:
		var at := _mm_point(mm, mm.chip_rect(i).get_center())
		var on := mm.layer_on(i)
		await _press(at)
		var first := mm.layer_on(i) != on
		await _press(at)
		toggled += int(first and mm.layer_on(i) == on)
	_expect(toggled == 3, "m5 each of the three buttons toggles its layer (%d of 3)" % toggled)
	# g3: the rim, below the first button and still inside the rectangle round the three.
	var rim := Vector2(2.0 + Minimap.CHIP_W * 0.5, 2.0 + Minimap.CHIP_H + Minimap.CHIP_GAP * 0.5)
	var was_g := _camera_to(start)
	await _press(_mm_point(mm, rim))
	var moved_g := world.camera._free_pos.distance_to(was_g)
	_expect(moved_g < 1.0 and mm.chip_at(rim * mm.size_scale()) == -1, "g3 a press on the rim below Fleet leaves the camera (moved %.0f)" % moved_g)
	view.overlay.clear_selection()
	print("uifix3b_check REACHED m: minimap at %s, squadron %d, orders up to id %d" % [str(mm.get_global_rect()), s.id, world.orders.next_id])
	await _mouse_to(Vector2(640.0, 300.0))


# --- p: the build list ------------------------------------------------------------------------------

## The team's build list.
func _prod() -> Production:
	return (world.teams[team] as TeamState).production


## A build list made of `kinds` ("F" a Fighter, "L" a Lance, "D" a mining drone, "R" a research) with nothing started, shown under
## the filter All, nothing picked. Returns the ids in order.
func _fresh(kinds: Array) -> Array:
	var p := _prod()
	p.items.clear()
	var ids: Array = []
	for k: String in kinds:
		var it: Dictionary
		match k:
			"F":
				it = p.add_ship("fighter", 1)
			"L":
				it = p.add_ship("lance", 1)
			"D":
				it = p.add_drone("")
			"R":
				it = p.add_research(str(Tech.TECHS.keys()[0]))
		ids.append(str(it["id"]))
	(world.teams[team] as TeamState).treasury = 0.0
	view.prod._picked = ""
	view.prod._confirm_id = ""
	view.prod._scroll = 0
	view.prod.filter = "all"
	view.prod.refresh()
	return ids


## The ids of the list now, in order.
func _ids() -> Array:
	return _prod().items.map(func(it: Dictionary) -> String: return str(it["id"]))


## The list now as letters, by the names `names` gives the ids.
func _order(ids: Array, names: Array) -> String:
	var out := ""
	for id: String in _ids():
		var at := ids.find(id)
		out += str(names[at]) if at >= 0 else "?"
	return out


## The point on shown row `k` of the build list, `x` pixels from the list's left edge.
func _row_point(k: int, x: float = 60.0) -> Vector2:
	return view.prod._area.global_position + Vector2(x, float(k - view.prod._scroll) * ProductionPanel.ROW_H + 13.0)


## A click on the filter button `f`.
func _filter(f: String) -> void:
	await _press_on(view.prod._filters[f] as Button)


## Pick shown row `k` with a click, then click its Up (-1) or Down (1); returns the number of orders filed.
func _arrow(k: int, dir: int) -> int:
	await _press(_row_point(k))
	var since: int = world.orders.next_id
	var b: Button = view.prod._rows[k]._up if dir < 0 else view.prod._rows[k]._down
	await _press_on(b)
	return world.orders.next_id - since


## Drag the grip of shown row `from` onto shown row `to` with the mouse.
func _drag(from: int, to: int) -> void:
	await _mouse_to(_row_point(from, 8.0))
	await _button(MOUSE_BUTTON_LEFT, true, _row_point(from, 8.0))
	await _mouse_to(_row_point(to, 8.0), true)
	await _button(MOUSE_BUTTON_LEFT, false, _row_point(to, 8.0))


## Hold the left button on the x of pool row `k`, let the item at place `gone` of the list finish (it leaves the list), let
## go at the same spot; returns the number of orders filed.
func _cancel_across(k: int, gone: int) -> int:
	var at: Vector2 = view.prod._rows[k]._cancel.get_global_rect().get_center()
	var since: int = world.orders.next_id
	await _mouse_to(at)
	await _button(MOUSE_BUTTON_LEFT, true, at)
	_prod().items.remove_at(gone)
	view.prod.refresh()
	await _frames(2)
	await _button(MOUSE_BUTTON_LEFT, false, at)
	return world.orders.next_id - since


## d1, d2: two drags in one command pause.
func _drag_group() -> void:
	# d1: A to the bottom, then B onto the row that still shows A: B already stands above A and stays.
	var ids := _fresh(["F", "L", "F"])
	await _frames(2)
	hud.panels.toggle_command_pause()
	await _frames(3)
	await _drag(0, 2)
	await _drag(1, 0)
	hud.panels.end_command_pause()
	await _ticks(3)
	var got := _order(ids, ["A", "B", "C"])
	_expect(got == "BCA", "d1 drag A onto C, then B onto A, gives BCA (list %s)" % got)
	# d2: A to the bottom, then C onto the top row: C goes to the top. And with a Cancel of A waiting, a drag down from B
	# onto C lands just below C.
	ids = _fresh(["F", "L", "F", "L"])
	await _frames(2)
	hud.panels.toggle_command_pause()
	await _frames(3)
	await _drag(0, 3)
	await _drag(2, 0)
	hud.panels.end_command_pause()
	await _ticks(3)
	got = _order(ids, ["A", "B", "C", "D"])
	ids = _fresh(["F", "L", "F", "L"])
	await _frames(2)
	hud.panels.toggle_command_pause()
	await _frames(3)
	await _press_on(view.prod._rows[0]._cancel)
	await _drag(1, 2)
	hud.panels.end_command_pause()
	await _ticks(3)
	var below := _order(ids, ["A", "B", "C", "D"])
	_expect(got == "CBDA" and below == "CBD", "d2 the dropped row goes to the side and place the screen shows (list %s wanted CBDA, then %s wanted CBD)" % [got, below])


## x1 to x3: the x of a build list row.
func _cancel_group() -> void:
	# x1: the row above finishes while the x of C is held.
	var ids := _fresh(["F", "L", "F", "L"])
	await _frames(2)
	var n := await _cancel_across(2, 0)
	await _ticks(3)
	var got := _order(ids, ["A", "B", "C", "D"])
	_expect(got == "BD" and n == 1, "x1 the x held on C cancels C after the row above finished (list %s, %d orders)" % [got, n])
	# x2: the item itself finishes while its x is held.
	ids = _fresh(["F", "L", "F"])
	await _frames(2)
	n = await _cancel_across(1, 1)
	await _ticks(3)
	got = _order(ids, ["A", "B", "C"])
	_expect(got == "AC" and n == 0, "x2 the x held on an item that finished sends nothing (list %s, %d orders)" % [got, n])
	# x3: three clicks on the x of a stack of two drones in the command pause: one Cancel (the others meet a waiting one).
	ids = _fresh(["D", "D", "L"])
	await _frames(2)
	hud.panels.toggle_command_pause()
	await _frames(3)
	var since: int = world.orders.next_id
	for i in 3:
		await _press_on(view.prod._rows[0]._cancel)
	n = world.orders.next_id - since
	hud.panels.end_command_pause()
	await _ticks(3)
	got = _order(ids, ["x", "y", "B"])
	_expect(got == "xB" and n == 1, "x3 three clicks in the pause cancel one drone (list %s, %d orders)" % [got, n])


## g1, g2, g4: a dragged stack, two Ups in one pause, the Down of the last row.
func _more_list_group() -> void:
	# g1: the stack of two drones dragged below the ship.
	var ids := _fresh(["D", "D", "L"])
	await _frames(2)
	await _drag(0, 1)
	await _ticks(3)
	var got := _order(ids, ["x", "y", "B"])
	_expect(got == "Bxy", "g1 the drag of a drone stack takes every drone of it (list %s)" % got)
	# g2: two Ups on the last ship under Ships, a research hidden between, in one command pause.
	ids = _fresh(["F", "R", "L", "F"])
	await _filter("ships")
	await _press(_row_point(2))
	hud.panels.toggle_command_pause()
	await _frames(3)
	await _press_on(view.prod._rows[2]._up)
	await _press_on(view.prod._rows[2]._up)
	hud.panels.end_command_pause()
	await _ticks(3)
	got = _order(ids, ["A", "R", "B", "C"])
	_expect(got.begins_with("CA"), "g2 two Ups in one pause put the row at the top (list %s)" % got)
	# g4: the last shown row cannot go down, the first can.
	ids = _fresh(["F", "L", "R"])
	await _filter("ships")
	await _press(_row_point(1))
	var last: ProductionRow = view.prod._rows[1]
	var first: ProductionRow = view.prod._rows[0]
	_expect(last.data.get("down_ok") == false and last.data.get("up_ok") == true and last._down.visible and last._down.disabled and first.data.get("down_ok") == true and first.data.get("up_ok") == false, "g4 under Ships the last row's Down is off and its Up on (down_ok %s, up_ok %s; first %s, %s)" % [last.data.get("down_ok"), last.data.get("up_ok"), first.data.get("down_ok"), first.data.get("up_ok")])


## p1 to p6: Up, Down and the drag.
func _list_group() -> void:
	# p1: a hidden item between the two ships.
	var ids := _fresh(["F", "R", "L"])
	await _filter("ships")
	var n := await _arrow(1, -1)
	await _ticks(3)
	var got := _order(ids, ["A", "R", "B"])
	_expect(got.find("B") < got.find("A"), "p1 under Ships, Up on B puts it above A (list %s, %d orders)" % [got, n])
	# p2: the first shown row cannot go up.
	ids = _fresh(["R", "F", "L"])
	await _filter("ships")
	await _press(_row_point(0))
	var row := view.prod._rows[0]
	_expect(row.data.get("up_ok") == false and row._up.visible and row._up.disabled, "p2 under Ships, A's Up is off (up_ok %s)" % str(row.data.get("up_ok")))
	# p3: edits that wait in the command pause.
	ids = _fresh(["L", "F", "R", "F"])
	hud.panels.toggle_command_pause()
	await _frames(3)
	var since: int = world.orders.next_id
	await _press_on(view.prod._rows[2]._cancel)
	var cancels: int = world.orders.next_id - since
	await _filter("ships")
	n = await _arrow(2, -1)
	hud.panels.end_command_pause()
	await _ticks(3)
	got = _order(ids, ["C", "A", "R", "B"])
	_expect(cancels == 1 and got == "CBA", "p3 with a Cancel waiting, Up on B once gives CBA (list %s, %d cancel, %d moves)" % [got, cancels, n])
	# p4: two drones in one stack.
	ids = _fresh(["D", "D", "L"])
	await _frames(2)
	n = await _arrow(0, 1)
	await _ticks(3)
	view.prod.refresh()
	got = _order(ids, ["x", "y", "B"])
	_expect(got.begins_with("B") and view.prod._entries.size() == 2, "p4 Down on the drone stack puts B above it (list %s, %d orders, %d rows)" % [got, n, view.prod._entries.size()])
	# p5: with nothing hidden, one place.
	ids = _fresh(["F", "L", "F"])
	n = await _arrow(2, -1)
	await _ticks(3)
	got = _order(ids, ["A", "C", "B"])
	_expect(got == "ABC" and n == 1, "p5 under All, Up on B is one place (list %s, %d orders)" % [got, n])
	# p6: a drag over two single rows.
	ids = _fresh(["F", "L", "F", "L"])
	await _frames(2)
	since = world.orders.next_id
	await _mouse_to(_row_point(0, 8.0))
	await _button(MOUSE_BUTTON_LEFT, true, _row_point(0, 8.0))
	await _mouse_to(_row_point(2, 8.0), true)
	await _button(MOUSE_BUTTON_LEFT, false, _row_point(2, 8.0))
	n = world.orders.next_id - since
	await _ticks(3)
	got = _order(ids, ["A", "B", "C", "D"])
	_expect(got == "BCAD" and n == 2, "p6 a drag from the first row to the third lands there (list %s, %d orders)" % [got, n])
	await _drag_group()
	await _cancel_group()
	await _more_list_group()
	view.prod.filter = "all"
	_prod().items.clear()
	view.prod._picked = ""
	view.prod.refresh()
	print("uifix3b_check REACHED p: orders up to id %d, tick %d" % [world.orders.next_id, world.tick_count])
	await _mouse_to(Vector2(640.0, 300.0))


# --- c: the chips of the order list ------------------------------------------------------------------

## A new bought squadron of `n` crew ships of hull "fighter", placed at `at` (they sit still).
func _squad(n: int, at: Vector2) -> Squad:
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = team
	s.kind = "squadron"
	s.hull_id = "fighter"
	s.max_members = 3
	s.created_tick = world.tick_count
	world.squads[s.id] = s
	for i in n:
		var p := Crew.make(world, team, "fighter", s, s.member_uids.size(), -1)
		world.profiles.append(p)
		var sh := world.spawner.spawn_pilot_ship(p, at + Vector2(float(i) * 60.0, 0.0), 0.0)
		sh.controller = null
		sh.velocity = Vector2.ZERO
		p.ship = sh
		p.state = "flying"
		s.member_uids.append(sh.uid)
	return s


## Select exactly squadron `s`.
func _select(s: Squad) -> void:
	var ids: Array[int] = [s.id]
	view.overlay.set_selection(ids, false)


## An order record of kind `kind` at point `p`.
func _rec(kind: String, p: Vector2) -> Dictionary:
	return {"kind": kind, "target_kind": "point", "target": Order.point(p), "tick": 0, "settings": {}}


## A squadron with a running Move, the waiting orders of `kinds` and, when `with_goal`, a goal; selected and shown.
func _listed(kinds: Array, with_goal: bool) -> Squad:
	var s := _squad(1, ground + Vector2(-2500.0, 2500.0))
	s.order = _rec(OrderKinds.MOVE, ground + Vector2(0.0, -6000.0))
	s.order_list.clear()
	for k: String in kinds:
		s.order_list.append(_rec(k, ground))
	s.goal = _rec(OrderKinds.DEFEND, ground) if with_goal else {}
	_select(s)
	view.sel.refresh()
	return s


## The chips that show now.
func _shown_chips() -> Array:
	return view.sel._chips.filter(func(c: Button) -> bool: return c.visible)


## c1, c2, c3: the chips in panels of three widths, and a click on the last one that can be clicked.
func _chip_group() -> void:
	var sel := view.sel
	var move := OrderKinds.MOVE
	var six := [move, OrderKinds.HOLD, OrderKinds.RETREAT, OrderKinds.ATTACK, move, OrderKinds.RETREAT]
	_listed(six, true)
	await _frames(2)
	view.sel.refresh()
	var bad := ""
	var count := 0
	for w: float in [630.0, 450.0, 260.0]:
		sel.size = Vector2(w, CommandView.SEL_H)
		sel.relayout()
		var chips := _shown_chips()
		count = chips.size()
		var rects: Array[Rect2] = []
		for c: Button in chips:
			var r := Rect2(c.position, c.size)
			if not Rect2(Vector2.ZERO, sel.size).encloses(r):
				bad += " %d px: %s outside;" % [int(w), str(r)]
			for other: Rect2 in rects:
				if r.intersects(other):
					bad += " %d px: %s overlaps %s;" % [int(w), str(r), str(other)]
			rects.append(r)
	_expect(count == 8 and bad == "", "c1 eight chips stay inside and apart (%d chips):%s" % [count, bad])
	# w1: at 450 the words are cut, never the x.
	sel.size = Vector2(450.0, CommandView.SEL_H)
	sel.relayout()
	var lost := ""
	var cut := 0
	for c: Button in _shown_chips():
		var box := c.get_theme_stylebox("disabled" if c.disabled else "normal")
		var wide := c.get_theme_font("font").get_string_size(c.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, c.get_theme_font_size("font_size")).x + box.get_margin(SIDE_LEFT) + box.get_margin(SIDE_RIGHT)
		cut += int(c.clip_text)
		if wide > c.size.x + 0.5 or (not c.disabled and not c.text.ends_with("  x")):
			lost += " '%s' %.0f in %.0f px;" % [c.text, wide, c.size.x]
	_expect(cut > 0 and lost == "", "w1 a cut chip keeps its x in sight (%d cut):%s" % [cut, lost])
	_listed([move], false)
	sel.size = Vector2(630.0, CommandView.SEL_H)
	sel.relayout()
	var two := _shown_chips()
	var widths: Array = []
	var right := two.size() == 2
	for c: Button in two:
		widths.append(c.size.x)
		right = right and is_equal_approx(c.size.x, maxf(56.0, 8.0 * float(c.text.length()) + 16.0))
	_expect(right, "c2 two orders keep their widths at 630 (%s)" % str(widths))
	view.layout(view.get_viewport_rect().size)
	sel.relayout()
	# Short words here, so that the sixth chip is inside the panel with or without the cut.
	var s := _listed([move, OrderKinds.HOLD, move, OrderKinds.HOLD, move, OrderKinds.HOLD], true)
	sel.relayout()
	await _frames(4)
	var last: Button = null
	for c: Button in _shown_chips():
		if not c.disabled:
			last = c
	var sixth: Dictionary = s.order_list[5]
	var since: int = world.orders.next_id
	if last != null:
		await _press_on(last)
	var filed: int = world.orders.next_id - since
	var entry := int((world.orders.last_submitted.get("settings", {}) as Dictionary).get("entry", -1))
	await _ticks(3)
	var gone := not s.order_list.any(func(o: Dictionary) -> bool: return is_same(o, sixth))
	_expect(last != null and filed == 1 and entry == 6 and gone, "c3 a click on the last chip takes off the sixth waiting order (orders %d, entry %d, gone %s, panel %d px)" % [filed, entry, gone, int(sel.size.x)])
	view.overlay.clear_selection()
	print("uifix3b_check REACHED c: chips %d, squadron %d, orders up to id %d" % [count, s.id, world.orders.next_id])
