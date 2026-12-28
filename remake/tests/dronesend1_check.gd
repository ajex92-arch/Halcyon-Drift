extends Node
## WHAT THIS IS: the check of sending mining drones to an ore field by mouse: the Admiral's click on the field, the drone box
## and its buttons, the release, where the box stands, a send to the field a drone works and to a dry field, what the box
## and the map may show of a field out of sight, and a recording played back.
##
## HOW IT WORKS: team 0 is made a person's team by hand; waves and computer pilots are off. It names the new things only as
## words (overlay.get("drone_node"), the node "DroneBox", its buttons), so it loads on a build without them. A click is a
## real mouse press and release pushed into the viewport. In most cases the World's ticks are held while the drones are put
## where the case needs them, and let run again so that the orders are carried out. Each case prints
## "dronesend1_check: PASS <name> (reached N)" or "dronesend1_check: FAIL <name>: <what>"; N counts what has to have
## happened for the case to mean anything, and 0 fails it. The last lines are "dronesend1_check: <n> checks, <k> failures"
## and, only when k is 0, "dronesend1_check: 0 failures". With --order-log=<file> it runs only p1's recording; with
## --replay=<file> only p1's playback, which compares its printed lines with the ones the recording wrote beside the log
## (<file>.lines).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai
##   --force-hud --seed=7 --map=standard --test=dronesend1_check
##
## WHO USES IT: main.gd loads it for --test=dronesend1_check.

## The window size the screen cases run at.
const WINDOW := Vector2i(1280, 720)
## A screen point no panel covers.
const FREE := Vector2(640.0, 330.0)
## The real-time guard (milliseconds).
const TIMEOUT_MS := 540000
## The names of the drone box's buttons.
const BUTTONS := ["Send1", "Send2", "Send3", "Send4", "SendAll", "Release"]

## The running match (set by setup()).
var world: World
## The HUD.
var hud: Hud
## The Admiral's command view of that HUD.
var view: CommandView
## How many checks were made.
var checks := 0
## How many of them failed.
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## Team 0's own ore fields, the fields in the middle and the other team's, in the map's order.
var ours: Array[ResourceNode] = []
## The shared ore fields.
var shared: Array[ResourceNode] = []
## The other team's ore fields.
var theirs: Array[ResourceNode] = []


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
		print("dronesend1_check: FAIL timeout")
		get_tree().quit()


## Pick the mode of this run, run it, print the total and quit.
func _run() -> void:
	await get_tree().physics_frame
	for n: ResourceNode in world.nodes:
		if n.ore.size() == 0:
			continue
		if n.node_kind != "jungle_team":
			shared.append(n)
		elif n.side == 0:
			ours.append(n)
		else:
			theirs.append(n)
	var rec: Variant = Game.opt("order-log")
	var play: Variant = Game.opt("replay")
	if rec != null:
		await _case_p1(str(rec), false)
	elif play != null:
		await _case_p1(str(play), true)
	elif not await _find_view():
		_case("c0", false, 0, "no command view")
	else:
		var fog_was := Game.fog_off
		Game.fog_off = false
		world.teams[0].admiral = "human"
		world.teams[0].admiral_docked = true
		await _ticks(30)
		await _case_c1()
		await _case_c2()
		await _case_c3()
		await _case_c4()
		await _case_c5()
		await _case_c6()
		await _case_c7()
		await _case_c9()
		await _case_c10()
		await _case_c11()
		await _case_h1_c12()
		await _case_c13()
		await _case_c14()
		await _case_c15()
		await _case_c16()
		await _case_c17()
		await _case_c18()
		await _case_c19()
		await _case_c20()
		await _case_c21()
		await _case_c22()
		await _case_s()
		await _case_c8()
		Game.fog_off = fog_was
	print("dronesend1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("dronesend1_check: 0 failures")
	get_tree().quit()


# --- helpers ----------------------------------------------------------------------

## Print one PASS or FAIL line for the case `case_name`; `reached` below 1 fails it.
func _case(case_name: String, ok: bool, reached: int, what: String, detail: String = "") -> void:
	checks += 1
	if ok and reached > 0:
		print("dronesend1_check: PASS %s (reached %d)" % [case_name, reached])
	else:
		fails += 1
		print("dronesend1_check: FAIL %s: %s (reached %d; %s)" % [case_name, what, reached, detail])


## Let `n` ticks of the World pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait until the World has taken tick `t`.
func _until(t: int) -> void:
	while world.tick_count < t:
		await get_tree().physics_frame


## Hold the World's ticks (`on`) or let them run.
func _hold(on: bool) -> void:
	world.set_physics_process(not on)


## Let the queued orders be carried out, then hold the ticks again.
func _carry_out() -> void:
	_hold(false)
	await _ticks(4)
	_hold(true)


## The living drones of team `t`, lowest id first.
func _drones(t: int = 0) -> Array[MiningDrone]:
	var out: Array[MiningDrone] = []
	for d: MiningDrone in world.mining_drones:
		if d.team == t and d.alive:
			out.append(d)
	out.sort_custom(func(a: MiningDrone, b: MiningDrone) -> bool: return a.uid < b.uid)
	return out


## Put drone `d` at `at` with these settings, standing still, with no rock chosen and no route.
func _put(d: MiningDrone, at: Vector2, assign: String, node: String, state: String = "out", cargo: float = 0.0) -> void:
	d.global_position = at
	d.velocity = Vector2.ZERO
	d.assign = assign
	d.node_id = node
	d.state = state
	d.rock = -1
	d.cargo = cargo
	d.path = PackedVector2Array()
	d.path_i = 0
	d.set_meta("idle_t", world.time)


## A point away from field `f` (and from any field's middle): `k` steps of 500 along its side.
func _away(f: ResourceNode, k: int) -> Vector2:
	return f.global_position + Vector2(900.0 + 500.0 * float(k), 0.0)


## Every drone of team 0 free, on its way to the second own field, far from field `f`.
func _free_all(f: ResourceNode) -> void:
	var list := _drones()
	for i in list.size():
		_put(list[i], _away(f, i), "", ours[1].node_id)


## A clean screen: no box, no selection, no tool, no waiting order, no squadron.
func _fresh() -> void:
	_hold(true)
	view.overlay.set("drone_node", "")
	view.overlay.clear_selection()
	view.overlay.disarm()
	view.overlay.next_mode = "replace"
	RtsSquadOrders.mass_disarm(view.overlay)
	for s: Ship in world.ships.duplicate():
		if s.profile != null and s.profile.is_crew:
			world.combat.kill_silently(s)
	for id: int in world.squads.keys():
		world.squads.erase(id)
	world.squad_changes += 1
	var p: Production = world.teams[0].production
	p.items.clear()
	p.capacity.reserved = 0
	p._cap_blocked = false
	world.orders.queue.clear()


## A squadron of one ship of ours standing still at `at`.
func _spawn(at: Vector2) -> Squad:
	var it: Dictionary = world.teams[0].production.spawn_now("fighter", 1)
	var sq: Squad = world.squads.get(int(it["squad"])) as Squad
	for s: Ship in SquadronThink.live_ships(world, sq):
		s.global_position = at
		s.velocity = Vector2.ZERO
		s.controller = null
	sq.rally = Vector2i(at)
	return sq


## The DRONE_SEND orders of team 0 still waiting, each [drone id, field id], in the order they will be carried out.
func _queued() -> Array:
	var out: Array = []
	for o: Dictionary in world.orders.queue:
		if str(o["kind"]) == OrderKinds.DRONE_SEND and int(o["team"]) == 0:
			out.append([int(o["target"]), str((o["settings"] as Dictionary)["node"])])
	return out


## The drone ids of the waiting DRONE_SEND orders.
func _queued_ids() -> Array:
	return _queued().map(func(e: Array) -> int: return int(e[0]))


## Team 0's counter `what` ("submitted", "ok" or "refused") of the orders of kind `kind`.
func _count(kind: String, what: String = "submitted") -> int:
	var t: Dictionary = world.orders.counters().get("t0", {})
	var row: Dictionary = t.get(kind, {})
	if what != "refused":
		return int(row.get(what, 0))
	var n := 0
	for v: Variant in (row.get("refused", {}) as Dictionary).values():
		n += int(v)
	return n


## The drone box, or null.
func _box() -> Control:
	return view.get_node_or_null("DroneBox") as Control


## The field whose box the overlay says is open ("" for none, and on a build without the box).
func _open_id() -> String:
	var v: Variant = view.overlay.get("drone_node")
	return "" if v == null else str(v)


## Is the box open for field `f`, showing, and inside the window?
func _box_on(f: ResourceNode) -> bool:
	var b := _box()
	if b == null or not b.is_visible_in_tree() or _open_id() != f.node_id:
		return false
	var r := b.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, b.size)
	return Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).grow(1.0).encloses(r)


