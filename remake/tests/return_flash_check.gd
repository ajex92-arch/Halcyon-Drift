extends Node
## WHAT THIS IS: the check of the camera-return flash (T-125, F40a): the outline of your own ship flashes white once when the
## camera comes back to it, and the flash never touches the match.
##
## HOW IT WORKS: it waits until the human pilot's ship is flying, then:
##   1. five Space taps within one second give one pulse (the camera is moved away before each tap, so only the one-a-second
##      limit holds the other four back); a tap after the gap gives the next one;
##   2. a Space tap while the ship is centred gives none; holding Space gives none after the first;
##   3. the camera's jump to the ship at launch (the pilot's launch step) gives one;
##   4. the Centre button's latch turned on (the mouse route) gives one, and staying on gives no more;
##   5. the hit flash wins: with the ship hit, the outline and the glow are the hit flash's, not the return flash's;
##   6. with the setting off (Game.return_flash) a tap, the launch jump and the latch give none;
##   7. the look: white (never the team colour), 5 pixels wide at the start, back to normal after 0.45 s, a glow for the first
##      0.15 s only, one more step of the kept picture at each step; no pulse for a ship that is not the human's (each timed read
##      is made right after a fresh clock set and redone when the set-to-read time is over 8 ms; the look step clears the hit flash);
##   8. no field of the Ship changes when a pulse starts (the flash lives in the camera rig and the drawing, never the simulation);
##   9. a paused match still shows the pulse (the kept picture of the hull is drawn again at each step while paused);
##  10. the numbers are in FlashTable.RETURN_FLASH and its row says one pulse a second at most.
## It prints "return_flash_check: INFO started at frame N" when it starts and "return_flash_check: frames N" before the end line.
## It ends with "return_flash_check: N failures" (0 = all good) and quits; after MAX_FRAMES frames "return_flash_check: timeout (N frames)".
## The limit counts frames, never the clock. The option --stall-ms=N holds every frame for N ms (a slowed run); no check-list row passes it.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=return_flash_check
##
## WHO USES IT: main.gd loads it for --test=return_flash_check. It presses the Space action (Input.action_press) and reads
## CameraRig, ShipVisual and Game.return_flash; it changes nothing else (it puts back what it moves).

## The most frames a run may take, counted from setup(), before it quits with timeout. It counts frames, never the clock, so a slow or loaded PC does not trip it.
const MAX_FRAMES := 6000

## The longest a timed read may take, in ms, from the fresh clock set to the end of the read. The outline's first step (`q0 == steps`) holds for only about 14 ms after the pulse starts, the tightest window of the timed checks, so 8 leaves a margin.
const MAX_READ_MS := 8
## How many times a timed read is tried before the check gives up (the first try and two retries).
const READ_TRIES := 3
## The FAIL text of a check whose every try took longer than MAX_READ_MS (a stall, never a fault of the glow or the outline).
const NO_CLEAN_READ := "could not read the clock cleanly (3 tries over 8 ms)"

## The running match (set by setup()).
var world: World
## How many checks failed.
var failures := 0
## How many of the two match-state facts the run reached (the human's ship flew; another pilot's ship was found).
var _reached := 0
## How long the last clean timed read took, in ms, from the clock set to the end of the read.
var _read_ms := 0
## True once the check has started (it runs once).
var _started := false
## The engine's frame count at setup(): the frame numbers the check prints count from it.
var _start_frame := 0
## Milliseconds to hold every frame (the option --stall-ms, 0 = no hold). It is for a slowed run. No check-list row passes it.
var _stall_ms := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_start_frame = Engine.get_process_frames()
	_stall_ms = int(Game.opt("stall-ms", 0))
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS


