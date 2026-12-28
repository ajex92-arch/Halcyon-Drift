extends Node
## WHAT THIS IS: the check of the ship function meter on the pilot's screen (the damage model on): the percent, the switch gate, the
## readout's numbers and fall marks, the bottom strip, who may know a ship's parts, the part marks on every hull and the help entry.
##
## HOW IT WORKS: it waits until the human pilot's ship flies, stops the match's physics (the HUD still runs), sets the damage model on
## in memory and runs the cases in order on real ships and the real HUD. New functions are looked up by name, so it also runs (and says
## FAIL) on a game without them. Part health, armour and the match clock are set by hand; only the Game fields are put back. It ends
## with "meter_ui_check: N checks, K failures" (and "meter_ui_check: 0 failures"); after 150 s of real time "meter_ui_check: timeout".
## With a window and --shots=<folder> it also saves five pictures of the screens (m1 to m5).
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --variant=damage_model:on --test=meter_ui_check
##
## WHO USES IT: main.gd loads it for --test=meter_ui_check.

## The rule switch this check turns on and off.
const SWITCH := "damage_model"
## The readings, in the order the cases give their numbers.
const KEYS := ["function", "mobility", "firepower", "survival"]
## The hulls whose parts are not a big ship's.
const SMALL_HULLS := ["scout", "fighter", "lance", "bomber", "bomber_light", "bomber_heavy", "logistics", "support"]
## The words that only the help panel's meter entry holds.
const HELP_WORDS := "At 0% the ship is lost, and you with it"

## The running match (set by setup()).
var world: World
## How many cases were made.
var checks := 0
## How many of them failed.
var failures := 0
## True once the cases have started (they run once).
var _started := false
## The HUD, found when the check starts.
var _hud: Hud
## The human pilot's ship.
var _ship: Ship
## A computer Battlecruiser of the human's team.
var _big: Ship
## The script of the meter, whose new functions are looked up by name.
var _meter: Script
## The script of the part marks.
var _rings: Script
## The script of the pilot's readout.
var _status_script: Script
## The folder the pictures go into ("" when none are asked for).
var _shot_dir := ""


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS


## Every frame: give up after 150 s of real time; start once, when the HUD, the camera and the human's live ship exist.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 150000:
		print("meter_ui_check: timeout")
		get_tree().quit()
		return
	if _started:
		return
	if get_tree().root.find_child("Hud", true, false) == null or world.camera == null:
		return
	if world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship) or not world.human.ship.alive:
		return
	_started = true
	_run()


