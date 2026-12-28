extends Node
## WHAT THIS IS: the check of sixteen repairs of screens and controls: wheels, cards, orders, build list, minimap, panels.
## HOW IT WORKS: at 1280 x 720 the pilot's seat runs the groups g, e, h, c; the Admiral's runs r, d, p, q, n, k, m, s,
## a, i, x, l docked, then launches and runs w and t. A member that may not be there is reached by get, call and
## has_method. Each group prints one REACHED line from the match. It writes no user file.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --seed=7 --force-hud --test=uifix1_check, with
## --role=pilot --test-wing, or with --role=admiral --bot=input --no-pilots --no-admiral-ai --map=standard.
## HOW TO READ THE OUTPUT: "uifix1_check: FAIL <case> <what>", then "uifix1_check: N checks, K failures".
## WHO USES IT: main.gd loads it for --test=uifix1_check.
## The window size every case is run at.
const WINDOW := Vector2i(1280, 720)
## A left press on a card, at a point inside it.
const INSIDE := Vector2(10.0, 10.0)
## The running match (set by setup()).
var world: World
## The HUD (found once it exists).
var hud: Hud
## The Admiral's command view.
var view: CommandView
## The seat: "pilot" or "admiral".
var role := ""
## Our team.
var team := 0
## The other team.
var foe_team := 0
## How many cases ran.
var checks := 0
## How many cases failed.
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## The order queue's counter when the last case ended: what was filed from here on belongs to the case.
var _since := 0
## Open ground between our mothership and the middle of the map.
var ground := Vector2.ZERO
## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	role = w.human_role
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	if role == "admiral" and world.human != null:
		world.teams[world.human_team].facilities["frigate"] = true
		world.human.credits = 6000.0
		var err := world.human.buy_hull("fighter", world.teams[world.human_team])
		if err != "": print("uifix1_check: the human could not buy a Fighter: %s" % err)
	_t0 = Time.get_ticks_msec()
	_run()
## A real-time guard.
func _process(_dt: float) -> void:
	if world != null and Time.get_ticks_msec() - _t0 > 300000:
		print("uifix1_check: FAIL timeout")
		get_tree().quit()
## Count one case, print its line when it fails, and take its orders out of the queue.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("uifix1_check: FAIL %s" % what)
	_unqueue(_since)
	_since = world.orders.next_id