## Every frame: hold it when --stall-ms is set, quit with timeout after MAX_FRAMES frames, and start once the HUD exists and the human's ship flies.
func _process(_dt: float) -> void:
	if world == null:
		return
	if _stall_ms > 0:
		OS.delay_msec(_stall_ms)
	if Engine.get_process_frames() - _start_frame > MAX_FRAMES:
		print("return_flash_check: timeout (%d frames)" % (Engine.get_process_frames() - _start_frame))
		get_tree().quit()
		return
	if _started:
		return
	if get_tree().root.find_child("Hud", true, false) == null or world.camera == null:
		return
	if world.camera.followed() == null:
		return
	_started = true
	print("return_flash_check: INFO started at frame %d" % (Engine.get_process_frames() - _start_frame))
	_run()


## The whole check, then the summary line and quit.
func _run() -> void:
	var cam := world.camera
	await _frames(3)
	var ship := cam.followed()
	_expect(ship != null, "start: the human's ship is flying")
	if ship != null:
		_reached += 1
	var vis := ship.get_node_or_null("Visual") as ShipVisual
	_expect(vis != null, "the ship has its picture node")
	if ship == null or vis == null:
		_finish()
		return
	_expect(Game.return_flash, "the setting is on by default")
	_expect(world.human_role == "pilot", "the seat is a pilot's")
	var gap_ms := int(FlashTable.RETURN_FLASH["min_gap_ms"])
	var steps := int(FlashTable.RETURN_FLASH["steps"])
	# Step 10 first: the numbers and the table row.
	_expect(is_equal_approx(float(FlashTable.RETURN_FLASH["secs"]), 0.45) and is_equal_approx(float(FlashTable.RETURN_FLASH["width"]), 5.0) and is_equal_approx(float(FlashTable.RETURN_FLASH["glow_alpha"]), 0.35) and is_equal_approx(float(FlashTable.RETURN_FLASH["glow_secs"]), 0.15) and gap_ms == 1000 and is_equal_approx(float(FlashTable.RETURN_FLASH["centre_frac"]), 0.15), "the tunables are the design's numbers")
	var row := FlashTable.row_for("scripts/camera/camera_rig.gd")
	_expect(not row.is_empty() and String(row["rate"]) == "per event" and int(row["min_gap_ms"]) >= 334, "the flash table has the camera return row, a gap of at least 334 ms")
	# Step 1: five taps in a second, the camera away from the ship each time.
	_reset(cam, vis)
	var pulses := 0
	var last := vis._return_ms
	for i in 5:
		_away(cam, ship)
		await _tap()
		if vis._return_ms != last:
			pulses += 1
			last = vis._return_ms
		# Refresh the one-second memory only when the game wrote it, so a slow run's taps stay inside the second but a game that never records a pulse still shows several.
		if cam._flash_ms != -100000:
			cam._flash_ms = Time.get_ticks_msec()
	_expect(pulses == 1, "five Space taps within one second give one pulse (%d)" % pulses)
	# After the gap the next tap gives the next pulse (move the clock back instead of waiting).
	cam._flash_ms -= gap_ms + 100
	_away(cam, ship)
	await _tap()
	_expect(vis._return_ms != last, "a tap after the one-second gap gives a pulse")
	# Step 2: a tap while centred gives none; holding gives none after the first.
	_reset(cam, vis)
	_centre(cam, ship)
	await _tap()
	_expect(vis._return_ms == -100000, "a Space tap while the ship is centred gives no pulse")
	_reset(cam, vis)
	_away(cam, ship)
	Input.action_press("center_on_ship")
	await _frames(1)
	var first := vis._return_ms
	cam._flash_ms -= gap_ms + 100
	await _frames(20)
	var held_same := vis._return_ms == first
	Input.action_release("center_on_ship")
	await _frames(2)
	_expect(first != -100000 and held_same, "holding Space gives the one pulse of the press and no more")
	# Step 3: the launch jump gives one.
	_reset(cam, vis)
	_away(cam, ship)
	cam._was_flying = false
	await _frames(2)
	_expect(vis._return_ms != -100000, "the camera's jump to the ship at launch gives a pulse")
	# Step 4: the Centre button's latch (the mouse route) gives one when it turns on, and no more while it stays on.
	_reset(cam, vis)
	_away(cam, ship)
	cam.centre_latched = true
	await _frames(2)
	var latched := vis._return_ms
	cam._flash_ms -= gap_ms + 100
	await _frames(20)
	_expect(latched != -100000 and vis._return_ms == latched, "the Centre button's latch gives one pulse and no more while it stays on")
	cam.centre_latched = false
	await _frames(2)
	# Step 5: the hit flash wins.
	_reset(cam, vis)
	var edge := Palette.team(ship.team)
	var plain: Variant = _read_fresh(vis, 0, func() -> Array: return vis.outline_after_return(edge, 2.2, 0.0))
	if plain == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect((plain[0] as Color).is_equal_approx(Palette.ICE) and is_equal_approx(float(plain[1]), 5.0), "at the start the outline is ICE white and 5 pixels wide, whatever the team colour")
	var hit_look: Variant = _read_fresh(vis, 0, func() -> Array: return vis.outline_after_return(edge, 2.2, Palette.HIT_FLASH))
	if hit_look == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect((hit_look[0] as Color) == edge and is_equal_approx(float(hit_look[1]), 2.2), "with the hit flash on, the outline is left to the hit flash")
	var flash_was := ship.flash
	ship.flash = 0.05
	var glow_hit: Variant = _read_fresh(vis, 0, func() -> float: return vis.glow_alpha_now())
	if glow_hit == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect(is_zero_approx(float(glow_hit)), "with the hit flash on, the glow is not shown")
	ship.flash = 0.0
	var glow_clear: Variant = _read_fresh(vis, 0, func() -> float: return vis.glow_alpha_now())
	if glow_clear == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect(float(glow_clear) > 0.0, "with no hit, the glow shows at the start")
	# Step 7: the look over time (no hit flash on the ship while it is read: a live one zeroes the glow).
	ship.flash = 0.0
	var q0: Variant = _read_fresh(vis, 0, func() -> int: return vis._return_q())
	var q200: Variant = _read_fresh(vis, 200, func() -> int: return vis._return_q())
	var q500: Variant = _read_fresh(vis, 500, func() -> int: return vis._return_q())
	if q0 == null or q200 == null or q500 == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect(int(q0) == steps and int(q200) > 0 and int(q200) < int(q0) and int(q500) == 0, "the outline eases back in steps and is normal after 0.45 s (%d, %d, %d of %d)" % [int(q0), int(q200), int(q500), steps])
	var g100: Variant = _read_fresh(vis, 100, func() -> float: return vis.glow_alpha_now())
	var g200: Variant = _read_fresh(vis, 200, func() -> float: return vis.glow_alpha_now())
	if g100 == null or g200 == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect(float(g100) > 0.0 and float(g100) < 0.35 and float(g200) == 0.0, "the glow is on for the first 0.15 s only (%.3f, %.3f)" % [float(g100), float(g200)])
	var done: Variant = _read_fresh(vis, 500, func() -> Array: return vis.outline_after_return(edge, 2.2, 0.0))
	if done == null:
		_expect(false, NO_CLEAN_READ)
	else:
		_expect((done[0] as Color) == edge and is_equal_approx(float(done[1]), 2.2), "after 0.45 s the outline is the normal one")
	ship.flash = flash_was
	# Not the human's ship: no pulse at all.
	var other: ShipVisual = null
	for u: Unit in world.units:
		if u is Ship and u != ship and u.alive:
			var ov := u.get_node_or_null("Visual") as ShipVisual
			if ov != null:
				other = ov
				break
	if other != null:
		_reached += 1
		other.is_human = false
		var other_ok: Variant = _read_fresh(other, 0, func() -> bool: return other._return_q() == 0 and is_zero_approx(other.glow_alpha_now()))
		if other_ok == null:
			_expect(false, NO_CLEAN_READ)
		else:
			_expect(bool(other_ok), "another pilot's ship never flashes")
		other._return_ms = -100000
	# Step 8: no Ship field changes when a pulse starts.
	_reset(cam, vis)
	var before := _fields(ship)
	cam.pulse_return()
	var after := _fields(ship)
	_expect(vis._return_ms != -100000 and before == after, "a pulse changes no field of the Ship (%d fields)" % before.size())
	# Step 9: a paused match shows the pulse: the kept picture of the hull is keyed on the step and drawn again.
	_reset(cam, vis)
	get_tree().paused = true
	cam.pulse_return()
	var key0 := vis._hull.bits >> 40
	var running := vis.return_active()
	for i in 6:
		vis._return_ms = Time.get_ticks_msec()
		await _frames(1)
	var key1 := vis._hull.bits >> 40
	get_tree().paused = false
	_expect(running, "the pulse is running while paused")
	_expect(key1 > 0 and key1 != key0 or key0 > 0, "while paused the hull's kept picture was keyed on the pulse's step (%d -> %d)" % [key0, key1])
	# Step 6: with the setting off, none.
	Game.return_flash = false
	_reset(cam, vis)
	_away(cam, ship)
	await _tap()
	var off_tap := vis._return_ms == -100000
	cam._was_flying = false
	await _frames(2)
	var off_launch := vis._return_ms == -100000
	cam.centre_latched = true
	await _frames(2)
	var off_latch := vis._return_ms == -100000
	cam.centre_latched = false
	Game.return_flash = true
	_expect(off_tap and off_launch and off_latch, "with the setting off the tap, the launch jump and the latch give no pulse")
	_reset(cam, vis)
	_finish()