## Every word the box shows.
func _words() -> String:
	var b := _box()
	if b == null or not b.is_visible_in_tree():
		return ""
	var out := PackedStringArray()
	for c: Node in b.find_children("*", "", true, false):
		if c is Label and (c as Label).is_visible_in_tree():
			out.append((c as Label).text)
		elif c is Button and (c as Button).is_visible_in_tree():
			out.append((c as Button).text)
	return "\n".join(out)


## The box's button named `button_name`, or null.
func _button_named(button_name: String) -> Button:
	var b := _box()
	return null if b == null else b.find_child(button_name, true, false) as Button


## Click the box's button `button_name`. False when the box is closed or the button is missing, hidden or greyed.
func _press(button_name: String) -> bool:
	var btn := _button_named(button_name)
	if _open_id() == "" or btn == null or not btn.is_visible_in_tree() or btn.disabled:
		return false
	_click(btn.get_global_transform_with_canvas() * (btn.size * 0.5))
	return true


## Is the box's button `button_name` there and greyed?
func _greyed(button_name: String) -> bool:
	var btn := _button_named(button_name)
	return btn != null and btn.is_visible_in_tree() and btn.disabled


## Look at field `f`, click its middle and say whether its box is open.
func _open(f: ResourceNode) -> bool:
	await _look(f.global_position)
	_click(_screen(f.global_position))
	await _frames(3)
	return _box_on(f)


## Wait for the HUD and its command view, at the window size the cases use. False when there is none.
func _find_view() -> bool:
	for i in 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null and hud.command_view.is_showing():
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null:
		return false
	view = hud.command_view
	get_tree().root.size = WINDOW
	return true


## The minimap under `n`, or null.
func _find_minimap(n: Node) -> Minimap:
	if n is Minimap:
		return n as Minimap
	for c in n.get_children():
		var got := _find_minimap(c)
		if got != null:
			return got
	return null


# --- the mouse and the keys -------------------------------------------------------------

