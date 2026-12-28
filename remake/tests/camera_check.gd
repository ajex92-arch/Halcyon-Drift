extends Node
## WHAT THIS IS: the camera check. It presses Space and moves the mouse the
## way a player does (through Godot's own input events) and checks what the
## camera does (DESIGN.md A15, the "Camera" line):
##   - the key map: Space is "center_on_ship" and no longer part of "fire";
##   - docked, a Space tap puts the camera on the mothership's spot;
##   - a pilot's camera jumps to a ship that launches (an Admiral's stays);
##   - look_at_point (a minimap click) moves the camera of a pilot too, and the
##     camera does not follow the ship by itself;
##   - the mouse at a screen edge pans the camera, and it stops when the mouse
##     comes back; a middle-button drag pulls the map;
##   - a Space tap centers the camera on the ship, and after the tap the
##     camera is free again;
##   - holding Space keeps the ship in the middle of the screen while it flies
##     at 900 units a second, letting go frees the camera, and Space never
##     fires the guns;
##   - how far a pilot may zoom out is unchanged (5,200 units across for a
##     fighter; an Admiral's free camera still sees the whole map).
## An Admiral's run ends with the mode 3 key check: with the command view open, one real R press leaves the repair-kit count alone and
## one press of the energy-shields digit leaves the energy routing alone (the card owns those keys then); one PROBE line prints the numbers.
## Then a click on the kit slot and one on the energy readout (the HUD's taps of those actions) must still work in mode 3.
## A pilot's run ends with the jerk case: at the closest zoom with the ship at 900 units a second it prints the ship's screen offset
## before one world tick, the step across the tick and the offset after three camera frames (PROBE lines; the jerk itself never fails).
## The jerk case goes on with the smoothness rows (pilot seat, all hand-driven in one call each, in simulated time): J1 flies the ship at
## 900 units a second for 50 world ticks at 60 a second with a camera picture 144 times a second (the ticks fall between the pictures at
## their exact times) and judges the largest picture-to-picture change of the ship's screen offset: at most 2.0 px (J1 with the drawn
## place of the ship, J1v with the ship picture's own place); J2 does the same at half speed, after a longer warm-up (J2_WARM_TICKS); the alpha trace prints
## the render pose's alpha and the drawn step per picture; a short real-clock run lets the engine drive ticks and pictures and prints
## the drawn step per frame, and the process order of two nodes is printed. The drawn place comes from the render pose layer when the
## game has one (found by name, so this file also runs on a game without it, where the drawn place is the simulation place).
## The end-of-match rows (E0 to E7 and E5p; pilot seat, right after the clock rows, hand-driven on a test clock) judge that once the match is
## over (phase "end") alpha() is 1, so nothing that is drawn moves from the tick fraction, and that while a match runs it is not.
## A spectator has no ship: Space must leave the camera alone.
##
## HOW IT WORKS: setup() looks at the key map and, for a pilot or an Admiral,
## buys a fighter for the human (it stays in the hangar until the test
## launches it). Then _physics_process() runs numbered steps, one after
## another, as tests/bot_pilot.gd does: each step parks the camera, presses a
## key, moves the mouse or the ship, waits for the camera to settle (it slides
## to its goal in well under a second) and prints a PASS or FAIL line. The
## test node runs after the World each tick (process_physics_priority), so
## the ship it moves is where the camera looks in the same frame. The mouse
## starts in the middle of the screen, because a windowless run's mouse sits at
## (0, 0), the screen corner, and the camera would pan into it. (A windowless
## run's window is only 64 pixels across, and the test branch stretches the
## picture to the window while v0.2.0 does not, so every mouse point here is
## worked out from the viewport's size and mapped to window pixels, which is
## what input events carry; a point outside the viewport counts as a screen
## edge.)
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the
## folder that holds remake/; the seat is picked by --role):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --no-pilots --no-admiral-ai --test=camera_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots --no-admiral-ai --test=camera_check
##   godot --headless --path remake --fixed-fps 60 -- --all-ai --no-pilots --no-admiral-ai --test=camera_check
## (the last one is the spectator seat). --bot=input tells main.gd not to
## launch the human's ship by itself.
##
## HOW TO READ THE OUTPUT: one line per check, "PASS <what> <detail>" or
## "FAIL <what> <detail>" (the detail is the number that was measured). The
## last line is "camera_check: N failures"; 0 means every check passed.
##
## WHO USES IT: main.gd loads it for --test=camera_check. It drives CameraRig
## (scripts/camera/camera_rig.gd) with the "center_on_ship" action of
## GameInputMap and reads PlayerController's ShipControls.

## Where the camera is parked for the checks: far from everything.
const FAR_A := Vector2(30000, 4200)
## A second parking spot, for the launch.
const FAR_B := Vector2(30000, 27000)
## Where the ship hovers: 9000 along the middle line on the standard map. On a half-turn map that
## point lies in a rock field, so the same x on Aurelian's bottom lane, which runs straight there.
static var SPOT_A: Vector2 = Vector2(9000, MapLayout.CY) if MapLayout.SYMMETRY != "half_turn" else Vector2(9000, MapLayout.lane_points("bot", Rules.HALCYON)[1].y)
## A spot to look at, as if it was clicked on the minimap.
const LOOK_P := Vector2(15000, 6000)
## The speed the ship flies at while Space is held (world units a second).
const FLY := Vector2(900, 0)
## The step the zoom checks start at (a spectator jumps straight to it).
const STEP_ZOOM := 15
## Where the render pose layer lives (the camera's own script holds its static functions).
const LAYER_PATH := "res://scripts/camera/camera_rig.gd"
## The limit of the smoothness rows J1, J1v and J2: the largest picture-to-picture change of the ship's screen offset (pixels).
const J_LIMIT := 2.0
## The slowed row's limit (pixels).
const J2_LIMIT := 2.0
## World ticks of the normal row (60 a second); the slowed row runs twice as many physics frames for the same number of ticks.
const J_TICKS := 50
## The first world ticks of a row are a warm-up: their pictures are not in the value.
const J_WARM_TICKS := 2
## J2's own warm-up: the row switches the world to half speed in one instant, and the camera, which trails in real time, glides to its new resting place first.
const J2_WARM_TICKS := 15
## Real-clock trace: frames skipped, then frames printed.
const TRACE_SKIP := 30
const TRACE_FRAMES := 120
## The length of one world tick in microseconds as the end-of-match rows give it to the layer.
const END_PERIOD := 16667.0
## How many end-of-match rows one run must reach (E0 to E7, and E5p).
const END_ROWS := 9

