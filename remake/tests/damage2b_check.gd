extends "res://tests/damage_faults_check.gd"
##   godot --headless --path . --fixed-fps 60 -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=damage2b_check

var _force := ""
var _meter: Script = load("res://scripts/data/ship_meter.gd")
var _status: Script = load("res://scripts/ui/ship_status.gd")


func _case(ok: bool, case_name: String, what: String) -> void:
	checks += 1
	if ok:
		print("damage2b_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage2b_check: FAIL %s: %s" % [case_name, what])


func _launch(hid: String, mode: String, team: int = 1) -> Ship:
	return super(hid, _force if _force != "" else mode, team)


func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	var had := Game.variants.has("damage_model")
	var was = Game.variants.get("damage_model", null)
	_pick_direction()
	_right_click()
	_held_view()
	_taps()
	_launch_held()
	_hidden()
	_rock_then_rack()
	_early_rock()
	_lost_counted()
	_reset_alone()
	_off_rack()
	_dock_after_repair()
	_climb_arc()
	_help_words()
	_viewer_and_reads()
	_minimal_key()
	_panel_asks()
	if had:
		Game.variants["damage_model"] = was
	else:
		Game.variants.erase("damage_model")
	print("damage2b_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage2b_check: 0 failures")
	get_tree().quit()


func _click(s: Ship) -> Array:
	var pc := PlayerController.new(world)
	world.mouse_fire = true
	world.mouse_special = true
	s.controls.cancel_run = false
	s.controls.special = false
	pc.update(s, DT)
	var got := [s.controls.cancel_run, s.controls.special]
	world.mouse_fire = false
	world.mouse_special = false
	return got


func _right_click() -> void:
	for v: Array in [["on", true, "rc-broken-rack-special"], ["off", false, "rc-whole-rack-cancels"], ["on", false, "rc-healthy-on-cancels"]]:
		var s := _launch("bomber", v[0], 0)
		_press(s, true, 2)
		var on0 := s.run_on()
		if v[1]:
			_gun(s, 2)
		var got := _click(s)
		var want := [false, true] if v[1] else [true, false]
		_case(on0 and got == want and (s.parts == null) == (v[0] == "off"), v[2], "run %s, [cancel, special] %s" % [on0, got])
		_retire(s)


func _seat_tick(pc: PlayerController, s: Ship, mouse: bool, view: bool) -> bool:
	world.view_open = view
	world.mouse_fire = mouse
	pc.update(s, DT)
	var fire: bool = s.controls.fire
	s._requests()
	s._weapons(DT)
	return fire


func _held_view() -> void:
	var role := world.human_role
	var view := world.view_open
	var s := _launch("lance", "on", 0)
	world.human_role = "admiral"
	var pc := PlayerController.new(world)
	_gun(s, 2)
	_tick(s, true)
	_gun(s, 0)
	var before := _seat_tick(pc, s, true, false)
	_seat_tick(pc, s, true, true)
	var after := _seat_tick(pc, s, true, false)
	_case(before and not after, "held-view-stays-void", "fire before %s, after the view %s" % [before, after])
	_seat_tick(pc, s, false, false)
	var again := _seat_tick(pc, s, true, false)
	_case(again, "held-view-new-press", "fire on a new press %s" % again)
	_retire(s)
	# The button is up at this launch: one already down then would be void on its own (see PlayerController._init()).
	world.mouse_fire = false
	s = _launch("lance", "on", 0)
	pc = PlayerController.new(world)
	_seat_tick(pc, s, true, false)
	_seat_tick(pc, s, true, true)
	var held := _seat_tick(pc, s, true, false)
	_case(held, "held-view-no-wait", "fire after the view %s" % held)
	_retire(s)
	world.mouse_fire = false
	world.view_open = view
	world.human_role = role