## One motion of the pointer to the viewport point `p`.
func _motion(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## One button down or up at viewport point `p`; `twice` marks the press as a double-click's second.
func _button(p: Vector2, down: bool, index: MouseButton, shift: bool, twice: bool = false) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.double_click = twice
	ev.position = get_viewport().get_final_transform() * p
	ev.global_position = ev.position
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## A click (press and release) at viewport point `p`; no frame passes.
func _click(p: Vector2, index: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	_motion(p)
	_button(p, true, index, shift)
	_button(p, false, index, shift)


## Press Esc and let two frames pass.
func _esc() -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_ESCAPE
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	get_viewport().push_input(ev)
	await _frames(2)


## Press the key `code` (with Ctrl when `ctrl`), let it go and let two frames pass.
func _key(code: Key, ctrl: bool = false) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.ctrl_pressed = ctrl
		ev.pressed = down
		get_viewport().push_input(ev)
	await _frames(2)


## Put the camera so that world point `p` lies at viewport point `at`, or as near as the camera goes.
func _look_at(p: Vector2, at: Vector2) -> void:
	_motion(FREE)
	await _look(p - (at - get_viewport().get_visible_rect().size * 0.5) / world.camera.zoom.x)


## Leave field `f` with no rock of 20 ore or more.
func _drain(f: ResourceNode) -> void:
	for i in f.ore.size():
		f.ore[i] = 19.0


## Let the ticks run until drone `d` stands still by field `f`, keeping the field dry, then hold them. Was it there in time?
func _fly_to_wait(f: ResourceNode, d: MiningDrone) -> bool:
	var there := false
	_hold(false)
	for i in 900:
		_drain(f)
		await get_tree().physics_frame
		if d.global_position.distance_to(f.global_position) <= MapLayout.NODE_RADIUS + 100.0 and d.velocity.length() < 20.0:
			there = true
			break
	_hold(true)
	return there


## The viewport point of world point `p`.
func _screen(p: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * p


## Put the camera on world point `p` and let it settle. The pointer is put in the middle first: at the window's corner it
## would scroll the camera.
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


# --- the cases ------------------------------------------------------------------------

## c1: a click on a field with a squadron selected empties the selection and opens the box on the field.
func _case_c1() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var sq := _spawn(f.global_position + Vector2(0.0, -2600.0))
	view.overlay.set_selection([sq.id], false)
	var had := view.overlay.sel_squads.size() == 1
	await _look(f.global_position)
	_click(_screen(f.global_position))
	var emptied := view.overlay.sel_squads.is_empty()
	await _frames(3)
	_case("c1", had and emptied and _box_on(f), 1 if had else 0, "no box", "had %s emptied %s open '%s'" % [had, emptied, _open_id()])


## c2: press 2: two sends are accepted, the answer line says so, the box closes, a drone holding ore keeps it.
func _case_c2() -> void:
	_fresh()
	var f := ours[0]
	var d := _drones()
	_free_all(f)
	_put(d[0], _away(f, 0), "", ours[1].node_id, "out", 50.0)
	var before := _count(OrderKinds.DRONE_SEND, "ok")
	var pressed := await _open(f) and _press("Send2")
	var line := view.overlay.result_text
	var closed := _open_id() == ""
	await _carry_out()
	var done := _count(OrderKinds.DRONE_SEND, "ok") - before
	_case("c2", pressed and closed and done == 2 and d[0].assign == f.node_id and d[1].assign == f.node_id and d[2].assign == "" and d[0].cargo >= 50.0 and line == Rules.display_label("2 drones sent here"), done,
			"not two sends accepted", "pressed %s closed %s done %d cargo %d line '%s'" % [pressed, closed, done, int(d[0].cargo), line])


## c3: who goes for 1, 2 and All, and two free drones already at the field are taken before another field's.
func _case_c3() -> void:
	_fresh()
	var f := ours[0]
	var g := shared[0].node_id
	var d := _drones()
	_put(d[0], _away(f, 0), "", f.node_id)
	_put(d[1], _away(f, 4), "", ours[1].node_id)
	_put(d[2], _away(f, 1), g, g)
	_put(d[3], f.global_position + Vector2(700.0, 0.0), g, g, "out", d[3].capacity)
	var want := {"Send1": [d[1].uid], "Send2": [d[1].uid, d[0].uid], "SendAll": [d[1].uid, d[0].uid, d[2].uid, d[3].uid]}
	var got := {}
	var chosen := 0
	for b: String in want:
		world.orders.queue.clear()
		var pressed := await _open(f) and _press(b)
		got[b] = _queued_ids() if pressed else []
		chosen += (got[b] as Array).size()
	# The two free drones already here go before the two of another field, and the field's X does not rise.
	world.orders.queue.clear()
	_put(d[0], _away(f, 0), "", f.node_id)
	_put(d[1], _away(f, 0), "", f.node_id)
	_put(d[2], _away(f, 1), g, g)
	_put(d[3], f.global_position + Vector2(700.0, 0.0), g, g)
	var x0 := int(f.numbers(0, true).get("drones", -1))
	var here := await _open(f) and _press("Send2")
	var ids := _queued_ids()
	await _carry_out()
	var x1 := int(f.numbers(0, true).get("drones", -2))
	_case("c3", got == want and here and ids == [d[0].uid, d[1].uid] and x0 == x1, chosen, "wrong drones", "got %s want %s; here %s X %d/%d" % [got, want, ids, x0, x1])


## c4: Release with a drone that stands mining there: its order goes, its work does not; after its delivery it takes the
## field the game's own rule picks (the released field drained, so that the rule picks another).
func _case_c4() -> void:
	_fresh()
	var f := ours[0]
	var d := _drones()[0]
	_free_all(f)
	var r := f.best_rock(f.global_position)
	_put(d, f.ore_pos[r], f.node_id, f.node_id, "mine", 60.0)
	d.rock = r
	var before := _count(OrderKinds.DRONE_SEND, "ok")
	var pressed := await _open(f) and _press("Release")
	var q := _queued()
	await _carry_out()
	var done := _count(OrderKinds.DRONE_SEND, "ok") - before
	var kept := d.assign == "" and d.node_id == f.node_id and d.rock == r and d.state == "mine" and d.cargo >= 60.0
	var saved := f.ore.duplicate()
	for i in f.ore.size():
		f.ore[i] = 1.0
	d.global_position = world.drop_off_point(0, d.global_position)
	d.cargo = 100.0
	d._go_home()
	var want := world.best_node_for_drone(0, d.global_position)
	await _carry_out()
	f.ore = saved
	var picked := d.assign == "" and d.state == "out" and d.cargo == 0.0 and d.node_id == want
	_case("c4", pressed and q == [[d.uid, ""]] and done == 1 and kept and picked, done if want != f.node_id and want != "" else 0, "still assigned",
			"pressed %s queued %s kept %s picked %s assign '%s' field '%s' want '%s'" % [pressed, q, kept, picked, d.assign, d.node_id, want])


## c5: in the command pause the box counts the waiting orders: the same drone is not sent twice, and a send then a
## release ends released.
func _case_c5() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	_hold(false)
	hud.panels.toggle_command_pause()
	var p1 := await _open(f) and _press("Send1")
	var p2 := await _open(f) and _press("Send1")
	var two := _queued_ids()
	world.orders.queue.clear()
	var p3 := await _open(f) and _press("Send1")
	var p4 := await _open(f) and _press("Release")
	var q := _queued()
	hud.panels.end_command_pause()
	await _carry_out()
	var released: bool = q.size() == 2 and q[0][0] == q[1][0] and q[0][1] == f.node_id and q[1][1] == ""
	if released:
		var u: MiningDrone = world.by_uid[q[0][0]]
		released = u.assign == ""
	_case("c5", p1 and p2 and p3 and p4 and two.size() == 2 and two[0] != two[1] and released, two.size() + q.size(), "same drone twice", "pressed %s two %s then %s" % [[p1, p2, p3, p4], two, q])


## c6: with no drone every button is off; with every drone sent here the Send buttons are off and Release is on.
func _case_c6() -> void:
	_fresh()
	var f := ours[0]
	var saved := world.mining_drones.duplicate()
	world.mining_drones.clear()
	await _open(f)
	var found := 0
	var all_off := true
	for b: String in BUTTONS:
		if _button_named(b) != null:
			found += 1
		all_off = all_off and _greyed(b)
	var none_words := _words()
	world.mining_drones.append_array(saved)
	view.overlay.set("drone_node", "")
	var d := _drones()
	for i in d.size():
		_put(d[i], _away(f, i), f.node_id, f.node_id)
	await _open(f)
	var sends_off := true
	for b: String in BUTTONS.slice(0, 5):
		sends_off = sends_off and _greyed(b)
	var rel := _button_named("Release")
	var rel_on := rel != null and not rel.disabled
	var words := _words()
	_case("c6", all_off and sends_off and rel_on and none_words.contains("No mining drones") and words.contains("Every drone is already sent here"), found, "Release is off",
			"all off %s sends off %s release on %s words '%s' / '%s'" % [all_off, sends_off, rel_on, none_words.replace("\n", " | "), words.replace("\n", " | ")])


## c7: the other team's field and a held field take drones and warn; an unexplored field says nothing of turrets.
func _case_c7() -> void:
	_fresh()
	var their := theirs[0]
	var held: ResourceNode = shared[1]
	var turret: Turret = null
	for u: Variant in world.by_uid.values():
		if u is Turret and (u as Turret).alive and (u as Turret).team == 1:
			turret = u
			break
	_free_all(ours[0])
	var before := _count(OrderKinds.DRONE_SEND, "ok")
	var was_their: Variant = their.slots[0]
	var was_held: Variant = held.slots[0]
	# Unexplored, with the fog on: no turret line.
	their.slots[0] = turret
	var unexplored := not world.vision.is_explored(0, their.global_position)
	await _open(their)
	var dark := _words()
	view.overlay.set("drone_node", "")
	Game.fog_off = true
	held.slots[0] = turret
	await _open(their)
	var w1 := _words()
	var p1 := _press("Send1")
	await _open(held)
	var w2 := _words()
	var p2 := _press("Send1")
	their.slots[0] = was_their
	held.slots[0] = was_held
	Game.fog_off = false
	await _carry_out()
	var done := _count(OrderKinds.DRONE_SEND, "ok") - before
	var warned := w1.contains("The enemy's own field") and w2.contains("Enemy turrets here") and dark.contains("The enemy's own field") and not dark.contains("Enemy turrets here")
	_case("c7", p1 and p2 and done == 2 and unexplored and turret != null and warned, done, "no warning", "unexplored %s words '%s' / '%s' / '%s'" % [unexplored, dark.replace("\n", " | "), w1.replace("\n", " | "), w2.replace("\n", " | ")])


## c8: a drone of the two dies between the press and the tick: one order is carried out, one refused, no third is sent.
func _case_c8() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var sent0 := _count(OrderKinds.DRONE_SEND)
	var ok0 := _count(OrderKinds.DRONE_SEND, "ok")
	var no0 := _count(OrderKinds.DRONE_SEND, "refused")
	var pressed := await _open(f) and _press("Send2")
	var ids := _queued_ids()
	var line := view.overlay.result_text
	if not ids.is_empty():
		world.combat.kill_silently(world.by_uid[ids[0]])
	await _carry_out()
	var sent := _count(OrderKinds.DRONE_SEND) - sent0
	var done := _count(OrderKinds.DRONE_SEND, "ok") - ok0
	var refused := _count(OrderKinds.DRONE_SEND, "refused") - no0
	_case("c8", pressed and sent == 2 and done == 1 and refused == 1 and line == Rules.display_label("2 drones sent here"), done + refused, "line does not say 2", "line '%s' sent %d ok %d refused %d" % [line, sent, done, refused])


## c9: a press on the minimap or a card cell, a panel and the field leaving the screen each close the box; the press acts.
func _case_c9() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var opened := 0
	var closed := 0
	var acted := 0
	if await _open(f):
		opened += 1
		var mm := _find_minimap(hud)
		var cam0 := world.camera.global_position
		_click(mm.get_global_transform_with_canvas() * (mm.size * Vector2(0.8, 0.6)))
		closed += 1 if _open_id() == "" else 0
		await _frames(4)
		acted += 1 if world.camera.global_position.distance_to(cam0) > 300.0 else 0
	if await _open(f):
		opened += 1
		var page := "build" if view.card.page != "build" else "base"
		var tab: Button = view.card._tabs[page]
		_click(tab.get_global_transform_with_canvas() * (tab.size * 0.5))
		closed += 1 if _open_id() == "" else 0
		await _frames(3)
		acted += 1 if view.card.page == page else 0
	if await _open(f):
		opened += 1
		hud.panels.toggle_board()
		await _frames(4)
		closed += 1 if _open_id() == "" else 0
		acted += 1 if hud.board.visible else 0
		hud.panels.toggle_board()
		await _frames(4)
	if await _open(f):
		opened += 1
		Groups.centre_on(world, Vector2(MapLayout.W, MapLayout.H) - f.global_position)
		for i in 240:
			await get_tree().process_frame
			if not RtsSelect.view_rect(world).grow(MapLayout.NODE_RADIUS).has_point(f.global_position):
				break
		await _frames(3)
		closed += 1 if _open_id() == "" else 0
		acted += 1 if not RtsSelect.view_rect(world).grow(MapLayout.NODE_RADIUS).has_point(f.global_position) else 0
	_case("c9", opened == 4 and closed == 4 and acted == 4, acted, "no box to close", "opened %d closed %d acted %d" % [opened, closed, acted])


## c10: Esc takes the armed mass order or the pending Then, then the box, then the menu; over the board and in the slim
## view there is no box.
func _case_c10() -> void:
	var f := ours[0]
	var escapes := 0
	var good: Array = []
	for kind: String in ["mass", "then"]:
		_fresh()
		_free_all(f)
		var sq := _spawn(f.global_position + Vector2(0.0, -2600.0))
		await _look(f.global_position)
		if kind == "mass":
			RtsSquadOrders.mass_press(view.overlay, "retreat", Time.get_ticks_msec())
		else:
			view.overlay.next_mode = "append"
		_click(_screen(f.global_position))
		await _frames(2)
		var opened := _box_on(f)
		var armed := RtsSquadOrders.mass_armed(view.overlay) != "" or view.overlay.next_mode == "append"
		await _esc()
		escapes += 1
		var first := armed and RtsSquadOrders.mass_armed(view.overlay) == "" and view.overlay.next_mode == "replace" and _box_on(f) and not get_tree().paused
		await _esc()
		escapes += 1
		var second := opened and _open_id() == "" and not get_tree().paused
		await _esc()
		escapes += 1
		var third := get_tree().paused
		await _esc()
		if get_tree().paused:
			hud._toggle_pause_menu()
			await _frames(3)
		good.append([sq != null, opened, first, second, third])
	_fresh()
	# Over the board (the docked Admiral with it open): no box. The field is put where the board does not cover it, so
	# that the click reaches the map: it lets the selected squadron go.
	var sq2 := _spawn(f.global_position + Vector2(0.0, -2600.0))
	hud.panels.toggle_board()
	await _frames(4)
	var on_board := false
	var through := ""
	for y: float in [700.0, 40.0, 360.0, 560.0, 200.0]:
		for x: float in [30.0, 1250.0, 200.0, 1080.0, 640.0]:
			if through == "":
				await _look_at(f.global_position, Vector2(x, y))
				view.overlay.set_selection([sq2.id], false)
				_click(_screen(f.global_position))
				if view.overlay.sel_squads.is_empty():
					through = str(_screen(f.global_position).round())
					on_board = _open_id() == "" and hud.board.visible
	hud.panels.toggle_board()
	await _frames(4)
	# The slim view: flying with the view closed.
	world.teams[0].admiral_docked = false
	await _frames(4)
	await _look(f.global_position)
	_click(_screen(f.global_position))
	var slim := _open_id() == ""
	world.teams[0].admiral_docked = true
	await _frames(6)
	_case("c10", good == [[true, true, true, true, true], [true, true, true, true, true]] and on_board and slim, escapes if through != "" else 0, "no box",
			"mass and then %s board %s (clicked at '%s') slim %s" % [good, on_board, through, slim])


## c11: the box opens with both replay flags false; with either one set there is none, and a press sends nothing.
func _case_c11() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var got: Array = []
	var clicks := 0
	for flags: Array in [[true, false], [false, true], [false, false]]:
		view.overlay.set("drone_node", "")
		await _look(f.global_position)
		world.orders.replaying = flags[0]
		world.orders.replaying_ai = flags[1]
		_click(_screen(f.global_position))
		clicks += 1
		got.append(_open_id() == f.node_id)
		world.orders.replaying = false
		world.orders.replaying_ai = false
	# An open box, then one flag or the other, then a press on its button: nothing is sent.
	var pressed: Array = []
	var queued := 0
	for flags: Array in [[true, false], [false, true]]:
		world.orders.queue.clear()
		var opened := await _open(f)
		world.orders.replaying = flags[0]
		world.orders.replaying_ai = flags[1]
		pressed.append(opened and _press("Send1"))
		world.orders.replaying = false
		world.orders.replaying_ai = false
		queued += _queued().size()
		view.overlay.set("drone_node", "")
	_case("c11", got == [false, false, true] and pressed == [true, true] and queued == 0, clicks, "no box with flags false", "open %s pressed %s queued %d" % [got, pressed, queued])


## h1 and c12: out of sight, a drone going home from a field keeps its figure; a drone only on its way there shows none.
func _case_h1_c12() -> void:
	_fresh()
	var d := _drones()
	for i in d.size():
		_put(d[i], world.drop_off_point(0, Vector2.ZERO), "", "", "idle")
	_hold(false)
	await _ticks(30)
	_hold(true)
	var u: ResourceNode = null
	for n: ResourceNode in shared + ours:
		if not world.vision.is_visible(0, n.global_position) and (u == null or n.global_position.distance_to(d[0].global_position) > u.global_position.distance_to(d[0].global_position)):
			u = n
	if u == null:
		_case("h1", false, 0, "no unseen field")
		_case("c12", false, 0, "unseen field shows", "no unseen field")
		return
	# h1: it mined there and flies home.
	_put(d[0], d[0].global_position, "", u.node_id, "home", 100.0)
	var home_shows := not u.screen_numbers().is_empty()
	_case("h1", home_shows and not world.vision.is_visible(0, u.global_position), 1, "figure gone while a drone flies home", "numbers %s" % u.screen_numbers())
	# c12: it is only sent there.
	_put(d[0], d[0].global_position, "", "", "idle")
	world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": u.node_id}, [], "unit", d[0].uid))
	await _carry_out()
	var way := 1 if d[0].assign == u.node_id and d[0].state == "out" else 0
	var blank := u.screen_numbers().is_empty() and not world.vision.is_visible(0, u.global_position)
	await _open(u)
	var words := _words()
	_case("c12", blank and words.contains("not in sight"), way, "unseen field shows", "numbers %s words '%s'" % [u.screen_numbers(), words.replace("\n", " | ")])


## c13: an open box of a field in sight works nothing out for the match: the field's haul for the game's rules stays empty.
func _case_c13() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	Game.fog_off = true
	f._hauls = {}
	var opened := await _open(f)
	await _frames(5)
	var words := _words()
	var read := 1 if opened and words.contains(Rules.display_label(f.node_name)) and words.contains("/") else 0
	_case("c13", opened and f._hauls.is_empty(), read, "no box", "hauls %s words '%s'" % [f._hauls, words.replace("\n", " | ")])
	Game.fog_off = false


## c14: with every rock under 20 the box says "Running dry"; a drone sent there flies there by itself and then the box
## says "A drone waits here", and with a second one "Drones wait here".
func _case_c14() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	Game.fog_off = true
	var saved := f.ore.duplicate()
	_drain(f)
	var words: Array = []
	var arrived := 0
	await _open(f)
	words.append(_words())
	for i in 2:
		var pressed := await _open(f) and _press("Send1")
		var ids := _queued_ids()
		await _carry_out()
		if pressed and ids.size() == 1 and await _fly_to_wait(f, world.by_uid[ids[0]] as MiningDrone):
			arrived += 1
		_drain(f)
		await _open(f)
		words.append(_words())
		view.overlay.set("drone_node", "")
	f.ore = saved
	Game.fog_off = false
	var said := words.size() == 3 and words.all(func(w: String) -> bool: return w.contains("Running dry"))
	var none: bool = said and not str(words[0]).contains("waits here") and not str(words[0]).contains("wait here")
	var one: bool = said and str(words[1]).contains("A drone waits here") and not str(words[1]).contains("Drones wait here")
	var two: bool = said and str(words[2]).contains("Drones wait here")
	_case("c14", none and one and two, arrived, "no dry line", "none %s one %s two %s; %s" % [none, one, two, " / ".join(words.map(func(w: String) -> String: return w.replace("\n", " | ")))])


## c15: the box stands beside the field, clear of its edge, at the right or else at the left; its top and its buttons stay
## where they are when warning lines come; a double-click's second press in it does nothing, a plain press does.
func _case_c15() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	Game.fog_off = true
	var sides: Array = []
	var near := 0
	for x: float in [420.0, 1000.0]:
		view.overlay.set("drone_node", "")
		# 420 down the screen: under the production panel and over the minimap.
		await _look_at(f.global_position, Vector2(x, 420.0))
		var mid := _screen(f.global_position)
		near += 1 if absf(mid.x - x) < 80.0 else 0
		_click(mid)
		_motion(FREE)
		await _frames(3)
		if not _box_on(f):
			sides.append("closed")
			continue
		var r := _box().get_global_rect()
		var rad := MapLayout.NODE_RADIUS * world.camera.zoom.x
		sides.append("right" if r.position.x >= mid.x + rad + 11.0 else ("left" if r.end.x <= mid.x - rad - 11.0 else "on the field"))
	# The top and the buttons stay when the warnings come.
	view.overlay.set("drone_node", "")
	await _open(f)
	var grew := false
	var fixed := false
	var send := _button_named("Send1")
	if send != null:
		var at := send.get_global_rect().position
		var was := _box().get_global_rect()
		var saved := f.ore.duplicate()
		var losses: Dictionary = world.teams[0].drone_loss_log.duplicate(true)
		_drain(f)
		world.teams[0].note_drone_loss(f.node_id, world.time)
		await _frames(4)
		var now := _box().get_global_rect()
		grew = now.size.y > was.size.y + 10.0
		fixed = send.get_global_rect().position.distance_to(at) < 0.5 and now.position.distance_to(was.position) < 0.5 and absf(now.size.x - was.size.x) < 0.5
		f.ore = saved
		world.teams[0].drone_loss_log = losses
		await _frames(3)
	# A double-click's second press does nothing; a plain press sends.
	world.orders.queue.clear()
	var twice := -1
	var stays := false
	var plain := -1
	send = _button_named("Send1")
	if send != null and _open_id() == f.node_id:
		var p := send.get_global_transform_with_canvas() * (send.size * 0.5)
		_motion(p)
		_button(p, true, MOUSE_BUTTON_LEFT, false, true)
		_button(p, false, MOUSE_BUTTON_LEFT, false)
		twice = _queued().size()
		stays = _box_on(f)
		_click(p)
		plain = _queued().size() - twice
	world.orders.queue.clear()
	Game.fog_off = false
	_case("c15", sides == ["right", "left"] and grew and fixed and twice == 0 and stays and plain == 1, near if grew and plain == 1 else 0, "the box lies on the field or moves",
			"sides %s grew %s fixed %s double-click sent %d stays %s plain sent %d" % [sides, grew, fixed, twice, stays, plain])


## c16: wherever the field is on the screen, the box covers neither the minimap, nor the command card, nor the production
## panel. `met` counts the places where a box right beside the field's edge would have covered one.
func _case_c16() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var met := 0
	var bad: Array = []
	for spot: Vector2 in [Vector2(760.0, 560.0), Vector2(760.0, 200.0), Vector2(130.0, 400.0), Vector2(1220.0, 420.0)]:
		view.overlay.set("drone_node", "")
		await _look_at(f.global_position, spot)
		var mid := _screen(f.global_position)
		_click(mid)
		_motion(FREE)
		await _frames(3)
		if not _box_on(f):
			bad.append([spot, "closed"])
			continue
		var r := _box().get_global_rect()
		var rad := MapLayout.NODE_RADIUS * world.camera.zoom.x
		var beside := [Rect2(mid + Vector2(rad + 12.0, -80.0), r.size), Rect2(mid + Vector2(-rad - 12.0 - r.size.x, -80.0), r.size)]
		var would := false
		for c: Control in [hud.minimap, view.card, view.prod]:
			var other := c.get_global_rect()
			would = would or other.intersects(beside[0]) or other.intersects(beside[1])
			if c.is_visible_in_tree() and other.intersects(r):
				bad.append([spot, String(c.name), r, other])
		met += 1 if would else 0
	_case("c16", bad.is_empty(), met, "the box covers a panel", "covered %s" % [bad])


## c17: a person's send to the field a drone already works (flying home from it, or mining there) only gives it the order:
## it goes on as it was. The computer's send of such a drone turns it round, as before.
func _case_c17() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var d := _drones()
	var r := f.best_rock(f.global_position)
	_put(d[0], f.global_position + Vector2(900.0, 0.0), "", f.node_id, "home", 80.0)
	_put(d[1], f.ore_pos[r], "", f.node_id, "mine", 40.0)
	d[1].rock = r
	_put(d[2], f.global_position + Vector2(900.0, 200.0), "", f.node_id, "home", 80.0)
	for i in 2:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": f.node_id}, [], "unit", d[i].uid))
	world.command.send_drone(0, d[2].uid, f.node_id)
	await _carry_out()
	var home: bool = d[0].assign == f.node_id and d[0].state == "home" and d[0].cargo >= 80.0
	var mine: bool = d[1].assign == f.node_id and d[1].state == "mine" and d[1].rock == r
	var turned: bool = d[2].assign == f.node_id and d[2].state == "out"
	_case("c17", home and mine and turned, int(d[0].assign == f.node_id) + int(d[1].assign == f.node_id) + int(d[2].assign == f.node_id), "a drone turns round",
			"home %s (%s) mine %s (%s) computer's turns %s" % [home, d[0].state, mine, d[1].state, turned])


## c18: a drone a person sent to a dry field flies there, waits at its edge on the same route and mines when a rock holds
## ore again. A released one leaves. On a computer's team such a drone stays as before.
func _case_c18() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var saved := f.ore.duplicate()
	_drain(f)
	var d := _drones()[0]
	_put(d, f.global_position + Vector2(2400.0, 0.0), "", "", "idle")
	world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": f.node_id}, [], "unit", d.uid))
	await _carry_out()
	var arrived := await _fly_to_wait(f, d)
	var path := d.path.duplicate()
	_hold(false)
	for i in 120:
		_drain(f)
		await get_tree().physics_frame
	var far := d.global_position.distance_to(f.global_position)
	var waits := arrived and d.state == "out" and d.node_id == f.node_id and d.path == path and far > MapLayout.NODE_RADIUS * 0.5
	f.ore[0] = 200.0
	for i in 600:
		await get_tree().physics_frame
		if d.state == "mine":
			break
	var mines := d.state == "mine" and d.node_id == f.node_id
	var after_fill := "state %s rock %d ore %d alive %s from the rock %d" % [d.state, d.rock, int(f.ore[0]), d.alive, int(d.global_position.distance_to(f.ore_pos[0]))]
	# Released while it waits: it takes a field of its own.
	_hold(true)
	_drain(f)
	var g := _drones()[1]
	_put(g, f.global_position + Vector2(300.0, 0.0), f.node_id, f.node_id)
	# Under 80 ore in all, so that the game's own rule does not pick this field for it again.
	for i in f.ore.size():
		f.ore[i] = 1.0
	world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": ""}, [], "unit", g.uid))
	await _carry_out()
	var leaves := g.assign == "" and g.node_id != f.node_id
	# A computer's team: as before, no flight.
	world.teams[0].admiral = "ai"
	var e := _drones()[2]
	var from := f.global_position + Vector2(2400.0, 400.0)
	_put(e, from, f.node_id, f.node_id)
	_hold(false)
	for i in 60:
		_drain(f)
		await get_tree().physics_frame
	_hold(true)
	var stays := e.global_position.distance_to(from) < 5.0
	world.teams[0].admiral = "human"
	f.ore = saved
	_case("c18", waits and mines and leaves and stays, int(arrived) + int(mines), "a sent drone does not wait at the field",
			"arrived %s waits %s at %d mines %s (%s) released leaves %s computer's stays %s" % [arrived, waits, int(far), mines, after_fill, leaves, stays])


## c19: the words for one drone.
func _case_c19() -> void:
	_fresh()
	var f := ours[0]
	var saved := world.mining_drones.duplicate()
	var only := _drones()[0]
	world.mining_drones.clear()
	world.mining_drones.append(only)
	_put(only, _away(f, 0), f.node_id, f.node_id)
	var opened := await _open(f)
	var words := _words()
	var pressed := _press("Release")
	var line := view.overlay.result_text
	world.mining_drones.clear()
	world.mining_drones.append_array(saved)
	await _carry_out()
	var one := words.contains("Your drone is already sent here") and not words.contains("Every drone")
	_case("c19", opened and pressed and one and line == Rules.display_label("1 released: it finishes this trip, then chooses its own field"), int(pressed), "plural words for one",
			"words '%s' line '%s'" % [words.replace("\n", " | "), line])


## c20: a flying Admiral with the view open gets the box. M, a control group's key and an armed tool each close it.
func _case_c20() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	world.teams[0].admiral_docked = false
	world.view_open = true
	await _frames(6)
	var flying := await _open(f)
	view.overlay.set("drone_node", "")
	world.view_open = false
	world.teams[0].admiral_docked = true
	await _frames(6)
	var sq := _spawn(f.global_position + Vector2(0.0, -2600.0))
	await _frames(20)
	var got: Array = []
	var opened := await _open(f)
	await _key(KEY_M)
	got.append(opened and view.overlay.sel_squads == [sq.id] and _open_id() == "")
	view.overlay.set_selection([sq.id], false)
	await _key(KEY_F1, true)
	view.overlay.clear_selection()
	opened = await _open(f)
	await _key(KEY_F1)
	got.append(opened and view.overlay.sel_squads == [sq.id] and _open_id() == "")
	var after_group := "open %s selected %s box '%s'" % [opened, view.overlay.sel_squads, _open_id()]
	view.overlay.clear_selection()
	opened = await _open(f)
	view.overlay.arm("turret")
	await _frames(3)
	got.append(opened and view.overlay.tool == "turret" and _open_id() == "")
	view.overlay.disarm()
	_case("c20", flying and got == [true, true, true], int(flying) + got.count(true), "the box stays open, or none while flying", "flying %s; M, group, tool %s; after the group key %s" % [flying, got, after_group])


## c21: Esc in the command pause closes the box and leaves the pause as it is.
func _case_c21() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	_hold(false)
	hud.panels.toggle_command_pause()
	var opened := await _open(f)
	await _esc()
	var closed := _open_id() == "" and get_tree().paused and hud.panels.command_paused
	hud.panels.end_command_pause()
	_hold(true)
	_case("c21", opened and closed, int(opened), "Esc leaves the pause or the box", "opened %s closed %s paused %s" % [opened, closed, get_tree().paused])


## c22: a send from the box is the person's input for the Deputy's stopwatch (Absence).
func _case_c22() -> void:
	_fresh()
	var f := ours[0]
	_free_all(f)
	var clock := Absence.new(world, 0)
	var start := clock.last_input
	_hold(false)
	await _ticks(20)
	_hold(true)
	var pressed := await _open(f) and _press("Send1")
	await _carry_out()
	clock.read_orders()
	_case("c22", pressed and clock.last_why == "order" and clock.last_input > start, int(pressed), "the send does not count as input", "why '%s' tick %d after %d" % [clock.last_why, clock.last_input, start])


## s0 to s4: what stays as it was.
func _case_s() -> void:
	var f := ours[0]
	# s0: the other team's drone cannot be released.
	_fresh()
	var foe := _drones(1)[0]
	var no0 := _count(OrderKinds.DRONE_SEND, "refused")
	var msg: String = world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": ""}, [], "unit", foe.uid))
	await _carry_out()
	_case("s0", msg == OrderKinds.TEXT_VALUE, _count(OrderKinds.DRONE_SEND, "refused") - no0, "release of the other team's drone not refused", "said '%s'" % msg)
	# s1: a squadron selected, right-click on empty ground inside a field: a Move, no box.
	_fresh()
	_free_all(f)
	var sq := _spawn(f.global_position + Vector2(0.0, -2600.0))
	view.overlay.set_selection([sq.id], false)
	await _look(f.global_position)
	var m0 := _count(OrderKinds.MOVE)
	# Read after the button goes down: with a squadron selected, the next event would close a box by itself.
	var at := _screen(f.global_position + Vector2(230.0, 170.0))
	_motion(at)
	_button(at, true, MOUSE_BUTTON_RIGHT, false)
	var box1 := _open_id()
	_button(at, false, MOUSE_BUTTON_RIGHT, false)
	await _frames(3)
	var moves := _count(OrderKinds.MOVE) - m0
	_case("s1", moves == 1 and box1 == "" and _open_id() == "", moves, "a right click opens the box", "moves %d open '%s'" % [moves, box1])
	# s2: the turret tool: a turret order, no box.
	_fresh()
	_free_all(f)
	world.teams[0].treasury = 5000.0
	await _look(f.global_position)
	view.overlay.arm("turret")
	var t0 := _count(OrderKinds.TURRET)
	_click(_screen(f.global_position))
	var box2 := _open_id()
	await _frames(3)
	var turrets := _count(OrderKinds.TURRET) - t0
	view.overlay.disarm()
	_case("s2", turrets == 1 and box2 == "" and _open_id() == "", turrets, "a tool click opens the box", "turret orders %d open '%s'" % [turrets, box2])
	# s3: a squadron's dot on a field: a click selects it, a Shift click lets it go, no box.
	_fresh()
	_free_all(f)
	var on := _spawn(f.global_position)
	await _look(f.global_position)
	var dot := _screen(f.global_position)
	_click(dot)
	var box3 := _open_id()
	var picked := view.overlay.sel_squads == [on.id]
	await _frames(3)
	_click(dot, MOUSE_BUTTON_LEFT, true)
	var box4 := _open_id()
	var dropped := view.overlay.sel_squads.is_empty()
	await _frames(3)
	_case("s3", box3 == "" and box4 == "" and _open_id() == "" and picked and dropped, int(picked) + int(dropped), "a squadron's dot opens the box", "open '%s' '%s' picked %s dropped %s" % [box3, box4, picked, dropped])
	# s4: a lane turret site has no box; a left click on the minimap only moves the camera.
	_fresh()
	var site: ResourceNode = null
	for n: ResourceNode in world.nodes:
		if n.ore.size() == 0 and n.side == 0 and (ours + shared + theirs).all(func(o: ResourceNode) -> bool: return o.global_position.distance_to(n.global_position) > 800.0):
			site = n
			break
	await _look(site.global_position)
	_click(_screen(site.global_position))
	var box5 := _open_id()
	await _frames(3)
	var mm := _find_minimap(hud)
	var cam0 := world.camera.global_position
	_click(mm.get_global_transform_with_canvas() * (mm.size * Vector2(0.8, 0.6)))
	var box6 := _open_id()
	await _frames(4)
	var camera := 1 if world.camera.global_position.distance_to(cam0) > 300.0 else 0
	_case("s4", box5 == "" and box6 == "" and _open_id() == "", camera, "a lane site or the minimap opens the box", "site '%s' minimap '%s'" % [box5, box6])


# --- p1: the playback ------------------------------------------------------------------

## The line of drone `d` at tick `t`: its order, field, mood and ore, and the match's fingerprint.
func _drone_line(t: int, d: MiningDrone) -> String:
	return "t%d assign %s node %s state %s ore %d %s" % [t, d.assign, d.node_id, d.state, int(d.cargo), OrderLog.fingerprint_pair(world)]


## Put drone `d` beside its mothership on its way home with 100 ore: it delivers on the next tick.
func _deliver(d: MiningDrone) -> void:
	d.global_position = world.drop_off_point(d.team, d.global_position)
	d.cargo = 100.0
	d._go_home()


## The recording (`play` false) sends a drone to a field and releases it; the playback of its log (`play` true) gives
## nothing itself. Both set the same things by hand at the same ticks and print the same lines.
func _case_p1(path: String, play: bool) -> void:
	var lines: Array = []
	var delivered := 0
	await _until(5)
	world.teams[0].admiral = "human"
	var d := _drones()[0]
	var f := ours[1]
	await _until(10)
	if not play:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": f.node_id}, [], "unit", d.uid))
	await _until(20)
	lines.append(_drone_line(20, d))
	var sent := d.assign == f.node_id
	await _until(30)
	_deliver(d)
	await _until(40)
	delivered += 1 if d.cargo == 0.0 else 0
	lines.append(_drone_line(40, d))
	var back := d.node_id == f.node_id
	await _until(50)
	if not play:
		world.orders.submit(Order.make(OrderKinds.DRONE_SEND, 0, Rules.ADMIRAL_SEAT, true, {"node": ""}, [], "unit", d.uid))
	await _until(60)
	lines.append(_drone_line(60, d))
	var released := sent and d.assign == ""
	await _until(70)
	_deliver(d)
	await _until(80)
	delivered += 1 if d.cargo == 0.0 else 0
	lines.append(_drone_line(80, d))
	await _until(400)
	lines.append(_drone_line(400, d))
	for l: String in lines:
		print("dronesend1_check: p1 %s" % l)
	var text := "\n".join(PackedStringArray(lines))
	var ok := released and back and d.assign == ""
	if play:
		var was := FileAccess.get_file_as_string(path + ".lines")
		_case("p1", ok and was == text, delivered, "no release line" if not ok else "the playback differs", "recorded:\n%s" % was)
	else:
		var out := FileAccess.open(path + ".lines", FileAccess.WRITE)
		if out != null:
			out.store_string(text)
			out.close()
		_case("p1", ok and out != null, delivered, "no release line", "sent %s back %s released %s" % [sent, back, released])
		# Past the last printed tick, then the log's end line: the playback runs as far as it.
		await _until(440)
		world.orders.close(world)
