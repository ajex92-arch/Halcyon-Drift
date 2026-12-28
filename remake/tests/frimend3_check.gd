extends Node
## WHAT THIS IS: the check of order FRIMEND3: a key pressed right after the selection changes acts on the new page, the
## order wheel with a build row picked gives the ships of that row their first order, a person's Stop holds against the
## deputy, and three small things (the hint under a picked row, the x of a drone stack in the command pause, the word a
## paused pilot's click gets).
##
## HOW IT WORKS: the screen cases run first, on the match main.gd built, in the seat of a human Admiral with no computer
## pilots, no computer Admiral and no waves; keys and clicks go through Godot's input. Then the Stop case plays two
## matches of its own, stepped by hand: once recorded, then played back from its log, where the person's acts come from
## the file. It prints "frimend3_check: PASS <name>" or "frimend3_check: FAIL <name>: <what>", then
## "frimend3_check: <n> checks, <k> failures" and, only when k is 0, "frimend3_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-jungle --no-admiral-ai --force-hud --seed=7 --map=standard --test=frimend3_check
##
## WHO USES IT: main.gd loads it for --test=frimend3_check (it calls setup()); the lead's check list runs it.

## The scene a match is built from.
const WORLD_SCENE := "res://scenes/world/world.tscn"
## The window size the screen cases run at, and a screen point no panel covers.
const WINDOW := Vector2i(1280, 720)
const FREE := Vector2(640.0, 330.0)
## Ten seconds of the match, in ticks.
const TEN_SECONDS := 600
## How far from our mothership the squadrons of the Stop case stand, and the enemy destroyers of its alarm.
const FAR := 9500.0
const FOE_DIST := 3000.0
## A Move whose target is this near the defend point is a Move there.
const NEAR := 2000.0
## The real-time guard (milliseconds).
const TIMEOUT_MS := 420000

## The match main.gd built.
var world: World
## Its HUD and the Admiral's command view.
var hud: Hud
var view: CommandView
## How many checks were made and how many failed.
var checks := 0
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0
## True while a playback runs: the person's acts then come from its log, not from the case.
var _playing := false
## The trace of the run now on, one line a tick.
var _trace: Array = []
## The enemy destroyers that hold the alarm on (empty: no alarm).
var _foes: Array = []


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
		print("frimend3_check: FAIL timeout")
		get_tree().quit()