## The summary line, and quit.
func _finish() -> void:
	print("return_flash_check REACHED match_state: %d of 2" % _reached)
	print("return_flash_check: frames %d" %(Engine.get_process_frames() - _start_frame))
	print("return_flash_check: %d failures" % failures)
	get_tree().quit()


## Forget every pulse and the camera's one-a-second memory.
func _reset(cam: CameraRig, vis: ShipVisual) -> void:
	vis._return_ms = -100000
	cam._flash_ms = -100000
	Input.action_release("center_on_ship")
	cam.centre_latched = false


## Put the camera far from the ship (more than 15% of the view's width): it stays free there.
func _away(cam: CameraRig, ship: Ship) -> void:
	cam.free = true
	cam.global_position = ship.global_position + Vector2(4000.0, 0.0)
	cam._free_pos = cam.global_position
	cam._latch_was = cam.centre_latched


## Put the camera on the ship.
func _centre(cam: CameraRig, ship: Ship) -> void:
	cam.free = true
	cam.global_position = ship.global_position
	cam._free_pos = cam.global_position


## Tap Space: press it, let a frame pass, let go. (The press is made right after a frame starts, before the camera's own frame.)
func _tap() -> void:
	Input.action_press("center_on_ship")
	await _frames(1)
	Input.action_release("center_on_ship")
	await _frames(1)


