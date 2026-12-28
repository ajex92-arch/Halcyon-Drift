extends Node
## WHAT THIS IS: the check of what the player sees of the damage model (rule variant damage_model): the crew, air and cockpit cells of
## the ship readout, the leak marks, the warnings, the ring's danger sign, the repair kit's refusals, the words of a slow death and the
## help entries.
##
## HOW IT WORKS: it waits until the human pilot's ship flies, stops the match's physics (the HUD still runs) and works on real ships
## and the real HUD. With the switch off (no --variant) it prints what today's screens say (o1 to o3, compared by hand between two
## builds) and checks that a holed ship says nothing (o4). With the switch on it runs the q cases. New code is looked up by name or
## path, so it also runs (and says FAIL) on a game without it. It ends with "damage4b_check: N checks, K failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=damage4b_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --variant=damage_model:on --test=damage4b_check
##
## WHO USES IT: main.gd loads it for --test=damage4b_check.

const DT := 1.0 / 60.0
const SWITCH := "damage_model"
## How many cases run with the switch on, and off.
const CASES_ON := 26
const CASES_OFF := 4
const PANEL_PATH := "res://scripts/ui/life_panel.gd"

## The new words, as the player reads them.
const W_BREACH := "Breach: air for %d s. Dock, or find a repair drone."
const W_NO_AIR := "No air: the crew is dying, %d s left. Dock, or find a repair drone."
const W_LOW_DRAIN := "Crew at %d%%: %d s left. Dock now."
const W_LOW := "Crew at %d%%. Dock now: only docking brings crew back."
const W_SEALED := "Breaches sealed: the crew is safe until the next hit."
const W_KIT_CREW := "Kit kept: under 40% crew a ship cannot repair itself. Dock, or find a repair drone."
const W_KIT_NOTHING := "Kit kept: nothing to repair. Only docking brings crew back."
const W_KIT_WORKING := "Kit kept: one is already at work."
const W_KIT_NOTHING_SMALL := "Kit kept: nothing to repair."
const HOVER_FUNCTION := "How much of your ship still works. At 0% it is lost."
const HOVER_CREW := "Under 40% crew your ship cannot repair itself. Only docking brings crew back."
const HOVER_COCKPIT := "Cockpit: at 0% you die with the ship. Drones repair it to half first, the rest last."
const HOVER_NO_BREACH := "No breach."
const HOVER_AIR := "%s. With no air the crew dies. Seal them all or dock. One breach takes about %s."
const HELP_METER := "At 0% the ship is lost, and you with it"
const HELP_CREW_HEAD := "Crew, air and cockpit"
const HELP_CREW := "Corvettes and larger ships live by their crew. An armour side shot black is a breach: air leaks out, and hits there kill crew. With no air left the crew dies, 1% a second. Dock, or let repair drones seal every breach. The crew of a bought Destroyer or Battlecruiser seals one breach by itself in about a minute. Under 40% crew your ship cannot repair itself. Smaller ships have no crew: you die when the cockpit is out."

var world: World
var checks := 0
var failures := 0
var _started := false
var _hud: Hud
## The sound cues sent since the last _quiet().
var _cues: Array = []
var _home := Vector2.ZERO


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)


func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 300000:
		print("damage4b_check: timeout")
		get_tree().quit()
		return
	if _started or get_tree().root.find_child("Hud", true, false) == null or world.camera == null:
		return
	if world.human == null or world.human.ship == null or not is_instance_valid(world.human.ship) or not world.human.ship.alive:
		return
	_started = true
	_run()


func _run() -> void:
	await _frames(5)
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	world.set_physics_process(false)
	Events.cue.connect(func(n: String, _p: Vector2) -> void: _cues.append(n))
	if Game.variant_for(world.human_team, SWITCH) != "on":
		_o1_parts()
		_o2_help()
		await _o3_deaths()
		await _o4_holed()
	else:
		_q1_read()
		_q2_honest()
		await _q3_cells()
		_q4_marks()
		await _q5_warnings()
		await _q6_silent()
		await _q7_ring()
		await _q8_kit()
		_q9_kits()
		await _q10_slow_death()
		_q14_other_team()
		_q15_parts_off()
		_q_help()
		_q16_words()
	# A case that a script error cut short leaves no line: the count tells.
	var want := CASES_ON if Game.variant_for(world.human_team, SWITCH) == "on" else CASES_OFF
	if checks != want:
		failures += 1
		print("damage4b_check: FAIL count: %d cases ran, want %d" % [checks, want])
	print("damage4b_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage4b_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage4b_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage4b_check: FAIL %s: %s" % [case_name, what])


