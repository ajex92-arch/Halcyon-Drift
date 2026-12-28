extends Node
## WHAT THIS IS: the check of the surrender vote box against the HUD's big panels. With each panel open the box must be on
## screen, above the panel, clear of the hangar's Launch button and of every panel's Close button, its Yes and No must take
## the click, and F10 and Delete must still answer. Under the pause menu the box is away and the vote's clock stands still.
## Cases b1 to b3 ask for the box's place (the top right corner with a panel open, clear of every panel, the top bar, the
## "me" panel and the pilot strip) at the first frame after each opening and closing; b4 the place with no panel; b5 clicks
## that must not fire or order; b6 (the Admiral in flight) the order wheel with the pointer on Yes and No.
## HOW IT WORKS: it waits for the HUD, opens a vote by hand, opens each panel in turn at four window sizes and reads the
## rectangles. A game that builds no vote box with a forced HUD gets one built here on layer 4, so the cases still measure.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=readfix2_check, with --role=pilot, or with --role=admiral --bot=tour.
## OUTPUT: "FAIL" lines and one "BOX" line for each panel, then "readfix2_check: N checks, K failures" (and "0 failures"
## alone). main.gd loads it.

## The window sizes the panels are opened at.
const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1366, 657), Vector2i(1920, 1080), Vector2i(2000, 745)]
## The panels, by the name _open() takes ("none" is the bare screen).
const PANELS: Array[String] = ["none", "hangar", "board", "help", "controls", "scores"]
## The corner's gap (pixels) to the top and right edges of the screen.
const CORNER := 8.0
## b4: the place of the box with no panel, as printed on the base, by "<seat>/<mode> <size>".
const NONE_PLACES := {
	"pilot/flight 1280x720": Rect2(357.5, 134.0, 565.0, 39.0), "pilot/flight 1366x657": Rect2(465.5, 134.0, 565.0, 39.0),
	"pilot/flight 1920x1080": Rect2(357.5, 134.0, 565.0, 39.0), "pilot/flight 2000x745": Rect2(683.5, 134.0, 565.0, 39.0),
	"admiral/docked 1280x720": Rect2(357.5, 124.0, 565.0, 39.0), "admiral/docked 1366x657": Rect2(465.5, 124.0, 565.0, 39.0),
	"admiral/docked 1920x1080": Rect2(357.5, 124.0, 565.0, 39.0), "admiral/docked 2000x745": Rect2(683.5, 124.0, 565.0, 39.0),
	"admiral/flight 1280x720": Rect2(357.5, 124.0, 565.0, 39.0), "admiral/flight 1366x657": Rect2(465.5, 124.0, 565.0, 39.0),
	"admiral/flight 1920x1080": Rect2(357.5, 124.0, 565.0, 39.0), "admiral/flight 2000x745": Rect2(683.5, 124.0, 565.0, 39.0),
}

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## The surrender feature of the match.
var sf: SurrenderFeature
## The vote box under test.
var prompt: SurrenderPrompt
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen so far.
var _seen := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built. Stop the minion waves.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF


## Wait for the HUD, then run every case once.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > 40000:
		print("readfix2_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or world == null or hud == null or _seen < 20 or world.phase != "play":
		return
	_started = true
	_run()


## Count one case; print it when it fails.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
		print("readfix2_check: FAIL %s %s" % [label, detail])


## Wait `n` drawn frames and as many ticks.
func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		if not get_tree().paused:
			await get_tree().physics_frame


## Every case, then the count.
func _run() -> void:
	print("readfix2_check: seat %s" % world.human_role)
	sf = world.features.get("surrender") as SurrenderFeature
	prompt = get_tree().get_first_node_in_group("surrender_prompt") as SurrenderPrompt
	_check("the match builds the vote box when the HUD is built", sf != null and prompt != null)
	if sf == null:
		_finish()
		return
	if prompt == null:
		var layer := CanvasLayer.new()
		layer.layer = 4
		prompt = SurrenderPrompt.new()
		prompt.setup(sf)
		layer.add_child(prompt)
		world.add_child(layer)
	_check("the vote box draws above the HUD's panels", prompt.get_canvas_layer_node().layer > hud.get_canvas_layer_node().layer)
	for size: Vector2i in SIZES:
		get_tree().root.size = size
		await _wait(6)
		for panel_name: String in PANELS:
			await _panel_case(panel_name, "%s %dx%d" % [panel_name, size.x, size.y])
		await _place_cases("docked" if world.human_role == "admiral" else "flight", size)
	get_tree().root.size = Vector2i(1280, 720)
	await _wait(6)
	await _click_cases("docked" if world.human_role == "admiral" else "flight")
	if world.human_role == "admiral":
		await _flying_admiral_cases()
		get_tree().root.size = Vector2i(1280, 720)
		await _wait(8)
		await _click_cases("flight")
	await _pause_case()
	_finish()


## Print the count and quit.
func _finish() -> void:
	print("readfix2_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("readfix2_check: 0 failures")
	get_tree().quit()


## Close every panel, then open `panel_name`.
func _open(panel_name: String) -> void:
	hud.panels.close_others(null)
	match panel_name:
		"hangar":
			hud._open_hangar()
		"board":
			hud._toggle_board()
		"help":
			hud._toggle_help()
		"controls":
			hud._toggle_controls()
		"scores":
			hud._show_scoreboard(true)


## Open a long vote for the human's team, with no answer yet.
func _open_vote() -> void:
	var team := world.human.team
	sf.vote_end[team] = world.time + 600.0
	sf.human_vote[team] = 0


## One panel: where the box is, what it covers, the two clicks and the two keys.
func _panel_case(panel_name: String, tag: String) -> void:
	_open(panel_name)
	_open_vote()
	await _wait(6)
	var team := world.human.team
	var box := prompt.panel.get_global_rect()
	_check("%s: the box shows" % tag, prompt.panel.is_visible_in_tree())
	_check("%s: the box is inside the window" % tag, get_viewport().get_visible_rect().encloses(box), str(box))
	var covered: Array[String] = []
	var seen: Array[String] = []
	for c: Control in [hud.hangar, hud.board, hud.help, hud.controls]:
		if c == null or not c.visible:
			continue
		for path: String in ["Col/Head/Launch", "Col/Head/Close"]:
			var b := c.get_node_or_null(path) as Control
			if b != null and b.is_visible_in_tree():
				seen.append("%s=%s" % [b.name, b.get_global_rect()])
				if box.intersects(b.get_global_rect()):
					covered.append(str(b.name))
	print("BOX %s box=%s %s" % [tag, box, " ".join(seen)])
	_check("%s: the box covers no Launch and no Close button" % tag, covered.is_empty(), " ".join(covered))
	await _click(prompt.yes_button)
	_check("%s: a click on Yes casts yes" % tag, int(sf.human_vote[team]) == 1, str(sf.human_vote))
	await _click(prompt.no_button)
	_check("%s: a click on No casts no" % tag, int(sf.human_vote[team]) == -1, str(sf.human_vote))
	_check("%s: the clicks left the panel as it was" % tag, _panel_shows(panel_name))
	sf.human_vote[team] = 0
	await _key(SurrenderFeature.YES_KEY)
	_check("%s: F10 casts yes" % tag, int(sf.human_vote[team]) == 1, str(sf.human_vote))
	await _key(SurrenderFeature.NO_KEY)
	_check("%s: Delete casts no" % tag, int(sf.human_vote[team]) == -1, str(sf.human_vote))


## Is the panel `panel_name` still the one on screen (or, for "none", is none)?
func _panel_shows(panel_name: String) -> bool:
	var panels := {"hangar": hud.hangar, "board": hud.board, "help": hud.help, "controls": hud.controls, "scores": hud.scoreboard}
	if panel_name == "none":
		return not hud._any_panel_open()
	var c: Control = panels[panel_name]
	return c != null and c.visible


## Click the middle of `b` with the mouse, through the viewport.
func _click(b: Control) -> void:
	var at := b.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	get_viewport().push_input(move, true)
	for pressed: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.position = at
		e.global_position = at
		get_viewport().push_input(e, true)
	await _wait(2)


## Press and let go of the key `code`, as the keyboard would.
func _key(code: Key) -> void:
	for pressed: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _wait(4)


## One process frame of the running tree (the call before it has then been drawn once).
func _frame() -> void:
	await get_tree().process_frame


## Close the vote.
func _close_vote() -> void:
	sf.vote_end[world.human.team] = 0.0


## What the box meets or lacks: "" when it is shown, inside the window and meets no panel, no top bar, no "me" panel and
## no pilot strip.
func _meets() -> String:
	if not prompt.panel.is_visible_in_tree():
		return "hidden"
	var box := prompt.panel.get_global_rect()
	var bad := PackedStringArray()
	if not get_viewport().get_visible_rect().encloses(box):
		bad.append("outside the window %s" % box)
	var parts := {"hangar": hud.hangar, "board": hud.board, "help": hud.help, "controls": hud.controls,
		"scores": hud.scoreboard, "top bar": hud.top_bar, "me panel": hud.me_panel, "pilot strip": hud.pilot_strip}
	for key: String in parts:
		var c := parts[key] as Control
		if c != null and c.is_visible_in_tree() and box.intersects(c.get_global_rect()):
			bad.append("%s %s with box %s" % [key, c.get_global_rect(), box])
	return ", ".join(bad)


## The box must be in the top right corner and meet nothing.
func _check_corner(tag: String) -> void:
	var box := prompt.panel.get_global_rect()
	var right := get_viewport().get_visible_rect().size.x - CORNER
	_check("%s: the box is in the top right corner" % tag, absf(box.end.x - right) < 1.0 and absf(box.position.y - CORNER) < 1.0, "%s, right edge wanted %.0f" % [box, right])
	var bad := _meets()
	_check("%s: the box meets nothing" % tag, bad == "", bad)


## The box must be at `want`, the place with no panel, and meet nothing.
func _check_middle(tag: String, want: Rect2) -> void:
	var box := prompt.panel.get_global_rect()
	_check("%s: the box is back at its place in the middle" % tag, box.position.distance_to(want.position) < 0.75 and box.size.distance_to(want.size) < 0.75, "%s, wanted %s" % [box, want])
	var bad := _meets()
	_check("%s: the box meets nothing" % tag, bad == "", bad)


## b1 to b4 for one mode ("docked" or "flight") at the size in force.
func _place_cases(mode: String, size: Vector2i) -> void:
	var seat := world.human_role
	var key := "%s/%s %dx%d" % [seat, mode, size.x, size.y]
	var panels: Array[String] = ["hangar", "board", "help", "controls", "scores"]
	# b4: the place with no panel.
	_open("none")
	_open_vote()
	await _wait(8)
	var middle := prompt.panel.get_global_rect()
	print("readfix2_check: BOX none %s box=%s" % [key, middle])
	var base: Variant = NONE_PLACES.get(key)
	_check("b4 %s: the base's place is recorded" % key, base != null, str(middle))
	if base != null:
		_check("b4 %s: with no panel the box has the base's place" % key, middle.position.distance_to((base as Rect2).position) < 0.75 and middle.size.distance_to((base as Rect2).size) < 0.75, "%s, the base %s" % [middle, base])
	for panel_name: String in panels:
		# b1: the vote first, then the panel; then the panel first, then the vote.
		for vote_first: bool in [true, false]:
			_open("none")
			_close_vote()
			await _wait(4)
			var tag := "b1 %s %s %s first" % [key, panel_name, "vote" if vote_first else "panel"]
			if vote_first:
				_open_vote()
			else:
				_open(panel_name)
			await _wait(4)
			await _frame()
			if vote_first:
				_open(panel_name)
			else:
				_open_vote()
			await _frame()
			print("readfix2_check: BOX %s box=%s" % [tag, prompt.panel.get_global_rect()])
			_check_corner(tag + " at frame one")
			await _wait(6)
			_check_corner(tag + " after 6 frames")
		# b3: closing the panel.
		_open("none")
		_open_vote()
		await _wait(6)
		var home := prompt.panel.get_global_rect()
		_open(panel_name)
		await _wait(6)
		await _frame()
		if panel_name == "scores":
			hud._show_scoreboard(false)
		else:
			hud.panels.close_others(null)
		await _frame()
		_check_middle("b3 %s %s closed at frame one" % [key, panel_name], home)
		# b2: Tab's scoreboard over the other panel, and let go again.
		if panel_name != "scores":
			_open_vote()
			_open(panel_name)
			await _wait(6)
			await _frame()
			hud._show_scoreboard(true)
			await _frame()
			_check_corner("b2 %s %s with the scoreboard at frame one" % [key, panel_name])
			await _wait(4)
			await _frame()
			hud._show_scoreboard(false)
			await _frame()
			_check_corner("b2 %s %s with Tab let go at frame one" % [key, panel_name])
	_open("none")
	_close_vote()
	await _wait(4)


## The Admiral in flight (the command view's thin strip): b1 to b4 at every size.
func _flying_admiral_cases() -> void:
	var rounds := 0
	while FleetFill.apply(world) > 0 and rounds < 6:
		rounds += 1
	_open("none")
	world.human.credits = 6000.0
	var err := world.human.buy_hull("fighter", world.teams[world.human_team])
	var ship := world.launch(world.human)
	_check("flight setup: the Admiral launched a Fighter", ship != null, err)
	await _wait(30)
	print("readfix2_check: REACHED flight: docked %s, ship %s" % [world.teams[world.human_team].admiral_docked, ship != null])
	for size: Vector2i in SIZES:
		get_tree().root.size = size
		await _wait(8)
		await _place_cases("flight", size)


## b5 with no panel and with the help open (the corner), and b6 for an Admiral in flight.
func _click_cases(mode: String) -> void:
	var team := world.human.team
	for panel_name: String in ["none", "help"]:
		for yes: bool in [true, false]:
			var tag := "b5 %s %s %s %s" % [world.human_role, mode, panel_name, "Yes" if yes else "No"]
			_open(panel_name)
			_open_vote()
			await _wait(6)
			var overlay: Variant = hud.get("overlay")
			var picked: Array = (overlay as CommandOverlay).sel_squads.duplicate() if overlay != null else []
			var last: Dictionary = world.orders.last_submitted.duplicate()
			var b := prompt.yes_button if yes else prompt.no_button
			var at := b.get_global_rect().get_center()
			world.mouse_fire = false
			var move := InputEventMouseMotion.new()
			move.position = at
			move.global_position = at
			get_viewport().push_input(move, true)
			_mouse(at, true)
			_check("%s: at mouse down the guns do not fire" % tag, not world.mouse_fire)
			await _frame()
			await _frame()
			_check("%s: with the button down the guns still do not fire" % tag, not world.mouse_fire)
			_mouse(at, false)
			await _wait(3)
			var after: Array = (overlay as CommandOverlay).sel_squads if overlay != null else []
			_check("%s: the selection is unchanged" % tag, after == picked, "%s -> %s" % [picked, after])
			_check("%s: no order was given" % tag, world.orders.last_submitted == last, str(world.orders.last_submitted))
			_check("%s: the answer is cast" % tag, int(sf.human_vote[team]) == (1 if yes else -1), str(sf.human_vote))
	_open("none")
	if world.human_role == "admiral" and mode == "flight":
		await _wheel_cases()


## A mouse button event at screen point `at`, through the viewport.
func _mouse(at: Vector2, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	e.global_position = at
	get_viewport().push_input(e, true)


## b6: the order wheel open with the pointer on Yes, then on No: the vote stays without an answer and the wheel gives the
## order of the slice under the pointer, or none outside its ring.
func _wheel_cases() -> void:
	var team := world.human.team
	var wheel := hud.order_wheel
	for yes: bool in [true, false]:
		for in_ring: bool in [true, false]:
			var tag := "b6 pointer on %s, %s the ring" % ["Yes" if yes else "No", "inside" if in_ring else "outside"]
			_open("none")
			_open_vote()
			await _wait(8)
			var b := prompt.yes_button if yes else prompt.no_button
			var at := b.get_global_rect().get_center()
			var open_pos := at + Vector2(-70.0, 70.0) if in_ring else Vector2(300.0, get_viewport().get_visible_rect().size.y)
			wheel.open_at(open_pos, world.human.ship.global_position + Vector2(0.0, -900.0))
			var move := InputEventMouseMotion.new()
			move.position = get_viewport().get_final_transform() * at
			move.global_position = move.position
			Input.parse_input_event(move)
			Input.flush_buffered_events()
			await _wait(3)
			var hit := wheel.hovered()
			_check("%s: the wheel is open" % tag, wheel.is_open)
			_check("%s: the pointer is on the box, not on the wheel" % tag, get_viewport().gui_get_hovered_control() == b, str(get_viewport().gui_get_hovered_control()))
			if in_ring:
				_check("%s: the slice under the pointer is Move here" % tag, str(hit.get("name", "")) == "move", str(hit))
			else:
				_check("%s: no slice is under the pointer" % tag, hit.is_empty(), str(hit))
			var id0 := world.orders.next_id
			wheel.close_and_apply()
			await _wait(3)
			_check("%s: the vote has no answer" % tag, int(sf.human_vote[team]) == 0, str(sf.human_vote))
			if in_ring:
				_check("%s: the wheel gave one Move order" % tag, world.orders.next_id == id0 + 1 and str(world.orders.last_submitted.get("kind", "")) == OrderKinds.MOVE, "%d -> %d, %s" % [id0, world.orders.next_id, world.orders.last_submitted.get("kind")])
			else:
				_check("%s: the wheel gave no order" % tag, world.orders.next_id == id0, "%d -> %d" % [id0, world.orders.next_id])
			_check("%s: the wheel is closed" % tag, not wheel.is_open)


## Under the pause menu the box is away, and the vote's clock does not move.
func _pause_case() -> void:
	_open("none")
	_open_vote()
	hud._toggle_pause_menu()
	await _wait(3)
	var time_was := world.time
	await _wait(30)
	_check("pause menu: the game is paused", get_tree().paused)
	_check("pause menu: the box does not lie over it", not prompt.panel.is_visible_in_tree())
	_check("pause menu: the vote's clock stands still", world.time == time_was and sf.human_vote_open(), "%f -> %f" % [time_was, world.time])
	# How to play over the menu, and Look around: the card is hidden but the pause holds, so the box stays away.
	hud._toggle_help()
	await _wait(3)
	_check("help over the pause menu: the menu holds the game", get_tree().paused and hud._pause_menu_active() and not hud.pause_menu.visible)
	_check("help over the pause menu: the box is away", not prompt.panel.is_visible_in_tree())
	hud._toggle_help()
	await _wait(3)
	hud.pause_menu.look_around()
	await _wait(3)
	_check("Look around: the menu holds the game", get_tree().paused and hud._pause_menu_active() and not hud.pause_menu.visible)
	_check("Look around: the box is away", not prompt.panel.is_visible_in_tree())
	hud._toggle_pause_menu()
	await _wait(3)
	_check("after the pause menu the box shows again", prompt.panel.is_visible_in_tree() and not get_tree().paused)