## The whole check, then the summary line, the pictures and quit.
func _run() -> void:
	await _frames(5)
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	_ship = world.human.ship
	_meter = load("res://scripts/data/ship_meter.gd")
	_rings = load("res://scripts/ui/part_rings.gd")
	_status_script = load("res://scripts/ui/ship_status.gd")
	world.set_physics_process(false)
	var had: bool = Game.variants.has(SWITCH)
	var was: Variant = Game.variants.get(SWITCH)
	_switch("on")
	_case_gate()
	_case_readout()
	_case_strip()
	_case_marks()
	_case_shapes()
	_case_hulls()
	_case_help()
	if had:
		Game.variants[SWITCH] = was
	else:
		Game.variants.erase(SWITCH)
	print("meter_ui_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("meter_ui_check: 0 failures")
	await _pictures()
	get_tree().quit()


## Let `n` frames pass.
func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


## Count one case, say what went wrong when `ok` is false, and print the PASS line of a good one.
func _expect(ok: bool, case_name: String, what: String = "") -> void:
	checks += 1
	if ok:
		print("meter_ui_check: PASS %s" % case_name)
	else:
		failures += 1
		print("meter_ui_check: FAIL %s: %s" % [case_name, what])


## Does `script` have a function named `fn`?
func _has(script: Script, fn: String) -> bool:
	for m: Dictionary in script.get_script_method_list():
		if str(m["name"]) == fn:
			return true
	return false


## Set the damage model switch to `v` ("on" or "off"), in memory only.
func _switch(v: String) -> void:
	Game.variants[SWITCH] = v


## Launch a computer pilot's ship of hull `hid` for `team`, with no controller, 600 pixels from the human's ship.
func _launch(hid: String, team: int) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _ship.global_position + Vector2(600.0, 0.0)
	world.registry.rebuild_hashes()
	return s


## Make every part and every armour section of `s` whole. (This and the two below change a ship by hand: the tick count goes on,
## as it would with a match's change, for the screens read a ship's meter once a tick.)
func _whole(s: Ship) -> void:
	world.tick_count += 1
	if s.parts != null:
		for i in s.parts.count():
			s.parts.hp[i] = int((s.parts.rows[i] as Dictionary)["hp_max"])
			s.parts.offline[i] = 0
	if s.armour != null:
		for n in s.armour.count:
			s.armour.a_hp[n] = s.armour.a_max[n]


## Hurt the part `id` of `s`: a quarter of its health is left.
func _hurt(s: Ship, id: String) -> void:
	world.tick_count += 1
	if s.parts == null:
		return
	var i: int = s.parts.index_of(id)
	if i >= 0:
		s.parts.hp[i] = int(float((s.parts.rows[i] as Dictionary)["hp_max"]) / 4.0)


## Knock out the part `id` of `s`.
func _out(s: Ship, id: String) -> void:
	world.tick_count += 1
	if s.parts == null:
		return
	var i: int = s.parts.index_of(id)
	if i >= 0:
		s.parts.hp[i] = 0
		s.parts.offline[i] = 1
		s.parts.since[i] = int(s.parts.tick_n)


## What the readout reads now: {} when this build's readout has no meter_step().
func _step() -> Dictionary:
	var st: ShipStatus = _hud.status
	if not st.has_method("meter_step"):
		return {}
	return st.call("meter_step")


## Does reading `m` hold the four numbers `want`, in the order of KEYS?
func _reads(m: Dictionary, want: Array) -> bool:
	for i in KEYS.size():
		if not m.has(KEYS[i]) or int(m[KEYS[i]]) != int(want[i]):
			return false
	return true


## Does reading `m` name exactly the fallen readings `want`?
func _fell(m: Dictionary, want: Array) -> bool:
	return m.has("fell") and (m["fell"] as PackedStringArray) == PackedStringArray(want)


## Cases 1 to 4: the ship the check flies, the whole percent and the gate of the switch.
func _case_gate() -> void:
	_expect(_ship.hull_id == "fighter" and _ship.parts != null, "setup: the human flies a fighter with parts", "hull %s, parts %s" % [_ship.hull_id, str(_ship.parts != null)])
	var got: Array = []
	if _has(_meter, "pct"):
		for v: float in [0.0, 0.001, 0.375, 0.999, 1.0]:
			got.append(int(_meter.callv("pct", [v])))
	_expect(got == [0, 1, 38, 99, 100], "pct: whole percents", "got %s" % str(got))
	var has_shown := _has(_meter, "shown")
	_switch("off")
	var off: Variant = _meter.callv("shown", [_ship]) if has_shown else null
	_switch("on")
	_expect(off is Dictionary and (off as Dictionary).is_empty(), "shown: off gives nothing", "got %s" % str(off))
	var on: Variant = _meter.callv("shown", [_ship]) if has_shown else null
	var full := ShipMeter.read(_ship)
	_expect(on is Dictionary and not (on as Dictionary).is_empty() and (on as Dictionary) == full, "shown: on gives the readings", "got %s, read %s" % [str(on), str(full)])


## Cases 5 to 10: what the readout reads, the mark of a fall and its end, another ship, and the switch off.
func _case_readout() -> void:
	var st: ShipStatus = _hud.status
	var has_step := st.has_method("meter_step")
	_whole(_ship)
	st.set_ship(_ship)
	var m := _step()
	_expect(_reads(m, [100, 100, 100, 100]) and _fell(m, []), "readout: a whole ship reads 100", "got %s" % str(m))
	_hurt(_ship, "engine")
	_out(_ship, "cockpit")
	_ship.armour.a_hp[0] = 0
	m = _step()
	# (The cockpit is out: function reads 0, the ship dies at its next tick. The match stands still here.)
	_expect(_reads(m, [0, 60, 100, 38]), "readout: a hurt ship reads by hand", "got %s" % str(m))
	_expect(_fell(m, ["function", "mobility", "survival"]), "readout: the readings that fell are named", "got %s" % str(m))
	world.time += 3.5
	m = _step()
	_expect(_reads(m, [0, 60, 100, 38]) and _fell(m, []), "readout: the mark ends", "got %s" % str(m))
	var other := _launch("fighter", world.human_team)
	_out(other, "engine")
	st.set_ship(other)
	m = _step()
	_expect(_fell(m, []), "readout: another ship starts clean", "got %s" % str(m))
	st.set_ship(_ship)
	_switch("off")
	m = _step()
	var has_list := st.has_method("pip_list")
	var listed: Array = st.call("pip_list") if has_list else []
	_switch("on")
	_expect(has_step and has_list and m.is_empty() and listed.is_empty(), "readout: off gives nothing", "meter_step %s, pip_list %s of %s" % [str(m), str(listed.size()), str(has_list)])


## Cases 11 and 12: the three texts of the bottom strip and the matches that keep the strip.
func _case_strip() -> void:
	var st: ShipStatus = _hud.status
	var consts := _status_script.get_script_constant_map()
	var ok := false
	var why := "meter_words, meter_rects or METER_STRIP is missing"
	if _has(_status_script, "meter_words") and _has(_status_script, "meter_rects") and consts.has("METER_STRIP"):
		var f: Font = st.font
		var words: PackedStringArray = _status_script.callv("meter_words", [f])
		var texts := PackedStringArray()
		for w: String in words:
			texts.append("%s 100" % w)
		var rects: Array = _status_script.callv("meter_rects", [texts, f])
		var strip: Rect2 = consts["METER_STRIP"]
		ok = rects.size() == 3 and strip.end.x <= ShipStatus.VENT_X
		var sum := 0.0
		for i in rects.size():
			var r: Rect2 = rects[i]
			sum += r.size.x
			if not strip.grow(0.01).encloses(r):
				ok = false
			if i > 0 and r.position.x - (rects[i - 1] as Rect2).end.x < 4.0:
				ok = false
		print("meter_ui_check: INFO words %s widths %.1f of %.1f" % [str(words), sum, strip.size.x])
		why = "rects %s, strip %s" % [str(rects), str(strip)]
	_expect(ok, "strip: the three texts fit", why)
	var strip_free := false
	if _has(_status_script, "meter_strip_free"):
		strip_free = bool(_status_script.callv("meter_strip_free", [{}])) \
			and not bool(_status_script.callv("meter_strip_free", [{EscortPdFeature.KEY: null}])) \
			and not bool(_status_script.callv("meter_strip_free", [{RoutingPayoffFeature.KEY: null}]))
	_expect(strip_free, "strip: RoleHud's match keeps its strip", "meter_strip_free is missing or wrong")


## Cases 13 to 19: whose parts the readout marks, whose rings the world draws and who may know them.
func _case_marks() -> void:
	var st: ShipStatus = _hud.status
	var team := world.human_team
	st.set_ship(_ship)
	var has_pips := _has(_rings, "pips")
	var marks: Array = _rings.callv("pips", [_ship, _ship.team]) if has_pips else []
	var listed: Array = st.call("pip_list") if st.has_method("pip_list") else []
	var n: int = _ship.parts.count() if _ship.parts != null else 0
	_expect(has_pips and n > 0 and marks.size() == n and listed.size() == n, "pips: the own small ship shows its parts on the readout", "parts %d, pips %d, pip_list %d" % [n, marks.size(), listed.size()])
	_expect(PartRings.rings(_ship, _ship.team).is_empty(), "rings: the own small ship shows none in the world", "rings %d" % PartRings.rings(_ship, _ship.team).size())
	var mate := _launch("fighter", team)
	_expect(PartRings.rings(mate, team).is_empty(), "rings: a friendly computer small ship shows none", "rings %d" % PartRings.rings(mate, team).size())
	_big = _launch("battlecruiser", team)
	_expect(not PartRings.rings(_big, team).is_empty(), "rings: a friendly big ship shows its parts", "no rings")
	var foe := _launch("battlecruiser", 1 - team)
	_expect(PartRings.rings(foe, world.human_team).is_empty(), "rings: an enemy shows none", "rings %d" % PartRings.rings(foe, world.human_team).size())
	var known := false
	if _has(_rings, "known_to"):
		known = bool(_rings.callv("known_to", [team, mate])) and not bool(_rings.callv("known_to", [team, foe]))
	_expect(known, "known: own side only", "known_to is missing or wrong")
	var foe_marks: Array = _rings.callv("pips", [foe, team]) if has_pips else []
	_expect(has_pips and foe_marks.is_empty(), "pips: an enemy shows none", "pips %s, %d marks" % [str(has_pips), foe_marks.size()])


## The shapes pip_shape() gives the states WORKING, DEGRADED and OFF with the model `model_on` ([] when it is missing).
func _shapes(model_on: bool) -> Array:
	var out: Array = []
	if _has(_status_script, "pip_shape"):
		for state: int in [ShipSystems.WORKING, ShipSystems.DEGRADED, ShipSystems.OFF]:
			out.append(str(_status_script.callv("pip_shape", [state, model_on])))
	return out


## Cases 20 and 21: a state has a shape with the model on, and every mark is the dot with it off.
func _case_shapes() -> void:
	var on := _shapes(true)
	_expect(on == ["dot", "ring", "cross"], "shape: on, the state has a shape", "got %s" % str(on))
	var off := _shapes(false)
	_expect(off == ["dot", "dot", "dot"], "shape: off, every pip is the dot", "got %s" % str(off))


## One entry for each part of `s`, holding only its place.
func _list(s: Ship) -> Array:
	var out: Array = []
	if s.parts != null:
		for row: Dictionary in s.parts.rows:
			out.append({"off": row["off"]})
	return out


## The places pip_points() gives the parts of `s`, spread or not ([] when it is missing).
func _points(s: Ship, spread: bool) -> Array:
	if not _has(_status_script, "pip_points"):
		return []
	return _status_script.callv("pip_points", [_list(s), float(s.def["length"]), spread])


## The three tests of the painted marks of `s`, spread: "" when they hold, else what is wrong.
func _apart(s: Ship) -> String:
	var consts := _status_script.get_script_constant_map()
	if not (_has(_status_script, "pip_points") and _has(_status_script, "pip_extent") and consts.has("PIP_MIN_GAP") and consts.has("PIP_FIT_R")):
		return "pip_points, pip_extent, PIP_MIN_GAP or PIP_FIT_R is missing"
	var gap := float(consts["PIP_MIN_GAP"])
	var fit := float(consts["PIP_FIT_R"])
	var pts := _points(s, true)
	var n: int = s.parts.count() if s.parts != null else 0
	if n == 0 or pts.size() != n:
		return "%d points for %d parts" % [pts.size(), n]
	for shape: String in ["dot", "ring", "cross"]:
		var reach := float(_status_script.callv("pip_extent", [shape]))
		if gap < 2.0 * reach:
			return "PIP_MIN_GAP %.2f is under twice the reach of the %s, %.2f" % [gap, shape, reach]
	for i in pts.size():
		var a: Vector2 = pts[i]
		if a.length() > fit:
			return "point %d at %s is outside the armour ring (%.2f)" % [i, str(a), fit]
		for j in i:
			var b: Vector2 = pts[j]
			if maxf(absf(a.x - b.x), absf(a.y - b.y)) < gap - 0.01:
				return "points %d and %d lie together: %s and %s" % [j, i, str(b), str(a)]
	return ""


## The big hulls' places: "" when the switch-off places are today's, `flak` and `ion` are apart spread, and `destroyer` and the
## Battlecruiser keep today's places spread; else what is wrong.
func _big_hulls(flak: Ship, ion: Ship, destroyer: Ship) -> String:
	if not _has(_status_script, "pip_points"):
		return "pip_points is missing"
	var k := ShipStatus.PIP_SPAN / float(_big.def["length"])
	var list := _list(_big)
	var plain := _points(_big, false)
	if list.is_empty() or plain.size() != list.size():
		return "battlecruiser: %d points for %d parts" % [plain.size(), list.size()]
	for i in list.size():
		var off: Vector2 = (list[i] as Dictionary)["off"]
		if not (plain[i] as Vector2).is_equal_approx(Vector2(off.y, -off.x) * k):
			return "battlecruiser: point %d is %s, not today's place" % [i, str(plain[i])]
	for s: Ship in [flak, ion]:
		var wrong := _apart(s)
		if wrong != "":
			return "%s: %s" % [s.hull_id, wrong]
	for s: Ship in [destroyer, _big]:
		var spread := _points(s, true)
		if spread.is_empty() or spread != _points(s, false):
			return "%s: the spread places are not today's places" % s.hull_id
	return ""


## Cases 22 to 30: the marks of the eight small hulls are apart, then the big hulls.
func _case_hulls() -> void:
	var team := world.human_team
	for hid: String in SMALL_HULLS:
		var s := _launch(hid, team)
		var wrong := _apart(s)
		_expect(wrong == "", "pips: %s apart" % hid, wrong)
	var flak := _launch("flak", team)
	var ion := _launch("ion", team)
	var destroyer := _launch("destroyer", team)
	var why := _big_hulls(flak, ion, destroyer)
	_expect(why == "", "pips: the big hulls", why)


## How many of the help panel's texts hold HELP_WORDS on the "Flying" page (-1 when there is no panel).
func _help_lines() -> int:
	if _hud.help == null:
		return -1
	_hud.help._show("Flying")
	var n := 0
	for l: Node in _hud.help.find_children("*", "Label", true, false):
		if (l as Label).text.contains(HELP_WORDS):
			n += 1
	return n


## Make the help panel when it is not there yet (it is made the first time it opens), leaving it closed.
func _make_help() -> void:
	if _hud.help == null:
		_hud._toggle_help()
		_hud._toggle_help()


## Cases 31 and 32: the help panel says it once with the switch on and not at all with it off.
func _case_help() -> void:
	_make_help()
	var n := _help_lines()
	_expect(n == 1, "help: the Flying page says it once", "%d texts say it" % n)
	_switch("off")
	n = _help_lines()
	_switch("on")
	_expect(n == 0, "help: off says nothing", "%d texts say it" % n)
	var more := "More hull from gear or research gives more armour, and hits kill less crew and hurt the cockpit less."
	for entry: Array in [HelpPanel.METER_HELP, HelpPanel.METER_HELP_BAR]:
		_expect(str(entry[1]).ends_with(" " + more), "help: what more hull does", str(entry[1]).right(120))


## Save one picture of the screen as `shot_name` after the screen has settled.
func _shot(shot_name: String) -> void:
	await _frames(8)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shot_dir.path_join(shot_name + ".png"))
	print("shot %s" % shot_name)