## The running match (set by setup()).
var world: World
## The match's camera.
var cam: CameraRig
## The seat: "pilot", "admiral" or "spectator".
var role := ""
## The human's ship once the test has launched it.
var ship: Ship
## Seconds since the test started.
var t := 0.0
## Which step of the test we are on (see _physics_process).
var step := 0
## Seconds since the current step began.
var step_t := 0.0
## How many checks failed so far.
var fails := 0
## A remembered position (the camera's, for comparing later).
var mark := Vector2.ZERO
## The largest distance between the camera and the ship while Space was held.
var max_off := 0.0
## True if the human's guns were ever told to fire while Space was down.
var fired := false
## The human's repair kits before the R probe (step 17, Admiral only).
var kits_before := 0
## Game.speed_zoom as it was before the jerk case turned it off (step 18, pilot seat).
var speed_zoom_was := true
## The ship's energy routing before the digit probe (step 17, Admiral only).
var energy_before := 0
## The render pose layer's script, once loaded (null when the game has none), and the names of its functions.
var _layer_script: Script = null
var _layer_names := {}
var _layer_tried := false
## The real-clock trace (steps 20 and 21): on or off, the frames counted, and what each printed frame measured.
var _tr_on := false
var _tr_n := 0
var _tr_prev := Vector2.ZERO
var _tr_delta: Array[float] = []
var _tr_norm: Array[float] = []
var _tr_lines: Array[String] = []
## The frame order of the two probe nodes (their tags, in the order Godot called them).
var _order_log: Array[String] = []
## Engine.max_fps before the real-clock trace.
var _fps_was := 0
## How many end-of-match rows the last run of them reached.
var _end_n := 0


## A node that notes its tag each time Godot calls its _process (the process order probe).
class OrderProbe extends Node:
	var tag := ""
	var sink: Array[String] = []

	func _process(_dt: float) -> void:
		sink.append(tag)


## main.gd calls this once, right after the World is built. Check the key
## map, make input events arrive at once, and buy the human a fighter.
func setup(w: World) -> void:
	world = w
	cam = w.camera
	role = w.human_role
	# Run after the World each physics tick, so the ship's place is the one
	# this test sets, and the camera (which runs later in the frame) sees it.
	process_physics_priority = 100
	# The camera's picture runs before every other node's _process, so the drawn places it reads are current (the process order probe
	# prints the order the engine really uses).
	cam.process_priority = -100
	# Input events reach the game at once, not at the start of the next frame.
	Input.use_accumulated_input = false
	# No minion waves.
	world.minion_director.next_wave = INF
	_check_key_map()
	if world.human != null:
		world.human.credits = 2000.0
		world.human.buy_hull("fighter", world.teams[0])


