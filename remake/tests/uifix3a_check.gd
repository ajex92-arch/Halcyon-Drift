extends Node
## WHAT THIS IS: the check of five small screen repairs: the mouse is held while a pilot's own pause (P) holds the match (k),
## but works on the Help and Controls pages (h) and a press held over P does nothing (c); the wing's preset keys work in Look
## around (w) and order to the place under the mouse while paused (a); no buying sound for the ship you already have (s); an
## ore node out of sight shows no tint, figure or triangle unless a drone of ours works at it (n); and the enemy's jungle node
## shows no figure without a drone of ours on it (f).
## HOW IT WORKS: it waits for the HUD and runs the cases of the seat once: the pilot's are a, c, h, k (but k6), w and s; the
## Admiral's are k6, n and f. A "click" is a real mouse event pushed into the viewport at the control's place; keys go the same way. Each
## case builds its own state and puts back what it changes. What the repairs add is looked up by name, so it also runs (and says
## FAIL) on a game without them. The node cases freeze the match and move one ship by hand.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7 --no-pilots
##   --no-jungle --no-admiral-ai --test=uifix3a_check, with --role=pilot --test-wing --record, or with --role=admiral
##   --bot=input --map=standard.
## OUTPUT: "FAIL <case> <what>" lines, "REACHED <case>" lines, last "uifix3a_check: N checks, K failures".
## WHO USES IT: main.gd loads it (--test=uifix3a_check).

## How many cases the pilot's seat makes.
const EXPECTED_PILOT := 25
## How many cases the Admiral's seat makes.
const EXPECTED_ADMIRAL := 10
## The real-time guard (milliseconds).
const TIMEOUT_MS := 300000
## The last five entries of a node's redraw key when it has no figure.
const NO_FIGURE := [-1, -1, -1, 0, 0]

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen since the HUD was ready.
var _ready_frames := 0
## True once the cases have started.
var _started := false
## The real time setup() ran at (milliseconds).
var _start_ms := 0


## main.gd calls this once, right after the World is built. Stop the minion waves and set the window size.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	get_tree().root.size = Vector2i(1280, 720)
	_start_ms = Time.get_ticks_msec()


## Guard the real time; wait for the HUD and the seat, then run the cases once.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() - _start_ms > TIMEOUT_MS:
		print("uifix3a_check: FAIL timeout")
		get_tree().quit()
		return
	if _started:
		return
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.phase != "play" or not _seat_ready():
		return
	_ready_frames += 1
	if _ready_frames < 70:
		return
	_started = true
	_run()


## Run the cases of the seat, print the count and quit.
func _run() -> void:
	print("uifix3a_check: seat %s" % world.human_role)
	hud._close_others(null)
	await _frames(3)
	var want := EXPECTED_PILOT
	if world.human_role == "admiral":
		want = EXPECTED_ADMIRAL
		await _admiral_card_case()
		await _node_cases()
	else:
		await _pause_cases()
		await _wing_cases()
		await _menu_cases()
		await _wheel_case()
		await _help_cases()
		await _aim_case()
		await _leak_case()
		await _death_cases()
		await _docked_cases()
		await _match_end_case()
	if checks != want:
		fails += 1
		print("uifix3a_check: FAIL count: %d cases ran, %d wanted" % [checks, want])
	print("uifix3a_check: %d checks, %d failures" % [checks, fails])
	get_tree().paused = false
	get_tree().quit()


## Is the seat ready: the Admiral's command view, or the pilot's flying ship?
func _seat_ready() -> bool:
	if world.human_role == "admiral":
		return hud.command_view != null
	return world.human != null and world.human.state == "flying" and world.human.ship != null


## Count one case; print a FAIL line with `what` (it starts with the case's id) when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if ok:
		print("uifix3a_check: REACHED " + what)
	else:
		fails += 1
		print("uifix3a_check: FAIL " + what)


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait `n` physics ticks.
func _ticks(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## The window point of `local` on control `c` (its middle when not given).
func _at(c: Control, local: Vector2 = Vector2.INF) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size * 0.5 if local == Vector2.INF else local)