## The pictures m1 to m5, only with a window and --shots=<folder>.
func _pictures() -> void:
	_shot_dir = str(Game.opt("shots", ""))
	if DisplayServer.get_name() == "headless" or _shot_dir.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(_shot_dir)
	var st: ShipStatus = _hud.status
	_whole(_ship)
	st.set_ship(_ship)
	await _shot("m1_pilot_whole")
	_hurt(_ship, "engine")
	_out(_ship, "cockpit")
	_ship.armour.a_hp[0] = 0
	await _shot("m2_pilot_hurt")
	world.try_dock(_ship, true)
	world.human.hull_id = "logistics"
	var corvette := world.launch(world.human)
	if corvette == null:
		print("shot m3 skipped")
	else:
		st.set_ship(corvette)
		_out(corvette, "pod_l")
		_hurt(corvette, "sensor")
		corvette.armour.a_hp[0] = 0
		corvette.armour.a_hp[1] = 0
		await _shot("m3_pilot_corvette")
	get_tree().root.size = Vector2i(1024, 600)
	_hud.layout.apply()
	await _shot("m4_pilot_hurt_1024")
	get_tree().root.size = Vector2i(1280, 720)
	_hud.layout.apply()
	_make_help()
	_hud.help.visible = true
	_hud.help._show("Flying")
	await _frames(2)
	var scroll := _hud.help.get_node("Col/Scroll") as ScrollContainer
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)
	await _shot("m5_help_flying")
	_hud.help.visible = false
