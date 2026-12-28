extends Node
## WHAT THIS IS: the checks of the cheaper screens (the ship readout, the minimap, the stop cue): each of them does less
## work in a picture, and what a player sees or can do stays as it was.
##
## HOW IT WORKS: drawings are counted through the item's own `draw` signal, so the game holds no counter. One picture is one
## tick under --fixed-fps 60. "In the very picture" means: the act is done right after a drawing (so the HUD's next one of
## its own, 10 times a second, is some pictures away), and the readout must be drawn in the picture that follows the tick
## in which the change shows. A "renewal" is one drawing of the minimap's moving layer inside its kept picture.
##   b1    600 pictures: the minimap's kept picture is renewed 45 to 55 times; its layers sit inside it, the moving one on top.
##   b2    while the camera is dragged on the minimap: 8 to 11 renewals a second.
##   b3    hidden: none; shown again: renewed in that very picture.
##   b4    sizes 80, 100 and 140% at three window sizes: the kept picture has the screen's own pixels, its corner whole,
##         measured against numbers of this check's own.
##   b5    paused: the peek under the pause card, the size, a layer button and a new window size renew it at once.
##   b6    a spectator's viewing team: still renewed 5 times a second, every ship has its mark and no fog is painted.
##   b1f   the fog picture's upload is in the kept picture within a picture of it, also one that comes right after a beat.
##   b6s   a drawing that a new size, a layer button or a new window size asked for takes no new sighting (LastSeen).
##   b7    a quiet ship for 5 s: the readout is drawn 40 to 60 times, not 300 times.
##   b8    shield focus, energy routing and Vent, each by click and by key, and flight assist by key: drawn at once.
##   b9    a first hit, the danger edge, another ship and death: drawn at once.
##   b10   3 s of steady fire: at most 40 drawings, the fades' pictures not counted.
##   b11   the stop cue's plan for 500 fixed states (under and over top speed, both kinds of hull, flight assist on and off) is
##         bit for bit what working out every key gives.
##   b12   with damage_model on: a quiet ship as b7; a part knocked out and a breach opened are drawn at once.
##   b8s   the special's charging, active, cooldown and ready states are drawn at once; a capital ship's focus swing is
##         drawn in every picture.
##   b13   a zone's break flash: drawn in every picture, and once more when it has ended.
##   b14   with damage_model on: a reading that fell and was mended at once keeps its warning.
## A windowless run draws no picture, so nothing here says what the readout looks like.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --no-admiral-ai --no-jungle --force-hud
##   --seed=7 --test=speed1b_check
## (not with --no-pilots or --bot: the human flies no ship then). Once with --variant=damage_model:on as well.
##
## HOW TO READ THE OUTPUT: one "PASS <case>" or "FAIL <case>: <what>" line for each, "INFO" lines with the counts, then
## "speed1b_check: N checks, M failures" and, when all passed, "speed1b_check: 0 failures".
##
## WHO USES IT: main.gd loads it for --test=speed1b_check.

## The switch of the damage model.
const SWITCH := "damage_model"
## How many cases a whole run has: a case that a script error cut short leaves no line, the count tells.
const CASES := 32
## The room (the minimap's own pixels) the kept picture must have round the minimap.
const MARGIN := 40.0

var world: World
var checks := 0
var failures := 0
var _hud: Hud = null
var _started := false
## Drawings of the ship readout so far.
var _draws := 0
## Renewals of the minimap's kept picture so far.
var _renews := 0


func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF


func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 400000 or (not _started and Time.get_ticks_msec() > 60000):
		print("speed1b_check: FAIL timeout (%s)" % ("a case hangs" if _started else "no ship of the human's is flying"))
		get_tree().quit()
		return
	if _started or get_tree().root.find_child("Hud", true, false) == null or world.camera == null:
		return
	if world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship) or not world.human.ship.alive:
		return
	_started = true
	_run()


