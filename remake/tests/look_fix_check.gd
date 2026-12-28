extends Node
## WHAT THIS IS: the check of seven small screen repairs: the banner's row (a1), the catch-up words (a2), dark shields (a3),
## the slipstream glow (a4), the selection header (a5), the selection panel's work and tooltips (a6), the pilot strip (a7).
## HOW IT WORKS: it waits for the HUD, fills both fleets (FleetFill) and runs the cases once. New functions and counters are
## looked up by name, so it also runs (and says FAIL) on a game without them.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=look_fix_check, with --role=pilot, or with --role=admiral --bot=tour.
## OUTPUT: "FAIL <case>", "WORD" and "INFO" lines, last "look_fix_check: N checks, K failures". main.gd loads it.

## How many cases one run makes.
const EXPECTED := 24
## The longest banner the features write today, two lines of it.
const LONG_BANNER := "CATCH-UP PAY: Aurelian are far behind. Each enemy turret or repair bay they destroy pays up to 1,000 extra (4,000 left this match).\nMORALE   Halcyon 0   Cinder 0   (new waves +1% hull and damage per point)"
## The rule switch of the ship function meter.
const SWITCH := "damage_model"

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen so far.
var _seen := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built. Stop the minion waves, and turn the ship function meter on
## (a ship has parts only when it is made with the meter on).
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	Game.variants[SWITCH] = "on"


## Wait for the HUD, run every case once, print the count and quit.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > 3000:
		print("look_fix_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or world == null or hud == null or hud.command_view == null or _seen < 20 or world.phase != "play":
		return
	_started = true
	print("look_fix_check: seat %s" % world.human_role)
	var rounds := 0
	while FleetFill.apply(world) > 0 and rounds < 6:
		rounds += 1
	await _banner_cases()
	_words_cases()
	_drawing_cases()
	await _panel_cases()
	await _strip_case()
	if checks != EXPECTED:
		fails += 1
		print("look_fix_check: FAIL count: %d cases ran, %d wanted" % [checks, EXPECTED])
	print("look_fix_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## Count one case; print a FAIL line with `what` when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("look_fix_check: FAIL " + what)


## Does `script` have a function named `fn`?
func _has(script: Script, fn: String) -> bool:
	return script.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == fn)


## Make the window `size`, close the big panels and let the HUD lay itself out.
func _window(size: Vector2i) -> void:
	get_tree().root.size = size
	for i in 20:
		hud._close_others(null)
		hud.layout.apply()
		await get_tree().process_frame


## a1: with one line and with two, the banner lies under the score panel, no wider than it, above the centre message and
## on nothing else (the death card too), in both window sizes; the catch-up line leads; an unchanged text is measured once.
func _banner_cases() -> void:
	var script: Script = load("res://scripts/features/econ_banner.gd")
	for size: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080)]:
		await _window(size)
		for i in 5:
			hud.feed.add_line("a feed line for the check %d" % i, Palette.MIST)
		for text: String in [LONG_BANNER.get_slice("\n", 0), LONG_BANNER]:
			var layer := CanvasLayer.new()
			add_child(layer)
			var box: Control = script.callv("build", [text])
			layer.add_child(box)
			for i in 8:
				script.callv("lay_out", [box, hud])
				await get_tree().process_frame
			hud.death_card.visible = true
			hud.layout.apply()
			var r := box.get_global_rect()
			var bar := hud.top_bar.get_global_rect()
			var message := hud.banner.get_global_rect().position.y
			var why: Array[String] = []
			if r.position.y < bar.end.y or r.size.y < 10.0 or r.size.x > bar.size.x + 0.5 or r.size.x < 100.0:
				why.append("it is not a row under the panel %s" % bar)
			if r.end.y > message:
				why.append("it reaches the centre message at %.0f" % message)
			for c: Control in [hud.me_panel, hud.feed, hud.pilot_strip, hud.command_view.alert_slot, hud.death_card]:
				if c.is_visible_in_tree() and r.intersects(c.get_global_rect()):
					why.append("it lies on %s %s" % [c.name, c.get_global_rect()])
			hud.death_card.visible = false
			print("look_fix_check: INFO a1 %s banner %s message at %.0f death card %s" % [size, r, message, hud.death_card.get_global_rect()])
			_expect(why.is_empty(), "a1 %s, %d lines: banner %s: %s" % [size, text.count("\n") + 1, r, ", ".join(why)])
			layer.queue_free()
	_expect(_has(script, "words_of") and str(script.callv("words_of", [{"morale": "m", "comeback": "c"}])) == "c\nm", "a1 order: the catch-up line does not lead")
	var once: Control = script.callv("build", ["one line"])
	add_child(once)
	for i in 3:
		script.callv("lay_out", [once, hud])
	var first := int(once.get_meta("measures", 0))
	(once.get_child(0) as Label).text = "another line"
	script.callv("lay_out", [once, hud])
	_expect(first == 1 and int(once.get_meta("measures", 0)) == 2, "a1 measure: %d after three lays of one text, %d after a new one" % [first, int(once.get_meta("measures", 0))])
	once.queue_free()