## Print one PASS or FAIL line for the check `name` (`ok` = it passed), with
## the measured `detail`, and count the failures.
func _check(name: String, ok: bool, detail: String = "") -> void:
	print("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		fails += 1


## Hurt the ship so that a repair kit has work. With damage_model on the hull number is only a picture of the parts, so an armour
## side is shot black; without it the hull is halved.
func _hurt_ship() -> void:
	if ship.by_function:
		ship.armour.a_hp[0] = 0
	else:
		ship.hull = ship.hull_max * 0.5


## Move on to the next step and restart the step clock.
func _next() -> void:
	step += 1
	step_t = 0.0


## Jump to step `n` and restart the step clock.
func _goto(n: int) -> void:
	step = n
	step_t = 0.0


## Key map checks: Space belongs to "center_on_ship" and not to "fire"; the
## left mouse button still fires.
func _check_key_map() -> void:
	var fire_space := false
	var fire_mouse := false
	for ev: InputEvent in InputMap.action_get_events("fire"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_SPACE:
			fire_space = true
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			fire_mouse = true
	var center_space := false
	for ev: InputEvent in InputMap.action_get_events("center_on_ship"):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == KEY_SPACE:
			center_space = true
	_check("Space is not a fire key", not fire_space, "fire has a Space key: %s" % fire_space)
	_check("the left mouse button still fires", fire_mouse)
	_check("Space is the center_on_ship key", center_space)


## Press (`down` true) or let go of the Space key, as the keyboard would.
func _space(down: bool) -> void:
	_key(KEY_SPACE, down)


## Press (`down` true) or let go of key `code`, as the keyboard would.
func _key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = code
	ev.keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


## Window pixels for screen point `p`. Input events carry window pixels, and
## the viewport maps them back to its own screen pixels through the stretch
## (the test branch stretches the picture to the window, v0.2.0 does not).
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p


## Move the mouse pointer to screen point `p` (pixels).
func _mouse_to(p: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _win(p)
	ev.global_position = _win(p)
	Input.parse_input_event(ev)


## Drag with the middle mouse button from screen point `a` to `b`.
func _drag_middle(a: Vector2, b: Vector2) -> void:
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_MIDDLE
	down.pressed = true
	down.position = _win(a)
	down.global_position = _win(a)
	Input.parse_input_event(down)
	var move := InputEventMouseMotion.new()
	move.position = _win(b)
	move.global_position = _win(b)
	move.relative = _win(b) - _win(a)
	Input.parse_input_event(move)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_MIDDLE
	up.pressed = false
	up.position = _win(b)
	up.global_position = _win(b)
	Input.parse_input_event(up)


## The middle of the screen (pixels).
func _mid() -> Vector2:
	return cam.get_viewport_rect().size * 0.5


## Put the camera at world point `p` at once, goal included.
func _park(p: Vector2) -> void:
	cam.look_at_point(p)
	cam.global_position = p


## How far the camera is from world point `p`.
func _off(p: Vector2) -> float:
	return cam.global_position.distance_to(p)


## The spot the camera looks at when there is no ship: 900 world units in
## front of the Aurelian mothership.
func _home() -> Vector2:
	var ms := world.mothership(0)
	return ms.global_position + Vector2.from_angle(ms.rotation) * 900.0


## Launch the human's fighter and hold it still at SPOT_A.
func _launch() -> void:
	ship = world.launch(world.human)
	ship.global_position = SPOT_A
	ship.velocity = Vector2.ZERO


## How many world units fit across the screen at the camera's current zoom.
func _width() -> float:
	return cam.get_viewport_rect().size.x / cam.zoom.x


## The jerk case (step 18): the ship's screen offset ((ship place - camera place) x zoom, pixels) before one world tick, the ship's step
## across that tick, and the offset after each of three camera frames of 1/144 s. The tick is World._physics_process called by hand once.
## Prints PROBE lines; fails only when the camera is not at the closest zoom, the ship's step across the tick is not about 900/60 units
## (so the tick ran), or the camera did not move.
func _measure_jerk() -> void:
	var lim := cam.zoom_limits()
	var z := cam.zoom.x
	_check("jerk case: the camera is at the closest zoom", absf(z - lim.y) <= lim.y * 0.0001, "zoom %.5f, limit %.5f" % [z, lim.y])
	var p0 := ship.global_position
	var cam0 := cam.global_position
	var off0 := (p0 - cam0) * z
	ship.velocity = FLY
	world._physics_process(1.0 / 60.0)
	var step_u := ship.global_position.distance_to(p0)
	var offs: Array[Vector2] = []
	for i in 3:
		cam._process(1.0 / 144.0)
		offs.append((ship.global_position - cam.global_position) * z)
	var d1 := offs[0] - off0
	var d2 := offs[1] - offs[0]
	var d3 := offs[2] - offs[1]
	print("PROBE jerk: zoom %.4f, offset before the tick (%.2f, %.2f) px, ship step across the tick %.2f units = %.2f px" % [z, off0.x, off0.y, step_u, step_u * z])
	print("PROBE jerk: offset after frame 1 (%.2f, %.2f), 2 (%.2f, %.2f), 3 (%.2f, %.2f) px" % [offs[0].x, offs[0].y, offs[1].x, offs[1].y, offs[2].x, offs[2].y])
	print("PROBE jerk: changes in px: before to frame 1 %.2f, frame 1 to 2 %.2f, frame 2 to 3 %.2f (x only %.2f, %.2f, %.2f)" % [d1.length(), d2.length(), d3.length(), d1.x, d2.x, d3.x])
	_check("jerk case: the ship's step across one world tick is about 900/60 units (8 to 20)", step_u >= 8.0 and step_u <= 20.0, "%.2f units" % step_u)
	_check("jerk case: the camera moved over the three frames", cam.global_position.distance_to(cam0) > 0.0, "moved %.3f units" % cam.global_position.distance_to(cam0))


## Call the render pose layer's static function `fn` with `args`, by name. Returns null when the game has no layer or the layer has no
## such function (so this check also runs on a game without one). The answer is a Variant: test it for null before any typed use.
func _layer(fn: String, args: Array) -> Variant:
	if not _layer_tried:
		_layer_tried = true
		if ResourceLoader.exists(LAYER_PATH):
			_layer_script = load(LAYER_PATH) as Script
		if _layer_script != null:
			for m: Dictionary in _layer_script.get_script_method_list():
				_layer_names[str(m["name"])] = true
	if _layer_script == null or not _layer_names.has(fn):
		return null
	return _layer_script.callv(fn, args)


## The place the picture of `u` is drawn at: the layer's pose when the game has one, else the simulation place.
func _drawn(u: Node2D) -> Vector2:
	var r: Variant = _layer("pos", [u])
	if r == null:
		return u.global_position
	var out: Vector2 = r
	return out


## Set the layer's test clock in microseconds (-1 gives the real clock back). Only the hand-driven rows call it.
func _set_clock(t_usec: int) -> void:
	_layer("set_test_clock", [t_usec])


## One hand-driven run in simulated time, all inside one call (no await: the engine's own ticks and camera frames must not mix in).
## Physics frame f happens at f/60 s and picture j at j/144 s; a tick at the same time as a picture goes first, so the ticks fall between
## the pictures at their exact times. mode 0 is J1 (50 ticks, world at normal speed), 1 is J2 (the world slowed to half speed, twice as
## many physics frames), 2 is the alpha trace (the J1 pattern, only the layer and the drawn ship place are read, the camera is not run).
## The ship's velocity is set once at the start; the simulation moves it inside each tick. The first J_WARM_TICKS ticks (J2: J2_WARM_TICKS) are a warm-up.
func _drive(mode: int) -> Dictionary:
	var slowed := mode == 1
	var phys_frames: int = J_TICKS * (2 if slowed else 1)
	var z: float = cam.zoom.x
	var vis: ShipVisual = ship.get_node_or_null("Visual") as ShipVisual
	var was_factor: float = world.speed.factor
	if slowed:
		world.speed.set_factor(0.5)
	_set_clock(0)
	ship.velocity = FLY
	var offs: Array[Vector2] = []
	var offs_v: Array[Vector2] = []
	var offs_w: Array[Vector2] = []
	var warm: int = J2_WARM_TICKS if slowed else J_WARM_TICKS
	var steps: Array[float] = []
	var lines: Array[String] = []
	var pattern: Array[int] = []
	var ticks := 0
	var pics := 0
	var sim_differs := 0
	var delta_probe := get_process_delta_time()
	var prev_drawn: Vector2 = _drawn(ship)
	for f in range(1, phys_frames + 1):
		var tc0: int = world.tick_count
		_set_clock(roundi(float(f) * 1000000.0 / 60.0))
		world._physics_process(1.0 / 60.0)
		var did: bool = world.tick_count > tc0
		if did:
			ticks += 1
		if pattern.size() < 12:
			pattern.append(1 if did else 0)
		for j in range(ceili(float(f * 12) / 5.0), ceili(float((f + 1) * 12) / 5.0)):
			_set_clock(roundi(float(j) * 1000000.0 / 144.0))
			var counted: bool = ticks > warm
			pics += 1
			if mode == 2:
				_layer("advance", [])
				var av: Variant = _layer("alpha", [])
				var d: Vector2 = _drawn(ship)
				var st: float = ((d - prev_drawn) * z).length()
				prev_drawn = d
				if d.distance_to(ship.global_position) > 0.01:
					sim_differs += 1
				var a_txt := "n/a" if av == null else "%.4f" % float(av)
				lines.append("PROBE alpha pic %d tick %d%s: alpha %s, drawn ship step %.3f px" % [j, ticks, "" if counted else " (warm-up)", a_txt, st])
				if counted:
					steps.append(st)
			else:
				cam._process(1.0 / 144.0)
				if vis != null:
					vis._process(1.0 / 144.0)
				if counted:
					offs.append((_drawn(ship) - cam.global_position) * z)
					if vis != null:
						offs_v.append((vis.global_position - cam.global_position) * z)
				else:
					offs_w.append((_drawn(ship) - cam.global_position) * z)
	_set_clock(-1)
	if slowed:
		world.speed.restore_physics()
		world.speed.set_factor(was_factor)
	return {"offs": offs, "offs_v": offs_v, "offs_w": offs_w, "steps": steps, "lines": lines, "pattern": pattern, "ticks": ticks, "pics": pics, "sim_differs": sim_differs, "delta_probe": delta_probe}


## The largest change from one vector of `v` to the next (its length, pixels) and how many changes are above J_LIMIT.
func _jump(v: Array[Vector2]) -> Array:
	var worst := 0.0
	var above := 0
	for i in range(1, v.size()):
		var c: float = (v[i] - v[i - 1]).length()
		worst = maxf(worst, c)
		if c > J_LIMIT:
			above += 1
	return [worst, above]


## Print one smoothness row's PROBE line and judge it against `limit` (a row with fewer than 60 counted pictures is void and fails).
func _judge_row(name: String, v: Array[Vector2], limit: float) -> void:
	var jm := _jump(v)
	var worst: float = jm[0]
	var above: int = jm[1]
	print("PROBE %s: largest picture-to-picture change %.3f px over %d counted pictures, %d changes above %.1f px" % [name, worst, v.size(), above, J_LIMIT])
	_check("%s: the largest picture-to-picture change of the ship's screen offset is at most %.1f px" % [name, limit], v.size() >= 60 and worst <= limit, "%.3f px, %d pictures, %d changes above %.1f px" % [worst, v.size(), above, J_LIMIT])


## The smoothness rows J1, J1v, J2 and the alpha trace (step 18, pilot seat, after the jerk case), each one hand-driven call.
func _measure_smooth() -> void:
	# J1 and J1v: the world at normal speed.
	var r1 := _drive(0)
	var o1: Array[Vector2] = r1["offs"]
	var o1v: Array[Vector2] = r1["offs_v"]
	print("PROBE render delta: the first two pictures of J1 were handed %.6f s and %.6f s (1/144 = %.6f); the engine's own frame delta at this call is %.6f s" % [1.0 / 144.0, 1.0 / 144.0, 1.0 / 144.0, float(r1["delta_probe"])])
	_judge_row("J1", o1, J_LIMIT)
	_judge_row("J1v", o1v, J_LIMIT)
	# J2: the world slowed to half speed.
	var r2 := _drive(1)
	var o2: Array[Vector2] = r2["offs"]
	print("PROBE J2 tick pattern (the first 12 physics frames, 1 = the frame took a tick): %s; %d ticks in %d pictures" % [str(r2["pattern"]), int(r2["ticks"]), int(r2["pics"])])
	_judge_row("J2", o2, J2_LIMIT)
	print("PROBE J2 warm-up (never judged): largest picture-to-picture change %.3f px" % float(_jump(r2["offs_w"])[0]))
	# The alpha trace: the J1 pattern once more, the layer's alpha and the drawn ship step per picture.
	if _layer("alpha", []) == null:
		print("PROBE alpha n/a: no layer")
		return
	var r3 := _drive(2)
	var ln: Array[String] = r3["lines"]
	for s: String in ln:
		print(s)
	var st3: Array[float] = r3["steps"]
	var lo := 1.0e9
	var hi := 0.0
	var swing := 0.0
	var over := 0
	for i in st3.size():
		lo = minf(lo, st3[i])
		hi = maxf(hi, st3[i])
		if i > 0:
			var dd: float = absf(st3[i] - st3[i - 1])
			swing = maxf(swing, dd)
			if dd > J_LIMIT:
				over += 1
	print("PROBE alpha summary: drawn step smallest %.3f px, largest %.3f px, swing %.3f px, %d pictures whose step differs from the previous by more than %.1f px, %d counted pictures" % [lo, hi, swing, over, J_LIMIT, st3.size()])
	print("PROBE alpha reach: %d of %d pictures were drawn more than 0.01 units from the simulation place" % [int(r3["sim_differs"]), int(r3["pics"])])


## The clock rows J3, T1, T3, T5 and T4 (step 18, pilot seat, right after the smoothness rows), each hand-driven in this one call (no await).
## WHAT: they judge the render pose layer's clock, not the follow camera. J3 is a late seed on a 144 Hz grid (the first tick comes at the first
## picture, ticks fall 2.4 pictures apart); T1 is the exact tick period (the alpha 1 us after each of 1200 ticks stays near 0); T3 is the pause
## freeze (30 pictures while the tree is paused draw the same place and the same alpha); T5 is the resume (the first picture after the pause
## goes on from the held alpha); T4 is the headless pin (a headless run with no test clock draws on the simulation place, alpha 1).
## HOW: J3 first, after a warm-up of 432 pictures on a far test clock so the follow camera has caught up with the flying ship, then the rows in
## the order of their tests. Every row prints its REACHED line from the real tick count. The clock and the pause are left as found.
func _measure_clock() -> void:
	var probe: Variant = _layer("alpha", [])
	if probe == null:
		print("PROBE clock rows n/a: no layer")
		return
	var vis: ShipVisual = ship.get_node_or_null("Visual") as ShipVisual
	# J3 warm-up: nothing counted, one report line.
	ship.velocity = FLY
	var wtc0: int = world.tick_count
	var wp0: Vector2 = ship.global_position
	var wnext := 0
	var wlast: Array[Vector2] = []
	for g in range(1, 433):
		_set_clock(1000000000 + roundi(float(g) * 1000000.0 / 144.0))
		while g * 60 >= 144 * wnext:
			world._physics_process(1.0 / 60.0)
			wnext += 1
		cam._process(1.0 / 144.0)
		if vis != null:
			vis._process(1.0 / 144.0)
		wlast.append((_drawn(ship) - cam.global_position) * cam.zoom.x)
		if wlast.size() > 31:
			wlast.pop_front()
	var wj := _jump(wlast)
	var wworst: float = wj[0]
	print("PROBE J3 WARM: 432 pictures, %d real ticks, ship moved %.1f units, last 30 largest change %.3f px" % [world.tick_count - wtc0, (ship.global_position - wp0).length(), wworst])
	_set_clock(-1)
	# J3: a late seed on a 144 Hz grid.
	var j3_tc0: int = world.tick_count
	var j3_p0: Vector2 = ship.global_position
	_set_clock(0)
	ship.velocity = FLY
	var j3_offs: Array[Vector2] = []
	var j3_next := 0
	for f in range(1, 91):
		_set_clock(roundi(float(f) * 1000000.0 / 144.0))
		while f * 60 >= 144 * j3_next:
			world._physics_process(1.0 / 60.0)
			j3_next += 1
		cam._process(1.0 / 144.0)
		if vis != null:
			vis._process(1.0 / 144.0)
		if j3_next > 5:
			j3_offs.append((_drawn(ship) - cam.global_position) * cam.zoom.x)
	var j3_ticks: int = world.tick_count - j3_tc0
	var j3_moved: float = (ship.global_position - j3_p0).length()
	print("PROBE J3 REACHED: %d ticks, 90 pictures" % j3_ticks)
	_judge_row("J3", j3_offs, J_LIMIT)
	_check("J3 reached: at least 38 real ticks and 300 units of flight in the 90 pictures", j3_ticks >= 38 and j3_moved >= 300.0, "%d real ticks, ship moved %.1f units" % [j3_ticks, j3_moved])
	# T1: the exact period. The ship goes back to where it was afterwards.
	var t1_pos: Vector2 = ship.global_position
	var t1_tc0: int = world.tick_count
	var t1_ms0: int = Time.get_ticks_msec()
	ship.velocity = FLY
	var t1_worst := 0.0
	for k in range(1, 1201):
		_set_clock(roundi(float(k) * 1000000.0 / 60.0))
		world._physics_process(1.0 / 60.0)
		_set_clock(roundi(float(k) * 1000000.0 / 60.0) + 1)
		_layer("advance", [])
		var t1_av: Variant = _layer("alpha", [])
		var t1_a: float = 0.0
		if t1_av != null:
			t1_a = float(t1_av)
		if k >= 600:
			t1_worst = maxf(t1_worst, t1_a)
	var t1_ms: int = Time.get_ticks_msec() - t1_ms0
	ship.global_position = t1_pos
	ship.velocity = FLY
	print("PROBE T1 REACHED: %d ticks, 1200 pictures" % (world.tick_count - t1_tc0))
	print("PROBE T1: largest alpha 1 us after a tick from tick 600 to 1200 is %.5f; the 1200 hand-driven ticks took %d ms" % [t1_worst, t1_ms])
	_check("T1: the alpha 1 us after each tick stays at most 0.001 from tick 600 to 1200", t1_worst <= 0.001, "largest %.5f" % t1_worst)
	# T3: the pause freeze. Three ticks, one picture unpaused, then 30 pictures while the tree is paused.
	_set_clock(0)
	ship.velocity = FLY
	var t3_tc0: int = world.tick_count
	var t3_t := 0
	for k in range(1, 4):
		t3_t = roundi(float(k) * 1000000.0 / 60.0)
		_set_clock(t3_t)
		world._physics_process(1.0 / 60.0)
	var t3_clock: int = t3_t + 4167
	_set_clock(t3_clock)
	cam._process(1.0 / 144.0)
	var d0: Vector2 = _drawn(ship)
	var a0v: Variant = _layer("alpha", [])
	var a0: float = 0.0
	if a0v != null:
		a0 = float(a0v)
	get_tree().paused = true
	var t3_move := 0.0
	var t3_da := 0.0
	for i in range(1, 31):
		t3_clock += 6944
		_set_clock(t3_clock)
		cam._process(1.0 / 144.0)
		var t3_av: Variant = _layer("alpha", [])
		var t3_a: float = 0.0
		if t3_av != null:
			t3_a = float(t3_av)
		t3_move = maxf(t3_move, (_drawn(ship) - d0).length() * cam.zoom.x)
		t3_da = maxf(t3_da, absf(t3_a - a0))
	print("PROBE T3 REACHED: %d ticks, 31 pictures" % (world.tick_count - t3_tc0))
	print("PROBE T3: while paused the largest move is %.4f px and the largest alpha difference %.6f (alpha before the pause %.5f)" % [t3_move, t3_da, a0])
	_check("T3: 30 paused pictures draw the same place (at most 0.01 px) and the same alpha (within 0.000001)", t3_move <= 0.01 and t3_da <= 0.000001, "move %.4f px, alpha difference %.6f" % [t3_move, t3_da])
	# T5: the resume, one picture after the pause with no tick.
	get_tree().paused = false
	t3_clock += 6944
	_set_clock(t3_clock)
	cam._process(1.0 / 144.0)
	var t5_av: Variant = _layer("alpha", [])
	var t5_a: float = 0.0
	if t5_av != null:
		t5_a = float(t5_av)
	var t5_px: float = (_drawn(ship) - d0).length() * cam.zoom.x
	print("PROBE T5 REACHED: %d ticks, 1 pictures" % (world.tick_count - t3_tc0))
	print("PROBE T5: the first picture after the pause has alpha %.5f (before the pause %.5f) and is %.4f px from the held place" % [t5_a, a0, t5_px])
	_check("T5: the first picture after the pause goes on from the held alpha (within 0.01) and place (within 1 px)", absf(t5_a - a0) <= 0.01 and t5_px <= 1.0, "alpha %.5f against %.5f, %.4f px" % [t5_a, a0, t5_px])
	# T4: the headless pin.
	var dname: String = DisplayServer.get_name()
	if dname == "headless":
		_set_clock(-1)
		var t4_worst := 0.0
		for i in range(30):
			_layer("mark_tick", [16666])
			_layer("advance", [])
			var t4_av: Variant = _layer("alpha", [])
			var t4_a: float = 0.0
			if t4_av != null:
				t4_a = float(t4_av)
			t4_worst = maxf(t4_worst, absf(t4_a - 1.0))
		print("PROBE T4 REACHED: 0 ticks, 30 pictures")
		print("PROBE T4: display %s, the largest distance of the alpha from 1.0 is %.5f" % [dname, t4_worst])
		_check("T4: a headless run with the real clock draws on the simulation place (alpha within 0.0001 of 1.0)", t4_worst <= 0.0001, "largest %.5f" % t4_worst)
	else:
		print("T4 n/a: windowed run (display %s)" % dname)
	_set_clock(-1)
	get_tree().paused = false


## True when the render pose layer has a static function called `fn`.
func _layer_has(fn: String) -> bool:
	_layer("alpha", [])
	return _layer_names.has(fn)


## The layer's alpha now (-1.0 when the game has no layer).
func _alpha_now() -> float:
	var v: Variant = _layer("alpha", [])
	if v == null:
		return -1.0
	return float(v)


## Put the test clock at `t_usec` and stamp a picture there (the layer's advance(), no rig).
func _picture(t_usec: int) -> void:
	_set_clock(t_usec)
	_layer("advance", [])


## Put the test clock at `t_usec` and take one picture of the rig itself (its _process).
func _rig_picture(t_usec: int) -> void:
	_set_clock(t_usec)
	cam._process(1.0 / 144.0)


## A world tick's stamp at `t_usec` on the test clock.
func _tick_at(t_usec: int) -> void:
	_set_clock(t_usec)
	_layer("mark_tick", [END_PERIOD, 1.0])


## True when `a` is the stamp rule's share `usec` microseconds after a tick.
func _is_share(a: float, usec: float) -> bool:
	return absf(a - usec / END_PERIOD) <= 0.000001


## One end-of-match row: count it and judge it.
func _end_row(name: String, ok: bool, detail: String) -> void:
	_end_n += 1
	_check(name, ok, detail)


## The end-of-match rows, all inside this one call: alpha() is 1 once the match is over and the tick's share while it runs.
## Clock, pause, phase and the ship's remembered place are left as found.
func _measure_end() -> void:
	_end_n = 0
	var keep_prev: Vector2 = ship.prev_pos
	var keep_phase: String = world.phase
	var has_hook: bool = _layer_has("set_over")
	_end_row("E0 hook: the layer has set_over", has_hook, "" if has_hook else "no such function")
	_tick_at(0)
	_picture(5000)
	var a5: float = _alpha_now()
	_picture(10000)
	var a10: float = _alpha_now()
	_end_row("E1 live: two pictures after a tick have their shares", _is_share(a5, 5000.0) and _is_share(a10, 10000.0), "alpha %.6f and %.6f" % [a5, a10])
	_layer("set_over", [false])
	_picture(12000)
	var a12: float = _alpha_now()
	_end_row("E2 before: the last picture before the end keeps its share", _is_share(a12, 12000.0), "alpha %.6f" % a12)
	ship.prev_pos = ship.global_position - Vector2(10.0, 0.0)
	var d_before: float = _drawn(ship).distance_to(ship.global_position)
	_layer("set_over", [true])
	var a_over: float = _alpha_now()
	var d_over: float = _drawn(ship).distance_to(ship.global_position)
	_end_row("E3 over: the first picture after the end stands on the simulation place", a_over == 1.0 and d_before > 1.0 and d_over <= 0.01, "alpha %.6f (want 1), %.3f units off before, %.3f after (want 0)" % [a_over, d_before, d_over])
	ship.prev_pos = keep_prev
	_layer("set_over", [false])
	var a_off: float = _alpha_now()
	_layer("set_over", [true])
	var a_held: float = _alpha_now()
	_tick_at(200000)
	var a_mid: float = _alpha_now()
	_picture(205000)
	var a_tick: float = _alpha_now()
	_end_row("E4 again: the flag off gives the share back, and a tick alone clears it", _is_share(a_off, 12000.0) and a_held == 1.0 and a_mid == 0.0 and _is_share(a_tick, 5000.0), "off %.6f, on %.6f (want 1), right after the tick %.6f (want 0), after its picture %.6f" % [a_off, a_held, a_mid, a_tick])
	_tick_at(300000)
	_rig_picture(305000)
	var r_play: float = _alpha_now()
	world.phase = "end"
	_rig_picture(310000)
	var r_end: float = _alpha_now()
	world.phase = keep_phase
	_rig_picture(311000)
	var r_back: float = _alpha_now()
	_end_row("E5 rig: the rig's first picture after the end stands, and a running match moves again", _is_share(r_play, 5000.0) and r_end == 1.0 and _is_share(r_back, 11000.0), "play %.6f, end %.6f (want 1), play again %.6f" % [r_play, r_end, r_back])
	get_tree().paused = true
	world.phase = "end"
	_rig_picture(312000)
	var p_end: float = _alpha_now()
	world.phase = keep_phase
	get_tree().paused = false
	_rig_picture(312000)
	var p_back: float = _alpha_now()
	_end_row("E5p paused: a match that ends while the tree is paused stands too", p_end == 1.0 and _is_share(p_back, 11000.0), "paused %.6f (want 1), play again %.6f" % [p_end, p_back])
	var tc0: int = world.tick_count
	world.phase = "end"
	world._physics_process(1.0 / 60.0)
	var took: int = world.tick_count - tc0
	world.phase = keep_phase
	_end_row("E6 control: after phase end a World call takes no tick", took == 0, "%d ticks taken" % took)
	var src: String = FileAccess.get_file_as_string(LAYER_PATH)
	var i_proc: int = src.find("func _process(dt: float) -> void:")
	var i_set: int = src.find("set_over(", i_proc) if i_proc >= 0 else -1
	var i_ret: int = src.find("if world == null or _typing():", i_proc) if i_proc >= 0 else -1
	var i_move: int = src.find("_move(dt)", i_proc) if i_proc >= 0 else -1
	_end_row("E7 order: in the rig's _process the match-over line stands before the early return and before the camera's move", i_proc >= 0 and i_set > i_proc and i_set < i_ret and i_set < i_move, "characters %d, %d, %d, %d" % [i_proc, i_set, i_ret, i_move])
	_layer("set_over", [false])
	_set_clock(-1)
	print("PROBE E REACHED: %d of %d rows" % [_end_n, END_ROWS])
	_check("E reached: every end-of-match row ran", _end_n == END_ROWS, "%d of %d" % [_end_n, END_ROWS])


## Real-clock trace, called every render frame (step 20 turns it on): the engine drives the ticks and the pictures. Skips TRACE_SKIP
## frames, then notes TRACE_FRAMES frames: the frame's delta, the tick count, the layer's alpha, the engine's interpolation fraction and
## the normalized drawn step n (the change of the drawn ship place across the frame in pixels, over delta x 144).
func _process(dt: float) -> void:
	if not _tr_on or ship == null:
		return
	_tr_n += 1
	var d: Vector2 = _drawn(ship)
	var z: float = cam.zoom.x
	var moved: float = (d - _tr_prev).x * z
	_tr_prev = d
	if _tr_n <= TRACE_SKIP or _tr_n > TRACE_SKIP + TRACE_FRAMES:
		return
	var n: float = moved / (dt * 144.0)
	var av: Variant = _layer("alpha", [])
	var a_txt := "n/a" if av == null else "%.4f" % float(av)
	_tr_delta.append(dt)
	_tr_norm.append(n)
	_tr_lines.append("PROBE realclock frame %d: delta %.5f s, tick %d, alpha %s, engine fraction %.4f, normalized drawn step %.3f px" % [_tr_n - TRACE_SKIP, dt, world.tick_count, a_txt, Engine.get_physics_interpolation_fraction(), n])


## Print the real-clock trace and the process order probe.
func _report_trace() -> void:
	for s: String in _tr_lines:
		print(s)
	var sd: Array[float] = []
	sd.append_array(_tr_delta)
	sd.sort()
	var med: float = sd[int(sd.size() * 0.5)] if sd.size() > 0 else 0.0
	var lo := 1.0e9
	var hi := -1.0e9
	var swing := 0.0
	for i in _tr_norm.size():
		lo = minf(lo, _tr_norm[i])
		hi = maxf(hi, _tr_norm[i])
		if i > 0:
			swing = maxf(swing, absf(_tr_norm[i] - _tr_norm[i - 1]))
	print("PROBE realclock summary: median delta %.5f s, n smallest %.3f px, largest %.3f px, swing %.3f px, %d frames" % [med, lo, hi, swing, _tr_norm.size()])
	if absf(med - 1.0 / 144.0) > (1.0 / 144.0) * 0.1:
		print("PROBE realclock VOID: the median frame delta %.5f s is not within 10%% of 1/144 s" % med)
	var order: Array[String] = []
	for i in mini(_order_log.size(), 6):
		order.append(_order_log[i])
	print("PROBE process order of two nodes (the engine's call order, first 6 calls): %s" % ", ".join(order))


## Print the total and quit. (The PROBE_JSON line is what the queue,
## run_batch.ps1, counts as this test's result.)
func _finish() -> void:
	print("camera_check: %d failures" % fails)
	print("PROBE_JSON %s" % JSON.stringify({"test": "camera_check", "role": role, "failures": fails}))
	get_tree().quit()


## Godot calls this every tick; `dt` is the tick's length in seconds. Run the
## current step: each one parks, presses, moves, waits and checks.
func _physics_process(dt: float) -> void:
	if world == null:
		return
	t += dt
	step_t += dt
	var first := step_t <= dt * 1.5
	match step:
		# 0: park the camera with the mouse in the middle. 0.5 s later it must
		# not have moved (no edge pan), which also proves this run can place
		# the mouse. Then press Space.
		0:
			if first:
				_mouse_to(_mid())
				_park(FAR_A)
			if step_t > 0.5:
				_check("mouse in the middle: the camera stays put", _off(FAR_A) < 5.0, "%.1f off, mouse at %s" % [_off(FAR_A), cam.get_viewport().get_mouse_position()])
				_space(true)
				_next()
		# 1: let go of Space 0.05 s later (a tap of a few ticks).
		1:
			if step_t > 0.05:
				_space(false)
				_next()
		# 2: a spectator has no ship: Space must have left the camera alone
		# (then only the zoom checks are left). Anyone else is docked: the
		# camera must be on the mothership's spot. Then park it far away and
		# launch the fighter.
		2:
			if step_t > 1.5:
				if role == "spectator":
					_check("spectator: Space leaves the camera alone", _off(FAR_A) < 5.0, "%.1f off" % _off(FAR_A))
					_goto(STEP_ZOOM)
					return
				_check("docked: a Space tap centers the camera on the mothership", _off(_home()) < 5.0, "%.1f off" % _off(_home()))
				_park(FAR_B)
				_launch()
				_next()
		# 3: a pilot's camera has jumped to the new ship; an Admiral's stays.
		# Then look at LOOK_P, as a minimap click does.
		3:
			if step_t > 1.5:
				if role == "pilot":
					_check("launch: a pilot's camera jumps to the new ship", _off(_drawn(ship)) < 5.0, "%.1f off" % _off(_drawn(ship)))
				else:
					_check("launch: an Admiral's camera stays where it was", _off(FAR_B) < 5.0, "%.1f off" % _off(FAR_B))
				cam.look_at_point(LOOK_P)
				_next()
		# 4: look_at_point moved the camera, and the camera is not following
		# the ship. Then push the mouse to the left screen edge.
		4:
			if step_t > 1.5:
				_check("look_at_point (a minimap click) moves the camera", _off(LOOK_P) < 5.0, "%.1f off" % _off(LOOK_P))
				_check("the camera does not follow the ship by itself", _off(ship.global_position) > 3000.0, "%.0f from the ship" % _off(ship.global_position))
				mark = cam.global_position
				_mouse_to(Vector2(2.0, _mid().y))
				_next()
		# 5: the camera has panned left; bring the mouse back.
		5:
			if step_t > 0.6:
				_check("mouse at the left edge pans the camera left", cam.global_position.x < mark.x - 800.0, "moved %.0f" % (cam.global_position.x - mark.x))
				_mouse_to(_mid())
				_next()
		# 6: wait for the slide to end.
		6:
			if step_t > 1.0:
				mark = cam.global_position
				_next()
		# 7: with the mouse back in the middle the camera has stopped. Then
		# drag the map with the middle button, 10 pixels left and 4 up (a
		# windowless run's screen is only 64 pixels across), and put the mouse
		# back in the middle.
		7:
			if step_t > 0.5:
				_check("mouse back in the middle: the camera stops", _off(mark) < 1.0, "%.2f moved" % _off(mark))
				mark = cam.global_position
				_drag_middle(_mid() + Vector2(5.0, 2.0), _mid() + Vector2(-5.0, -2.0))
				_mouse_to(_mid())
				_next()
		# 8: pulling the map left and up moves the camera right and down by
		# those pixels over the zoom. Then tap Space.
		8:
			if step_t > 1.0:
				var want := mark + Vector2(10.0, 4.0) / cam.zoom.x
				var got := cam.global_position - mark
				_check("middle-drag pulls the map", cam.global_position.distance_to(want) < 0.03 * want.distance_to(mark), "moved %.0f, %.0f (wanted %.0f, %.0f)" % [got.x, got.y, want.x - mark.x, want.y - mark.y])
				_space(true)
				_next()
		# 9: let go of Space.
		9:
			if step_t > 0.05:
				_space(false)
				_next()
		# 10: the camera is on the ship. Move the ship away.
		10:
			if step_t > 1.5:
				_check("a Space tap centers the camera on the ship", _off(_drawn(ship)) < 5.0, "%.1f off" % _off(_drawn(ship)))
				ship.global_position = SPOT_A + Vector2(5000.0, 0.0)
				_next()
		# 11: after a tap the camera is free: it stayed. Then park the camera
		# far away, put the ship back and press Space for the hold.
		11:
			if step_t > 1.0:
				_check("after a tap the camera does not follow the ship", _off(SPOT_A) < 5.0, "%.1f off" % _off(SPOT_A))
				_park(FAR_A)
				ship.global_position = SPOT_A
				ship.velocity = Vector2.ZERO
				max_off = 0.0
				_space(true)
				_next()
		# 12: hold Space while the ship flies at FLY. From 1.5 s on the ship
		# must stay in the middle of the screen, and the guns must stay quiet.
		# At 3.5 s let go.
		12:
			ship.global_position = SPOT_A + FLY * step_t
			ship.velocity = FLY
			if ship.controls.fire:
				fired = true
			if step_t > 1.5:
				max_off = maxf(max_off, _off(_drawn(ship)))
			if step_t > 3.5:
				_check("holding Space keeps the ship in the middle of the screen", max_off < 30.0, "at most %.1f units off at %d units a second" % [max_off, int(FLY.length())])
				_check("Space does not fire the guns", not fired, "controls.fire seen: %s" % fired)
				_space(false)
				_next()
		# 13: the ship flies on; after 0.7 s the camera should have settled:
		# remember where it is.
		13:
			ship.global_position = SPOT_A + FLY * (3.5 + step_t)
			ship.velocity = FLY
			if step_t > 0.7:
				mark = cam.global_position
				_next()
		# 14: a second later the camera must not have moved, while the ship is
		# far away: letting go of Space made it free.
		14:
			ship.global_position = SPOT_A + FLY * (4.2 + step_t)
			ship.velocity = FLY
			if step_t > 1.0:
				_check("letting go of Space frees the camera", _off(mark) < 1.0 and _off(ship.global_position) > 400.0, "%.2f moved, %.0f from the ship" % [_off(mark), _off(ship.global_position)])
				_next()
		# 15: how far out can the camera go? Ask for far too much; a pilot
		# must stop at the fighter's 5,200 units across (times the zoom_max
		# variant's factor), an Admiral or spectator at the whole map plus 10%.
		15:
			if first:
				cam.target_zoom = 0.0001
				# The ship stops: the speed zoom backs the view out while a pilot's ship flies fast, and these two limits are the wheel's.
				if ship != null:
					ship.velocity = Vector2.ZERO
			if step_t > 2.0:
				var lim := cam.zoom_limits()
				var want := 5200.0 * ZoomMaxFeature.factor() if role == "pilot" else MapLayout.W * 1.1
				_check("zoom-out limit (%s)" % role, absf(_width() - want) < want * 0.005 and absf(lim.x - cam.get_viewport_rect().size.x / want) < 0.0001, "%.0f units across, wanted %.0f" % [_width(), want])
				_check("zoom_limited() (%s)" % role, cam.zoom_limited() == (role == "pilot"), "free %s, limited %s" % [cam.free, cam.zoom_limited()])
				cam.target_zoom = 1000.0
				_next()
		# 16: the closest zoom is unchanged: 1,100 units across. Then the C
		# switch: a pilot or an Admiral can follow the ship (and then
		# has a pilot's zoom limit) and go free again.
		16:
			if step_t > 2.0:
				_check("closest zoom is 1100 units across", absf(_width() - CameraRig.MIN_VIEW_WIDTH) < 6.0, "%.0f units across" % _width())
				cam.toggle_free()
				var after_one := cam.free
				var limited := cam.zoom_limited()
				cam.toggle_free()
				if role == "admiral":
					_check("Admiral: C follows the ship (pilot zoom limit) and frees it again", not after_one and limited and cam.free, "free after one switch %s, limited %s, free after two %s" % [after_one, limited, cam.free])
				elif role == "pilot":
					_check("pilot: C follows the ship (still the pilot zoom limit) and frees it again", not after_one and limited and cam.free, "free after one switch %s, limited %s, free after two %s" % [after_one, limited, cam.free])
				if role == "admiral":
					_next()
				elif role == "pilot":
					_goto(18)
				else:
					_finish()
		# 17 (Admiral only): the pilot's own keys while the command view is open (mode 3) yield to the card, so one press does one
		# thing: one real R press leaves the repair-kit count alone, and one real 2 press (the energy-shields key) leaves the energy
		# routing alone. (The card's side, the board opening and the squadron queued, is checked in rts_tour_research.)
		17:
			world.view_open = true
			if first:
				# A kit does nothing on a whole ship: hurt the ship first.
				_hurt_ship()
				world.human.buy_kit()
				world.human.buy_kit()
				kits_before = world.human.kit_count()
				energy_before = ship.energy.mode
				_key(KEY_R, true)
				_key(KEY_2, true)
			if step_t > 0.3:
				_key(KEY_R, false)
				_key(KEY_2, false)
				var hud_node := get_tree().root.find_child("Hud", true, false)
				print("PROBE clash in mode 3 (hull %.0f of %.0f): kits %d -> %d, energy mode %d -> %d (the shields key would make it %d), mode3 %s, home base_research key %s, flying use_kit key %s, hud %s" % [ship.hull, ship.hull_max, kits_before, world.human.kit_count(), energy_before, ship.energy.mode, Rules.ENERGY_SHIELDS, world.mode3(), ",".join(KeyMap.effective_keys("home", "base_research")), ",".join(KeyMap.effective_keys("flying", "use_kit")), hud_node != null])
				_check("mode 3: one R press leaves the repair-kit count alone", world.human.kit_count() == kits_before, "kits %d -> %d" % [kits_before, world.human.kit_count()])
				_check("mode 3: one press of the energy-shields digit leaves the energy routing alone", ship.energy.mode == energy_before, "energy mode %d -> %d" % [energy_before, ship.energy.mode])
				_goto(19)
		# 19 (Admiral only): the HUD's clicks still work in mode 3: a click on the repair-kit slot and a click on the energy readout reach the
		# ship as taps of their actions (the last line of the HUD's click(), WorldSpeed.tap), and use a kit and set the energy routing; only
		# the KEYS yield in mode 3.
		19:
			world.view_open = true
			if first:
				_hurt_ship()
				kits_before = world.human.kit_count()
				energy_before = ship.energy.mode
				world.speed.tap("use_kit")
				world.speed.tap("energy_shields")
			if step_t > 0.3:
				_check("mode 3: a click on the repair-kit slot uses a kit", world.human.kit_count() == kits_before - 1 and kits_before > 0, "kits %d -> %d" % [kits_before, world.human.kit_count()])
				_check("mode 3: a click on the energy readout (shields) sets the energy routing", ship.energy.mode == Rules.ENERGY_SHIELDS and energy_before != Rules.ENERGY_SHIELDS, "energy mode %d -> %d" % [energy_before, ship.energy.mode])
				world.view_open = false
				_finish()
		# 18 (pilot seat): the jerk of a following camera at the closest zoom, measured and never judged: the ship flies at 900 units a
		# second and the speed zoom is off; the screen offset of the ship before one world tick, the ship's step across the tick and the
		# offset after each of three camera frames at 144 a second are printed. Only the zoom, the step and a camera move can fail.
		18:
			if first:
				speed_zoom_was = Game.speed_zoom
				Game.speed_zoom = false
				cam.free = false
				cam.target_zoom = cam.zoom_limits().y
			ship.global_position = SPOT_A + FLY * (6.0 + step_t)
			ship.velocity = FLY
			if step_t > 2.5:
				_measure_jerk()
				_measure_smooth()
				_measure_clock()
				_measure_end()
				_goto(20)
		# 20 (pilot seat): the real-clock trace and the process order probe. The engine drives the ticks and the pictures (Engine.max_fps
		# 144); the ship's velocity is set once and the test writes no ship place. _process() notes 30 skipped and then 120 frames.
		20:
			if first:
				_fps_was = Engine.max_fps
				Engine.max_fps = 144
				cam.free = false
				cam.target_zoom = cam.zoom_limits().y
				ship.velocity = FLY
				for tag: String in ["A default priority", "B priority -100"]:
					var p := OrderProbe.new()
					p.tag = tag
					p.sink = _order_log
					if tag.begins_with("B"):
						p.process_priority = -100
					add_child(p)
				_tr_prev = _drawn(ship)
				_tr_on = true
			if _tr_n >= TRACE_SKIP + TRACE_FRAMES:
				_tr_on = false
				Engine.max_fps = _fps_was
				_report_trace()
				Game.speed_zoom = speed_zoom_was
				_finish()