## Every case, then the result.
func _run() -> void:
	await get_tree().physics_frame
	if await _find_view():
		world.teams[world.human_team].admiral_docked = true
		await _frames(6)
		view.prod.set_folded(false)  # a folded panel takes no pick
		await _frames(2)
		await _case_keys()
		await _case_wheel()
		await _case_stack()
		_case_paused_pilot()
	else:
		_check("s0 the command view shows", false, "no command view")
	_cases_stop()
	print("frimend3_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("frimend3_check: 0 failures")
	get_tree().quit()


## Count one check and print its line.
func _check(case_name: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if ok:
		print("frimend3_check: PASS %s" % case_name)
	else:
		fails += 1
		print("frimend3_check: FAIL %s: %s" % [case_name, detail])


# --- the screens ---------------------------------------------------------------------

## Wait for the HUD and its command view. False when there is none.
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


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Let `n` ticks of the match pass.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Our team's build list.
func _prod() -> Production:
	return world.teams[world.human_team].production


## An empty build list, with no room still held for what was on it.
func _clear_list() -> void:
	var p := _prod()
	p.items.clear()
	p.capacity.reserved = 0
	p._cap_blocked = false


## A point of the map away from both motherships, `side` units to one side.
func _spot(side: float = 0.0) -> Vector2:
	var ms := world.mothership(world.human_team).global_position
	return (ms.lerp(Vector2(MapLayout.W, MapLayout.H) * 0.5, 0.45) + Vector2(0.0, side)).round()


## How many orders of `kind` our team has sent.
func _sent(kind: String) -> int:
	var t: Dictionary = world.orders.counters().get("t%d" % world.human_team, {})
	return int((t.get(kind, {}) as Dictionary).get("submitted", 0))


## One key down and up, through the viewport; no frame passes.
func _key_press(code: Key) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.pressed = down
		get_viewport().push_input(ev)


## A left click at viewport point `p`, two frames between the move, the press and the release.
func _click(p: Vector2) -> void:
	var at := get_viewport().get_final_transform() * p
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	Input.parse_input_event(motion)
	await _frames(2)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
		await _frames(2)


## The text of the pop-up hint ("" when none shows).
func _toast() -> String:
	return str(hud.toast_box._label.text) if hud.toast_box.visible else ""


## One line of the screens' state, for a reader of the log.
func _screen_state(where: String) -> void:
	print("frimend3_check: reached %s: docked %s, view shown %s, build panel visible %s in tree %s folded %s, pick '%s'" % [where,
			world.teams[world.human_team].admiral_docked, view.is_showing(), view.prod.visible, view.prod.is_visible_in_tree(), view.prod.folded, view.overlay.build_pick])


## M1: F1 and then H with no frame between them, from nothing selected and from a picked build row.
func _case_keys() -> void:
	var ov := view.overlay
	var team := world.human_team
	for from: String in ["nothing selected", "a picked row"]:
		# A build key of a hull not yet researched opens the research board, which hides the view.
		hud._close_others(null)
		await _frames(3)
		_clear_list()
		var sq := _spawn(world, _spot(900.0 if from == "a picked row" else -900.0))
		view.groups.set_group(1, [sq.id])
		ov.clear_selection()
		world.teams[team].treasury = 0.0
		if from == "a picked row":
			ov.pick_build(str(_prod().add_ship("fighter", 3)["id"]))
		_screen_state("m1 from " + from)
		view.refresh()
		await _frames(3)
		var page := view.card.page
		var picked := ov.build_pick
		var retreats := _sent(OrderKinds.RETREAT)
		var bought := _sent(OrderKinds.PRODUCE)
		_key_press(KEY_F1)
		var then_page := view.card.page
		_key_press(KEY_H)
		retreats = _sent(OrderKinds.RETREAT) - retreats
		bought = _sent(OrderKinds.PRODUCE) - bought
		_check("m1 F1 then H from %s: one Retreat and nothing bought" % from, ov.sel_squads == [sq.id] and retreats == 1 and bought == 0,
				"page %s with the pick '%s', after F1 %s, selection %s, Retreat %d, bought %d" % [page, picked, then_page, str(ov.sel_squads), retreats, bought])
		await _ticks(3)


## M2 and S2: the order wheel and its tap with a build row picked, and the hint under the picked row.
func _case_wheel() -> void:
	var ov := view.overlay
	var team := world.human_team
	hud._close_others(null)
	await _frames(3)
	_clear_list()
	ov.clear_selection()
	var a := _spawn(world, _spot(-1500.0))
	var b := _spawn(world, _spot(1500.0))
	for sq: Squad in [a, b]:
		world.orders.apply_now(Order.make(OrderKinds.MOVE, team, Rules.ADMIRAL_SEAT, true, {}, [sq.id], "point", Order.point(_spot(sq.id * 10.0))))
	await _ticks(3)
	var marks := [str(a.order), str(b.order)]
	world.teams[team].treasury = 0.0
	var it: Dictionary = _prod().add_ship("fighter", 3)
	ov.pick_build(str(it["id"]))
	view.refresh()
	view.sel.refresh()
	var hint := str(view.sel._hint.text)
	_check("s2 the hint under a picked row says what a right click does", view.sel._hint.visible and hint == "Right-click gives the ships you picked their first order.", "'%s'" % hint)
	var target := _spot(3000.0)
	var moves := _sent(OrderKinds.MOVE)
	var firsts := _sent(OrderKinds.FIRST_ORDER)
	var said := hud.field_command("move", target)
	var popup := _toast()
	await _ticks(3)
	var first: Dictionary = it.get("first", {})
	_check("m2 the wheel's Move with a row picked is its first order", said == "" and _sent(OrderKinds.FIRST_ORDER) == firsts + 1 and _sent(OrderKinds.MOVE) == moves
			and str(first.get("kind", "")) == OrderKinds.MOVE and [str(a.order), str(b.order)] == marks and popup.begins_with("First order: Move"),
			"answer '%s', first orders %d, Moves %d, the item's first '%s', squadrons %s, popup '%s'" % [said, _sent(OrderKinds.FIRST_ORDER) - firsts, _sent(OrderKinds.MOVE) - moves, str(first.get("kind", "")), "unchanged" if [str(a.order), str(b.order)] == marks else "changed", popup])
	var stops := _sent(OrderKinds.STOP)
	said = hud.field_command("stop", target)
	await _ticks(3)
	_check("m2 the wheel's Stop takes the first order off and stops nobody", said == "" and _sent(OrderKinds.STOP) == stops and (it.get("first", {}) as Dictionary).is_empty() and [str(a.order), str(b.order)] == marks,
			"answer '%s', Stops %d, first '%s', squadrons %s, %s" % [said, _sent(OrderKinds.STOP) - stops, str(it.get("first", {})), str(a.order.get("kind", "")), str(b.order.get("kind", ""))])
	moves = _sent(OrderKinds.MOVE)
	firsts = _sent(OrderKinds.FIRST_ORDER)
	hud.field_tap(target)
	await _ticks(3)
	first = it.get("first", {})
	_check("m2 a tap of the order key is the first order too", _sent(OrderKinds.FIRST_ORDER) == firsts + 1 and _sent(OrderKinds.MOVE) == moves and str(first.get("kind", "")) == OrderKinds.MOVE and [str(a.order), str(b.order)] == marks,
			"first orders %d, Moves %d, first '%s', popup '%s'" % [_sent(OrderKinds.FIRST_ORDER) - firsts, _sent(OrderKinds.MOVE) - moves, str(first.get("kind", "")), _toast()])
	firsts = _sent(OrderKinds.FIRST_ORDER)
	var holds := _sent(OrderKinds.HOLD)
	var retreats := _sent(OrderKinds.RETREAT)
	var hold := hud.field_command("hold", target)
	var retreat := hud.field_command("retreat", target)
	popup = _toast()
	await _ticks(3)
	_check("m2 Hold and Retreat say the ships are not built", hold == RtsSquadOrders.TEXT_NOT_BUILT and retreat == RtsSquadOrders.TEXT_NOT_BUILT and popup == RtsSquadOrders.TEXT_NOT_BUILT
			and _sent(OrderKinds.HOLD) == holds and _sent(OrderKinds.RETREAT) == retreats and _sent(OrderKinds.FIRST_ORDER) == firsts and [str(a.order), str(b.order)] == marks,
			"Hold '%s', Retreat '%s', popup '%s', Holds %d, Retreats %d" % [hold, retreat, popup, _sent(OrderKinds.HOLD) - holds, _sent(OrderKinds.RETREAT) - retreats])
	ov.clear_selection()
	view.sel.refresh()
	hint = str(view.sel._hint.text)
	_check("s2 with no row picked the hint is the old one", hint.begins_with("Click a ship or drag a box"), "'%s'" % hint)


## S3: two clicks in the command pause on the x of a stack of two drones send one Cancel, and the row says "pending".
func _case_stack() -> void:
	view.overlay.clear_selection()
	_clear_list()
	_prod().add_drone("")
	_prod().add_drone("")
	world.teams[world.human_team].treasury = 0.0
	view.prod._picked = ""
	view.prod._scroll = 0
	view.prod.filter = "all"
	view.prod.refresh()
	await _frames(2)
	hud.panels.toggle_command_pause()
	await _frames(3)
	var cancels := _sent(OrderKinds.CANCEL)
	var row: ProductionRow = view.prod._rows[0]
	var stacked: int = (view.prod._entries[0]["ids"] as Array).size()
	await _click(row._cancel.get_global_rect().get_center())
	view.prod.refresh()
	var pending := bool(row.data.get("pending", false))
	await _click(row._cancel.get_global_rect().get_center())
	cancels = _sent(OrderKinds.CANCEL) - cancels
	hud.panels.end_command_pause()
	await _ticks(3)
	_check("s3 the stack's row says pending after one click", stacked == 2 and pending, "stack of %d, pending %s" % [stacked, pending])
	_check("s3 two clicks in the pause cancel one drone", cancels == 1 and _prod().items.size() == 1, "%d Cancels, %d drones left, the x %s at %s" % [cancels, _prod().items.size(), "shown" if row._cancel.is_visible_in_tree() else "hidden", str(row._cancel.get_global_rect())])


## S1: a paused pilot's click that reaches nothing is answered, and not again at once.
func _case_paused_pilot() -> void:
	var role := world.human_role
	var paused := hud.panels.command_paused
	world.human_role = "pilot"
	hud.panels.command_paused = true
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = FREE
	hud.toast_box.visible = false
	hud._input(ev)
	var said := _toast()
	hud.toast_box.visible = false
	hud._input(ev)
	var again := _toast()
	world.human_role = role
	hud.panels.command_paused = paused
	var want := Rules.display_label("Paused: press %s to resume" % KeyMapText.key_of("pause"))
	_check("s1 a paused pilot's click says how to go on, once", said == want and again == "", "'%s', then '%s'" % [said, again])


# --- a person's Stop -----------------------------------------------------------------

## M3: the case, recorded and then played back.
func _cases_stop() -> void:
	var hold: Variant = Game.variants.get("order_hold", "")
	var dir := MatchRecorder.folder()
	DirAccess.make_dir_recursive_absolute(dir)
	var main := world
	main.set_physics_process(false)
	Game.variants["order_hold"] = "on"
	var path := dir.path_join("frimend3_m3.log")
	_playing = false
	_trace = []
	var w := _new_world()
	w.orders.open_log(path)
	var got := _stop_case(w)
	w.orders.close(w)
	_drop(w)
	for v: Array in got:
		_check(str(v[0]), bool(v[1]), str(v[2]))
	var rec := _trace
	_trace = []
	_playing = true
	Game.options["replay"] = path
	w = _new_world()
	Game.options.erase("replay")
	var again := _stop_case(w)
	_drop(w)
	_playing = false
	var d := 0
	for i in maxi(rec.size(), _trace.size()):
		if i >= rec.size() or i >= _trace.size() or rec[i] != _trace[i]:
			d = i + 1
			break
	var wrong := ""
	for v: Array in again:
		if not bool(v[1]):
			wrong += " [%s: %s]" % [v[0], v[2]]
	_check("m3 the recording of a person's Stop plays back the same, tick for tick", d == 0 and wrong == "" and not rec.is_empty(),
			"first difference at line %d of %d and %d%s" % [d, rec.size(), _trace.size(), wrong])
	Game.variants["order_hold"] = hold


## A new match in the seat of a human Admiral with no waves, stepped by the check.
func _new_world() -> World:
	seed(7)
	var w := (load(WORLD_SCENE) as PackedScene).instantiate() as World
	add_child(w)
	w.set_physics_process(false)
	Game.world = w
	w.setup("admiral")
	w.minion_director.next_wave = INF
	_foes = []
	return w


## Free a match the check built.
func _drop(w: World) -> void:
	remove_child(w)
	w.free()
	Game.world = world


## One tick of `w` with empty treasuries and the enemy destroyers held; a line of the trace.
func _step(w: World) -> void:
	for t in 2:
		w.teams[t].treasury = 0.0
	_hold_foes(w)
	Game.world = w
	w._physics_process(1.0 / 60.0)
	var dep := w.orders.deputy
	var squads := ""
	var ids: Array = w.squads.keys()
	ids.sort()
	for id: int in ids:
		var sq: Squad = w.squads[id]
		if sq.team == w.human_team:
			squads += " %d:%s/%d" % [id, str(sq.order.get("kind", "-")), int(sq.order.get("person", 0))]
	var print_of := "  " + str(OrderLog.fingerprint_pair(w)) if w.tick_count % 100 == 0 else ""
	_trace.append("%d %s %d%s%s" % [w.tick_count, dep.away, dep.absence.last_input, squads, print_of])


## `n` ticks of `w`.
func _steps(w: World, n: int) -> void:
	for i in n:
		_step(w)


## An act of the person in the Admiral's seat; a playback does nothing here, the act is in its log.
func _person(w: World, kind: String, target_kind: String, target: Variant, subjects: Array) -> String:
	if _playing:
		return ""
	return w.orders.submit(Order.make(kind, w.human_team, Rules.ADMIRAL_SEAT, true, {}, subjects, target_kind, target))


## A squadron of three fighters of ours standing at `at`.
func _spawn(w: World, at: Vector2) -> Squad:
	var it: Dictionary = w.teams[w.human_team].production.spawn_now("fighter", 3)
	var sq: Squad = w.squads.get(int(it["squad"])) as Squad
	var ships := SquadronThink.live_ships(w, sq)
	for i in ships.size():
		ships[i].global_position = at + Vector2(0.0, float(i) * 150.0)
		ships[i].velocity = Vector2.ZERO
	return sq


## Where the leading ship of `sq` is (INF with no ship).
func _lead(w: World, sq: Squad) -> Vector2:
	var ships := SquadronThink.live_ships(w, sq)
	return ships[0].global_position if not ships.is_empty() else Vector2.INF


## A new enemy destroyer.
func _destroyer(w: World) -> Ship:
	var prod: Production = w.teams[Rules.enemy_of(w.human_team)].production
	var it := prod.spawn_now("destroyer", 1)
	var sq: Squad = w.squads.get(int(it["squad"])) as Squad
	return SquadronThink.live_ships(w, sq)[0]


## Hold every enemy destroyer of the alarm at its place, whole and in our sight.
func _hold_foes(w: World) -> void:
	if _foes.is_empty():
		return
	var ms := w.mothership(w.human_team).global_position
	for i in _foes.size():
		var s := _foes[i] as Ship
		if not is_instance_valid(s) or not s.alive:
			s = _destroyer(w)
			_foes[i] = s
		s.controller = null
		s.global_position = ms + Vector2(FOE_DIST, 500.0 * float(i))
		s.velocity = Vector2.ZERO
		s.hull = s.hull_max
		s.visible_mask |= 1 << w.human_team


## A squadron the person stops (a), one with no order (b) and one whose Attack ends on its own (c); ninety silent
## seconds, the deputy's fleet layer, then an alarm at our base. Returns [[name, ok, detail], ...].
func _stop_case(w: World) -> Array:
	var team := w.human_team
	var ms := w.mothership(team).global_position
	var dep := w.orders.deputy
	var home_a := ms + Vector2(FAR, -5000.0)
	var home_b := ms + Vector2(FAR, 0.0)
	var home_c := ms + Vector2(FAR, 5000.0)
	_steps(w, 5)
	var a := _spawn(w, home_a)
	var b := _spawn(w, home_b)
	var c := _spawn(w, home_c)
	_steps(w, 2)
	var foe := _destroyer(w)
	foe.controller = null
	foe.global_position = home_c + Vector2(1500.0, 0.0)
	foe.visible_mask |= 1 << team
	var said := _person(w, OrderKinds.STOP, "none", 0, [a.id])
	said += _person(w, OrderKinds.ATTACK, "unit", foe.uid, [c.id])
	_steps(w, 2)
	w.combat.kill_silently(foe)
	_steps(w, 120)
	var marked := str(a.order.get("kind", "")) == OrderKinds.STOP and int(a.order.get("person", 0)) == 1
	var left := str(c.order.get("kind", "")) == OrderKinds.STOP and int(c.order.get("person", 0)) == 0
	var out: Array = [["m3 a person's Stop is marked as theirs, the Stop an ended Attack leaves is not", said == "" and marked and left,
			"answers '%s', the stopped one %s, after the Attack %s" % [said, str(a.order), str(c.order)]]]
	var mark := str(a.order)
	var away := false
	for i in Absence.AWAY_TICKS + 120:
		_step(w)
		if dep.away:
			away = true
			break
	var a_free := true
	var b_free := false
	var c_free := false
	if away:
		var free: Array[Squad] = (w.admiral_ai[team] as AdmiralAI).fleet.free_squads()
		a_free = free.has(a)
		b_free = free.has(b)
		c_free = free.has(c)
	_steps(w, TEN_SECONDS)
	var stays := str(a.order) == mark and _lead(w, a).distance_to(home_a) < 500.0
	out.append(["m3 the deputy away leaves the stopped squadron, and may take the others", away and not a_free and b_free and c_free and stays,
			"away %s, free: stopped %s, no order %s, ended Attack %s; the stopped one %s, %d from its place" % [away, a_free, b_free, c_free, str(a.order), int(_lead(w, a).distance_to(home_a))]])
	_foes = [_destroyer(w), _destroyer(w)]
	var ts := w.teams[team] as TeamState
	for i in 1200:
		if ts.defending(w.time):
			break
		_step(w)
	var alarm := ts.defending(w.time)
	_steps(w, TEN_SECONDS)
	stays = str(a.order) == mark and _lead(w, a).distance_to(home_a) < 500.0
	var called := str(b.order.get("kind", "")) == OrderKinds.MOVE and Vector2(b.order.get("target", Vector2i.ZERO)).distance_to(ts.defend_point) < NEAR
	out.append(["m3 the call home of a base alarm leaves it too", away and alarm and stays and called,
			"alarm %s, the stopped one %s, %d from its place; the one with no order is called home %s (%s)" % [alarm, str(a.order), int(_lead(w, a).distance_to(home_a)), called, str(b.order)]])
	return out