## a2: the banner and news words with 4,000, 625 and 0 left.
func _words_cases() -> void:
	var d: Object = load("res://scripts/features/comeback_director.gd").new()
	d.set("world", world)
	var team: String = Rules.TEAM_NAMES[0]
	var head := "CATCH-UP PAY: %s are far behind. " % team
	var pays := "Each enemy turret or repair bay they destroy pays up to "
	for row: Array in [[10, 0.0, pays + "1,000 extra (4,000 left this match)."], [5, 3375.0, pays + "625 extra, the last of this match."], [5, 4000.0, "Their 4,000 for this match is used up."]]:
		d.set("gap", [row[0], -int(row[0])])
		d.set("paid", [row[1], 0.0])
		var banner := str(d.call("banner_text", 0))
		var news := str(d.call("news_text", 0))
		print("look_fix_check: WORD banner: %s" % Rules.display_label(banner))
		_expect(banner == head + str(row[2]) and news.begins_with("Catch-up pay: %s are far behind." % team), "a2 paid %d: banner '%s', news '%s'" % [row[1], banner, news])
	print("look_fix_check: WORD news: %s" % Rules.display_label(str(d.call("news_text", 0))))


## a3 and a4: dark shields on the readout's rule and on the target card; the glow's hue, nearer the team's than the band's.
func _drawing_cases() -> void:
	var ship: Ship = world.ships.filter(func(s: Ship) -> bool: return s.alive and s.shields != null and not s.shields.single)[0]
	var sh := ship.shields
	for z in 4:
		sh.values[z] = sh.cap(z) * 0.25 * float(z + 1)
	var script: Script = load("res://scripts/ui/ship_status.gd")
	var ok := _has(script, "zone_fill") and _has(script, "bar_colour")
	if ok:
		for z in 4:
			var light := float(script.callv("zone_fill", [sh.values[z], sh.cap(z), false]))
			ok = ok and float(script.callv("zone_fill", [sh.values[z], sh.cap(z), true])) == 0.0 and absf(light - sh.values[z] / sh.cap(z)) < 0.001
		ok = ok and script.callv("bar_colour", [false]) == Palette.SHIELD and (script.callv("bar_colour", [true]) as Color).a < 0.3
	_expect(ok, "a3 readout: dark does not give 0 for every zone and a faint bar (or zone_fill, bar_colour are missing)")
	var card := TargetCard.new()
	card.world = world
	sh.dark = false
	var key_lit: int = card._frame_key_of(ship, 40.0)
	var lit: Array = card._fills.duplicate()
	sh.dark = true
	var key_dark: int = card._frame_key_of(ship, 40.0)
	var out: Array = card._fills.duplicate()
	_expect(key_lit != key_dark and float(lit[0]) > 0.0 and out == [0.0, 0.0, 0.0, 0.0], "a3 card: fills lit %s, dark %s, key changed %s" % [lit, out, key_lit != key_dark])
	_expect(_has(script, "flash_strength") and float(script.callv("flash_strength", [0.5, true])) == 0.0 and float(script.callv("flash_strength", [0.5, false])) == 0.5, "a3 readout flash: a dark zone still flashes (or flash_strength is missing)")
	card._flash_at = [world.time, world.time, world.time, world.time]
	var key_flash: int = card._frame_key_of(ship, 40.0)
	_expect(key_flash == key_dark and card._levels == [0.0, 0.0, 0.0, 0.0], "a3 card flash: levels %s while dark, key same %s" % [card._levels, key_flash == key_dark])
	sh.dark = false
	card.free()
	script = load("res://scripts/world/world_slipstream.gd")
	var band: Color = script.get_script_constant_map()["BAND_COLOR"]
	for t in 2:
		var col: Color = script.callv("glow_colour", [t]) if _has(script, "glow_colour") else band
		var near := absf(col.h - Palette.team(t).h)
		var far := absf(col.h - band.h)
		_expect(minf(near, 1.0 - near) < minf(far, 1.0 - far), "a4 team %d: the glow colour %s is not nearer the team (or glow_colour is missing)" % [t, col])