## Wait for the HUD, run the seat's cases, print the total and quit.
func _run() -> void:
	for i in 1200:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.order_wheel != null and hud.command_view != null: break
		await get_tree().process_frame
	if hud == null or world.human == null:
		print("uifix1_check: FAIL no HUD or no human (run with --force-hud)")
		get_tree().quit()
		return
	view = hud.command_view
	team = world.human_team
	foe_team = Rules.enemy_of(team)
	get_tree().root.size = WINDOW
	await _frames(10)
	_since = world.orders.next_id
	var want := 0
	if role == "admiral":
		want = 71
		await _admiral_cases()
	elif role == "pilot":
		want = 26
		await _pilot_cases()
	if checks != want:
		fails += 1
		print("uifix1_check: FAIL count %d cases ran, %d asked" % [checks, want])
	print("uifix1_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()
## Wait `n` ticks of the World.
func _ticks(n: int) -> void:
	for i in n: await get_tree().physics_frame
## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame
## Wait `ms` real milliseconds on the clock the order key times itself with, then two frames more.
func _real_wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms: await get_tree().process_frame
	await _frames(2)
## A key event for `code` handed to the HUD's input.
func _key(code: Key, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = pressed
	hud.router.handle(ev)
## Move the mouse to the HUD point `p` as a real mouse does (with the left button held when `held`).
func _mouse_to(p: Vector2, held: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	if held: ev.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(ev)
	await _frames(2)
## A mouse button event.
func _button(index: MouseButton, down: bool, at: Vector2) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.position = at
	ev.global_position = at
	return ev
## The left mouse button down or up at HUD point `p`, as a real mouse does, then two frames.
func _click(p: Vector2, down: bool) -> void:
	Input.parse_input_event(_button(MOUSE_BUTTON_LEFT, down, get_viewport().get_final_transform() * p))
	await _frames(2)
## How many orders were filed since the last case ended.
func _filed() -> int:
	return world.orders.next_id - _since
## The orders filed since the last case ended, as the queue holds them.
func _orders() -> Array:
	var out: Array = []
	for o: Dictionary in world.orders.queue:
		if int(o["id"]) >= _since: out.append(o)
	return out
## The kind of the last order given.
func _last_kind() -> String:
	return str(world.orders.last_submitted.get("kind", ""))
## Take every order from id `id0` on out of the queue, so nothing is carried out.
func _unqueue(id0: int) -> void:
	for i in range(world.orders.queue.size() - 1, -1, -1):
		if int((world.orders.queue[i] as Dictionary)["id"]) >= id0: world.orders.queue.remove_at(i)
## A new bought squadron of `n` crew ships of hull "fighter" for team `t`, placed at `at` (they sit still).
func _squad(t: int, n: int, at: Vector2) -> Squad:
	var s := Squad.new()
	s.id = world.next_uid()
	s.team = t
	s.kind = "squadron"
	s.hull_id = "fighter"
	s.max_members = 3
	s.created_tick = world.tick_count
	world.squads[s.id] = s
	for i in n:
		var p := Crew.make(world, t, "fighter", s, s.member_uids.size(), -1)
		world.profiles.append(p)
		var sh := world.spawner.spawn_pilot_ship(p, at + Vector2(float(i) * 60.0, 0.0), 0.0)
		sh.controller = null
		sh.velocity = Vector2.ZERO
		p.ship = sh
		p.state = "flying"
		s.member_uids.append(sh.uid)
	return s
## Select exactly these squadrons, in this order.
func _select(list: Array) -> void:
	var ids: Array[int] = []
	for s: Squad in list: ids.append(s.id)
	view.overlay.set_selection(ids, false)
## Does `wheel` answer anything under the pointer now?
func _over(wheel: Control) -> bool:
	var h: Variant = wheel.call("hovered")
	if h is Dictionary: return not (h as Dictionary).is_empty()
	return int(h) >= 0
## Hold `code` with the pointer at `at` until the wheel is open.
func _open(wheel: Control, code: Key, at: Vector2) -> bool:
	await _mouse_to(at)
	_key(code, true)
	await _real_wait(270)
	return bool(wheel.get("is_open"))
## Let the key go and return how many orders that filed. The team wheel is closed first, so nothing is sent.
func _let_go(wheel: Control, code: Key) -> int:
	if wheel == hud.team_wheel: hud.team_wheel.cancel()
	var before: int = world.orders.next_id
	_key(code, false)
	return world.orders.next_id - before
## A still pointer, and one moved 11 px, answer nothing and file nothing.
func _still_case(id: String, wheel: Control, code: Key, at: Vector2) -> void:
	var opened: bool = await _open(wheel, code, at)
	var still := _over(wheel)
	await _mouse_to(at + Vector2(11.0, 0.0))
	var moved := _over(wheel)
	var filed := _let_go(wheel, code)
	_expect(opened and not still and not moved and filed == 0, "%s at %s: open %s, answers still %s and after 11 px %s, orders %d" % [id, str(at), opened, still, moved, filed])
	await _ticks(35)
## 13 px from the press the wheel answers at every place; with `files` each release files an order too.
func _answer_case(id: String, wheel: Control, code: Key, places: Array, files: bool) -> void:
	var ok := true
	var said := ""
	for at: Vector2 in places:
		if wheel == hud.order_wheel: _picked_squad()
		await _open(wheel, code, at)
		await _mouse_to(at + Vector2(13.0, 0.0))
		var over := _over(wheel)
		var filed := _let_go(wheel, code)
		said += " %s:%d" % [over, filed]
		ok = ok and over and (not files or filed >= 1)
		await _ticks(35)
	_expect(ok, "%s 13 px from the press it answers:%s" % [id, said])
## In the dead zone nothing is given, still and (with `nudge`) after 11 and 13 px.
func _dead_case(id: String, wheel: Control, code: Key, places: Array, nudge: bool) -> void:
	var ok := true
	var said := ""
	for at: Vector2 in places:
		var opened: bool = await _open(wheel, code, at)
		var over := _over(wheel)
		if nudge:
			for off: float in [11.0, 13.0]:
				await _mouse_to(at + Vector2(off, 0.0))
				over = over or _over(wheel)
		var filed := _let_go(wheel, code)
		if not opened or over or filed != 0:
			ok = false
			said += " %s:%s,%d" % [str(at), over, filed]
		await _ticks(35)
	_expect(ok, "%s the dead zone gives nothing%s" % [id, said])
## Away from the start and back near it the wheel still answers (and with `files` the release files).
func _back_case(id: String, wheel: Control, code: Key, at: Vector2, back: Vector2, files: bool) -> void:
	await _open(wheel, code, at)
	await _mouse_to(wheel.get("center"))
	await _mouse_to(back)
	var h: Variant = wheel.call("hovered")
	var over := str((h as Dictionary).get("name", "")) == "retreat" if wheel == hud.order_wheel else _over(wheel)
	var filed := _let_go(wheel, code)
	_expect(over and (not files or filed >= 1), "%s back near the start it answers %s and files %d" % [id, str(h), filed])
	await _ticks(35)
## A tap of X files one order.
func _tap_case(id: String) -> void:
	_key(KEY_X, true)
	_key(KEY_X, false)
	_expect(_filed() == 1, "%s a tap of X files one order (%d)" % [id, _filed()])
	await _ticks(35)
## The pilot's groups: the wing wheel, the hangar's cards and the Controls page.
func _pilot_cases() -> void:
	for i in 1800:
		hud._close_others(null)
		var flying := world.human.ship != null and is_instance_valid(world.human.ship) and world.human.ship.alive
		if flying and hud.wing_strip != null and hud.wing_strip.visible and hud.wing_ready(): break
		await get_tree().process_frame
	await _frames(12)
	_since = world.orders.next_id
	await _group_g()
	_group_e()
	await _group_h()
	await _group_c()
## The wing wheel: a still pointer, a moved one, the click wheel, the tap, and the key after a click.
func _group_g() -> void:
	var wing := hud.wing_wheel
	var places := [Vector2(60.0, 300.0), Vector2(1220.0, 300.0), Vector2(640.0, 700.0)]
	for i in 3: await _still_case("g%d" % (i + 1), wing, KEY_X, places[i])
	await _answer_case("g4", wing, KEY_X, places, false)
	await _dead_case("g5", wing, KEY_X, [Vector2(200.0, 300.0), Vector2(1080.0, 300.0), Vector2(640.0, 560.0), Vector2(640.0, 360.0)], false)
	await _mouse_to(Vector2(60.0, 300.0))
	wing.open_at(Vector2(60.0, 300.0), hud.wing_aim(), true)
	var at_once := _over(wing)
	_since = world.orders.next_id
	wing.click_at(wing.shape_chip(1).get_center())
	_expect(at_once and _filed() == 1, "g6 the click wheel answers at once %s and its chip files (%d)" % [at_once, _filed()])
	wing.close()
	await _ticks(35)
	await _mouse_to(Vector2(640.0, 360.0))
	_since = world.orders.next_id
	await _tap_case("g7")
	await _back_case("g8", wing, KEY_X, Vector2(60.0, 300.0), Vector2(65.0, 300.0), true)
	await _open(wing, KEY_X, Vector2(640.0, 360.0))
	var before: int = world.orders.next_id
	wing.click_at(wing.shape_chip(1).get_center())
	var after_click: int = world.orders.next_id - before
	await _frames(10)
	var shut := not wing.is_open
	var at_up := _let_go(wing, KEY_X)
	_expect(after_click == 1 and shut and at_up == 0, "g9 after a click the held key stays spent: orders %d, shut %s, at X up %d" % [after_click, shut, at_up])
	wing.close()
	await _ticks(35)
	print("uifix1_check REACHED g: wing wheel cases %d, orders filed up to id %d, tick %d" % [checks, world.orders.next_id, world.tick_count])
## The wing wheel's chips and ring stay inside the window.
func _group_e() -> void:
	var wing := hud.wing_wheel
	var win := Rect2(Vector2.ZERO, Vector2(WINDOW))
	var ring := Vector2(WingWheel.RING_R, WingWheel.RING_R)
	var measured := 0
	for row: Array in [["e1", [Vector2(0.0, 300.0)]], ["e2", [Vector2(1280.0, 300.0)]], ["e3", [Vector2(640.0, 0.0), Vector2(640.0, 720.0)]]]:
		var bad := ""
		for at: Vector2 in row[1]:
			wing.open_at(at, hud.wing_aim())
			var rects: Array = [Rect2(wing.center - ring, ring * 2.0)]
			for i in Formations.COUNT: rects.append(wing.shape_chip(i))
			for i in 3: rects.append(wing.fire_chip(i))
			for r: Rect2 in rects:
				measured += 1
				if not win.encloses(r): bad += " %s" % str(r)
			wing.close()
		_expect(bad == "", "%s outside the window:%s" % [str(row[0]), bad])
	print("uifix1_check REACHED e: %d rects measured, window %s" % [measured, str(get_tree().root.size)])
## A new card in a new holder under the HUD: [holder, card, counter].
func _card() -> Array:
	var holder := Control.new()
	holder.position = Vector2(100.0, 100.0)
	holder.size = Vector2(120.0, 60.0)
	hud.add_child(holder)
	var card := CardButton.new("Test")
	holder.add_child(card)
	card.size = Vector2(120.0, 60.0)
	var count := [0]
	card.pressed.connect(func() -> void: count[0] += 1)
	return [holder, card, count]
## A left press or release on `card` at its point `p`.
func _on_card(card: CardButton, p: Vector2, down: bool) -> void:
	card._gui_input(_button(MOUSE_BUTTON_LEFT, down, p))
## One step on a card: d press, u release inside, o release outside, X disable, E enable, H hide, S show, F free
## the holder.
func _step(step: String, card: CardButton) -> void:
	match step:
		"d", "u":
			_on_card(card, INSIDE, step == "d")
		"o":
			_on_card(card, Vector2(card.size.x + 20.0, 10.0), false)
		"X", "E":
			card.set_state(step == "X", false)
		"H", "S":
			card.visible = step == "S"
		"F":
			card.get_parent().queue_free()
## The hangar's cards act on the release inside the card.
func _group_h() -> void:
	var total := 0
	var rows := [["h1", "d", 0], ["h2", "du", 1], ["h3", "do", 0], ["h4", "u", 0], ["h5", "Xdu", 0], ["h6", "XdEu", 0], ["h8", "dXEu", 0], ["h9", "dHSu", 0], ["h10", "dFu", 0]]
	for row: Array in rows:
		var made := _card()
		for step: String in str(row[1]): _step(step, made[1])
		var got: int = made[2][0]
		total += got
		_expect(got == int(row[2]), "%s steps %s send %d, asked %d" % [str(row[0]), str(row[1]), got, int(row[2])])
		(made[0] as Control).queue_free()
	hud._open_hangar()
	await _frames(4)
	var ship_card: CardButton = hud.hangar._cards.get("ship:fighter") as CardButton
	var cards: int = hud.hangar._cards.size()
	if ship_card == null:
		_expect(false, "h7 the hangar has no card ship:fighter")
	else:
		var n := [0]
		var count_it := func() -> void: n[0] += 1
		ship_card.set_state(false, false)
		ship_card.pressed.connect(count_it)
		_on_card(ship_card, INSIDE, true)
		var early: int = n[0]
		_on_card(ship_card, INSIDE, false)
		var late: int = n[0]
		_expect(early == 0 and late == 1, "h7 the hangar's Fighter card: %d after the press, %d after the release" % [early, late])
		if is_instance_valid(ship_card): ship_card.pressed.disconnect(count_it)
	hud.hangar.visible = false
	hud._close_others(null)
	await _frames(2)
	print("uifix1_check REACHED h: hangar cards %d, sends %d, tick %d" % [cards, total, world.tick_count])
## The Controls page's layout buttons by preset id.
func _layout_buttons(page: ControlsPage) -> Dictionary:
	var presets: Dictionary = KeyMap.preset_group("home_layout")["presets"]
	var out := {}
	for row in page._pickers.get_children():
		for c in row.get_children():
			if c is Button:
				for pid: String in presets:
					if (c as Button).text == str(presets[pid]["label"]): out[pid] = c
	return out
## The preset ids whose layout button is pressed now.
func _marked(page: ControlsPage) -> Array:
	var out: Array = []
	var buttons := _layout_buttons(page)
	for pid: String in buttons:
		if (buttons[pid] as Button).button_pressed: out.append(pid)
	return out
## The page made again with its two frames, then a click on the layout button of `pid`: a toggle button changes its own
## look (to `on`), then says so.
func _click_layout(page: ControlsPage, pid: String, on: bool) -> void:
	page.show_mode("home")
	page.rebuild()
	await _frames(2)
	var b: Button = _layout_buttons(page).get(pid)
	if b != null:
		b.button_pressed = on
		b.pressed.emit()
	await _frames(2)
## After every click on a layout button exactly the layout in force is marked.
func _group_c() -> void:
	var over := KeyMap.overrides()
	var picks := KeyMap.choices()
	var page := (load("res://scenes/ui/controls_page.tscn") as PackedScene).instantiate() as ControlsPage
	page.autosave = false
	hud.add_child(page)
	await _frames(2)
	KeyMap.set_preset("home_layout", "B")
	await _click_layout(page, "A", true)
	var count := _layout_buttons(page).size()
	var c1 := _marked(page)
	page.confirm_no()
	await _frames(2)
	_expect(c1 == ["B"] and _marked(page) == ["B"], "c1 another layout asked: marked %s, after No %s" % [str(c1), str(_marked(page))])
	KeyMap.set_preset("home_layout", "B")
	await _click_layout(page, "B", false)
	_expect(_marked(page) == ["B"], "c2 the layout in force clicked again: marked %s" % str(_marked(page)))
	KeyMap.set_preset("home_layout", "B")
	await _click_layout(page, "A", true)
	page.confirm_yes()
	await _frames(2)
	_expect(_marked(page) == ["A"], "c3 another layout and Yes: marked %s" % str(_marked(page)))
	KeyMap.replace_state({}, {})
	await _click_layout(page, "B", false)
	_expect(_marked(page) == ["B"], "c4 the default nobody picked, clicked: marked %s" % str(_marked(page)))
	KeyMap.replace_state(over, picks)
	page.queue_free()
	await _frames(2)
	print("uifix1_check REACHED c: layout buttons %d, layout in force %s" % [count, KeyMap.preset_choice("home_layout")])
## The Admiral's groups: the docked ones with the view open, then the wheels out flying.
func _admiral_cases() -> void:
	for i in 1200:
		if view.is_showing() and view.prod != null and view.prod.visible: break
		await get_tree().process_frame
	ground = world.mothership(team).global_position.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.5).round()
	view.refresh()
	await _frames(4)
	_since = world.orders.next_id
	await _group_r()
	await _group_d()
	await _group_p()
	_group_q()
	_group_n()
	await _group_k()
	await _group_m()
	_group_s()
	await _group_a()
	await _group_i()
	await _group_x()
	await _group_l()
	view.overlay.clear_selection()
	world.launch(world.human)
	for i in 600:
		hud._close_others(null)
		if hud.field_ready(): break
		await get_tree().process_frame
	await _frames(20)
	_since = world.orders.next_id
	await _group_w()
	await _group_t()
## Set or clear our team's sight of every ship of squadron `s`.
func _see(s: Squad, on: bool) -> void:
	for uid: int in s.member_uids:
		var u: Unit = world.by_uid.get(uid)
		if u != null: u.visible_mask = (u.visible_mask | (1 << team)) if on else 0
## Move squadron `s` far away (past the other mothership) and out of sight.
func _banish(s: Squad) -> void:
	var far := world.mothership(foe_team).global_position + Vector2(0.0, 3000.0)
	for uid: int in s.member_uids:
		var u: Unit = world.by_uid.get(uid)
		if u != null: u.global_position = far
	_see(s, false)
	world.registry.rebuild_hashes()
## A new enemy squadron at `at`, in our sight.
func _foe(at: Vector2) -> Squad:
	var s := _squad(foe_team, 1, at)
	world.registry.rebuild_hashes()
	_see(s, true)
	return s
## Is the last order an Attack on a ship of squadron `s`?
func _attacks(s: Squad) -> bool:
	return _filed() == 1 and _last_kind() == OrderKinds.ATTACK and s.member_uids.has(int(world.orders.last_submitted.get("target", -1)))
## The right click on the place of our mothership: the enemy first.
func _group_r() -> void:
	var ov := view.overlay
	var at := world.mothership(team).global_position
	var a := _squad(team, 2, ground + Vector2(0.0, 2500.0))
	await _ticks(2)
	_select([a])
	world.registry.rebuild_hashes()
	_since = world.orders.next_id
	var k2 := RtsSquadOrders.target_kind_at(ov, at)
	RtsSquadOrders.smart_order_at(ov, at)
	_expect(k2 == "base" and _filed() == 1 and _last_kind() == OrderKinds.RETREAT, "r2 the mothership alone is base and Retreat (%s %s)" % [k2, _last_kind()])
	_squad(team, 1, at)
	world.registry.rebuild_hashes()
	_expect(RtsSquadOrders.target_kind_at(ov, at) == "base", "r3 our squadron at the mothership is still base")
	var foe := _foe(at)
	var k1 := RtsSquadOrders.target_kind_at(ov, at)
	RtsSquadOrders.smart_order_at(ov, at)
	_expect(k1 == "enemy" and _attacks(foe), "r1 an enemy at the mothership is attacked (%s %s)" % [k1, _last_kind()])
	_banish(foe)
	var foe2 := _foe(at)
	hud.field_tap(at)
	_expect(_attacks(foe2), "r5 the order key's tap attacks it too (%s)" % _last_kind())
	_see(foe2, false)
	world.registry.rebuild_hashes()
	_expect(RtsSquadOrders.target_kind_at(ov, at) == "base", "r4 an enemy out of sight leaves base")
	_banish(foe2)
	print("uifix1_check REACHED r: squadrons %d, %d, %d, orders up to id %d" % [a.id, foe.id, foe2.id, world.orders.next_id])
## The team's build list.
func _prod_list() -> Production:
	return (world.teams[team] as TeamState).production
## A build list of `n` Fighters with nothing started, the panel scrolled to `scroll` with nothing picked.
func _fresh_list(n: int, scroll: int = 0) -> void:
	var p := _prod_list()
	p.items.clear()
	for i in n: p.add_ship("fighter", 1)
	(world.teams[team] as TeamState).treasury = 0.0
	view.prod._picked = ""
	view.prod._confirm_id = ""
	view.prod._scroll = 0
	view.prod.refresh()
	view.prod._scroll = scroll
	view.prod.refresh()
	_since = world.orders.next_id
## The point (HUD pixels) on the grip of the shown row `k` of the build list.
func _row_point(k: int) -> Vector2:
	return view.prod._area.global_position + Vector2(5.0, float(k) * ProductionPanel.ROW_H + 13.0)
## Press the grip of shown row `k`.
func _grab(k: int) -> void:
	await _mouse_to(_row_point(k))
	await _click(_row_point(k), true)
## Drag the held grip to shown row `k` and let go.
func _drop_on(k: int) -> void:
	await _mouse_to(_row_point(k), true)
	await _click(_row_point(k), false)
## The "dir" of the last order given.
func _last_dir() -> int:
	return int((world.orders.last_submitted.get("settings", {}) as Dictionary).get("dir", 0))
## The build list's drag lands under the pointer and keeps its item.
func _group_d() -> void:
	var prod := view.prod
	var seen: Array = []
	for row: Array in [["d1", 0], ["d2", 2]]:
		_fresh_list(10, row[1])
		await _frames(3)
		await _grab(0)
		seen = []
		var ok := true
		for k in 8:
			await _mouse_to(_row_point(k), true)
			seen.append(prod._drag_to)
			ok = ok and prod._drag_to == k + int(row[1])
		await _drop_on(0)
		_expect(ok and _filed() == 0, "%s the drag's row is the row under the pointer: %s, orders %d" % [str(row[0]), str(seen), _filed()])
	for row: Array in [["d3", 0, 3, 4, 1, 1], ["d4", 0, 3, 2, 1, -1], ["d5", 2, 3, 7, 4, 1]]:
		_fresh_list(10, row[1])
		await _grab(row[2])
		await _drop_on(row[3])
		_expect(_filed() == int(row[4]) and _last_dir() == int(row[5]), "%s rows moved: %d orders (dir %d), asked %d" % [str(row[0]), _filed(), _last_dir(), int(row[4])])
	for row: Array in [["d6", 0, 3], ["d7", 3, 0]]:
		_fresh_list(10)
		var grabbed := str(_prod_list().items[3]["id"])
		await _grab(3)
		await _mouse_to(_row_point(5), true)
		_prod_list().items.remove_at(row[1])
		prod.refresh()
		await _click(_row_point(5), false)
		var right := _filed() == int(row[2])
		if right and int(row[2]) > 0:
			right = _last_dir() == 1 and str(world.orders.last_submitted.get("target", "")) == grabbed
		_expect(right, "%s the list changed during the drag: %d moves of %s, grabbed %s" % [str(row[0]), _filed(), str(world.orders.last_submitted.get("target", "")), grabbed])
	await _mouse_to(Vector2(640.0, 300.0))
	print("uifix1_check REACHED d: list %d items, drag rows %s, orders up to id %d" % [_prod_list().items.size(), str(seen), world.orders.next_id])
## The row of the picked item, or -1.
func _picked_row() -> int:
	for i in view.prod._entries.size():
		if (view.prod._entries[i]["ids"] as Array).has(view.prod._picked): return i
	return -1
## Is the picked row among the eight shown?
func _picked_shown() -> bool:
	var i := _picked_row()
	return i >= view.prod._scroll and i < view.prod._scroll + ProductionPanel.SHOWN
## The picked row no longer takes the scroll back.
func _group_p() -> void:
	var prod := view.prod
	_fresh_list(11)
	prod._pick(0)
	for i in 3: prod._gui_input(_button(MOUSE_BUTTON_WHEEL_DOWN, true, Vector2.ZERO))
	prod.refresh()
	var s1 := prod._scroll
	_expect(s1 == 3, "p1 the wheel's scroll stays with a row picked (%d)" % s1)
	_fresh_list(10)
	prod._picked = str((prod._entries[9]["ids"] as Array)[0])
	prod.refresh()
	_expect(_picked_shown(), "p2 a new pick is scrolled into view (row %d, scroll %d)" % [_picked_row(), prod._scroll])
	_fresh_list(10, 2)
	prod._pick(2)
	prod._move_row(2, -1)
	await _ticks(3)
	prod.refresh()
	_expect(_picked_shown(), "p3 a moved row is scrolled into view (row %d, scroll %d)" % [_picked_row(), prod._scroll])
	print("uifix1_check REACHED p: scroll %d and %d, picked row %d, tick %d" % [s1, prod._scroll, _picked_row(), world.tick_count])
## A fresh two-item list whose newest is started, 40% built; returns its id.
func _started_list() -> String:
	_fresh_list(2)
	var it: Dictionary = _prod_list().items.back()
	it["started"] = true
	it["running"] = true
	it["done"] = int(int(it["ticks"]) * 0.4)
	it["paid"] = 300
	view.overlay.say("", true)
	return str(it["id"])
## The card's Undo last.
func _undo() -> void:
	CardActions.run(view.card, "base", "cancel")
## Undo last asks before it cancels a started build.
func _group_q() -> void:
	var ov := view.overlay
	_started_list()
	_undo()
	_expect(_filed() == 0 and ov.result_text.begins_with("sure? 40% of the build lost"), "q1 Undo of a started build asks: orders %d, said %s" % [_filed(), ov.result_text])
	var target := _started_list()
	_undo()
	_undo()
	_expect(_filed() == 1 and _last_kind() == OrderKinds.CANCEL and str(world.orders.last_submitted.get("target", "")) == target and ov.result_text == "Cancelled the newest order", "q2 the second Undo cancels it: orders %d, said %s" % [_filed(), ov.result_text])
	_fresh_list(2)
	_undo()
	_expect(_filed() == 1 and _last_kind() == OrderKinds.CANCEL, "q3 nothing started cancels at once (%d)" % _filed())
	_started_list()
	_undo()
	view.prod._confirm_until = Time.get_ticks_msec() - 1
	_undo()
	_expect(_filed() == 0, "q4 after the time it asks again (%d orders)" % _filed())
	view.prod._confirm_id = ""
	print("uifix1_check REACHED q: target %s, list %d items, orders up to id %d" % [target, _prod_list().items.size(), world.orders.next_id])
## Press Full retreat `ago` milliseconds ago, with nothing armed before, and return the words under its cell.
func _arm_retreat(ago: int) -> String:
	RtsSquadOrders.mass_disarm(view.overlay)
	RtsSquadOrders.mass_press(view.overlay, "retreat", Time.get_ticks_msec() - ago)
	return str(CardState.snapshot(view.card, "orders", "full_retreat").get("sub", ""))
## An armed mass order ends on time.
func _group_n() -> void:
	var ov := view.overlay
	var a := _squad(team, 2, ground + Vector2(1500.0, 2500.0))
	ov.clear_selection()
	var sub := _arm_retreat(4000)
	var armed := RtsSquadOrders.mass_armed(ov)
	_expect(armed == "" and sub != "press again", "n1 armed 4 s ago is over: armed '%s', cell '%s'" % [armed, sub])
	var sub2 := _arm_retreat(0)
	var armed2 := RtsSquadOrders.mass_armed(ov)
	view.card.refresh()
	var line := ov.result_text
	_since = world.orders.next_id
	RtsSquadOrders.mass_press(ov, "retreat", Time.get_ticks_msec())
	_expect(armed2 == "retreat" and sub2 == "press again" and line.ends_with("Press again to send.") and _filed() == 1 and _last_kind() == OrderKinds.RETREAT, "n2 two presses send: '%s' '%s' '%s', orders %d" % [armed2, sub2, line, _filed()])
	_arm_retreat(4000)
	var d3 := RtsSquadOrders.mass_disarm(ov)
	_expect(not d3, "n3 Esc is not spent on an order that is over (%s)" % d3)
	_arm_retreat(4000)
	view.card.refresh()
	var gone := not ov.has_meta(RtsSquadOrders.META_ARMED)
	var line4 := ov.result_text
	_arm_retreat(0)
	var d4 := RtsSquadOrders.mass_disarm(ov)
	_expect(line4 == "" and gone and d4 and ov.result_text == "", "n4 the words leave with the order: '%s', gone %s, disarm %s, after '%s'" % [line4, gone, d4, ov.result_text])
	ov.say("", true)
	print("uifix1_check REACHED n: squadron %d, mass set %d, orders up to id %d" % [a.id, RtsSquadOrders.mass_set(ov, "retreat").size(), world.orders.next_id])
## The minimap of the HUD.
func _minimap() -> Minimap:
	for n: Node in hud.find_children("*", "", true, false):
		if n is Minimap: return n as Minimap
	return null
## Put the tool away and choose where new ships gather.
func _yard(kind: String, spot_set: bool) -> void:
	view.overlay.disarm()
	view.yard["rally"] = kind
	view.overlay.rally_set = spot_set
	view.overlay.rally_spot = Order.point(ground)
## The spot for new ships counts only once it is clicked.
func _group_k() -> void:
	var ov := view.overlay
	var yard: Dictionary = view.yard
	var mm := _minimap()
	_yard("mothership", false)
	view.prod._pick_rally("point")
	_expect(ov.tool == "rally" and str(yard["rally"]) == "mothership", "k1 Spot arms the tool and changes nothing yet: tool '%s', yard %s" % [ov.tool, str(yard["rally"])])
	_yard("lane", true)
	view.prod._pick_rally("point")
	ov.disarm()
	var r2 := str(CardActions.rally_settings(view)["rally"])
	_expect(str(yard["rally"]) == "lane" and r2 == "lane", "k2 Spot given up keeps Lane: yard %s, settings %s" % [str(yard["rally"]), r2])
	_yard("mothership", false)
	view.prod._pick_rally("point")
	var at := ground + Vector2(700.0, 300.0)
	ov.apply_at(at)
	var s3 := CardActions.rally_settings(view)
	var spot := Order.point(at)
	_expect(str(yard["rally"]) == "point" and str(s3["rally"]) == "point" and int(s3.get("rx", -1)) == spot.x and int(s3.get("ry", -1)) == spot.y, "k3 the clicked spot counts: yard %s, settings %s" % [str(yard["rally"]), str(s3)])
	_yard("mothership", false)
	CardActions.run(view.card, "base", "rally")
	_expect(ov.tool == "rally" and str(yard["rally"]) == "mothership", "k4 the card's Spot the same: tool '%s', yard %s" % [ov.tool, str(yard["rally"])])
	_yard("lane", true)
	mm.layer_lines = true
	var drawn := 0
	if not mm.has_method("flag_shown"):
		_expect(false, "k5 the minimap has no flag_shown()")
	else:
		var a: bool = mm.call("flag_shown")
		await _frames(2)
		var d0 := int(mm.get("flag_draws"))
		mm.queue_redraw()
		await _frames(2)
		var d1 := int(mm.get("flag_draws"))
		yard["rally"] = "point"
		var b: bool = mm.call("flag_shown")
		mm.queue_redraw()
		await _frames(2)
		drawn = int(mm.get("flag_draws"))
		_expect(not a and d1 == d0 and b and drawn > d1, "k5 the flag only for Spot: lane %s draws %d to %d, point %s draws %d" % [a, d0, d1, b, drawn])
	_yard("mothership", true)
	view.prod._pick_rally("point")
	view.prod._pick_rally("lane")
	_expect(ov.tool == "" and str(yard["rally"]) == "lane", "k6 Lane puts the tool away: tool '%s', yard %s" % [ov.tool, str(yard["rally"])])
	_yard("mothership", false)
	print("uifix1_check REACHED k: spot %s, flag draws %d, tick %d" % [str(ov.rally_spot), drawn, world.tick_count])
## A site where we may build a turret now with no other site within 20 minimap pixels, or (with `skip`) any other free
## one than `skip`.
func _free_site(mm: Minimap, skip: ResourceNode = null) -> ResourceNode:
	for n: ResourceNode in world.nodes:
		if n == skip or world.command.turret_blocker(team, n.node_id, "pd") != "": continue
		var clear := true
		for other: ResourceNode in world.nodes:
			if other != n and mm.to_map(other.global_position).distance_to(mm.to_map(n.global_position)) <= 20.0: clear = false
		if clear or skip != null: return n
	return null
## Arm the turret tool with a full treasury and return a site taken anew.
func _armed_site(mm: Minimap) -> ResourceNode:
	(world.teams[team] as TeamState).treasury = 100000.0
	view.overlay.disarm()
	view.overlay.arm("turret")
	view.overlay.say("", true)
	_unqueue(_since)
	_since = world.orders.next_id
	return _free_site(mm)
## A left press on the minimap, `off` base pixels from site `n`.
func _mm_press(mm: Minimap, n: ResourceNode, off: Vector2) -> void:
	mm._gui_input(_button(MOUSE_BUTTON_LEFT, true, (mm.to_map(n.global_position) + off) * mm.size_scale()))
## Was exactly one turret ordered for site `n`?
func _one_turret(n: ResourceNode) -> bool:
	return _filed() == 1 and _last_kind() == OrderKinds.TURRET and str(world.orders.last_submitted.get("target", "")) == str(n.node_id)
## What lit_site() answers with a real pointer `off` base pixels right of site `n`.
func _lit(mm: Minimap, n: ResourceNode, off: float) -> Variant:
	await _mouse_to(mm.get_global_rect().position + (mm.to_map(n.global_position) + Vector2(off, 0.0)) * mm.size_scale())
	return mm.call("lit_site")
## Is nothing filed and `why` (not empty) on the result line?
func _says(why: String) -> bool:
	return why != "" and _filed() == 0 and view.overlay.result_text.contains(Rules.display_label(why))
## A turret click on the minimap takes the site near it, which lights.
func _group_m() -> void:
	var ov := view.overlay
	var mm := _minimap()
	var n := _free_site(mm)
	if n == null:
		for i in 9: _expect(false, "m%d no free site stands alone on the minimap" % (i + 1))
		return
	n = _armed_site(mm)
	_mm_press(mm, n, Vector2(8.0, 0.0))
	_expect(_one_turret(n), "m1 8 px from the site orders it (orders %d, said %s)" % [_filed(), ov.result_text])
	var pct := Game.minimap_pct
	var ok2 := true
	for p: int in [Game.MINIMAP_PCT_MIN, Game.MINIMAP_PCT_MAX]:
		Game.minimap_pct = p
		mm.apply_size()
		n = _armed_site(mm)
		_mm_press(mm, n, Vector2(8.0, 0.0))
		ok2 = ok2 and _one_turret(n)
	Game.minimap_pct = pct
	mm.apply_size()
	_expect(ok2, "m2 the same at both ends of the size")
	n = _armed_site(mm)
	_mm_press(mm, n, Vector2(10.0, 0.0))
	_expect(_filed() == 0 and ov.tool == "turret", "m3 10 px off orders nothing (%d, tool '%s')" % [_filed(), ov.tool])
	n = _armed_site(mm)
	var lock := n.rebuild_lock_until
	n.rebuild_lock_until = world.time + 60.0
	var why := world.command.turret_blocker(team, n.node_id, "pd")
	_mm_press(mm, n, Vector2(5.0, 0.0))
	_expect(_says(why), "m4 a blocked site says why: reason '%s', said '%s'" % [why, ov.result_text])
	n.rebuild_lock_until = lock
	n = _armed_site(mm)
	var n2 := _free_site(mm, n)
	if n2 == null:
		_expect(false, "m8 no second free site")
	else:
		var pos2 := n2.global_position
		n2.global_position = n.global_position + Vector2(12.0 / mm.k, 0.0)
		n.rebuild_lock_until = world.time + 60.0
		var why8 := world.command.turret_blocker(team, n.node_id, "pd")
		_mm_press(mm, n, Vector2(4.0, 0.0))
		_expect(_says(why8), "m8 never another site than the one clicked: orders %d, said '%s'" % [_filed(), ov.result_text])
		n.rebuild_lock_until = lock
		n2.global_position = pos2
	n = _armed_site(mm)
	(world.teams[team] as TeamState).treasury = 0.0
	var words := OrderChecks.price(world.teams[team], float(TurretData.TURRETS["pd"]["cost"]))
	_mm_press(mm, n, Vector2(5.0, 0.0))
	_expect(words != "" and _filed() == 0 and ov.result_text.contains(words), "m9 too poor says so: '%s', said '%s'" % [words, ov.result_text])
	n = _armed_site(mm)
	if not mm.has_method("lit_site"):
		_expect(false, "m5 the minimap has no lit_site()")
	else:
		var near: Variant = await _lit(mm, n, 8.0)
		var off: Variant = await _lit(mm, n, 10.0)
		n.rebuild_lock_until = world.time + 60.0
		var blocked: Variant = await _lit(mm, n, 8.0)
		n.rebuild_lock_until = lock
		_expect(near == n and off == null and blocked == null, "m5 the site lights: 8 px %s, 10 px %s, blocked %s" % [str(near), str(off), str(blocked)])
	if not ov.has_method("preview_hidden"):
		_expect(false, "m6 the overlay has no preview_hidden()")
	else:
		await _mouse_to(mm.get_global_rect().get_center())
		var over_map: bool = ov.call("preview_hidden")
		await _mouse_to(Vector2(400.0, 300.0))
		var over_world: bool = ov.call("preview_hidden")
		_expect(over_map and not over_world, "m6 the preview hides over the minimap: %s, over the world %s" % [over_map, over_world])
	await _mouse_to(Vector2(400.0, 300.0))
	n = _armed_site(mm)
	ov.apply_at(n.global_position + Vector2(14.0 / world.camera.zoom.x + 260.0, 0.0))
	var far := _filed()
	ov.apply_at(n.global_position)
	_expect(far == 0 and _one_turret(n), "m7 the world view's click is as before: far %d, on it %d" % [far, _filed()])
	ov.disarm()
	ov.say("", true)
	print("uifix1_check REACHED m: site %s, size %d, orders up to id %d" % [str(n.node_name), Game.minimap_pct, world.orders.next_id])
## Lay out `n` tags in a panel `w` wide.
func _lay_tags(w: float, n: int) -> void:
	var sel := view.sel
	sel.size = Vector2(w, 112.0)
	for i in SelectionPanel.POOL: sel._tag_ids[i] = [i + 1] if i < n else []
	sel._place_tags()
## "" when 1 to 24 tags all fit a panel `w` wide, small from `big_up_to` + 1 on; else the first fault.
func _tags_fit(w: float, big_up_to: int) -> String:
	var sel := view.sel
	for n in range(1, 25):
		_lay_tags(w, n)
		var rects: Array[Rect2] = []
		for i in n:
			var t: SelectionTag = sel._tags[i]
			var r := Rect2(t.position, t.size)
			if not Rect2(Vector2.ZERO, sel.size).encloses(r): return "n %d tag %d at %s outside" % [n, i, str(r)]
			for other: Rect2 in rects:
				if r.intersects(other): return "n %d tag %d overlaps" % [n, i]
			rects.append(r)
			if t.compact != (n > big_up_to): return "n %d compact %s" % [n, t.compact]
			for pip: ColorRect in t._pips:
				if not Rect2(Vector2.ZERO, t.size).encloses(Rect2(pip.position, pip.size)): return "n %d tag %d pip outside" % [n, i]
	return ""
## The selection tags stay inside the panel.
func _group_s() -> void:
	var sel := view.sel
	for row: Array in [["s1", 630.0, 10], ["s2", 612.0, 10], ["s3", 260.0, 4]]:
		var bad := _tags_fit(row[1], row[2])
		_expect(bad == "", "%s tags in %d px: %s" % [str(row[0]), int(row[1]), bad])
	var ok4 := true
	for n: int in [5, 10]:
		_lay_tags(630.0, n)
		for i in n: ok4 = ok4 and sel._tags[i].size == Vector2(102.0, 38.0)
	_expect(ok4, "s4 5 and 10 tags are big at 630")
	var bad5 := ""
	var widths: Array = []
	for row: Array in [[630.0, 13, 3], [260.0, 13, 3], [260.0, 24, 0]]:
		var n: int = row[1]
		_lay_tags(row[0], n)
		widths.append(sel._tags[0].size.x)
		for i in n:
			var t: SelectionTag = sel._tags[i]
			t.show_data({"text": "Ftr idle", "tiny": "Ftr", "ships": 3, "pips": 3, "hull": 1.0, "on": false, "badge": "F1", "tip": "tag %d" % i})
			var badge := Rect2(t._badge.position, t._badge.size)
			var shown := 0
			var met := false
			for pip: ColorRect in t._pips:
				shown += int(pip.visible)
				met = met or (pip.visible and Rect2(pip.position, pip.size).intersects(badge))
			if met or shown != int(row[2]):
				bad5 = "n %d width %d: %d pips show, meets the badge %s" % [n, int(t.size.x), shown, met]
	_expect(bad5 == "", "s5 grouped tags: %s" % bad5)
	sel._sig = ""
	view.layout(view.get_viewport_rect().size)
	view.refresh()
	print("uifix1_check REACHED s: tag widths %s, squadrons in the match %d" % [str(widths), world.squads.size()])
## The first fleet card's data changed in its ids, lines and tooltip only.
func _changed_data(card: ArmyCard, id: int, line: String, tip: String) -> Dictionary:
	var d: Dictionary = card.data.duplicate(true)
	d["ids"] = [id]
	d["lines"] = [line]
	d["tip"] = tip
	return d
## A fleet card's data and tooltip follow every beat.
func _group_a() -> void:
	view.overlay.clear_selection()
	await _mouse_to(Vector2(640.0, 300.0))
	view.refresh()
	await _frames(3)
	if view.army._shown.is_empty():
		for c: String in ["a1", "a2"]: _expect(false, "%s no fleet card" % c)
		return
	var card: ArmyCard = view.army._shown[0]
	card.show_data(_changed_data(card, 999, "NEW LINE", "new tip"))
	view.army._fill_detail(card)
	var ids: Variant = card.data.get("ids")
	var line: String = view.army._lines[1].text
	_expect(ids == [999] and card.tooltip_text == "new tip" and line == "NEW LINE", "a1 the card holds the new ids, tip and lines: ids %s, tip '%s', line '%s'" % [str(ids), card.tooltip_text, line])
	view.army._close()
	view.refresh()
	await _frames(3)
	card = view.army._shown[0]
	var draws: int = card.draws
	card.show_data(_changed_data(card, 998, "OTHER LINE", "other tip"))
	await _frames(2)
	_expect(card.draws == draws, "a2 new ids and lines draw nothing again (%d to %d)" % [draws, card.draws])
	print("uifix1_check REACHED a: cards %d, draws %d, tick %d" % [view.army._shown.size(), card.draws, world.tick_count])
## An order record at point `p`.
func _rec(kind: String, p: Vector2) -> Dictionary:
	return {"kind": kind, "target_kind": "point", "target": Order.point(p), "tick": 0, "settings": {}}
## A new squadron with a standing Move far away and the waiting orders `waiting` ([kind, point] each).
func _listed(waiting: Array) -> Squad:
	var s := _squad(team, 1, ground + Vector2(-2500.0, 2500.0))
	s.order = _rec(OrderKinds.MOVE, ground + Vector2(0.0, -6000.0))
	s.order_list.clear()
	for w: Array in waiting: s.order_list.append(_rec(str(w[0]), w[1]))
	return s
## The visible chip that takes off entry `n`, or null.
func _chip(n: int) -> Button:
	for i in view.sel._chips.size():
		if view.sel._chip_n[i] == n and view.sel._chips[i].visible: return view.sel._chips[i]
	return null
## A squadron with two waiting Moves, selected and shown, and its chip 1.
func _chip_setup() -> Array:
	var s := _listed([[OrderKinds.MOVE, ground], [OrderKinds.MOVE, ground + Vector2(3000.0, 0.0)]])
	_select([s])
	view.sel.refresh()
	_since = world.orders.next_id
	return [s, _chip(1)]
## Is `o` a Stop with entry `entry` whose subjects are exactly the squadrons of `list`?
func _is_stop(o: Dictionary, entry: int, list: Array) -> bool:
	if str(o.get("kind", "")) != OrderKinds.STOP or int((o.get("settings", {}) as Dictionary).get("entry", -1)) != entry: return false
	var have: Array = []
	for id: int in o.get("subjects", []): have.append(id)
	var want: Array = []
	for s: Squad in list: want.append(s.id)
	have.sort()
	want.sort()
	return have == want
## The orders of the case in words.
func _said() -> String:
	var out := PackedStringArray()
	for o: Dictionary in _orders(): out.append("%s %s %s" % [str(o["kind"]), str((o.get("settings", {}) as Dictionary).get("entry", "")), str(o.get("subjects", []))])
	return "; ".join(out)
## A chip acts on the squadron and the order it showed when it went down, or on nothing.
func _group_i() -> void:
	var a: Squad = _chip_setup()[0]
	var other := _listed([[OrderKinds.MOVE, ground], [OrderKinds.MOVE, ground]])
	_select([other])
	var c1 := _chip(1)
	if c1 != null: c1.pressed.emit()
	_expect(c1 != null and _filed() == 0, "i1 a chip of squadron %d takes nothing off %d: %s" % [a.id, other.id, _said()])
	var two := _chip_setup()
	var c2: Button = two[1]
	if c2 != null: c2.pressed.emit()
	_expect(c2 != null and _filed() == 1 and _is_stop(world.orders.last_submitted, 1, [two[0]]), "i2 the chip takes its own order off: %s" % _said())
	var later := _listed([[OrderKinds.MOVE, ground], [OrderKinds.MOVE, ground]])
	var c3: Button = _chip_setup()[1]
	await _frames(3)
	if c3 == null:
		_expect(false, "i3 no chip")
	else:
		var at := c3.get_global_rect().get_center()
		await _mouse_to(at)
		await _click(at, true)
		_select([later])
		view.sel.refresh()
		await _click(at, false)
		_expect(_filed() == 0, "i3 the selection changed under the held button: %d orders, last %s %s" % [_filed(), _last_kind(), str(world.orders.last_submitted.get("subjects", []))])
	await _mouse_to(Vector2(640.0, 300.0))
	var four := _chip_setup()
	var a4: Squad = four[0]
	var c4: Button = four[1]
	if c4 != null:
		c4.button_down.emit()
		a4.order = a4.order_list.pop_front()
		view.sel.refresh()
		c4.pressed.emit()
	_expect(c4 != null and _filed() == 1 and _is_stop(world.orders.last_submitted, 0, [a4]), "i4 the list moved up under the chip: %s" % _said())
	view.overlay.clear_selection()
	print("uifix1_check REACHED i: squadrons %d, %d, %d, orders up to id %d" % [a.id, other.id, a4.id, world.orders.next_id])
## Shift and a right click at point `p`.
func _gesture(p: Vector2) -> void:
	var ev := _button(MOUSE_BUTTON_RIGHT, true, Vector2.ZERO)
	ev.shift_pressed = true
	view.overlay._right_click_order(ev, p)
## The dot's gesture takes the same waiting order off every selected squadron that has it.
func _group_x() -> void:
	var p := ground + Vector2(0.0, -1500.0)
	var q := p + Vector2(3000.0, 0.0)
	var move := OrderKinds.MOVE
	var a := _listed([[move, p]])
	var b := _listed([[move, p]])
	var c := _listed([[move, q]])
	_select([a, b, c])
	_since = world.orders.next_id
	_gesture(p)
	var o1 := _orders()
	_expect(o1.size() == 1 and _is_stop(o1[0], 1, [a, b]), "x1 one Stop for both that have it: %s" % _said())
	for row: Array in [["x2", false], ["x4", true]]:
		var a2 := _listed([[move, p]])
		var d := _listed([[OrderKinds.HOLD, p]])
		var e := _listed([[move, q], [move, p]])
		_select([a2, e, d] if row[1] else [a2, d, e])
		_since = world.orders.next_id
		_gesture(p)
		var o2 := _orders()
		var one := false
		var two := false
		for o: Dictionary in o2:
			one = one or _is_stop(o, 1, [a2])
			two = two or _is_stop(o, 2, [e])
		_expect(o2.size() == 2 and one and two, "%s each by its own number, never another kind: %s (A %d, D %d, E %d)" % [str(row[0]), _said(), a2.id, d.id, e.id])
	var f := _listed([[move, p], [move, q]])
	var g := _listed([[move, p], [move, q]])
	_select([f, g])
	hud.panels.toggle_command_pause()
	_since = world.orders.next_id
	_gesture(p)
	_gesture(p)
	var stops := _orders().size()
	var words := _said()
	hud.panels.toggle_command_pause()
	await _ticks(3)
	var want := Order.point(q)
	var left := f.order_list.size() == 1 and g.order_list.size() == 1
	if left: left = f.order_list[0]["target"] == want and g.order_list[0]["target"] == want
	_expect(stops == 1 and left, "x5 a second gesture in the pause sends nothing: %d Stops (%s), lists %d and %d" % [stops, words, f.order_list.size(), g.order_list.size()])
	var one_only := _listed([[move, p], [move, q]])
	_select([one_only])
	_since = world.orders.next_id
	_gesture(p)
	var o3 := _orders()
	_expect(o3.size() == 1 and _is_stop(o3[0], 1, [one_only]), "x3 one selected, one Stop: %s" % _said())
	view.overlay.clear_selection()
	print("uifix1_check REACHED x: squadrons %d, %d, %d, orders up to id %d" % [a.id, f.id, one_only.id, world.orders.next_id])
## "" when the open More list shows `want` entries, whole and apart from the card's other parts; else the first fault.
func _list_fault(want: int) -> String:
	var card := view.card
	var shown: Array[Button] = []
	for e: Button in card._entries:
		if e.visible: shown.append(e)
	if shown.size() != want: return "%d entries shown" % shown.size()
	var others: Array = [card._more, card._result]
	others.append_array(card._extra)
	others.append_array(card._grid)
	others.append_array(card._tabs.values())
	var screen := Rect2(Vector2.ZERO, Vector2(WINDOW))
	for i in shown.size():
		var r := shown[i].get_global_rect()
		if absf(shown[i].size.y - 20.0) > 0.01 or shown[i].text == "": return "entry %d height %.1f text '%s'" % [i, shown[i].size.y, shown[i].text]
		if not screen.encloses(r): return "entry %d outside the window" % i
		for j in i:
			if r.intersects(shown[j].get_global_rect()): return "entries %d and %d overlap" % [j, i]
		for o: Control in others:
			if o.visible and r.intersects(o.get_global_rect()): return "entry %d at %s meets %s at %s" % [i, str(r), o.get_class(), str(o.get_global_rect())]
	return ""
## Open the More list of the Orders page in layout `preset` and return its fault for `want` entries.
func _open_more(preset: String, want: int) -> String:
	KeyMap.set_preset("home_layout", preset)
	view.card.close_list()
	view.card.relayout()
	view.card.set_page("orders")
	view.card.refresh()
	view.card.toggle_list("more")
	await _frames(2)
	return _list_fault(want)
## "" when a real click on More closes the list.
func _more_click() -> String:
	var at := view.card._more.get_global_rect().get_center()
	await _mouse_to(at)
	var over := get_viewport().gui_get_hovered_control()
	if over != view.card._more: return "the pointer on More %s is over %s" % [str(view.card._more.get_global_rect()), "nothing" if over == null else "%s %s '%s'" % [over.get_path(), over.get_global_rect(), str(over.get("text"))]]
	await _click(at, true)
	await _click(at, false)
	return "" if view.card._open == "" else "a click on More does not close the list"
## The More list is whole, in both layouts.
func _group_l() -> void:
	var over := KeyMap.overrides()
	var picks := KeyMap.choices()
	var card := view.card
	view.overlay.clear_selection()
	card.refresh()
	for row: Array in [["l1", "B", 8], ["l2", "A", 6]]:
		var bad: String = await _open_more(row[1], row[2])
		var click: String = await _more_click()
		_expect(bad == "" and click == "", "%s %d entries in layout %s: %s %s" % [str(row[0]), int(row[2]), str(row[1]), bad, click])
	for i in 4:
		CommandOrders.add(world, {"id": "ufx_%d" % (i + 1), "label": "Test order %d" % (i + 1), "hint": "test", "run": func(_t: int, _p: Vector2, _paid: float) -> void: pass})
	var bad3: String = await _open_more("B", 12)
	_expect(bad3 == "", "l3 12 entries: %s" % bad3)
	for i in 4: world.command.orders.erase("ufx_%d" % (i + 1))
	card.close_list()
	card.refresh()
	await _frames(2)
	var tabs := 0
	for t: Variant in card._tabs.values(): tabs += int((t as Button).visible)
	_expect(tabs == 3, "l4 the three tabs show with the list closed (%d)" % tabs)
	KeyMap.replace_state(over, picks)
	card.relayout()
	card.refresh()
	await _mouse_to(Vector2(640.0, 300.0))
	print("uifix1_check REACHED l: page %s, tabs %d, card at %s" % [card.page, tabs, str(card.get_global_rect())])
## A new squadron of ours beside the Admiral's ship, selected.
func _picked_squad() -> Squad:
	var s := _squad(team, 2, ground + Vector2(2500.0, 2500.0))
	_select([s])
	return s
## The fleet wheel: a still pointer gives nothing.
func _group_w() -> void:
	var wheel := hud.order_wheel
	var places := [Vector2(200.0, 300.0), Vector2(1080.0, 300.0), Vector2(640.0, 560.0)]
	_picked_squad()
	for i in 3: await _still_case("w%d" % (i + 1), wheel, KEY_X, places[i])
	await _answer_case("w4", wheel, KEY_X, places, true)
	await _dead_case("w5", wheel, KEY_X, [Vector2(640.0, 360.0)], true)
	_picked_squad()
	await _open(wheel, KEY_X, Vector2(640.0, 330.0))
	_since = world.orders.next_id
	var mid := deg_to_rad(-90.0 + 45.0)
	wheel.click_at(wheel.center + Vector2.from_angle(mid) * ((OrderWheel.DEAD_R + OrderWheel.RING_R) * 0.5))
	var filed := _filed()
	var kind := _last_kind()
	_key(KEY_X, false)
	_expect(filed >= 1 and kind == OrderKinds.MOVE, "w6 a click on Move files it (%d %s)" % [filed, kind])
	_picked_squad()
	await _mouse_to(Vector2(640.0, 300.0))
	_since = world.orders.next_id
	await _tap_case("w7")
	var s8 := _picked_squad()
	await _back_case("w8", wheel, KEY_X, Vector2(200.0, 300.0), Vector2(205.0, 300.0), true)
	print("uifix1_check REACHED w: cases so far %d, squadron %d, orders up to id %d" % [checks, s8.id, world.orders.next_id])
## The team wheel: a still pointer gives nothing.
func _group_t() -> void:
	var wheel := hud.team_wheel
	var places := [Vector2(1220.0, 300.0), Vector2(640.0, 660.0)]
	for i in 2: await _still_case("t%d" % (i + 1), wheel, KEY_T, places[i])
	await _answer_case("t3", wheel, KEY_T, places, false)
	await _dead_case("t4", wheel, KEY_T, [Vector2(640.0, 360.0), Vector2(200.0, 300.0), Vector2(1080.0, 300.0), Vector2(640.0, 560.0)], false)
	await _back_case("t5", wheel, KEY_T, Vector2(1220.0, 300.0), Vector2(1215.0, 300.0), false)
	print("uifix1_check REACHED t: cases so far %d, orders up to id %d, tick %d" % [checks, world.orders.next_id, world.tick_count])