## Move the pointer to window point `pos`.
func _motion(pos: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev, true)
	await _frames(1)


## One press (`down`) or release of mouse button `index` at window point `pos`.
func _mouse(pos: Vector2, index: MouseButton, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = index
	ev.pressed = down
	ev.factor = 1.0
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down and index == MOUSE_BUTTON_LEFT else 0
	ev.position = pos
	ev.global_position = pos
	get_viewport().push_input(ev, true)
	await _frames(1)


## A left click at window point `pos`.
func _click(pos: Vector2) -> void:
	await _motion(pos)
	await _mouse(pos, MOUSE_BUTTON_LEFT, true)
	await _mouse(pos, MOUSE_BUTTON_LEFT, false)
	await _frames(2)


## Press and let go of keyboard key `code` through the game's input path.
func _key(code: Key, shift: bool = false) -> void:
	for down: bool in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = code
		ev.keycode = code
		ev.shift_pressed = shift
		ev.pressed = down
		get_viewport().push_input(ev)
		await _frames(1)
	await _frames(1)


## The button under `root` that shows and reads `text`, or null.
func _button(root: Node, text: String) -> Button:
	for c in root.find_children("*", "Button", true, false):
		if (c as Button).text == text and (c as Button).is_visible_in_tree():
			return c as Button
	return null


## The window point of the readout's button for energy action `action`.
func _energy_at(action: String) -> Vector2:
	var i: int = ShipStatus.ROUTE_ACTIONS.find(action)
	return _at(hud.status, Vector2(140.0 + 70.75 * i + 33.0, 67.0))


## Is the Hangar open?
func _hangar_open() -> bool:
	return hud.hangar != null and hud.hangar.visible


## k5 (no pause), k1 and k2: in flight.
func _pause_cases() -> void:
	var ship: Ship = world.human.ship
	var lead := Squads.lead_record(world, world.human.team, world.human.slot)
	if lead == null or not Squads.wing_alive(world, lead.wing_id):
		print("uifix3a_check: FAIL setup: the pilot has no wing")
	ship.energy.mode = Rules.ENERGY_BALANCED
	ship.energy_cd = 0.0
	await _click(_energy_at("energy_weapons"))
	await _ticks(4)
	_expect(ship.energy.mode == Rules.ENERGY_WEAPONS, "k5 no pause: an energy button works (mode %d)" % ship.energy.mode)
	ship.energy.mode = Rules.ENERGY_BALANCED
	ship.energy_cd = 0.0
	# k1: P, an energy button and a kit slot, P: nothing changed. The ship is hurt, so a kit has work.
	world.human.inventory[0] = {"id": Items.KIT["id"], "count": 3}
	if ship.by_function:
		ship.armour.a_hp[0] = 0
	else:
		ship.hull = ship.hull_max * 0.5
	await _frames(20)
	await _key(KEY_P)
	await _click(_energy_at("energy_weapons"))
	await _click(_at(hud.slots._boxes[0]))
	await _key(KEY_P)
	await _ticks(6)
	_expect(not get_tree().paused and ship.energy.mode == Rules.ENERGY_BALANCED and world.human.kit_count() == 3, "k1 in P a click changes nothing (mode %d, kits %d of 3)" % [ship.energy.mode, world.human.kit_count()])
	for d: RepairDrone in ship.kit_drones:
		if is_instance_valid(d) and d.alive:
			world.combat.kill_silently(d)
	if ship.by_function:
		ship.armour.a_hp[0] = ship.armour.a_max[0]
	ship.hull = ship.hull_max
	ship.energy.mode = Rules.ENERGY_BALANCED
	world.human.inventory[0] = {}
	await _ticks(40)
	# k2: P, the Wing button and the order key's mouse button.
	await _frames(20)
	await _key(KEY_P)
	var shown: bool = hud.wing_strip.button.is_visible_in_tree()
	await _click(_at(hud.wing_strip.button))
	var open: bool = hud.wing_wheel.is_open
	hud.wing_wheel.close()
	world.orders.last_submitted = {}
	var middle := Vector2(640.0, 300.0)
	await _motion(middle)
	await _mouse(middle, MOUSE_BUTTON_XBUTTON2, true)
	await _mouse(middle, MOUSE_BUTTON_XBUTTON2, false)
	var filed: Dictionary = world.orders.last_submitted
	_expect(shown and not open and filed.is_empty(), "k2 in P the Wing button and the order button do nothing (button shown %s, wheel open %s, order '%s')" % [shown, open, str(filed.get("kind", ""))])
	await _key(KEY_P)
	await _ticks(40)


## Open the pause menu and hide its card (Look around).
func _look_around() -> void:
	hud._toggle_pause_menu()
	await _frames(2)
	hud.pause_menu.look_around()
	await _frames(2)


## w: preset B's keys in Look around.
func _wing_cases() -> void:
	KeyMap.set_preset("wing_commands", "B")
	var lead := Squads.lead_record(world, world.human.team, world.human.slot)
	await _look_around()
	lead.fire_stance = 0
	lead.formation = 1
	await _key(KEY_K)
	await _key(KEY_N, true)
	var queued: int = world.orders.queue.size()
	await _key(KEY_P)
	await _ticks(12)
	lead = Squads.lead_record(world, world.human.team, world.human.slot)
	var kind := str(lead.order.get("kind"))
	_expect(not get_tree().paused and queued == 2 and kind == OrderKinds.HOLD and lead.fire_stance == 1 and lead.formation == 1, "w1 in Look around K and Shift+N are filed and carried out (queued %d, order %s, fire %d, formation %d)" % [queued, kind, lead.fire_stance, lead.formation])
	await _ticks(40)
	await _look_around()
	await _key(KEY_B)
	var hangar := _hangar_open()
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_TAB
	ev.keycode = KEY_TAB
	ev.pressed = true
	get_viewport().push_input(ev)
	await _frames(2)
	var table: bool = hud.scoreboard != null and hud.scoreboard.visible
	var up := ev.duplicate() as InputEventKey
	up.pressed = false
	get_viewport().push_input(up)
	await _frames(2)
	_expect(not hangar and not table, "w3 in Look around B opens no Hangar and Tab shows no table (hangar %s, table %s)" % [hangar, table])
	if hangar:
		hud._close_others(null)
		await _frames(2)
	if get_tree().paused:
		await _key(KEY_P)
	await _ticks(40)
	hud._toggle_pause_menu()
	await _frames(2)
	world.orders.last_submitted = {}
	await _key(KEY_K)
	_expect(hud.pause_menu.visible and world.orders.last_submitted.is_empty() and world.orders.queue.is_empty(), "w2 with the menu's card up K files nothing (%d queued)" % world.orders.queue.size())
	hud._toggle_pause_menu()
	KeyMap.set_preset("wing_commands", "A")
	await _ticks(10)


## Open Help with H, click the page button number `tab` and tell whether that page shows; H closes it again.
func _help_tab_works(tab: int) -> bool:
	await _key(KEY_H)
	var help: HelpPanel = hud.help
	help._show("The match")
	await _frames(2)
	var b: Button = help._tabs[tab]
	await _click(_at(b))
	var ok: bool = str(help._page) == b.text
	await _key(KEY_H)
	return ok


## k7, k11, k8 and k9: what stays open to the mouse.
func _menu_cases() -> void:
	# k7: P, Esc: the pause menu takes the pause over; its buttons take the mouse.
	await _key(KEY_P)
	await _key(KEY_ESCAPE)
	var resume := _button(hud.pause_menu, "Resume")
	if resume != null:
		await _click(_at(resume))
	var ran := not get_tree().paused
	if not ran:
		hud._toggle_pause_menu()
	await _ticks(5)
	await _key(KEY_P)
	await _key(KEY_ESCAPE)
	var look := _button(hud.pause_menu, "Look around")
	if look != null:
		await _click(_at(look))
	var looked: bool = hud.pause_menu.looking
	if not looked:
		hud.pause_menu.look_around()
	await _frames(20)
	await _click(_at(hud.seat_bar.buttons["menu"]))
	var back: bool = hud.pause_menu.visible and not hud.pause_menu.looking
	_expect(ran and looked and back, "k7 from the menu the mouse resumes, looks around and comes back (%s %s %s)" % [ran, looked, back])
	hud._toggle_pause_menu()
	await _ticks(5)
	# k11: a click in the note box.
	await _key(KEY_P)
	await _key(KEY_F9)
	var got := [0]
	var seen := func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			got[0] += 1
	var box: Node = hud.note_box
	var line: LineEdit = box._line
	line.gui_input.connect(seen)
	await _frames(3)
	await _click(_at(line))
	line.gui_input.disconnect(seen)
	_expect(box.is_open() and int(got[0]) == 1, "k11 in P a click reaches the note box (%d)" % int(got[0]))
	box.cancel()
	await _frames(2)
	await _key(KEY_P)
	await _ticks(5)
	# k8: a spectator's pause holds no mouse.
	world.human_role = "spectator"
	await _key(KEY_P)
	var spec := await _help_tab_works(1)
	await _key(KEY_P)
	world.human_role = "pilot"
	_expect(spec, "k8 a spectator in P: a click on a Help page button works")
	await _ticks(5)
	# k9: while a recording plays the pilot, the mouse is the watcher's. (Set only while paused: no tick asks for a recording.)
	await _key(KEY_P)
	world.orders.replaying = true
	var playing: bool = world.orders.playing_back()
	var watched := await _help_tab_works(1)
	world.orders.replaying = false
	await _key(KEY_P)
	_expect(playing and watched, "k9 playing a recording, P: a click on a Help page button works (playing %s, worked %s)" % [playing, watched])
	await _ticks(5)


## k12: the wheel still zooms the paused pilot's camera.
func _wheel_case() -> void:
	await _key(KEY_P)
	var middle := Vector2(640.0, 300.0)
	await _motion(middle)
	var z0: float = world.camera.target_zoom
	await _mouse(middle, MOUSE_BUTTON_WHEEL_DOWN, true)
	await _mouse(middle, MOUSE_BUTTON_WHEEL_DOWN, false)
	var z1: float = world.camera.target_zoom
	if is_equal_approx(z0, z1):
		await _mouse(middle, MOUSE_BUTTON_WHEEL_UP, true)
		await _mouse(middle, MOUSE_BUTTON_WHEEL_UP, false)
		z1 = world.camera.target_zoom
	_expect(get_tree().paused and not is_equal_approx(z0, z1), "k12 in P the wheel zooms the camera (%.3f to %.3f)" % [z0, z1])
	await _key(KEY_P)
	await _ticks(5)


## h1 to h3: in P the Help and Controls pages take the mouse; what lies beside them stays held.
func _help_cases() -> void:
	await _key(KEY_P)
	var tabbed := await _help_tab_works(1)
	_expect(tabbed, "h1 in P a Help page button changes the page")
	hud._toggle_controls()
	await _frames(3)
	var up: bool = hud.controls != null and hud.controls.visible
	if up:
		await _click(_at(hud.controls._close))
	_expect(up and not hud.controls.visible, "h2 in P the Controls page closes with its button (shown %s)" % up)
	if hud.controls != null and hud.controls.visible:
		hud._toggle_controls()
	await _key(KEY_H)
	await _frames(3)
	var beside := _energy_at("energy_weapons")
	var off: bool = not hud.help.get_global_rect().has_point(beside)
	var got := [0]
	var seen := func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			got[0] += 1
	hud.status.gui_input.connect(seen)
	await _motion(beside)
	var over: bool = get_viewport().gui_get_hovered_control() == hud.status
	await _mouse(beside, MOUSE_BUTTON_LEFT, true)
	await _mouse(beside, MOUSE_BUTTON_LEFT, false)
	hud.status.gui_input.disconnect(seen)
	_expect(over and off and int(got[0]) == 0, "h3 with Help open in P a press beside the page is held (over the readout %s, off the page %s, got %d)" % [over, off, int(got[0])])
	await _key(KEY_H)
	await _key(KEY_P)
	await _ticks(10)


## a1: paused, a preset key orders to the place under the mouse, not to where the reticle stood.
func _aim_case() -> void:
	KeyMap.set_preset("wing_commands", "B")
	var foe := world.mothership(Rules.enemy_of(world.human.team))
	var mouse_was: Variant = world.test_mouse
	# The key picks only an enemy the team can see: the enemy mothership counts as seen for this case.
	var seen_was: int = foe.visible_mask
	foe.visible_mask |= 1 << world.human.team
	await _key(KEY_P)
	world.test_mouse = foe.global_position
	world.orders.last_submitted = {}
	await _key(KEY_I)
	var filed: Dictionary = world.orders.last_submitted
	var kind := str(filed.get("kind", ""))
	_expect(kind == OrderKinds.ATTACK and int(filed.get("target", 0)) == foe.uid, "a1 in P the I key orders the attack under the mouse (order '%s')" % kind)
	world.orders.queue.clear()
	world.test_mouse = mouse_was
	foe.visible_mask = seen_was
	await _key(KEY_P)
	KeyMap.set_preset("wing_commands", "A")
	await _ticks(10)


## c1: a press on a kit slot or an energy button, held while P comes, does nothing when it is let go. c2: the watcher of a
## recording is not held by that.
func _leak_case() -> void:
	var ship: Ship = world.human.ship
	world.human.inventory[0] = {"id": Items.KIT["id"], "count": 3}
	if ship.by_function:
		ship.armour.a_hp[0] = 0
	else:
		ship.hull = ship.hull_max * 0.5
	ship.energy.mode = Rules.ENERGY_BALANCED
	ship.energy_cd = 0.0
	await _frames(20)
	for at: Vector2 in [_at(hud.slots._boxes[0]), _energy_at("energy_weapons")]:
		await _motion(at)
		await _mouse(at, MOUSE_BUTTON_LEFT, true)
		await _key(KEY_P)
		await _mouse(at, MOUSE_BUTTON_LEFT, false)
		await _key(KEY_P)
		await _ticks(6)
	_expect(not get_tree().paused and ship.energy.mode == Rules.ENERGY_BALANCED and world.human.kit_count() == 3, "c1 a press held over P does nothing (mode %d, kits %d of 3)" % [ship.energy.mode, world.human.kit_count()])
	for d: RepairDrone in ship.kit_drones:
		if is_instance_valid(d) and d.alive:
			world.combat.kill_silently(d)
	if ship.by_function:
		ship.armour.a_hp[0] = ship.armour.a_max[0]
	ship.hull = ship.hull_max
	ship.energy.mode = Rules.ENERGY_BALANCED
	world.human.inventory[0] = {}
	await _ticks(40)
	await _key(KEY_P)
	world.orders.replaying = true
	hud.router.click("help")
	await _frames(3)
	var opened: bool = hud.help != null and hud.help.visible
	hud._close_others(null)
	world.orders.replaying = false
	await _key(KEY_P)
	_expect(opened, "c2 playing a recording, P: the watcher's click() still works")
	await _ticks(10)


## k3 and k5: the death card's Shop button, in P and running.
func _death_cases() -> void:
	world.combat.kill(world.human.ship, DamageInfo.new())
	await _frames(60)
	await _key(KEY_P)
	var card_up: bool = hud.death_card.visible
	var shop: Button = hud.death_card._shop
	await _click(_at(shop))
	var opened := _hangar_open()
	_expect(card_up and not opened, "k3 dead, in P the Shop button opens no Hangar (card %s, hangar %s)" % [card_up, opened])
	hud._close_others(null)
	await _key(KEY_P)
	await _frames(5)
	await _click(_at(shop))
	var live := _hangar_open()
	_expect(live, "k5 dead, no pause: the Shop button opens the Hangar")
	hud._close_others(null)


## How many buy_hull lines the recording holds now.
func _buy_lines() -> int:
	world.orders.log.flush()
	var n := 0
	for line in FileAccess.get_file_as_string(world.orders.log.path).split("\n"):
		if line.begins_with("b ") and line.contains(" buy_hull "):
			n += 1
	return n


## k4 and s: docked.
func _docked_cases() -> void:
	for i in 3600:
		if world.human.state == "docked":
			break
		await get_tree().physics_frame
	await _frames(5)
	hud._close_others(null)
	var p: PilotProfile = world.human
	p.credits = 100000.0
	# The death lost the hull: buy one again, so that there is an own hull to keep.
	if p.hull_id == "":
		HumanCmd.run(world, "buy_hull", ["fighter"])
		p.credits = 100000.0
	var own := p.hull_id
	var other := "scout" if own != "scout" else "fighter"
	await _key(KEY_P)
	await _key(KEY_B)
	await _frames(10)
	var up := _hangar_open()
	var card: Control = hud.hangar._cards.get("ship:" + other) if up else null
	if card != null:
		await _click(_at(card))
	_expect(card != null and p.hull_id == own, "k4 docked, in P a click on another hull's card buys nothing (hull %s, was %s)" % [p.hull_id, own])
	# h4: a Help page opened and left for the Hangar in the same pause holds nothing open.
	await _key(KEY_H)
	await _key(KEY_B)
	await _frames(10)
	card = hud.hangar._cards.get("ship:" + other) if _hangar_open() else null
	if card != null:
		await _click(_at(card))
	_expect(card != null and p.hull_id == own, "h4 docked, in P after Help a hangar card buys nothing (hull %s, was %s)" % [p.hull_id, own])
	hud._close_others(null)
	await _key(KEY_P)
	await _ticks(5)
	# s: the buying sound and the recording's line. buy() is the card's handler.
	hud._open_hangar()
	await _frames(3)
	var cues := [0]
	var said := [""]
	var on_cue := func(cue: String, _pos: Vector2) -> void:
		if cue == "buy":
			cues[0] += 1
	var on_toast := func(text: String) -> void: said[0] = text
	Events.cue.connect(on_cue)
	Events.toast.connect(on_toast)
	var logged: bool = world.orders.log != null
	var had := _buy_lines() if logged else 0
	own = p.hull_id
	HangarShips.buy(hud.hangar, own)
	var wrote := (_buy_lines() - had) if logged else -1
	_expect(int(cues[0]) == 0 and wrote == 1 and p.hull_id == own, "s1 the own hull: no buy sound and one line written (sounds %d, lines %d)" % [int(cues[0]), wrote])
	other = "scout" if own != "scout" else "fighter"
	cues[0] = 0
	p.credits = 100000.0
	had = _buy_lines() if logged else 0
	HangarShips.buy(hud.hangar, other)
	wrote = (_buy_lines() - had) if logged else -1
	_expect(int(cues[0]) == 1 and wrote == 1 and p.hull_id == other, "s2 another hull: one sound, one line, the hull changes (sounds %d, lines %d, hull %s)" % [int(cues[0]), wrote, p.hull_id])
	cues[0] = 0
	said[0] = ""
	p.credits = 0.0
	HangarShips.buy(hud.hangar, "battlecruiser")
	_expect(int(cues[0]) == 0 and str(said[0]) != "" and p.hull_id == other, "s3 a refusal toasts and plays no buy sound (sounds %d, said '%s')" % [int(cues[0]), said[0]])
	Events.cue.disconnect(on_cue)
	Events.toast.disconnect(on_toast)
	hud._close_others(null)


## k10: the match ends during P: the end screen's buttons take the mouse. (The press only: the release is let go elsewhere.)
func _match_end_case() -> void:
	await _key(KEY_P)
	hud._on_match_over(world.human.team, "check")
	await _frames(20)
	var b := hud.end_screen.find_child("NewMatch", true, false) as Button
	var downs := [0]
	b.button_down.connect(func() -> void: downs[0] += 1)
	var at := _at(b)
	await _motion(at)
	await _mouse(at, MOUSE_BUTTON_LEFT, true)
	var away := Vector2(8.0, 8.0)
	await _motion(away)
	await _mouse(away, MOUSE_BUTTON_LEFT, false)
	_expect(int(downs[0]) == 1, "k10 the match ended in P: the end screen's button takes the click (%d)" % int(downs[0]))


## k6: the Admiral in P: a click on a card cell reaches it.
func _admiral_card_case() -> void:
	await _key(KEY_P)
	await _frames(5)
	var cell: Button = null
	for c: Button in hud.command_view.card._grid:
		if c.is_visible_in_tree() and not c.disabled:
			cell = c
			break
	var pressed := [0]
	if cell != null:
		var note := func() -> void: pressed[0] += 1
		cell.pressed.connect(note)
		await _click(_at(cell))
		cell.pressed.disconnect(note)
	_expect(get_tree().paused and cell != null and int(pressed[0]) == 1, "k6 the Admiral in P: a click on a card cell works (cell %s, pressed %d)" % [cell != null, int(pressed[0])])
	await _key(KEY_P)
	await _ticks(5)


## The first node of kind `kind` with ore that `ok` accepts, or null.
func _node_of(kind: String, ok: Callable) -> ResourceNode:
	for n: ResourceNode in world.nodes:
		if n.node_kind == kind and n.ore.size() > 0 and bool(ok.call(n)):
			return n
	return null


## Put ship `s` at `at` and work the team's sight out again.
func _stand(s: Ship, at: Vector2) -> void:
	s.global_position = at
	world.vision.update_team(s.team, world._viewers(s.team))


## Point the camera at node `n` and have it drawn again.
func _show(n: ResourceNode) -> void:
	world.camera.global_position = n.global_position
	world.camera.zoom = Vector2.ONE
	n.queue_redraw()
	await _frames(3)


## The last five entries of node `n`'s redraw key.
func _tail(n: ResourceNode) -> Array:
	var key := n._look_key()
	return Array(key.slice(key.size() - 5))


## True when node `n`'s last drawing had no tint, no figure and no triangle.
func _nothing_drawn(n: ResourceNode) -> bool:
	var d: Variant = n.get("drawn")
	return d is Dictionary and not bool(d.get("tint")) and str(d.get("figure")) == "" and not bool(d.get("danger"))


## What shows_figure() says for `viewer` on node `n`: 1 yes, 0 no, -1 for a game without it (which shows every figure).
func _shows(n: ResourceNode, viewer: int) -> int:
	if not n.has_method("shows_figure"):
		return -1
	return 1 if bool(n.call("shows_figure", viewer)) else 0


## n and f: what a node shows, by the sight of the team.
func _node_cases() -> void:
	for i in 180:
		if world.mining_drones.any(func(d: MiningDrone) -> bool: return d.team == world.viewer_team):
			break
		await get_tree().physics_frame
	var team: int = world.viewer_team
	var fog_was: bool = Game.fog_off
	Game.fog_off = false
	world.set_physics_process(false)
	world.camera.set_process(false)
	var home := world.mothership(team).global_position
	var p := PilotProfile.new("uifix3a", team, 70 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	_stand(s, home)
	var unseen := func(n: ResourceNode) -> bool: return not world.vision.is_visible(team, n.global_position) and int(n.numbers(team, true).get("drones", 0)) == 0
	var shared := _node_of("jungle_shared", unseen)
	if shared == null or team < 0:
		print("uifix3a_check: FAIL setup: no unseen shared node (team %d)" % team)
		return
	await _show(shared)
	var tail := _tail(shared)
	_expect(tail == NO_FIGURE and _nothing_drawn(shared), "n1 out of sight: no figure, nothing drawn (key %s, drawn %s)" % [tail, shared.get("drawn")])
	_stand(s, shared.global_position + Vector2(300.0, 0.0))
	await _show(shared)
	tail = _tail(shared)
	var d: Variant = shared.get("drawn")
	var there: bool = d == null or (bool(d.get("tint")) and str(d.get("figure")) != "")
	_expect(world.vision.is_visible(team, shared.global_position) and tail != NO_FIGURE and there, "n2 a ship beside it: tint and figure (key %s, drawn %s)" % [tail, d])
	_stand(s, home)
	await _show(shared)
	tail = _tail(shared)
	_expect(tail == NO_FIGURE and _nothing_drawn(shared), "n3 the ship gone: as n1 (key %s, drawn %s)" % [tail, shared.get("drawn")])
	var was: int = int(shared.site.pilots[team])
	shared.site.pilots[team] = 1
	await _show(shared)
	tail = _tail(shared)
	_expect(tail == NO_FIGURE and _nothing_drawn(shared), "n4 a pilot counted at the site, out of sight: as n1 (key %s, drawn %s)" % [tail, shared.get("drawn")])
	shared.site.pilots[team] = was
	var nums := shared.numbers(team)
	_expect(not nums.is_empty(), "n5 the numbers of an unseen node are still there (%d entries)" % nums.size())
	var worker: MiningDrone = null
	for dr: MiningDrone in world.mining_drones:
		if dr.team == team and dr.alive:
			worker = dr
			break
	if worker != null:
		var job := worker.node_id
		var mood := worker.state
		worker.node_id = shared.node_id
		worker.state = "mine"
		await _show(shared)
		tail = _tail(shared)
		d = shared.get("drawn")
		var kept: bool = d is Dictionary and bool(d.get("tint")) and str(d.get("figure")) != ""
		_expect(not world.vision.is_visible(team, shared.global_position) and tail != NO_FIGURE and kept, "n6 a drone of ours at work there, out of sight: tint and figure (key %s, drawn %s)" % [tail, d])
		worker.node_id = job
		worker.state = mood
	# f: the enemy's jungle node, worn low so that today's drawing has a triangle too.
	var theirs := _node_of("jungle_team", func(n: ResourceNode) -> bool: return n.side >= 0 and n.side != team)
	var ours := _node_of("jungle_team", func(n: ResourceNode) -> bool: return n.side == team)
	if theirs == null or ours == null:
		print("uifix3a_check: FAIL setup: no team nodes")
		return
	var saved := theirs.ore.duplicate()
	for i in theirs.ore.size():
		theirs.ore[i] = theirs.ore_max[i] * 0.05
	for dr: MiningDrone in world.mining_drones:
		if dr.node_id == theirs.node_id and dr.team == team:
			dr.node_id = ours.node_id
	_stand(s, theirs.global_position + Vector2(300.0, 0.0))
	await _show(theirs)
	d = theirs.get("drawn")
	var bare: bool = d is Dictionary and str(d.get("figure")) == "" and not bool(d.get("danger"))
	_expect(world.vision.is_visible(team, theirs.global_position) and _shows(theirs, team) == 0 and bare, "f1 the enemy jungle node, no drone of ours: no figure, no triangle (shows %d, drawn %s)" % [_shows(theirs, team), d])
	var yes := [_shows(ours, team), _shows(shared, team), _shows(theirs, -1)]
	_expect(not yes.has(0), "f2 our jungle node, a shared node and no team: a figure (%s)" % str(yes))
	var drone: MiningDrone = null
	for dr: MiningDrone in world.mining_drones:
		if dr.team == team and dr.alive:
			drone = dr
			break
	var shown := -2
	if drone != null:
		var at := drone.node_id
		drone.node_id = theirs.node_id
		shown = _shows(theirs, team)
		drone.node_id = at
	_expect(shown == 1, "f3 a drone of ours on the enemy node: a figure (%d)" % shown)
	theirs.ore = saved
	Game.fog_off = fog_was