## One left button event through the world's own handlers: a press by _unhandled_input(), a release by _input().
func _button(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	if down:
		world._unhandled_input(e)
	else:
		world._input(e)


## Let go and press again with no tick between (at slow play several such events fall between two ticks).
func _taps() -> void:
	for taps: int in [1, 2]:
		var s := _launch("lance", "on", 0)
		var pc := PlayerController.new(world)
		_button(true)
		_seat_tick(pc, s, world.mouse_fire, false)
		for _i in taps:
			_button(false)
			_button(true)
		var got := []
		for _i in 3:
			got.append(_seat_tick(pc, s, world.mouse_fire, false))
		_case(got == [false, true, true], "tap-between-ticks" if taps == 1 else "taps-read-once", "fire at the three ticks after %s" % str(got))
		_button(false)
		_retire(s)


func _launch_held() -> void:
	var role := world.human_role
	var view := world.view_open
	world.human_role = "admiral"
	var s := _launch("lance", "on", 0)
	var p: PilotProfile = s.profile
	var pc := PlayerController.new(world)
	_gun(s, 2)
	_tick(s, true)
	_seat_tick(pc, s, true, true)
	_gun(s, 0)
	s.global_position = world.mothership(s.team).global_position
	s.controls.dock = true
	s._requests()
	var s2: Ship = world.launch(p) if p.state == "docked" else null
	var got := []
	if s2 != null:
		pc = PlayerController.new(world)
		s2.controller = null
		s2.fill_energy()
		got = [_seat_tick(pc, s2, true, false), _seat_tick(pc, s2, false, false), _seat_tick(pc, s2, true, false)]
	_retire(s2 if s2 != null else s)
	_case(got == [false, false, true], "view-dock-held-void", "fire after the launch, let go, pressed %s" % str(got))
	s = _launch("destroyer", "off", 0)
	world.mouse_fire = true
	pc = PlayerController.new(world)
	var held := _seat_tick(pc, s, true, false)
	_case(s.parts != null and held, "launch-held-off-fires", "fire %s" % held)
	_retire(s)
	world.mouse_fire = false
	world.view_open = view
	world.human_role = role


func _bomber(mode: String) -> Dictionary:
	_force = mode
	var d := _bomber_setup()
	_force = ""
	return d


func _hidden() -> void:
	for mode: String in ["on", "off"]:
		var d := _bomber(mode)
		var b: Ship = d["b"]
		var brain: PilotAI = d["brain"]
		var on0 := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and b.run_on()
		var h0 := _count("torpedo_runs_ai_cancel_hidden")
		_hide(brain, d["target"])
		_ai(b, brain)
		var hidden := _count("torpedo_runs_ai_cancel_hidden") - h0
		var want := PilotRun.IDLE if mode == "on" else PilotRun.COMMIT
		_case(on0 and hidden == 1 and brain.run.phase == want, "hidden-finishes" if mode == "on" else "hidden-off-as-today", "run %s, hidden %d, phase %d" % [on0, hidden, brain.run.phase])
		_retire(b)
		_retire(d["target"])


func _rock_then_rack() -> void:
	var d := _bomber("on")
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var on0 := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and b.run_on()
	var part0 := _count("torpedo_runs_ai_cancel_part")
	var drop0 := _count("torpedo_runs_ai_cancel_dropped")
	b.run_mount.run.cancel(true)
	_gun(b, 2)
	_ai(b, brain)
	var part := _count("torpedo_runs_ai_cancel_part") - part0
	var dropped := _count("torpedo_runs_ai_cancel_dropped") - drop0
	_case(on0 and part == 0 and dropped == 1, "rock-then-rack-is-dropped", "run %s, part %d, dropped %d" % [on0, part, dropped])
	_retire(b)
	_retire(d["target"])


func _hide(brain: PilotAI, target: Ship) -> void:
	brain.flight._hid = true
	brain.flight._hid_t = 100
	brain.flight._hid_goal = target.global_position


## A rock ends the run inside its first two ticks and hides the target.
func _early_rock() -> void:
	var d := _bomber("on")
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var on0 := _wait_commit(b, brain, _count("torpedo_runs_ai_commit"), 600) and b.run_on()
	var d0 := _count("torpedo_runs_ai_cancel_dropped")
	b.run_mount.run.cancel(true)
	_hide(brain, d["target"])
	_ai(b, brain)
	var got := _count("torpedo_runs_ai_cancel_dropped") - d0
	_case(on0 and got == 1 and brain.run.phase == PilotRun.IDLE, "early-rock-then-hidden-ends", "run %s, dropped %d, phase %d" % [on0, got, brain.run.phase])
	_retire(b)
	_retire(d["target"])


## A refused commitment and a destroyed ship (a real removal), then a replacement ship and the brain's fresh plan.
func _lost_counted() -> void:
	for mode: String in ["on", "off"]:
		var d := _bomber(mode)
		var b: Ship = d["b"]
		var brain: PilotAI = d["brain"]
		var p: PilotProfile = b.profile
		var un := _commit_unstarted(b, brain)
		var d0 := _count("torpedo_runs_ai_cancel_dropped")
		b.controller = brain
		b.alive = false
		world.remove_unit(b)
		var at_loss := _count("torpedo_runs_ai_cancel_dropped") - d0
		p.state = "docked"
		p.hull_id = "bomber"
		var s2 := world.launch(p)
		brain._reset_after_launch()
		var later := _count("torpedo_runs_ai_cancel_dropped") - d0
		var want := 1 if mode == "on" else 0
		_case(un and s2 != null and at_loss == want and later == want, "lost-counted-once" if mode == "on" else "lost-off-as-today", "refused %s, counted %d then %d, want %d" % [un, at_loss, later, want])
		if s2 != null:
			_retire(s2)
		_retire(d["target"])


## A takeover of a flying ship resets the brain, here twice: nothing is counted.
func _reset_alone() -> void:
	var d := _bomber("on")
	var b: Ship = d["b"]
	var brain: PilotAI = d["brain"]
	var un := _commit_unstarted(b, brain)
	var d0 := _count("torpedo_runs_ai_cancel_dropped")
	brain._reset_after_launch()
	brain._reset_after_launch()
	var got := _count("torpedo_runs_ai_cancel_dropped") - d0
	_case(un and got == 0, "reset-alone-counts-none", "refused %s, counted %d" % [un, got])
	_retire(b)
	_retire(d["target"])


func _off_rack() -> void:
	for model: bool in [false, true]:
		var s := _launch("bomber", "on", 0)
		_press(s, true, 2)
		s.parts.model = model
		_gun(s, 2)
		var fan := RunPaint.fan_on(s)
		if model:
			_case(not fan, "on-rack-no-fan", "fan %s" % fan)
		else:
			_case(s.run_on() and fan, "off-rack-old-rule", "run %s, fan %s" % [s.run_on(), fan])
		_retire(s)


## A ship whose first gun was out with fire held, repaired before it docks, fire held through the launch.
func _redock_repaired(hid: String) -> Ship:
	var s := _launch(hid, "on", 1)
	var p: PilotProfile = s.profile
	_tick(s, false)
	_gun(s, 2)
	_ticks(s, true, 3)
	_gun(s, 0)
	_tick(s, true)
	s.global_position = world.mothership(s.team).global_position
	s.controls.fire = true
	s.controls.dock = true
	s._requests()
	if p.state != "docked":
		_retire(s)
		return null
	var s2 := world.launch(p)
	if s2 != null:
		s2.controller = null
		s2.fill_energy()
	return s2


func _dock_after_repair() -> void:
	var lance := _redock_repaired("lance")
	var bomber := _redock_repaired("bomber")
	if lance == null or bomber == null:
		_case(false, "dock-latch-after-repair", "no dock or launch")
		return
	var fired := _ticks(lance, true, 12)
	_press(bomber, true, 3)
	var run: bool = bomber.run_on()
	_case(not fired and not run, "dock-latch-after-repair", "Lance bolt %s, Bomber run %s with fire held" % [fired, run])
	_retire(lance)
	_retire(bomber)


func _climb_arc() -> void:
	var c := _status.get_script_constant_map()
	var ok := c.has("CLIMB_R") and c.has("CLIMB_W")
	if ok:
		var r := float(c["CLIMB_R"])
		var w := float(c["CLIMB_W"])
		ok = r + w * 0.5 + ShipStatus.pip_extent("dot") <= ShipStatus.PIP_MIN_GAP + 0.001 and r - w * 0.5 >= ShipStatus.PIP_R - 0.2
	_case(ok and _status.source_code.contains("draw_arc(p, CLIMB_R,"), "climb-arc", "CLIMB_R and CLIMB_W missing, too wide or not drawn")


## The meter's entry on the Flying page of the real help panel, "" when it has none.
func _page() -> String:
	var panel := (load("res://scenes/ui/help_panel.tscn") as PackedScene).instantiate() as HelpPanel
	add_child(panel)
	panel._show("Flying")
	var got := ""
	for row in panel._body.get_children():
		if (row.get_child(0) as Label).text == "Ship function":
			got = (row.get_child(1) as Label).text
	panel.free()
	return got


func _help_words() -> void:
	var role := world.human_role
	var had := Game.options.has("parts")
	var was = Game.options.get("parts")
	Game.variants["damage_model"] = "on"
	Game.options.erase("parts")
	world.human_role = "pilot"
	var full := _page()
	world.features[EscortPdFeature.KEY] = null
	var bar := _page()
	world.features.erase(EscortPdFeature.KEY)
	Game.options["parts"] = "off"
	var no_parts := _page()
	Game.options.erase("parts")
	world.human_role = "spectator"
	var watcher := _page()
	world.human_role = role
	if had:
		Game.options["parts"] = was
	_case(full.contains("Under it stand Mobility") and full.contains("At 0% the ship is lost"), "help-seated", full)
	_case(bar.contains("At 0% the ship is lost") and not bar.contains("Firepower"), "help-bar", bar)
	_case(full != "" and no_parts == "", "help-parts-off", no_parts)
	_case(full != "" and watcher == "", "help-spectator", watcher)


func _viewer_and_reads() -> void:
	var team_was := world.human_team
	var h := Hud.new()
	h.world = world
	var st := ShipStatus.new()
	st.hud = h
	for seat: int in [0, 1]:
		world.human_team = seat
		var own := _launch("battlecruiser", "on", seat)
		var foe := _launch("battlecruiser", "on", 1 - seat)
		st.set_ship(own)
		var mine: int = st.pip_list().size()
		var my_read := not st.meter_step().is_empty()
		st.set_ship(foe)
		var theirs: int = st.pip_list().size()
		var their_read := not st.meter_step().is_empty()
		st.set_ship(null)
		var none := st.meter_step().is_empty()
		_case(mine > 0 and my_read and theirs == 0 and not their_read and none, "viewer-seat%d" % seat, "own marks %d read %s, enemy marks %d read %s, no ship %s" % [mine, my_read, theirs, their_read, none])
		_retire(own)
		_retire(foe)
	world.human_team = 0
	var got := []
	for hid: String in ["battlecruiser", "fighter"]:
		var s := _launch(hid, "on", 0)
		st.set_ship(s)
		if _meter.get("reads") != null:
			var r0 := int(_meter.get("reads"))
			st.pip_list()
			var r1 := int(_meter.get("reads"))
			st.meter_step()
			got.append([r1 - r0, int(_meter.get("reads")) - r1])
		_retire(s)
	_case(got == [[0, 1], [0, 1]] and _status.source_code.contains("var model_on := ShipMeter.on_for(ship)"), "one-read", "reads [marks, step] %s" % str(got))
	st.free()
	h.free()
	world.human_team = team_was


func _minimal_key() -> void:
	var s := _launch("battlecruiser", "on", 0)
	var card := TargetCard.new()
	card.world = world
	card._preset = 2
	s.shields.dark = false
	var lit: int = card._frame_key_of(s, 40.0)
	s.shields.dark = true
	var dark: int = card._frame_key_of(s, 40.0)
	_case(lit == dark, "minimal-key", "lit %d, dark %d" % [lit, dark])
	s.shields.dark = false
	card.free()
	_retire(s)


func _panel_asks() -> void:
	var a := _launch("destroyer", "on", 0)
	var b := _launch("destroyer", "on", 0)
	var script: Script = load("res://scripts/ui/rts/selection_panel.gd")
	var three := false
	for m: Dictionary in script.get_script_method_list():
		three = three or (String(m["name"]) == "mean_of" and (m["args"] as Array).size() == 3)
	var got := [-1, -1]
	if three and _meter.get("switch_asks") != null:
		var ships: Array[Ship] = [a, b]
		var q0 := int(_meter.get("switch_asks"))
		var r0 := int(_meter.get("reads"))
		script.callv("mean_of", [ships, {}, true])
		got = [int(_meter.get("switch_asks")) - q0, int(_meter.get("reads")) - r0]
	_case(got == [0, 2] and script.source_code.contains("mean_of(all, _read, true)") and script.source_code.contains("mean_of(ships, _read, true)"), "panel-one-ask", "[asks, reads] %s" % str(got))
	_retire(a)
	_retire(b)