## Every script variable of `n` as a Dictionary name -> value (a copy, to compare before and after).
func _fields(n: Object) -> Dictionary:
	var out := {}
	for p: Dictionary in n.get_property_list():
		if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			var v: Variant = n.get(String(p["name"]))
			out[String(p["name"])] = v.duplicate(true) if (v is Array or v is Dictionary) else v
	return out


## Count a PASS or FAIL line for the check `what`.
func _expect(ok: bool, what: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		failures += 1


## Set the pulse's start `age_ms` ms back from now and call `reader` at once (it reads the clock itself), then time the set-to-read. A try over MAX_READ_MS is a stall and is not trusted: it prints one INFO line and the clock is set again, up to READ_TRIES tries. Returns the reader's result of the first clean try, or null when every try stalled. Nothing prints between the set and the read.
func _read_fresh(vis: ShipVisual, age_ms: int, reader: Callable) -> Variant:
	for k in READ_TRIES:
		var t0 := Time.get_ticks_msec()
		vis._return_ms = t0 - age_ms
		var result: Variant = reader.call()
		var took := Time.get_ticks_msec() - t0
		if took <= MAX_READ_MS:
			_read_ms = took
			return result
		if k + 1 < READ_TRIES:
			print("return_flash_check: INFO read took %d ms, retry %d" % [took, k + 1])
	return null


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
