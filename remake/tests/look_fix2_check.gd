extends Node
## WHAT THIS IS: the check of ten small screen repairs, b1 to b11. New functions are looked up by name, so it also runs (and
## says FAIL) on a game without them. HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud
## --seed=7 --test=look_fix2_check, with --role=pilot, or with --role=admiral --bot=tour. Last line "N checks, K failures".

## How many cases one run makes.
const EXPECTED := 41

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

## main.gd calls this once, right after the World is built. Stop the minion waves.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF

## Wait for the HUD, run every case once, print the count and quit.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > 3000:
		print("look_fix2_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or world == null or hud == null or hud.command_view == null or _seen < 20 or world.phase != "play":
		return
	_started = true
	print("look_fix2_check: seat %s" % world.human_role)
	await _hint_case()
	var rounds := 0
	while FleetFill.apply(world) > 0 and rounds < 6:
		rounds += 1
	await _panel_case()
	_name_cases()
	_shield_cases()
	_words_cases()
	_talk_cases()
	await _hangar_case()
	await _research_case()
	if checks != EXPECTED:
		fails += 1
		print("look_fix2_check: FAIL count: %d cases ran, %d wanted" % [checks, EXPECTED])
	print("look_fix2_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()

## Count one case; print a FAIL line with `what` when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("look_fix2_check: FAIL " + what)

## The words the static function `fn` of `script` gives for `args`, or "(no words)" where there is none.
func _ask(script: Script, fn: String, args: Array) -> String:
	if script.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == fn):
		return str(script.callv(fn, args))
	return "(no words)"

## Let `n` frames pass.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame

## The words of a feed line: a plain label's text, or a row's labels joined.
func _words(node: Node) -> String:
	var out := (node as Label).text if node is Label else ""
	for child in node.get_children():
		out += _words(child)
	return out

## The words of the newest feed line.
func _last_line() -> String:
	return _words(hud.feed.get_child(hud.feed.get_child_count() - 1))

## b4: the launch hint is not up while the pilot's ship is in space; it shows to a docked pilot and goes at the launch.
func _hint_case() -> void:
	var label: Label = hud.toast_box.get_node("Text")
	var up := func() -> bool: return hud.toast_box.visible and label.text.begins_with("Pick a ship in the hangar")
	var p := world.human
	var pilot := world.human_role == "pilot"
	_expect(not up.call(), "b4 %s at the start: the hint '%s' is up" % [world.human_role, label.text])
	var ship: Ship = p.ship
	var state: String = p.state
	if pilot:
		p.ship = null
		p.state = "docked"
	if hud.has_method("show_launch_hint"):
		hud.call("show_launch_hint")
	var shown: bool = up.call()
	p.ship = ship
	p.state = state
	await _frames(3)
	_expect(shown == pilot and not up.call(), "b4 %s: hint shown to a docked pilot %s, up in space %s" % [world.human_role, shown, up.call()])

## b2: before a sighting the enemy's side of the score panel says "not seen" and draws no bar; a ship of ours then goes to
## their mothership and their posts, and it shows both.
func _panel_case() -> void:
	var vt := world.viewer_team
	var foe := 1 - vt
	var line: Label = hud.top_bar._turret_labels[foe]
	var bar: ProgressBar = hud.top_bar._ms_bars[foe]
	hud.top_bar.refresh(world)
	print("look_fix2_check: WORD enemy panel before: %s" % line.text)
	_expect(line.text == "Turrets  not seen" and bar.modulate.a == 0.0, "b2 before: '%s', bar alpha %.1f" % [line.text, bar.modulate.a])
	var eye: Ship = null
	for s: Ship in world.ships:
		if s.team == vt and s.alive:
			eye = s
	var spots: Array[Vector2] = [world.mothership(foe).global_position + Vector2(500, 0)]
	for post: DefensePost in world.posts:
		if post.team == foe:
			spots.append(post.global_position + Vector2(300, 0))
	var home := eye.global_position
	for spot in spots:
		for i in 30:
			if is_instance_valid(eye) and eye.alive:
				eye.global_position = spot
			await get_tree().physics_frame
		hud.top_bar.refresh(world)
	if is_instance_valid(eye):
		eye.global_position = home
	_expect(line.text.begins_with("Turrets  top ") and bar.modulate.a == 1.0, "b2 after: '%s', bar alpha %.1f" % [line.text, bar.modulate.a])

## A screen line of team `t` says the player's name of it and not the code's.
func _shows(what: String, t: int, text: String) -> void:
	_expect(text.contains(Rules.TEAM_DISPLAY[t]) and not text.contains(Rules.TEAM_NAMES[t]), "%s, team %d: '%s'" % [what, t, text])

## b1: every door to the screen, for both teams; then the logs' side, which keeps the code's names.
func _name_cases() -> void:
	var alerts := get_tree().root.find_child("AlertFeed", true, false) as AlertFeed
	var posts: Array = [null, null]
	for p: DefensePost in world.posts:
		posts[p.team] = p
	for t in 2:
		var n: String = Rules.TEAM_NAMES[t]
		Events.feed.emit("The %s fleet is massing." % n, "info", -1)
		_shows("b1 feed", t, _last_line())
		hud.feed.add_line("%s mothership" % n, Palette.ICE)
		_shows("b1 plain line", t, _last_line())
		hud.feed.add_parts([t, "%s turret destroyed" % n], Palette.ICE)
		_shows("b1 line with a mark", t, _last_line())
		hud.toast("Wing: guarding %s top defense post" % n)
		_shows("b1 toast", t, (hud.toast_box.get_node("Text") as Label).text)
		var at := Vector2i.ZERO
		for node: ResourceNode in world.nodes:
			if node.node_name.begins_with(n):
				at = Vector2i(node.global_position)
		_shows("b1 alert", t, alerts.alert_text({"kind": "turret_lost", "key": "", "text": "Turret lost", "pos": at}))
		hud.overlay.say("no build at %s Mid" % n)
		_shows("b1 command card", t, hud.overlay.result_text)
		_shows("b1 unit name", t, SquadOrders.unit_name(posts[t]))
	var heard: Array[String] = []
	var ear := func(text: String, _tone: String, _team: int) -> void: heard.append(text)
	Events.feed.connect(ear)
	Events.feed.emit("The %s base is FORTIFIED" % Rules.TEAM_NAMES[0], "info", -1)
	Events.feed.disconnect(ear)
	var record: Dictionary = StatsPilotRecord.new(world.profiles[0], null).to_dict()
	var kept: bool = heard[0].contains("Halcyon") and str(record["team"]) == "Halcyon" and (posts[0] as DefensePost).display_name.begins_with("Halcyon")
	_expect(kept, "b1 logs: heard '%s', stats team '%s'" % [heard[0], record["team"]])

## b3: a dark shield reads "Shields offline" where its number was written; the number returns with the shields.
func _shield_cases() -> void:
	var script: Script = load("res://scripts/ui/ship_status.gd")
	var sh: ShieldZones = null
	for s: Ship in world.ships:
		if s.shields != null and s.shields.max_total > 0.0:
			sh = s.shields
	var was := sh.dark
	sh.dark = true
	var dark := _ask(script, "shields_words", [sh])
	sh.dark = false
	var lit := _ask(script, "shields_words", [sh])
	sh.dark = was
	print("look_fix2_check: WORD readout dark: %s" % dark)
	_expect(dark == "Shields offline" and lit == "Shields %d / %d" % [int(sh.total()), int(sh.max_total)], "b3 readout: dark '%s', lit '%s'" % [dark, lit])
	var ms := world.mothership(0)
	for off: bool in [true, false]:
		ms.shields.dark = off
		var first := str(AdmiralBoardMothership._status_lines(world.teams[0], ms)[0])
		var want := "shields offline" if off else "shields %s / %s" % [Util.money(ms.shields.total()), Util.money(ms.shields.max_total)]
		_expect(first.ends_with(want), "b3 mothership card, dark %s: '%s'" % [off, first])

## b7, b8, b9 and b10: the bomber paragraph, the camps line's plate, the banner with 4,000, 1,000, 125 and 0 left, the
## payment line and the help.
func _words_cases() -> void:
	var text := ""
	for entry: Array in HelpPanel.page_entries("Flying"):
		if str(entry[0]) == "Bomber runs":
			text = str(entry[1])
	_expect(text.begins_with("Fly straight") and text.ends_with("torpedoes."), "b7 the Bomber runs entry: '%s'" % text)
	Events.feed.emit(JungleScaleFeature.GROWTH_LINE, "info", -1)
	var row_node := hud.feed.get_child(hud.feed.get_child_count() - 1) as Control
	var box: StyleBoxFlat = row_node.get_theme_stylebox("panel") as StyleBoxFlat if row_node is PanelContainer else null
	var plated: bool = box != null and absf(box.bg_color.a - HudFeed.OWN_PLATE_ALPHA) < 0.01 and str(row_node.get_meta("text", "")) == JungleScaleFeature.GROWTH_LINE
	_expect(plated, "b8 the camps line has no plate: %s" % row_node.get_class())
	var d: Object = load("res://scripts/features/comeback_director.gd").new()
	d.set("world", world)
	var head := "CATCH-UP PAY: %s are far behind. " % Rules.TEAM_NAMES[0]
	var pays := "Each enemy turret or repair bay they destroy pays up to "
	for row: Array in [[0.0, pays + "1,000 extra (4,000 left this match)."], [3000.0, pays + "1,000 extra (1,000 left this match)."], [3875.0, pays + "125 extra, the last of this match."], [4000.0, "Their 4,000 for this match is used up."]]:
		d.set("gap", [10, -10])
		d.set("paid", [row[0], 0.0])
		var banner := str(d.call("banner_text", 0))
		print("look_fix2_check: WORD banner: %s" % Rules.display_label(banner))
		_expect(banner == head + str(row[1]), "b9 paid %d: '%s'" % [row[0], banner])
	var bounties: Script = load("res://scripts/features/comeback_bounties.gd")
	for row: Array in [[475.0, "475"], [1000.0, "1,000"]]:
		var line := _ask(bounties, "paid_text", [1, row[0], "turret"])
		print("look_fix2_check: WORD pay: %s" % Rules.display_label(line))
		_expect(line == "Catch-up pay: %s are paid %s for the turret." % [Rules.TEAM_NAMES[1], row[1]], "b10 pay %s: '%s'" % [row[1], line])
	var help := HelpPanel.fill(str(HelpPanel.LANE_SPEED_HELP[1]))
	_expect(help.contains("An enemy ship your team can see within 2,500 ends it") and not help.contains("you can see within"), "b10 help: '%s'" % help)

## The computer Admiral of team `t` says `words` through its fleet's talk (else straight to the feed); is it on screen?
func _talk(t: int, words: String) -> bool:
	var ai := world.admiral_ai[t] as AdmiralAI
	if ai != null and ai.fleet != null:
		ai.fleet._say(words, world.time + 1000.0)
	else:
		AdmiralLog.feed(world, t, words)
	return hud.feed.get_children().any(func(c: Node) -> bool: return _words(c).contains(words))

## b11: a computer Admiral speaks to its own team's screen only; a Deputy that only stands by says nothing to its human.
func _talk_cases() -> void:
	_expect(AdmiralProfile.for_team(0, {}).on("log_feed"), "b11 a computer Admiral of a match has log_feed off")
	var vt := world.viewer_team
	var pilot := world.human_role == "pilot"
	if not pilot and world.orders.deputy != null:
		world.orders.deputy.call("_apply", "balanced")
	var own := _talk(vt, "Pushing top")
	_expect(own == pilot, "b11 %s: own team's line 'Pushing top' on screen %s" % [world.human_role, own])
	_expect(not _talk(1 - vt, "Pushing mid"), "b11 %s: the other team's line is on screen" % world.human_role)

## b5: the chosen ship's card lies whole inside the hangar's list, at opening and after another choice, at both sizes.
func _hangar_case() -> void:
	var p := world.human
	var was := p.hull_id
	for row: Array in [[Vector2i(1280, 720), "bomber", true], [Vector2i(1280, 720), "bomber_heavy", false], [Vector2i(1280, 720), "scout", false], [Vector2i(1920, 1080), "bomber", true]]:
		if row[2]:
			hud._close_others(null)
			get_tree().root.size = row[0]
			await _frames(10)
		p.hull_id = row[1]
		if row[2]:
			hud._open_hangar()
			hud.hangar._set_tab("Ships")
		await _frames(45)
		var card: Control = hud.hangar._cards["ship:" + str(row[1])]
		var view := hud.hangar._card_scroll.get_global_rect()
		var rect := card.get_global_rect()
		_expect(view.grow(1.0).encloses(rect), "b5 %s %s: card %s, list %s" % [row[0], row[1], rect, view])
	p.hull_id = was

## b6: each bomber research card names the ship it unlocks.
func _research_case() -> void:
	get_tree().root.size = Vector2i(1280, 720)
	hud._close_others(null)
	hud._toggle_board()
	await _frames(10)
	for row: Array in [["lancetTorps", "Light Bomber"], ["fusionBombs", "Bomber"], ["improvedBombs", "Heavy Bomber"]]:
		var card: CardButton = hud.board._cards.get("tech:" + str(row[0]))
		var words: String = card.sub.text if card != null and card.sub.visible else "(none)"
		print("look_fix2_check: WORD research card %s: %s" % [row[0], words])
		_expect(words == "Unlocks the %s" % row[1], "b6 %s: '%s'" % [row[0], words])