## Select the squadrons `ids` and refresh the selection panel; returns the header's words.
func _select(ids: Array[int]) -> String:
	hud.overlay.set_selection(ids, false)
	hud.command_view.sel.refresh()
	return hud.command_view.sel._head.text


## a5: the four header texts (1 ship, 2 ships, one squadron with the readings, two squadrons); then a6.
func _panel_cases() -> void:
	await _window(Vector2i(1280, 720))
	var sel := hud.command_view.sel
	var tip_of := func(id: int) -> String: return sel._tags[sel._tag_ids.find([id])].tooltip_text if sel._tag_ids.has([id]) else ""
	var script: Script = sel.get_script()
	var helper := _has(script, "head_words")
	var groups: Array = RtsSelect.our_squads(world, world.human_team).filter(func(rec: Squad) -> bool: return RtsSelect.ships_of(world, rec).size() >= 2)
	var one := RtsSelect.ships_of(world, groups[0])
	for i in range(1, one.size()):
		world.combat.kill_silently(one[i])
	var head := _select([groups[0].id])
	print("look_fix_check: WORD header 1 ship: %s" % head)
	_expect(helper and str(script.callv("head_words", [1, 1, false, -1])) == "1 squadron selected (1 ship)" and head.contains("(1 ship)"), "a5 one ship: '%s'" % head)
	_expect(helper and str(script.callv("head_words", [1, 2, false, -1])) == "1 squadron selected (2 ships)", "a5 two ships: head_words is missing or wrong")
	var ships := RtsSelect.ships_of(world, groups[1])
	# A change by hand: the tick count goes on, for the screens read a ship's meter once a tick.
	world.tick_count += 1
	for i in ships[0].parts.count():
		ships[0].parts.hp[i] = 0
		ships[0].parts.offline[i] = 1
	var sum := [0.0, 0.0, 0.0]
	for s in ships:
		var m := ShipMeter.read(s)
		sum = [sum[0] + float(m["mobility"]), sum[1] + float(m["firepower"]), sum[2] + float(m["survival"])]
	var pcts: Array = sum.map(func(v: float) -> int: return ShipMeter.pct(v / float(ships.size())))
	var want := "Mobility %d%%, Firepower %d%%, Survival %d%%" % pcts
	head = _select([groups[1].id])
	var tip: String = tip_of.call(groups[1].id)
	print("look_fix_check: WORD header one squadron: %s" % head)
	print("look_fix_check: WORD tag one squadron: %s" % tip)
	var long := "%s  ·  %s" % [head, want.replace(",", "  ·")]
	print("look_fix_check: INFO a5 the header has %.0f px, the line with the readings needs %.0f px" % [sel._head.size.x, sel._head.get_theme_font("font").get_string_size(long, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x])
	_expect(head.begins_with("Ship function ") and tip.contains(want), "a5 one squadron: want '%s', header '%s', tag '%s'" % [want, head, tip])
	head = _select([groups[0].id, groups[1].id])
	print("look_fix_check: WORD header two squadrons: %s" % head)
	_expect(helper and head.begins_with("Ship function ") and head.contains("2 squadrons selected (%d ships)" % (1 + ships.size())) and not str(tip_of.call(groups[1].id)).contains("Mobility") and str(script.callv("head_words", [2, 4, false, 55])) == "Ship function 55%  ·  2 squadrons selected (4 ships)", "a5 two squadrons: '%s'" % head)
	# a6: every squadron selected, a refresh with the switch off asks it once and reads no ship, on reads each ship once; and
	# a merged class tag that goes from 6 ships to 5 takes the new tooltip though nothing it draws has changed.
	var ids: Array[int] = []
	var all := 0
	for rec: Squad in RtsSelect.our_squads(world, world.human_team):
		ids.append(rec.id)
		all += RtsSelect.ships_of(world, rec).size()
	var seen: Array = []
	if sel.get("switch_checks") != null:
		for value: String in ["off", "on"]:
			Game.variants[SWITCH] = value
			_select(ids)
			sel.set("switch_checks", 0)
			sel.set("readings_taken", 0)
			sel.refresh()
			seen.append([int(sel.get("switch_checks")), int(sel.get("readings_taken"))])
	print("look_fix_check: INFO a6 %d ships, [checks, readings] off and on %s" % [all, seen])
	_expect(all >= 50 and seen == [[1, 0], [1, all]], "a6 count: %d ships, %s (no counters when empty)" % [all, seen])
	var tag := SelectionTag.new()
	tag.setup()
	add_child(tag)
	tag.fit(SelectionPanel.TAG_NORMAL, false)
	var d := {"ids": [1, 2], "text": "Fig x2", "tiny": "Fig x2", "ships": 3, "pips": 3, "hull": 1.0, "on": false, "badge": "", "tip": "2 Fighter squadrons (6 ships), hull 100%."}
	tag.show_data(d)
	d["tip"] = "2 Fighter squadrons (5 ships), hull 100%."
	tag.show_data(d)
	_expect(tag.tooltip_text.contains("(5 ships)"), "a6 tooltip: still '%s'" % tag.tooltip_text)
	tag.fit(SelectionPanel.TAG_COMPACT, true)
	d["tip"] = "Click to select only these; Shift+click or the x takes them out."
	tag.show_data(d)
	_expect(tag.tooltip_text == "Click to select only these; Shift+click takes them out.", "a9 compact tag: '%s'" % tag.tooltip_text)
	tag.queue_free()
	var big: Array = RtsSelect.our_squads(world, world.human_team).filter(func(rec: Squad) -> bool: return rec.max_members == 1)
	var big_id: int = big[0].id if not big.is_empty() else -1
	_select([big_id])
	var big_tip: String = tip_of.call(big_id)
	print("look_fix_check: WORD tag one hull: %s" % big_tip)
	_expect(big_tip.contains(": 1 of 1 ship,"), "a9 one hull: '%s'" % big_tip)
	_select([])


## a7: no other line is drawn over the score panel's middle column: the pilot's strip, or the Admiral's top strip.
func _strip_case() -> void:
	await _window(Vector2i(1280, 720))
	var pilot := world.human_role == "pilot"
	var other: Control = hud.pilot_strip if pilot else hud.command_view.strip
	var why: Array[String] = []
	if pilot and not other.is_visible_in_tree():
		why.append("the pilot strip is hidden")
	for path: String in ["Row/Middle/Wave", "Row/Middle/DiffTag", "Row/Middle/Lead", "Row/Middle/LeadText"]:
		var c: Control = hud.top_bar.get_node(path)
		if other.is_visible_in_tree() and c.is_visible_in_tree() and other.get_global_rect().intersects(c.get_global_rect()):
			why.append("%s crosses %s %s" % [other.get_global_rect(), path, c.get_global_rect()])
	print("look_fix_check: INFO a7 panel %s strip %s shown %s" % [hud.top_bar.get_global_rect(), other.get_global_rect(), other.is_visible_in_tree()])
	_expect(why.is_empty(), "a7: %s" % ", ".join(why))