## "" when `got` equals `want`, else the two of them.
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if str(got) == str(want) else " %s is %s, want %s;" % [label, str(got), str(want)]


## Put the human in a new ship of hull `hid` with the switch at `mode` when it is made.
func _fly(hid: String, mode: String) -> Ship:
	var h := world.human
	if h.ship != null and is_instance_valid(h.ship) and h.ship.alive:
		world.try_dock(h.ship, true)
	Game.variants[SWITCH] = mode
	h.state = "docked"
	h.hull_id = hid
	var s := world.launch(h)
	s.global_position = _home
	s.rotation = 0.0
	s.velocity = Vector2.ZERO
	world.registry.rebuild_hashes()
	return s


## A computer pilot's ship of hull `hid` for `team`, with no controller; `gear` goes into the pilot's slots first.
func _launch(hid: String, team: int, gear: Array = []) -> Ship:
	var p := PilotProfile.new("%s%d" % [Ships.HULLS[hid]["label"], world.profiles.size()], team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	for i in gear.size():
		p.inventory[i] = {"id": gear[i], "count": 1}
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home + Vector2(700.0, 0.0)
	world.registry.rebuild_hashes()
	return s


func _enemy() -> int:
	return 1 - world.human_team


## Open a breach in section `sec` of `s` for the attacker `uid`.
func _hole(s: Ship, sec: int, uid: int = 7, who: PilotProfile = null) -> void:
	s.armour.a_hp[sec] = 0
	s.air_crew.open_breach(sec, uid, who)


func _ticks(s: Ship, n: int) -> void:
	for i in n:
		world.time += DT
		world.tick_count += 1
		if not s.alive:
			return
		s._timers(DT)


## LifePanel's reading of `s`, {} on a build with none.
func _read(s: Ship) -> Dictionary:
	if not ResourceLoader.exists(PANEL_PATH):
		return {}
	return (load(PANEL_PATH) as Script).call("read", s)


## One tick of the warnings.
func _watch() -> void:
	if _hud.has_method("life_tick"):
		_hud.call("life_tick", DT)


func _quiet() -> void:
	_cues.clear()
	_hud.toast_box.show_text("-", false)


## The pop-up now: its words.
func _toast() -> String:
	return _hud.toast_box._label.text if _hud.toast_box.visible else ""


func _warns() -> int:
	return _cues.count("life_warn")


## Watch once and compare the pop-up, its dress and the warning cues.
func _moment(label: String, want: String, danger: bool, cues: int) -> String:
	_quiet()
	_watch()
	return _eq(label, _toast(), want) + _eq(label + " dress", _hud.toast_box._danger, danger) + _eq(label + " cues", _warns(), cues)


## The hover of the readout's part at `p`: [part, words].
func _hover(p: Vector2) -> Array:
	return [_hud.status.part_at(p), _hud.status._get_tooltip(p)]


## Kill ship `s` with one blow of kind `kind` from `source` (its pilot `who`).
func _blow(s: Ship, kind: int, source: Unit, who: PilotProfile) -> void:
	var d := DamageInfo.new()
	d.kind = kind
	d.pierce = 1.0
	d.amount = 100000.0
	d.strength = 100000.0
	d.source = source
	if source != null:
		d.source_uid = source.uid
		d.source_team = source.team
	d.source_profile = who
	d.from_pos = s.global_position + Vector2(300.0, 0.0)
	world.combat.apply_damage(s, d)
	if s.alive:
		world.combat.kill(s, d)


## The sentence of the death the card shows now and the card's first row.
func _card() -> String:
	_hud.death_card.refresh(true)
	return "%s | %s" % [_hud.feed.last_cause, _hud.death_card._cause.text]


# --- the switch off ------------------------------------------------------------------

## o1: every part and hover of the readout, over all its pixels.
func _o1_parts() -> void:
	var all := ""
	for hid: String in ["fighter", "destroyer"]:
		var s := _fly(hid, "off")
		s.armour.a_hp[0] = 0
		s.hull = s.hull_max * 0.3
		_hud.status.set_ship(s)
		var last := ""
		for y in ShipStatus.H:
			for x in ShipStatus.W:
				var got := str(_hover(Vector2(x, y)))
				if got != last:
					last = got
					all += "%d,%d %s\n" % [x, y, got]
	print("damage4b_check: INFO o1 %d chars md5 %s" % [all.length(), all.md5_text()])
	_case("o1_parts_off", "" if all.length() > 200 else "nothing was read")


## The words of every help page.
func _help_texts() -> String:
	var panel := (load("res://scenes/ui/help_panel.tscn") as PackedScene).instantiate() as HelpPanel
	add_child(panel)
	var out := ""
	for p: String in HelpPanel.PAGES.keys() + ["Keys"]:
		panel._show(p)
		for l: Node in panel._body.find_children("*", "Label", true, false):
			out += (l as Label).text + "\n"
	panel.free()
	return out


## o2: the help pages and the words the sheet's section 8 names.
func _o2_help() -> void:
	Game.variants[SWITCH] = "off"
	var all := _help_texts()
	all += str(Items.KIT) + str(ShipRingParts.PARTS) + str(DeathRecap.RULE_WORDS)
	print("damage4b_check: INFO o2 %d chars md5 %s" % [all.length(), all.md5_text()])
	_case("o2_help_off", "" if all.length() > 2000 else "nothing was read")


## o3: the feed's sentence and the card of three deaths.
func _o3_deaths() -> void:
	var killer := _launch("fighter", _enemy())
	var all: Array = []
	for n in 3:
		var s := _fly("fighter", "off")
		match n:
			0:
				_blow(s, Rules.W_BOLT, killer, killer.profile)
			1:
				_blow(s, Rules.W_BOLT, world.mothership(_enemy()), null)
			2:
				_blow(s, Rules.W_COLLISION, null, null)
		await _frames(3)
		all.append(_card())
	print("damage4b_check: INFO o3 %s md5 %s" % [str(all), str(all).md5_text()])
	_case("o3_deaths_off", "" if str(all).length() > 100 else "no cards")


## o4: a holed Destroyer with the switch off says nothing.
func _o4_holed() -> void:
	var s := _fly("destroyer", "off")
	await _frames(2)
	_quiet()
	_watch()
	s.armour.a_hp[0] = 0
	_ticks(s, 1200)
	_watch()
	await _frames(3)
	_case("o4_holed_off", _eq("pop-up", _toast(), "-") + _eq("cues", _warns(), 0) + _eq("crew", s.air_crew, null))


# --- the switch on -------------------------------------------------------------------

## The values of reading `r` in one order.
func _row(r: Dictionary) -> Array:
	var out: Array = []
	for k: String in ["kind", "function", "crew", "air", "cockpit", "holes", "air_s", "crew_s", "danger"]:
		out.append(r.get(k, "?"))
	return out


## q1: the reading by hand (a Destroyer: 80 crew, 50 s of air).
func _q1_read() -> void:
	var s := _launch("destroyer", world.human_team)
	s.controller = null
	var c := s.air_crew
	var what := _eq("whole", _row(_read(s)), ["crew", 100, 100, 100, -1, 0, -1, -1, false])
	_hole(s, 0)
	var r := _read(s)
	what += _eq("one hole", [r.get("crew"), r.get("air"), r.get("holes"), r.get("air_s"), r.get("crew_s")], [95, 100, 1, 50, -1])
	_hole(s, 1)
	what += _eq("two holes air_s", _read(s).get("air_s"), 25)
	c.air = 100
	what += _eq("100 ticks, two holes", _read(s).get("air_s"), 1)
	c.air = 200
	what += _eq("200 ticks, two holes", _read(s).get("air_s"), 2)
	c.seal(1)
	c.air = 100
	what += _eq("100 ticks before the end", _read(s).get("air_s"), 2)
	c.air = 0
	c.set_alive(c.full * 62 / 100)
	r = _read(s)
	what += _eq("no air at 62", [r.get("crew"), r.get("air"), r.get("air_s"), r.get("crew_s"), r.get("danger")], [62, 0, -1, 62, true])
	c.seal(0)
	r = _read(s)
	what += _eq("sealed", [r.get("holes"), r.get("air_s"), r.get("crew_s"), r.get("danger")], [0, -1, -1, false])
	c.set_alive(c.full / 4 + 1)
	what += _eq("just above 25", _read(s).get("danger"), false)
	c.set_alive(c.full / 4)
	what += _eq("at 25", _read(s).get("danger"), true)
	_case("q1_crew", what)
	var f := _launch("fighter", world.human_team)
	var i: int = f.parts.index_of("cockpit")
	f.parts.hp[i] = int(f.parts.rows[i]["hp_max"]) * 80 / 100
	r = _read(f)
	what = _eq("fighter", [r.get("kind"), r.get("cockpit"), r.get("air_s"), r.get("crew_s"), r.get("danger")], ["cockpit", 80, -1, -1, false])
	f.parts.hp[i] = int(f.parts.rows[i]["hp_max"]) / 4
	what += _eq("cockpit at a quarter", _read(f).get("danger"), true)
	_case("q1_cockpit", what)


## q2: the two times come true, with only the ship's own timers running.
func _q2_honest() -> void:
	for hid: String in ["logistics", "battlecruiser"]:
		var s := _launch(hid, world.human_team)
		var c := s.air_crew
		_hole(s, 0)
		var air_s := int(_read(s).get("air_s", -1))
		var what := ""
		if air_s < 1:
			what = "no air time"
		else:
			_ticks(s, (air_s - 1) * 60)
			what += _eq("air left a second early", c.air > 0, true)
			_ticks(s, 60)
			what += _eq("air at the time", c.air, 0)
			var crew_s := int(_read(s).get("crew_s", -1))
			if crew_s < 2:
				what += " no crew time;"
			else:
				_ticks(s, (crew_s - 1) * 60)
				what += _eq("alive a second early", s.alive, true)
				_ticks(s, 61)
				what += _eq("dead at the time", s.alive, false)
			print("damage4b_check: INFO q2 %s air_s %d crew_s %d" % [hid, air_s, crew_s])
		_case("q2_%s" % hid, what)
	var two := _launch("destroyer", world.human_team)
	_hole(two, 0)
	_hole(two, 1)
	two.air_crew.air = 0
	two.air_crew.set_alive(two.air_crew.full / 2)
	var before := int(_read(two).get("crew_s", -1))
	two.air_crew.seal(1)
	_case("q2_one_of_two", _eq("crew_s after sealing one", [before, _read(two).get("crew_s", -2)], [50, 50]))


## q3: the cells and their words fit, and the hovers answer.
func _q3_cells() -> void:
	var what := ""
	var st := _hud.status
	if not ResourceLoader.exists(PANEL_PATH):
		_case("q3_cells", "no LifePanel")
		_case("q3_hovers", "no LifePanel")
		return
	var k := (load(PANEL_PATH) as Script).get_script_constant_map()
	var cells: Array = [k["FUNCTION_RECT"], k["CREW_RECT"], k["AIR_RECT"]]
	var cockpit: Rect2 = k["COCKPIT_RECT"]
	for i in cells.size():
		var a: Rect2 = cells[i]
		what += _eq("inside %d" % i, Rect2(140, 6, 280, 14).encloses(a), true)
		for j in i:
			what += _eq("apart %d %d" % [i, j], a.intersects(cells[j]), false)
	what += _eq("cockpit apart", [cockpit.intersects(cells[0]), Rect2(140, 6, 280, 14).encloses(cockpit)], [false, true])
	var f: Font = st.font
	var sign_room := float(k["SIGN_ROOM"])
	for row: Array in [["Ship function 100%", 11, 136.0 - 4.0], ["Crew 100%", 10, 67.0 - 4.0], ["Cockpit 100%", 10, 138.0 - 4.0],
			["Crew 25%", 10, 67.0 - sign_room - 2.0], ["100 s left", 10, 67.0 - sign_room - 2.0], ["Air 100 s", 10, 67.0 - float(k["MARK_ROOM"]) - 2.0]]:
		var px := int((load(PANEL_PATH) as Script).call("fit_px", f, row[0], row[1], row[2]))
		var wide := f.get_string_size(row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		print("damage4b_check: INFO q3 '%s' %d px %.1f of %.1f" % [row[0], px, wide, row[2]])
		what += _eq("fits " + str(row[0]), wide <= float(row[2]) and px >= 9, true)
	_case("q3_cells", what)
	var s := _fly("destroyer", "on")
	st.set_ship(s)
	what = _eq("function", _hover(Vector2(208, 13)), ["life_function", HOVER_FUNCTION])
	what += _eq("crew", _hover(Vector2(315, 13)), ["life_crew", HOVER_CREW])
	what += _eq("air, whole", _hover(Vector2(386, 13)), ["life_air", HOVER_NO_BREACH])
	_hole(s, 0)
	_hole(s, 1)
	var kits := int((load(PANEL_PATH) as Script).call("kits_for", s))
	what += _eq("air, two holes", _hover(Vector2(386, 13)), ["life_air", HOVER_AIR % ["2 breaches", "%d kits" % kits]])
	s.air_crew.seal(1)
	what += _eq("air, one hole", _hover(Vector2(386, 13))[1], HOVER_AIR % ["1 breach", "%d kits" % kits])
	await _frames(3)
	var fighter := _fly("fighter", "on")
	st.set_ship(fighter)
	what += _eq("cockpit", _hover(Vector2(350, 13)), ["life_cockpit", HOVER_COCKPIT])
	await _frames(3)
	_case("q3_hovers", what)


## q4: a leak mark at each open section and at no other.
func _q4_marks() -> void:
	var s := _launch("destroyer", world.human_team)
	if not ResourceLoader.exists(PANEL_PATH):
		_case("q4_marks", "no LifePanel")
		return
	var script := load(PANEL_PATH) as Script
	var centre := Vector2(66, 54)
	var what := ""
	s.armour.a_hp[2] = 0
	what += _eq("black but not open", script.call("leak_lines", s, centre).size(), 0)
	_hole(s, 0)
	_hole(s, 3)
	var lines: PackedVector2Array = script.call("leak_lines", s, centre)
	what += _eq("points for two holes", lines.size(), 12)
	var near := INF
	var far := 0.0
	var i := 0
	for sec: int in [0, 3]:
		var span := s.armour.section_span(sec)
		var mid := (span.x + span.y) * 0.5 - PI * 0.5
		for n in 6:
			if i >= lines.size():
				break
			var v := lines[i] - centre
			near = minf(near, v.length())
			far = maxf(far, v.length())
			what += _eq("point %d at section %d" % [i, sec], absf(angle_difference(v.angle(), mid)) < 0.2, true)
			i += 1
	what += _eq("radius", [near > 25.9, far < 29.6], [true, true])
	_case("q4_marks", what)


## q5: each moment once, with its words, dress and cue; the worse of two wins; a new ship starts silent.
func _q5_warnings() -> void:
	var sfx := Sfx.new()
	add_child(sfx)
	sfx.setup(world)
	_case("q5_hook", _eq("a hook of every tick", world.tick_hooks.has(Callable(_hud, "life_tick")), true)
			+ _eq("the cue has a sound", sfx._streams.has("life_warn"), true))
	var s := _fly("destroyer", "on")
	await _frames(2)
	var c := s.air_crew
	_watch()
	_hole(s, 0)
	var what := _moment("first hole", W_BREACH % 50, true, 1)
	_quiet()
	_watch()
	what += _eq("again", [_toast(), _warns()], ["-", 0])
	c.seal(0)
	what += _moment("sealed", W_SEALED, false, 0)
	world.time += 5.0
	_hole(s, 0)
	what += _moment("a new hole within 10 s of a sealing", W_BREACH % 50, true, 1)
	c.seal(0)
	_watch()
	world.time += 10.0
	_hole(s, 0)
	what += _moment("a new hole later", W_BREACH % 50, true, 1)
	c.air = 0
	c.set_alive(c.full * 62 / 100)
	what += _moment("no air", W_NO_AIR % 62, true, 1)
	c.set_alive(c.full * 256 / 1000)
	what += _moment("25.6% is above the line", "-", false, 0)
	c.set_alive(c.full * 25 / 100)
	what += _moment("crew 25, draining", W_LOW_DRAIN % [25, 25], true, 1)
	c.set_alive(c.full * 20 / 100)
	what += _moment("once", "-", false, 0)
	_case("q5_moments", what)
	s = _fly("destroyer", "on")
	await _frames(2)
	c = s.air_crew
	what = _eq("launch", _warns(), 0)
	_watch()
	c.set_alive(c.full * 17 / 100)
	what += _moment("crew 17, not draining", W_LOW % 17, true, 1)
	s = _fly("destroyer", "on")
	await _frames(2)
	c = s.air_crew
	_watch()
	_hole(s, 0)
	c.air = 0
	what += _moment("first hole with no air: the worse wins", W_NO_AIR % 95, true, 1)
	s = _fly("destroyer", "on")
	await _frames(2)
	c = s.air_crew
	_watch()
	_hole(s, 0)
	c.air = 0
	c.set_alive(c.full * 9 / 100)
	what += _moment("low and no air: the low wins", W_LOW_DRAIN % [9, 9], true, 1)
	s = _fly("destroyer", "on")
	await _frames(2)
	_hole(s, 0)
	what += _moment("a ship first seen holed", "-", false, 0)
	_case("q5_worse_and_new", what)
	print("damage4b_check: INFO q5 sfx heard %s" % str(sfx.cues_heard.get("life_warn", 0)))
	_case("q5_sound", _eq("the sound player played it", int(sfx.cues_heard.get("life_warn", 0)) > 0, true))
	sfx.free()


## q6: no warning after docking or death, in a replay or for a spectator.
func _q6_silent() -> void:
	var s := _fly("destroyer", "on")
	await _frames(2)
	_watch()
	_hole(s, 0)
	_quiet()
	_watch()
	var what := _eq("warned", _toast(), W_BREACH % 50)
	world.try_dock(s, true)
	_watch()
	what += _eq("docked: the old warning is gone", _toast(), "")
	_quiet()
	_watch()
	what += _eq("docked: nothing", [_toast(), _warns()], ["-", 0])
	_case("q6_docked", what)
	s = _fly("destroyer", "on")
	await _frames(2)
	_watch()
	_hole(s, 0)
	_quiet()
	_watch()
	what = _eq("warned", _toast(), W_BREACH % 50)
	world.combat.kill_silently(s)
	_watch()
	what += _eq("dead: the old warning is gone", _toast(), "")
	_case("q6_dead", what)
	s = _fly("destroyer", "on")
	await _frames(2)
	_watch()
	world.orders.replaying = true
	_hole(s, 0)
	what = _moment("replay", "-", false, 0)
	world.orders.replaying = false
	var role := world.human_role
	_watch()
	world.human_role = "spectator"
	s.air_crew.air = 0
	what += _moment("spectator", "-", false, 0)
	world.human_role = role
	world.view_open = true
	_watch()
	s.air_crew.set_alive(s.air_crew.full / 5)
	what += _moment("with the board open", W_LOW_DRAIN % [20, 20], true, 1)
	world.view_open = false
	_case("q6_replay_spectator_board", what)


## q7: the ring's sign in the three presets, outside the arrows.
func _q7_ring() -> void:
	var s := _fly("destroyer", "on")
	var ring: ShipRing = _hud.ship_ring
	var preset := Game.ring_preset
	var what := ""
	await _frames(4)
	what += _eq("whole: no sign", _sign(ring).is_empty(), true)
	_hole(s, 0)
	s.air_crew.air = 0
	s.air_crew.set_alive(s.air_crew.full / 5)
	for p in 3:
		Game.ring_preset = p
		ring.queue_redraw()
		await _frames(3)
		what += _eq("preset %d" % p, _sign(ring).get("text", "none"), "20 s")
	_case("q7_presets", what)
	ring.set_process(false)
	ring.marks = [{"t": 3.0, "bearing": deg_to_rad(315.0), "over": false}]
	ring.queue_redraw()
	await _frames(3)
	var mark := _sign(ring)
	what = "no sign"
	if not mark.is_empty():
		var r := float(mark["r"])
		var out := ((mark["at"] as Vector2) - ring.last_c).length()
		var arrow_end := ShipRing.arrow_tip_px(r, 3.0) + ShipRing.ARROW_LEN
		print("damage4b_check: INFO q7 sign at r+%.1f, arrow ends at r+%.1f" % [out - r, arrow_end - r])
		what = _eq("outside the arrow", out - 6.5 >= arrow_end, true) + _eq("both drawn", ring.drawn > 5, true)
	_case("q7_arrow", what)
	ring.set_process(true)
	Game.ring_preset = preset


func _sign(ring: ShipRing) -> Dictionary:
	var v: Variant = ring.get("life_sign")
	return v if v is Dictionary else {}


## Press R on the human's ship `s`: "" when the pop-up is `want`, the kits stay and the recorded line holds the press.
func _press(label: String, s: Ship, want: String) -> String:
	var kits := world.human.kit_count()
	_quiet()
	s.controls.use_kit = true
	var body := HumanLines.controls_body(s.controls)
	# The line is written before the ship acts on the press, as PlayerController does.
	world.orders.record_controls(s)
	s._requests()
	var what := _eq(label, _toast(), want) + _eq(label + " kits", world.human.kit_count(), kits)
	var last := ""
	for line: String in Array(world.orders.log._early) + Array(world.orders.log._buf):
		if line.begins_with("c "):
			last = line
	what += _eq(label + " recorded line", [last.ends_with(body), int(body.split(" ", false)[-3]) & HumanLines.F_KIT != 0], [true, true])
	s.controls.use_kit = false
	return what


## q8: the three refusals of R say why.
func _q8_kit() -> void:
	if world.orders.log == null:
		world.orders.open_log("user://damage4b_q8.log")
	world.human.inventory[0] = {"id": Items.KIT["id"], "count": 3}
	# A hull with no crew says nothing about crew.
	var small := _fly("fighter", "on")
	await _frames(2)
	var what := _press("nothing to mend, no crew", small, W_KIT_NOTHING_SMALL)
	var s := _fly("destroyer", "on")
	await _frames(2)
	what += _press("nothing to mend", s, W_KIT_NOTHING)
	_hole(s, 0)
	s.air_crew.set_alive(s.air_crew.full * 39 / 100)
	what += _press("under 40", s, W_KIT_CREW)
	s.air_crew.set_alive(s.air_crew.full)
	s.controls.use_kit = true
	s._requests()
	what += _eq("a kit is spent when it can help", world.human.kit_count(), 2)
	what += _press("one at work", s, W_KIT_WORKING)
	world.human.inventory[0] = {}
	what += _press("no kit: silent", s, "-")
	_case("q8_kit_words", what)


## q9: the hover's number of kits against a real sealing, three sizes, with and without the Stim gear.
func _q9_kits() -> void:
	var what := ""
	for hid: String in ["logistics", "flak", "destroyer"]:
		for stim: bool in [false, true]:
			var s := _launch(hid, world.human_team, ["impl_stim"] if stim else [])
			s.profile.inventory[1] = {"id": Items.KIT["id"], "count": 9}
			_hole(s, 0)
			var want := -1
			if ResourceLoader.exists(PANEL_PATH):
				want = int((load(PANEL_PATH) as Script).call("kits_for", s))
			var used := 0
			while not s.air_crew.open.is_empty() and used < 9:
				s.use_repair_kit()
				used += 1
				if s.kit_drones.is_empty():
					break
				var d: RepairDrone = s.kit_drones[-1]
				while d.alive and not s.air_crew.open.is_empty():
					_ticks(s, 1)
					d.sim_update(DT)
				if d.alive:
					world.combat.kill_silently(d)
			print("damage4b_check: INFO q9 %s recv %.2f real %d hover %d" % [hid, s.repair_recv, used, want])
			what += _eq("%s stim %s" % [hid, stim], [want, s.repair_recv > 1.0], [used, stim])
	_case("q9_kit_count", what)


## q10: a slow death's sentence, feed line, card and paid names.
func _q10_slow_death() -> void:
	var killer := _launch("fighter", _enemy())
	var helper := _launch("fighter", _enemy())
	var bystander := _launch("fighter", _enemy())
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hole(s, 0, killer.uid, killer.profile)
	_hole(s, 2, killer.uid, killer.profile)
	_hole(s, 1, helper.uid, helper.profile)
	world.time += 60.0
	var earned := [killer.profile.earned, helper.profile.earned, bystander.profile.earned]
	s.air_crew.air = 0
	_ticks(s, 3000)
	# One small hit shortly before the death, from a pilot who opened nothing.
	var tap := DamageInfo.new()
	tap.kind = Rules.W_BOLT
	tap.pierce = 1.0
	tap.amount = 5.0
	tap.strength = 5.0
	tap.source = bystander
	tap.source_uid = bystander.uid
	tap.source_team = bystander.team
	tap.source_profile = bystander.profile
	tap.from_pos = s.global_position + Vector2(300.0, 0.0)
	world.combat.apply_damage(s, tap)
	_ticks(s, 3100)
	await _frames(3)
	var victim := world.human.callsign
	var card := _card()
	var want := "%s breached %s's Destroyer: its crew is lost" % [killer.profile.callsign, victim]
	# (The dead ship may be freed by now.)
	var what := _eq("dead", not is_instance_valid(s) or not s.alive, true) + _eq("sentence", _hud.feed.last_cause, want)
	what += _eq("card", [card.contains("breached"), card.contains("raw damage")], [true, false])
	_case("q10_sentence", what)
	what = _eq("a page", _hud.death_card.has_data, true)
	var paid: Array = _hud.death_card.recap.death.get("paid", {}).keys()
	var rose: Array = []
	for n in 3:
		var p: PilotProfile = [killer, helper, bystander][n].profile
		if p != killer.profile and p.earned > float(earned[n]):
			rose.append("p:" + p.callsign)
	what += _eq("paid names", paid, rose) + _eq("the helper was paid", rose, ["p:" + helper.profile.callsign])
	_case("q10_paid", what)
	var d := DamageInfo.new()
	d.slow = true
	d.kind = Rules.W_PURE
	var foe := _launch("destroyer", _enemy())
	var line: Array = _hud.feed._ship_line(foe, d, world.human, false, false)
	var icon := -1
	for piece: Variant in line:
		if piece is Dictionary and (piece as Dictionary).has("icon"):
			icon = int((piece as Dictionary)["icon"])
	_case("q10_feed_line", _eq("icon", icon, KillIcons.OTHER) + _eq("victim", str(line[-1]).ends_with("(Destroyer) · crew lost"), true))
	s = _fly("destroyer", "on")
	await _frames(2)
	# The new ship ends the last death's card, as it does at the HUD's next refresh.
	_hud.death_card.refresh(true)
	_hole(s, 0, 9999, null)
	s.air_crew.air = 0
	_ticks(s, 6100)
	await _frames(3)
	_card()
	what = _eq("no killer", _hud.feed.last_cause, "%s's Destroyer lost its crew" % victim)
	what += _eq("killer is no pilot", bool(_hud.death_card.recap.death.get("killer", {}).get("pilot", true)), false)
	_case("q10_turret_breach", what)


## q14: only the other team has the model: today's screens.
func _q14_other_team() -> void:
	var had: Array = [Game.team_variants[0].duplicate(), Game.team_variants[1].duplicate()]
	Game.team_variants[world.human_team][SWITCH] = "off"
	Game.team_variants[_enemy()][SWITCH] = "on"
	var s := _fly("destroyer", "on")
	_hud.status.set_ship(s)
	var what := _eq("by function", s.by_function, false) + _eq("reading", _read(s), {})
	what += _eq("hover", _hover(Vector2(315, 13)), ["", ""])
	what += _eq("help", _help_texts().contains(HELP_CREW) or _help_texts().contains(HELP_METER), false)
	_quiet()
	_watch()
	what += _eq("warning", [_toast(), _warns()], ["-", 0])
	Game.team_variants[0] = had[0]
	Game.team_variants[1] = had[1]
	Game.variants[SWITCH] = "on"
	# (A guard: a build without the new screens passes it too.)
	_case("q14_other_team", what)


## q15: with the parts off a Destroyer keeps its function and crew, a Fighter its hull.
func _q15_parts_off() -> void:
	var had := Game.options.has("parts")
	var was: Variant = Game.options.get("parts")
	Game.options["parts"] = "off"
	var s := _fly("destroyer", "on")
	s.hull = s.hull_max * 0.5
	var r := _read(s)
	var what := _eq("destroyer", [r.get("kind"), r.get("function"), r.get("crew")], ["crew", 50, 100])
	var f := _fly("fighter", "on")
	_hud.status.set_ship(f)
	what += _eq("fighter", [_read(f), _hover(Vector2(350, 13))[0]], [{}, ""])
	var help := _help_texts()
	what += _eq("help: crew without parts", [help.contains(HELP_CREW), help.contains(HELP_METER)], [true, false])
	if had:
		Game.options["parts"] = was
	else:
		Game.options.erase("parts")
	_case("q15_parts_off", what)


## The help entries of the Flying page.
func _q_help() -> void:
	var help := _help_texts()
	_case("q_help", _eq("meter", help.count(HELP_METER), 1) + _eq("crew entry", help.count(HELP_CREW), 1))


## q16: every new word on a WORD line.
func _q16_words() -> void:
	for w: String in [W_BREACH, W_NO_AIR, W_LOW_DRAIN, W_LOW, W_SEALED, W_KIT_CREW, W_KIT_NOTHING, W_KIT_WORKING, HOVER_FUNCTION,
			HOVER_CREW, HOVER_COCKPIT, HOVER_NO_BREACH, HOVER_AIR, HELP_CREW_HEAD, HELP_CREW, W_KIT_NOTHING_SMALL]:
		print("WORD %s" % w)