func _run() -> void:
	await _frames(30)
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	_hud.status.draw.connect(func() -> void: _draws += 1)
	# A panel that is open from the start would hide the minimap: close them all, and say which they were.
	var open: PackedStringArray = []
	for c: Control in [_hud.hangar, _hud.board, _hud.help, _hud.controls, _hud.scoreboard, _hud.pause_menu]:
		if c != null and c.visible:
			open.append(String(c.name))
	print("speed1b_check: INFO panels open at the start: %s" % str(open))
	_hud._close_others(null)
	await _frames(10)
	_stop_case()
	await _minimap_cases()
	await _readout_cases()
	if checks != CASES:
		failures += 1
		print("speed1b_check: FAIL count: %d cases ran, want %d" % [checks, CASES])
	print("speed1b_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("speed1b_check: 0 failures")
	get_tree().quit()


# --- helpers -------------------------------------------------------------------------

func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("speed1b_check: PASS %s" % case_name)
	else:
		failures += 1
		print("speed1b_check: FAIL %s: %s" % [case_name, what])


## Wait until the readout has just been drawn. False when it is not drawn for half a second.
func _after_drawing() -> bool:
	var n := _draws
	for i in 30:
		await get_tree().process_frame
		if _draws != n:
			return true
	return false


## Do `act` right after a drawing, wait for the picture in which `changed` is first true and say whether the readout was
## drawn in it: "" when it was. With `before_tick` the act runs at the start of a tick (a key press, a change by hand).
func _at_once(act: Callable, changed: Callable, before_tick := false) -> String:
	if not await _after_drawing():
		return "no drawing to start from"
	if before_tick:
		await get_tree().physics_frame
		act.call()
		await get_tree().process_frame
	else:
		act.call()
	for i in 6:
		if changed.call():
			var before := _draws
			await get_tree().process_frame
			return "" if _draws > before else "it changed and was not drawn in that picture"
		await get_tree().process_frame
	return "the change never came"


## A small hit from the other side on `s`: the shields take it.
func _hit(s: Ship, amount: float) -> void:
	var d := DamageInfo.new()
	d.kind = Rules.W_BOLT
	d.amount = amount
	d.strength = amount
	d.source_uid = 71
	d.source_team = Rules.enemy_of(s.team)
	d.from_pos = s.global_position + Vector2.from_angle(s.rotation) * 1000.0
	world.combat.apply_damage(s, d)


## Is one of the readout's two short fades running (worked out here, so a game without the repair answers too)?
func _fade_on(s: Ship) -> bool:
	for z in 4:
		if not s.shields.dark and s.shields.flash[z] > 0.0:
			return true
	if s.armour != null:
		for i in s.armour.count:
			var since: float = world.time - s.armour.breach_time[i]
			if since >= 0.0 and since < ShipStatus.ARMOUR_PULSE:
				return true
	return false


## The drawings of 5 quiet seconds: "" when there are 40 to 60.
func _quiet(label: String) -> String:
	await _frames(60)
	var from := _draws
	await _frames(300)
	var n := _draws - from
	print("speed1b_check: INFO %s: %d drawings in 300 quiet pictures" % [label, n])
	return "" if n >= 40 and n <= 60 else "%d drawings in 300 quiet pictures" % n


# --- the stop cue --------------------------------------------------------------------

## The plan with every key worked out: stop_plan() as it was before any key was left out.
func _every_key(s: Ship) -> Dictionary:
	var keys: Array[String] = ["thrust_back", "thrust_forward"]
	if not s.f_line and not s.run_locked():
		keys.append("strafe_left")
		keys.append("strafe_right")
	var action := ""
	var best := Vector2.INF
	var works := false
	for a: String in keys:
		if TurnCues.key_dir(s, a).dot(s.velocity) >= -0.01:
			continue
		works = true
		var off := TurnCues.key_stop(s, a)
		if off.is_finite() and (action == "" or off.length() < best.length() - 0.5):
			best = off
			action = a
	if not works:
		best = TurnCues.key_stop(s, "")
	if not best.is_finite():
		return {}
	return {"action": action, "offset": best, "dist": best.length()}


## A ship of hull `hid` with no pilot, for the plans only.
func _spare(hid: String) -> Ship:
	var p := PilotProfile.new("Spare%d" % world.profiles.size(), world.human_team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	return s


func _stop_case() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var ships: Array[Ship] = [_spare("fighter"), _spare("destroyer")]
	var differ := 0
	var strafe_wins := 0
	var over_top := 0
	var cap_wins := 0
	for i in 500:
		var s: Ship = ships[0] if i % 5 != 0 else ships[1]
		s.rotation = rng.randf_range(-PI, PI)
		s.controls.assist = i % 3 != 0
		var nose := Vector2.from_angle(s.rotation)
		var side := nose.rotated(PI * 0.5) * (1.0 if rng.randf() < 0.5 else -1.0)
		match i % 4:
			# Any course at all, up to twice the top speed.
			0:
				s.velocity = Vector2.from_angle(rng.randf_range(-PI, PI)) * rng.randf_range(0.0, 2.0 * s.f_max)
			# Nearly sideways: round the line where a side key still stops the ship.
			1:
				s.velocity = side * rng.randf_range(20.0, 0.9 * s.f_max) + nose * rng.randf_range(-9.0, 9.0)
			# Over top speed, where the cap shrinks the speed along the nose too.
			2, 3:
				s.velocity = side * rng.randf_range(1.2 * s.f_max, 2.0 * s.f_max) + nose * rng.randf_range(-10.0, 10.0)
		var want := _every_key(s)
		var got := TurnCues.stop_plan(s)
		var same := want.is_empty() == got.is_empty()
		if same and not want.is_empty():
			same = got["action"] == want["action"] and got["offset"] == want["offset"] and got["dist"] == want["dist"]
		if not same:
			differ += 1
		if s.velocity.length() > s.f_max:
			over_top += 1
		if not want.is_empty() and String(want["action"]).begins_with("strafe"):
			strafe_wins += 1
			# A stop that a rule without the top speed's share would have left out: more along the nose than the drag alone takes.
			if absf(s.velocity.dot(nose)) > 5.1:
				cap_wins += 1
	print("speed1b_check: INFO stop plans: 500 states, %d over top speed, %d won by a side key, %d of them only thanks to the cap" % [over_top, strafe_wins, cap_wins])
	_case("b11_stop_plan", "" if differ == 0 and strafe_wins > 20 and cap_wins > 0 else "%d of 500 differ (%d won by a side key, %d thanks to the cap)" % [differ, strafe_wins, cap_wins])


# --- the minimap ---------------------------------------------------------------------

## Wait until the kept picture has just been renewed. False when it is not for a second.
func _after_renewal() -> bool:
	var n := _renews
	for i in 60:
		await get_tree().process_frame
		if _renews != n:
			return true
	return false


## Do `act` right after a renewal and say whether the next picture renews again: "" when it does.
func _renews_at_once(label: String, act: Callable) -> String:
	if not await _after_renewal():
		return " %s: no renewal to start from;" % label
	var before := _renews
	act.call()
	await get_tree().process_frame
	return "" if _renews > before else " %s: not renewed in that picture;" % label


## What the kept picture must be at window size `window` and minimap size `pct`, from numbers of this check's own: the
## screen stretches the 1280 x 720 picture by the smaller of the two ratios, the minimap is 300 pixels square at 100% and
## sits 8 from the right and the bottom edge, and the picture reaches MARGIN further. "" when it is so.
func _fits(mm: Minimap, keep: SubViewport, window: Vector2i, pct: int) -> String:
	var s := minf(float(window.x) / 1280.0, float(window.y) / 720.0)
	var side := 3.0 * float(pct)
	var map_at := Vector2(window) - Vector2.ONE * (8.0 + side) * s
	var from := map_at - Vector2.ONE * MARGIN * s
	var want := (side + 2.0 * MARGIN) * s
	var out := ""
	# Whole pixels: the picture starts on the pixel before `from` and ends on the one after `from + want`; one pixel more
	# is left for where the HUD's own layout rounds at a fractional stretch.
	var more := Vector2(keep.size) - Vector2.ONE * want
	if minf(more.x, more.y) < -0.5 or maxf(more.x, more.y) > 2.5:
		out += " size %s, want %.1f square;" % [str(keep.size), want]
	var corner: Vector2 = mm.get("_corner")
	var off := (corner - from).abs()
	if corner != corner.floor() or off.x > 1.5 or off.y > 1.5:
		out += " corner %s, want %s;" % [str(corner), str(from)]
	var xf := keep.canvas_transform
	if absf(xf.get_scale().x - s) > 0.002 or absf(xf.get_scale().y - s) > 0.002 or (corner + xf.origin - map_at).length() > 0.5:
		out += " the picture's transform is %s (stretch %.4f, the map at %s);" % [str(xf), s, str(map_at)]
	if not is_equal_approx(keep.oversampling_override, mm.get_viewport().get_oversampling()):
		out += " letters at %f, the screen at %f;" % [keep.oversampling_override, mm.get_viewport().get_oversampling()]
	return out


## A sighting is taken on the minimap's own beat only. Each asking for a drawing is done 7 pictures after a sighting, so
## no beat is due (they are 12 pictures apart) and the least time between two sightings has passed.
func _sightings_case(mm: Minimap) -> void:
	var drew := [0]
	var count := func() -> void: drew[0] += 1
	mm.draw.connect(count)
	var what := ""
	var root := get_tree().root
	var resize := func() -> void:
		mm.apply_size()
	var layer := func() -> void:
		mm.toggle_layer(2)
	var window := func() -> void:
		root.size = Vector2i(1366, 657)
	var acts := {"size": resize, "layer button": layer, "window size": window}
	for act_name: String in acts:
		var at: float = mm.last_seen.get("_last")
		for i in 60:
			await get_tree().process_frame
			if float(mm.last_seen.get("_last")) != at:
				break
		at = mm.last_seen.get("_last")
		await _frames(7)
		if float(mm.last_seen.get("_last")) != at:
			what += " %s: a beat came early;" % act_name
			continue
		var before: int = drew[0]
		(acts[act_name] as Callable).call()
		await _frames(2)
		if drew[0] == before:
			what += " %s: no drawing;" % act_name
		if float(mm.last_seen.get("_last")) != at:
			what += " %s: a new sighting;" % act_name
	mm.toggle_layer(2)
	root.size = Vector2i(1280, 720)
	mm.draw.disconnect(count)
	_case("b6s_sightings", what)
	await _frames(30)


## How long after each upload of the fog picture the kept picture is renewed.
func _fog_case() -> void:
	var fog := world.get_node_or_null("FogView") as Sprite2D
	if fog == null or fog.texture == null:
		_case("b1f_follows_fog", "no fog picture")
		return
	var ups := [0]
	var count := func() -> void: ups[0] += 1
	fog.texture.changed.connect(count)
	await _frames(60)
	var seen: int = ups[0]
	var renewed := _renews
	var waiting := 0
	var uploads := 0
	var late := 0
	for i in 300:
		await get_tree().process_frame
		if ups[0] != seen:
			seen = ups[0]
			uploads += 1
			waiting = 2
		if _renews != renewed:
			renewed = _renews
			waiting = 0
		elif waiting > 0:
			waiting -= 1
			if waiting == 0:
				late += 1
	fog.texture.changed.disconnect(count)
	print("speed1b_check: INFO %d fog uploads in 300 pictures, %d not in the kept picture within one" % [uploads, late])
	_case("b1f_follows_fog", "" if uploads >= 15 and late == 0 else "%d uploads, %d late" % [uploads, late])
	# An upload one picture after a beat: a whole beat away from the next one, and still renewed in that picture.
	var what := " no renewal to start from;"
	if await _after_renewal():
		await get_tree().process_frame
		var before := _renews
		fog.texture.emit_changed()
		await get_tree().process_frame
		what = "" if _renews > before else " an upload one picture after a beat was not renewed in that picture"
	_case("b1f_upload_after_beat", what)


func _minimap_cases() -> void:
	var mm: Minimap = _hud.minimap
	await _frames(30)
	await _sightings_case(mm)
	var keep := mm.get("_keep") as SubViewport
	var live := mm.get("_live") as Control
	if keep == null or live == null:
		for case_id: String in ["b1_renewals", "b1_layers", "b1f_follows_fog", "b1f_upload_after_beat", "b2_drag", "b3_hidden", "b4_sizes", "b5_paused", "b6_spectator"]:
			_case(case_id, "the minimap has no kept picture")
		return
	live.draw.connect(func() -> void: _renews += 1)
	await _frames(30)

	var from := _renews
	await _frames(600)
	var n := _renews - from
	print("speed1b_check: INFO %d renewals in 600 pictures" % n)
	_case("b1_renewals", "" if n >= 45 and n <= 55 else "%d renewals in 600 pictures" % n)
	var stills := 0
	var wrong := 0
	for c in mm.find_children("*", "Control", true, false):
		if c is MinimapStill:
			stills += 1
			if c.get_parent() != live.get_parent() or c.get_index() > live.get_index():
				wrong += 1
	print("speed1b_check: INFO %d still layers" % stills)
	_case("b1_layers", "" if stills == world.nodes.size() + 2 and wrong == 0 and keep.is_ancestor_of(live) else "%d still layers, %d out of place" % [stills, wrong])
	await _fog_case()

	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = mm.size * 0.5
	mm._gui_input(press)
	await _frames(20)
	from = _renews
	for i in 60:
		var move := InputEventMouseMotion.new()
		move.position = mm.size * (0.4 + 0.2 * float(i) / 60.0)
		mm._gui_input(move)
		await get_tree().process_frame
	n = _renews - from
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = mm.size * 0.5
	mm._gui_input(release)
	print("speed1b_check: INFO %d renewals in 60 pictures of a drag" % n)
	_case("b2_drag", "" if n >= 8 and n <= 11 else "%d renewals in a second of dragging" % n)

	_hud.visible = false
	await _frames(2)
	from = _renews
	await _frames(120)
	var hidden := _renews - from
	from = _renews
	_hud.visible = true
	await get_tree().process_frame
	_case("b3_hidden", "" if hidden == 0 and _renews > from else "%d renewals while hidden, %d in the picture it was shown again" % [hidden, _renews - from])

	var root := get_tree().root
	var bad := ""
	var scales: Array = []
	for window: Vector2i in [Vector2i(1280, 720), Vector2i(1366, 657), Vector2i(1920, 1080)]:
		root.size = window
		for pct: int in [80, 100, 140]:
			Game.minimap_pct = pct
			mm.apply_size()
			await _frames(30)
			var misfit := _fits(mm, keep, window, pct)
			if misfit != "":
				bad += " %s at %d%%:%s" % [str(window), pct, misfit]
		scales.append(snappedf((mm.get_viewport().get_final_transform() * mm.get_global_transform_with_canvas()).get_scale().x, 0.001))
	root.size = Vector2i(1280, 720)
	Game.minimap_pct = 100
	mm.apply_size()
	await _frames(30)
	print("speed1b_check: INFO screen pixels per minimap pixel at the three windows: %s" % str(scales))
	_case("b4_sizes", bad if bad != "" or scales[0] != scales[2] else " the window sizes changed nothing: %s" % str(scales))

	_hud._toggle_pause_menu()
	await _frames(30)
	var pm := _hud.pause_menu
	var what := "" if get_tree().paused and not mm.visible else " the pause card did not hide the minimap;"
	var was := _renews
	pm._peek_minimap()
	await get_tree().process_frame
	if _renews == was:
		what += " peek: not renewed in that picture;"
	var bigger := func() -> void:
		Game.minimap_pct = 110
		mm.apply_size()
	what += await _renews_at_once("size", bigger)
	var layer := func() -> void:
		mm.toggle_layer(0)
	what += await _renews_at_once("layer button", layer)
	mm.toggle_layer(0)
	await _frames(30)
	if not await _after_renewal():
		what += " no renewal before the new window size;"
	was = _renews
	root.size = Vector2i(1366, 657)
	await _frames(2)
	if _renews == was:
		what += " new window size: not renewed;"
	what += _fits(mm, keep, Vector2i(1366, 657), 110)
	root.size = Vector2i(1280, 720)
	Game.minimap_pct = 100
	mm.apply_size()
	pm.resume()
	await _frames(30)
	_case("b5_paused", what)

	# (The two numbers are read by name, so that a game without them still compiles this check.)
	var fog_before: bool = mm.get("fog_drawn") == true
	var team := world.viewer_team
	world.viewer_team = -1
	await _frames(12)
	var fogged := [0]
	var thin := [0]
	var look := func() -> void:
		var ships := 0
		for u: Unit in world.units:
			if u.alive and u.kind == Unit.K_SHIP:
				ships += 1
		if mm.get("fog_drawn") == true:
			fogged[0] += 1
		if ships == 0 or int(mm.get("marks_drawn")) < ships:
			thin[0] += 1
	live.draw.connect(look)
	from = _renews
	await _frames(120)
	n = _renews - from
	live.draw.disconnect(look)
	world.viewer_team = team
	print("speed1b_check: INFO spectator: %d renewals, the fog in %d of them, fewer marks than ships in %d" % [n, fogged[0], thin[0]])
	var spec := "" if n >= 8 and n <= 11 else " %d renewals in 120 pictures;" % n
	if not fog_before:
		spec += " the pilot's drawing had no fog to begin with;"
	if fogged[0] > 0 or thin[0] > 0:
		spec += " the fog drawn %d times, fewer marks than ships %d times;" % [fogged[0], thin[0]]
	_case("b6_spectator", spec)
	await _frames(12)


# --- the ship readout ----------------------------------------------------------------

func _readout_cases() -> void:
	var s: Ship = world.human.ship
	var status: ShipStatus = _hud.status
	_case("b7_quiet", await _quiet("damage model off"))

	# b8: each by click and by key.
	var front := Rules.FOCUS_FRONT
	var left := Rules.FOCUS_LEFT
	s.focus_cd = 0.0
	_case("b8_focus_click", await _at_once(func() -> void: status.click_part("shield_0"),
		func() -> bool: return s.shields.focus == front))
	await _frames(20)
	s.focus_cd = 0.0
	_case("b8_focus_key", await _at_once(func() -> void: Input.action_press("shield_left"),
		func() -> bool: return s.shields.focus == left, true))
	Input.action_release("shield_left")
	await _frames(20)
	s.energy_cd = 0.0
	_case("b8_mode_click", await _at_once(func() -> void: status.click_part("energy_0"),
		func() -> bool: return s.energy.mode == Rules.ENERGY_WEAPONS))
	await _frames(20)
	s.energy_cd = 0.0
	_case("b8_mode_key", await _at_once(func() -> void: Input.action_press("energy_thrusters"),
		func() -> bool: return s.energy.mode == Rules.ENERGY_THRUSTERS, true))
	Input.action_release("energy_thrusters")
	await _frames(20)
	s.energy.value = 0.0
	_case("b8_vent_click", await _at_once(func() -> void: status.click_part("vent"),
		func() -> bool: return s.venting))
	s.venting = false
	await _frames(20)
	s.energy.value = 0.0
	_case("b8_vent_key", await _at_once(func() -> void: Input.action_press("vent"),
		func() -> bool: return s.venting, true))
	Input.action_release("vent")
	s.venting = false
	s.energy.value = s.energy.max_value
	await _frames(20)
	var assist := s.assist
	_case("b8_assist_key", await _at_once(func() -> void: Input.action_press("assist_toggle"),
		func() -> bool: return s.assist != assist, true))
	Input.action_release("assist_toggle")
	await _frames(20)
	# The special's three states, written by hand (the ship's own tick counts them down).
	var states := ""
	states += await _at_once(func() -> void: s.charge_t = 2.0, func() -> bool: return s.charge_t > 0.0, true)
	await _frames(20)
	var to_active := func() -> void:
		s.charge_t = 0.0
		s.special_t = 2.0
	states += await _at_once(to_active, func() -> bool: return s.charge_t <= 0.0 and s.special_t > 0.0, true)
	await _frames(20)
	var to_cooldown := func() -> void:
		s.special_t = 0.0
		s.special_cd = 2.0
	states += await _at_once(to_cooldown, func() -> bool: return s.special_t <= 0.0 and s.special_cd > 0.0, true)
	s.special_cd = 0.0
	_case("b8s_special_states", states)
	# The special turns ready when the battery holds enough for it: set by hand, the cooldown being over.
	s.energy.value = 0.0
	await _frames(20)
	var filled := func() -> void:
		s.energy.value = s.energy.max_value
	_case("b8s_special_ready", await _at_once(filled, func() -> bool: return s.special_ready(), true))
	await _frames(60)

	# b9: the things nobody presses.
	var hit_at := s.last_damage_time
	_case("b9_first_hit", await _at_once(func() -> void: _hit(s, 0.5),
		func() -> bool: return s.last_damage_time != hit_at))
	await _frames(60)
	var role := world.human_role
	var to_admiral := func() -> void:
		world.human_role = "admiral"
		s.last_hull_damage_time = world.time
	_case("b9_danger_edge", await _at_once(to_admiral, func() -> bool: return status.under_fire()))
	world.human_role = role
	s.last_hull_damage_time = -999.0
	await _frames(60)

	# b10: 3 s of steady fire.
	var drawn := 0
	var fades := 0
	var hits := 0
	var last := _draws
	for i in 180:
		var at := s.last_damage_time
		_hit(s, 0.2)
		if s.last_damage_time != at:
			hits += 1
		var fade := _fade_on(s)
		await get_tree().process_frame
		if fade:
			fades += 1
		else:
			drawn += _draws - last
		last = _draws
	print("speed1b_check: INFO steady fire: %d hits in 180 pictures, %d drawings, %d pictures of fades left out" % [hits, drawn, fades])
	_case("b10_steady_fire", "" if hits > 150 and drawn >= 20 and drawn <= 40 else "%d hits, %d drawings, %d fade pictures" % [hits, drawn, fades])
	await _frames(60)

	# b13: a broken zone's flash, written by hand: drawn in every picture and once more when it is over.
	await get_tree().physics_frame
	s.shields.flash[0] = 0.4
	await get_tree().process_frame
	var lit := 0
	var lit_drawn := 0
	var ended := false
	var end_drawn := false
	last = _draws
	for i in 40:
		var flash: float = s.shields.flash[0]
		await get_tree().process_frame
		var here := _draws > last
		last = _draws
		if flash > 0.0:
			lit += 1
			if here:
				lit_drawn += 1
		elif not ended:
			ended = true
			end_drawn = here
	print("speed1b_check: INFO flash: %d pictures, %d of them drawn, drawn once more: %s" % [lit, lit_drawn, str(end_drawn)])
	_case("b13_flash_end", "" if lit >= 15 and lit_drawn == lit and end_drawn else "%d pictures of flash, %d drawn, the last drawing %s" % [lit, lit_drawn, str(end_drawn)])
	await _frames(30)

	var other: Ship = null
	var p := PilotProfile.new("Other", world.human_team, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	other = world.launch(p)
	other.controller = null
	_case("b9_other_ship", await _at_once(func() -> void: status.set_ship(other),
		func() -> bool: return status.ship == other))
	await _frames(20)
	_case("b9_death", await _at_once(func() -> void: world.combat.kill(s, DamageInfo.new()),
		func() -> bool: return not s.alive))
	await _frames(20)
	await _model_cases()


## The same readout with the damage model on: the human in a new Destroyer.
func _model_cases() -> void:
	var had: bool = Game.variants.has(SWITCH)
	var was: Variant = Game.variants.get(SWITCH)
	Game.variants[SWITCH] = "on"
	var h := world.human
	if h.ship != null and is_instance_valid(h.ship) and h.ship.alive:
		world.try_dock(h.ship, true)
	h.state = "docked"
	h.hull_id = "destroyer"
	var s := world.launch(h)
	s.global_position = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	await _frames(20)
	var reached := _hud.status.ship == s and s.parts != null and s.air_crew != null and not _hud.status.life_now().is_empty()
	print("speed1b_check: INFO model on reached: %s" % str(reached))
	var what := await _quiet("damage model on")
	_case("b12_model_quiet", what if reached else "the readout does not show a ship of the damage model")
	var knock_out := func() -> void:
		s.parts.hp[0] = 0
		s.parts.offline[0] = 1
		s.parts.since[0] = int(s.parts.tick_n)
	_case("b12_model_part", await _at_once(knock_out, func() -> bool: return s.parts.state(0) == ShipSystems.OFF, true))
	await _frames(60)
	# b14: a section lost and put back within a picture or two: the warning stays.
	await get_tree().physics_frame
	s.armour.a_hp[3] = 0
	await get_tree().process_frame
	await get_tree().physics_frame
	s.armour.a_hp[3] = s.armour.a_max[3]
	await _frames(12)
	var fell: PackedStringArray = _hud.status.meter_step().get("fell", PackedStringArray())
	_case("b14_fall_kept", "" if fell.has("survival") else "the readings named as fallen: %s" % str(fell))
	# b8s: a capital ship's focus swings for 3 s: every picture is drawn.
	await _frames(200)
	s.focus_cd = 0.0
	_hud.status.click_part("shield_0")
	await _frames(3)
	var from := _draws
	await _frames(60)
	var swung := _draws - from
	print("speed1b_check: INFO focus swing: %.1f s, %d drawings in 60 pictures, %.1f s left" % [s.shields.swing_s, swung, s.shields.swing_left])
	_case("b8s_focus_swing", "" if s.shields.swing_left > 0.0 and swung >= 58 else "%d drawings in 60 pictures of a swing, %.1f s left" % [swung, s.shields.swing_left])
	await _frames(200)
	var breach := func() -> void:
		s.armour.a_hp[2] = 0
		s.air_crew.open_breach(2, 7, null)
	_case("b12_model_breach", await _at_once(breach, func() -> bool: return s.air_crew.open.size() > 0, true))
	if had:
		Game.variants[SWITCH] = was
	else:
		Game.variants.erase(SWITCH)
