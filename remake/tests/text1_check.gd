extends Node
## WHAT THIS IS: the check of the names a player reads on the pilot's screens, the shared texts (start screen, pause menu,
## hangar, readouts, scoreboard, the computer Admiral's talk lines) and the Admiral's screens (the command view's strip, cards,
## production panel, alerts, wheels, board and refusals): one name for each thing, and no line that says something false.
## HOW IT WORKS: it waits for the HUD, fills both fleets (FleetFill; B3 runs before that, a full fleet answers first) and runs
## each case once. New functions are looked up by name, so it also runs (and says FAIL) on a game without them. Every text a
## case reads is printed as a "WORD <row> <text>" line.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=text1_check, with --role=pilot, or with --role=admiral --bot=tour.
## OUTPUT: "FAIL" and "WORD" lines, then "text1_check: N checks, K failures" (and "0 failures" alone). main.gd loads it.

## How many cases one run makes.
const EXPECTED := 32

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
		print("text1_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or world == null or hud == null or hud.command_view == null or _seen < 20 or world.phase != "play":
		return
	_started = true
	print("text1_check: seat %s" % world.human_role)
	_card_case()
	var rounds := 0
	while FleetFill.apply(world) > 0 and rounds < 6:
		rounds += 1
	_start_cases()
	_hangar_cases()
	_readout_cases()
	_control_cases()
	_strip_cases()
	_alert_cases()
	_tool_cases()
	_board_cases()
	_place_case()
	_queue_case()
	if checks != EXPECTED:
		fails += 1
		print("text1_check: FAIL count: %d cases ran, %d wanted" % [checks, EXPECTED])
	print("text1_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("text1_check: 0 failures")
	get_tree().quit()


## Count one case; print a FAIL line with `what` when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("text1_check: FAIL " + what)


## Print the text a case read, on one line.
func _word(row: String, text: String) -> void:
	print("WORD %s %s" % [row, text.replace("\n", "\\n")])


## Does `script` have a function named `fn`?
func _has(script: Script, fn: String) -> bool:
	return script.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == fn)


## Every Label's text under `node`, `node` included.
func _labels(node: Node) -> Array:
	var out := []
	if node is Label:
		out.append((node as Label).text)
	for c: Node in node.get_children():
		out.append_array(_labels(c))
	return out


## A1 to A3: the start screen's scene and map words, and the pause menu's two questions.
func _start_cases() -> void:
	var scene: PackedScene = load("res://scenes/ui/start_screen.tscn")
	var s: Node = scene.instantiate()
	var head: String = (s.get_node("Scroll/Center/Card/Col/SeatHeading") as Label).text
	var admiral: String = (s.get_node("Scroll/Center/Card/Col/Seats/Admiral/Col/Body") as Label).text
	var pilot: String = (s.get_node("Scroll/Center/Card/Col/Seats/Pilot/Col/Body") as Label).text
	s.free()
	_word("A.27", head)
	_word("A.28", admiral)
	_word("A.29", pilot)
	_expect(head == "PICK A ROLE TO START. YOU CAN'T SWITCH ROLES MID-MATCH."
			and admiral == "Lead the fleet. Use team funds to build ships and research upgrades. You can fly too."
			and pilot.contains("parts and pilot gear") and pilot.contains("while you're alive") and not pilot.contains("modules"),
			"A1 start screen: [%s] [%s] [%s]" % [head, admiral, pilot])

	var label: String = StartScreen.MAP_LABELS["trace"]
	var tips: Array = [String(StartScreen.MAP_TIPS["standard"]), String(StartScreen.MAP_TIPS["trace"])]
	_word("A.30", label)
	var ok := label == "Halcyon Trace (default)" and Rules.display_label(label) == label
	for tip: String in tips:
		_word("A.30", tip)
		ok = ok and tip.contains("Halcyon Trace") and tip.contains("by default") and not tip.contains("New map") and not tip.contains("every launch") \
				and Rules.display_label(tip) == tip
	_expect(ok, "A2 map words: [%s] %s, shown [%s]" % [label, str(tips), Rules.display_label(label)])

	hud._close_others(null)
	hud._toggle_pause_menu()
	hud.pause_menu.ask(PauseMenu.VIEW_RESTART)
	var restart: String = hud.pause_menu._question_text()
	hud.pause_menu.ask(PauseMenu.VIEW_START)
	var back: String = hud.pause_menu._question_text()
	hud.pause_menu.resume()
	_word("A.32", restart)
	_word("A.32", back)
	_expect(restart.contains("same role") and back.contains("pick a role"), "A3 pause questions: [%s] [%s]" % [restart, back])


## A4, A6, A7: the hangar's ship-change line, the gear cards' words and the Parts tab's words.
func _hangar_cases() -> void:
	hud.panels.open_hangar()
	var hg: Hangar = hud.hangar
	var p: PilotProfile = world.human
	var keep_hull := p.hull_id
	var keep_state := p.state
	p.state = "docked"
	p.hull_id = "fighter"
	hg._set_tab("Ships")
	var with_hull: String = hg._sub.text
	p.hull_id = ""
	hg._refresh()
	var without: String = hg._sub.text
	p.hull_id = keep_hull
	p.state = keep_state
	hg._refresh()
	hud._close_others(null)
	var change := "for 50% and its parts for 40%. You keep gear."
	_word("A.12", with_hull)
	_expect(with_hull.contains(change) and not without.contains(change), "A4 ship change line: with a ship [%s], with none [%s]" % [with_hull.replace("\n", " / "), without.replace("\n", " / ")])

	_blurb_case()
	_gear_case()
	_parts_case()


## A5: the Ion card's blurb and the Fighter's Snap turn words.
func _blurb_case() -> void:
	var ion: String = Ships.blurb("ion")
	var snap: String = Ships.HULLS["fighter"]["special_info"]
	_word("A.17", ion)
	_word("A.16", snap)
	_expect(ion == "Aim the nose. The ion beam hits shields only." and snap == "turns 90% faster for 1.5s", "A5 ion and snap turn: [%s] [%s]" % [ion, snap])


## A6: what a Mk II gear card says, and armour that rounds to nothing.
func _gear_case() -> void:
	var script: Script = load("res://scripts/ui/hangar_gear.gd")
	if not _has(script, "effect_line"):
		_expect(false, "A6 gear lines: HangarGear has no effect_line")
		return
	var suit := str(script.call("effect_line", "suit_pressure", 2, ""))
	var scout := str(script.call("effect_line", "chair_command", 1, "scout"))
	var big := str(script.call("effect_line", "chair_command", 1, "destroyer"))
	var none := str(script.call("effect_line", "chair_command", 1, ""))
	var points := ArmourSections.gear_a(int(Ships.HULLS["destroyer"]["armour"]), 0.05)
	for t: String in [suit, scout, big, none]:
		_word("A.14", t)
	_expect(suit == "Mk II: +16% hull." and scout == "+7 points of shield resistance" and points > 0
			and big.contains(" armour") and big.contains("+%d armour" % points) and none.contains("depends on your ship"),
			"A6 gear lines: [%s] [%s] [%s] [%s], %d armour points wanted on the destroyer" % [suit, scout, big, none, points])


## A7: no part for a small ship, the point-defense label and the two-parts refusal.
func _parts_case() -> void:
	var script: Script = load("res://scripts/ui/hangar_parts.gd")
	var nothing := _has(script, "nothing_to_fit")
	var small: bool = nothing and bool(script.call("nothing_to_fit", "scout", []))
	var large: bool = nothing and bool(script.call("nothing_to_fit", "destroyer", []))
	var part: String = Parts.ROWS["pd_module"]["label"]
	var module: String = Modules.MODULES["pd_module"]["label"]
	var pr := PilotProfile.new("text1", world.human_team, 40, false)
	pr.hull_id = "destroyer"
	pr.modules.assign(["plating", "sensor_suite"])
	var full: String = pr.shop.module_blocker("pd_module")
	_word("A.10", part)
	_word("A.11", full)
	_expect(nothing and small and not large and part == "Point defense" and module == "Point defense" and full == "Ships hold 2 parts; sell one first",
			"A7 parts: nothing_to_fit %s (scout %s, destroyer %s), labels [%s] [%s], full [%s]" % [str(nothing), str(small), str(large), part, module, full])


## A8 to A13: the status readout, the escort words, the scoreboard, the corner panel, the death card, the bar and keys page.
func _readout_cases() -> void:
	var ship: Ship = null
	for u: Unit in world.units:
		if u is Ship and u.alive:
			ship = u as Ship
			break
	var status: Script = load("res://scripts/ui/ship_status.gd")
	var energy := ""
	var emp := ""
	if ship != null:
		var keep_hard := ship.energy.hard
		ship.energy.hard = 40.0
		if _has(status, "energy_line"):
			energy = str(status.call("energy_line", ship))
		ship.energy.hard = keep_hard
		var keep_emp := ship.emp_t
		ship.emp_t = 3.0
		if _has(status, "emp_words"):
			emp = str(status.call("emp_words", ship))
		ship.emp_t = keep_emp
	_word("A.4", energy)
	_word("A.5", emp)
	_expect(energy.contains("40 locked") and not energy.contains("held") and emp == "  ·  THRUST REDUCED 3s",
			"A8 readout: ship %s, energy [%s], emp [%s]" % [str(ship != null), energy, emp])
	var escort := RoleHud.short_words("ESCORTED x3")
	var alone := RoleHud.short_words("ISOLATED")
	_word("A.6", escort)
	_expect(escort == "SUPPORT x3" and alone == "ISOLATED", "A9 escort words: [%s] [%s]" % [escort, alone])
	var scene: PackedScene = load("res://scenes/ui/scoreboard.tscn")
	var board: Node = scene.instantiate()
	var texts := _labels(board)
	board.free()
	var shares := texts.count("Scum shares")
	var bounties := texts.count("Bounties")
	var figure: String = Scoreboard.FIGURE_TITLE
	_word("A.7", figure)
	_word("A.8", "Scum shares x%d, Bounties x%d" % [shares, bounties])
	_expect(figure == "Bounty" and shares == 2 and bounties == 0, "A10 scoreboard: figure [%s], Scum shares %d, Bounties %d" % [figure, shares, bounties])
	_me_case()
	_recap_case()
	var keep_role := world.human_role
	world.human_role = "pilot"
	hud.seat_bar.refresh()
	var tip: String = (hud.seat_bar.buttons["seat"] as Button).tooltip_text
	world.human_role = keep_role
	hud.seat_bar.refresh()
	var later := []
	for mode: String in KeyMapData.MODES:
		for row: Dictionary in KeyMapText.help_table(mode):
			if String(row["comes"]).contains("later stage"):
				later.append("%s: %s" % [mode, row["label"]])
	var speed: String = SpeedControl.NOT_READY
	_word("A.19", speed)
	_word("A.18", tip)
	_expect(speed == "Speed unavailable" and tip.contains("for scores") and not tip.contains("later") and later.is_empty(),
			"A13 later-stage words: speed [%s], bar [%s], keys %s" % [speed, tip, str(later)])


## A11: the corner panel for the Admiral and for a pilot in the bottom lane.
func _me_case() -> void:
	var h: PilotProfile = world.human
	var keep_role := world.human_role
	var keep_lane := h.role
	world.human_role = "admiral"
	hud.me_panel.refresh(world)
	var admiral: String = hud.me_panel._me_title.text + "\n" + hud.me_panel._me_line.text
	world.human_role = "pilot"
	h.role = "bot"
	hud.me_panel.refresh(world)
	var pilot: String = hud.me_panel._me_title.text + "\n" + hud.me_panel._me_line.text
	world.human_role = keep_role
	h.role = keep_lane
	hud.me_panel.refresh(world)
	_word("A.1", admiral)
	_word("A.3", pilot)
	_expect(admiral.contains("Team funds ") and admiral.contains("Your credits ") and not admiral.contains("Treasury") and not admiral.contains("Wallet")
			and pilot.contains("Bottom lane"), "A11 corner panel: admiral [%s], pilot [%s]" % [admiral.replace("\n", " / "), pilot.replace("\n", " / ")])


## A12: the death card names a hit by the neutral side "Scum".
func _recap_case() -> void:
	var u: Unit = null
	for x: Unit in world.units:
		if x.team == Rules.NEUTRAL and x.alive:
			u = x
			break
	if u == null:
		u = world.units[0]
	var keep_team := u.team
	u.team = Rules.NEUTRAL
	var d := DamageInfo.new()
	d.source = u
	var who: String = DeathRecap.describe(d, world.human_team)["label"]
	u.team = keep_team
	_word("A.9", who)
	_expect(who == "Scum", "A12 death card source: [%s]" % who)


## A14 to A16: the practice limit words, the codes and ids that must not move, and the computer Admiral's two lines.
func _control_cases() -> void:
	var purse: String = PracticeSwitches.TEXT_PURSE_FULL
	var team_full: String = PracticeSwitches.TEXT_TREASURY_FULL
	_word("A.24", purse)
	_word("A.24", team_full)
	_expect(purse == "Personal limit reached" and team_full == "Team limit reached" and OrderKinds.reason_code(purse) == "room" and OrderKinds.reason_code(team_full) == "room",
			"A14 practice limits: [%s] %s, [%s] %s" % [purse, OrderKinds.reason_code(purse), team_full, OrderKinds.reason_code(team_full)])

	var ids := []
	for r: Dictionary in KeyMapData.ROWS:
		ids.append(String(r["id"]))
	var line: String = HumanLines.command_line(1, 0, "buy_hull", ["x"], "refused")
	_expect(Rules.TEAM_NAMES[0] == "Halcyon" and Rules.TEAM_NAMES[1] == "Cinder" and OrderKinds.CODES.size() == 13
			and ids.has("base_rally") and ids.has("order_rally_all") and line.ends_with(" refused"),
			"A15 control: team names %s, %d codes, line [%s]" % [str(Rules.TEAM_NAMES), OrderKinds.CODES.size(), line])

	var fleet: Script = load("res://scripts/ai/admiral_fleet.gd")
	var first: String = AdmiralFleet.goal_line("", "bot")
	var moved: String = AdmiralFleet.goal_line("bot", "mid")
	var gone: String = AdmiralFleet.goal_line("bot", "")
	var help_bot := ""
	var help_top := ""
	if _has(fleet, "help_line"):
		help_bot = str(fleet.call("help_line", "bot"))
		help_top = str(fleet.call("help_line", "top"))
	_word("A.35", first)
	_word("A.35", help_bot)
	_expect(first == "Pushing bottom" and moved == "Pushing mid" and gone == "" and help_bot == "Help coming to bottom" and help_top == "Help coming to top",
			"A16 talk lines: [%s] [%s] [%s] [%s] [%s]" % [first, moved, gone, help_bot, help_top])


## B3: the Build and Orders cells (asked before the fleets are filled: a full fleet answers first, ui/rts/card_state.gd).
func _card_case() -> void:
	var view := hud.command_view
	var ts: TeamState = world.teams[view.team]
	var keep := ts.treasury
	ts.treasury = 0.0
	var build: Dictionary = CardState.snapshot(view.card, "build", "fighter")
	ts.treasury = keep
	var patrol: Dictionary = CardState.snapshot(view.card, "orders", "patrol")
	var tip := str(build["tip"])
	var later := str(patrol["tip"])
	_word("B.10", tip)
	_word("B.12", "%s / %s" % [patrol["sub"], later])
	_expect(str(build["state"]) == "cannot_pay" and tip.contains("team funds") and tip.contains("Short ") and not tip.contains(" ore")
			and str(patrol["sub"]) == "not in use" and later.contains("Unavailable.") and not later.contains(".."),
			"B3 cards: build %s [%s], patrol [%s] [%s]" % [build["state"], tip, patrol["sub"], later])


## B1, B2, B5, B6, B12: the top strip, the card's names, the gather-fleet words, the production list's words and the deputy tips.
func _strip_cases() -> void:
	var view := hud.command_view
	var ts: TeamState = world.teams[view.team]
	var items: Array = ts.production.items
	var keep_items: Array = items.duplicate()
	var keep_money := ts.treasury
	items.clear()
	ts.treasury = 5000.0
	view.strip.refresh()
	var ore: String = (view.strip._b["ore"] as Button).text
	var list: String = (view.strip._b["list"] as Button).text
	var tips: Array = []
	for b: Button in view.strip._b.values():
		tips.append(b.tooltip_text)
	items.append_array(keep_items)
	ts.treasury = keep_money
	view.strip.refresh()
	_word("B.1", ore)
	_word("B.4", list)
	for t: String in tips:
		_word("B.2", t)
	var clean := tips.all(func(t: String) -> bool: return not t.contains("treasury") and not t.contains("ORE") and not t.contains("LIST"))
	_expect((ore.begins_with("Team funds ") or ore.begins_with("Funds ")) and list.begins_with("Queue") and clean,
			"B1 strip: [%s] [%s], tooltips clean %s %s" % [ore, list, str(clean), str(tips)])
	_cells_case()
	_gather_case()
	_production_case()
	_deputy_case()


## B2: the card's names: Gather fleet, New ships, no "rally" and no "for ore" in any name or tip.
func _cells_case() -> void:
	var bad := []
	for key: String in CardPages.CELLS:
		var rec: Dictionary = CardPages.CELLS[key]
		var all := "%s %s" % [rec["name"], rec["tip"]]
		if all.to_lower().contains("rally") or all.contains("for ore"):
			bad.append(key)
	var gather: String = CardPages.CELLS["orders/rally_all"]["name"]
	var ships: String = CardPages.CELLS["base/rally"]["name"]
	_word("B.7", gather)
	_word("B.7", str(CardPages.CELLS["orders/rally_all"]["tip"]))
	_word("B.8", ships)
	_word("B.8", str(CardPages.CELLS["base/waypoint"]["tip"]))
	_word("B.9", str(CardPages.CELLS["orders/retreat"]["tip"]))
	_word("B.9", str(CardPages.CELLS["base/torpedo"]["tip"]))
	_expect(gather == "Gather fleet" and ships == "New ships" and bad.is_empty(), "B2 card words: [%s] [%s], old words in %s" % [gather, ships, str(bad)])


## B5: the first press of Gather fleet, without and with a waypoint.
func _gather_case() -> void:
	var ov := hud.command_view.overlay
	var ts: TeamState = world.teams[hud.command_view.team]
	var keep := [ts.waypoint, ts.waypoint_until, ts.waypoint_by_human]
	ts.waypoint = Vector2.INF
	var now := Time.get_ticks_msec()
	RtsSquadOrders.mass_disarm(ov)
	var none := RtsSquadOrders.mass_press(ov, "rally", now)
	RtsSquadOrders.mass_disarm(ov)
	ts.set_waypoint(world.nodes[0].global_position)
	var some := RtsSquadOrders.mass_press(ov, "rally", now)
	RtsSquadOrders.mass_disarm(ov)
	ts.waypoint = keep[0]
	ts.waypoint_until = keep[1]
	ts.waypoint_by_human = keep[2]
	_word("B.20", none)
	_word("B.20", some)
	_expect(none.begins_with("Gather fleet: ") and none.contains("gather at base") and some.begins_with("Gather fleet: ") and some.contains("go to the waypoint"),
			"B5 gather fleet: no waypoint [%s], with one [%s]" % [none, some])


## B6: the production list's state words, its header and its buttons' tips.
func _production_case() -> void:
	var view := hud.command_view
	var ts: TeamState = world.teams[view.team]
	var p: Production = ts.production
	var short_line := p.state_text({"held": false, "running": false, "why": "ore", "need": 350})
	var long_line := view.prod._state_text(p, {"held": false, "running": false, "why": "ore", "need": 1050})
	var items: Array = p.items
	var keep_items: Array = items.duplicate()
	var keep_money := ts.treasury
	var keep_folded := view.prod.folded
	items.clear()
	items.append({"started": false, "price": 1.0})
	ts.treasury = 5000.0
	view.prod.folded = true
	view.prod.refresh()
	var header: String = view.prod._count.text
	items.clear()
	items.append_array(keep_items)
	ts.treasury = keep_money
	view.prod.folded = keep_folded
	view.prod.refresh()
	var tips: Array = [str(CardPages.CELLS["base/cancel"]["tip"]), str(CardPages.CELLS["build/repeat"]["tip"])]
	var row := ProductionRow.new()
	row.setup()
	for c: Node in row.get_children():
		if c is Button:
			tips.append((c as Button).tooltip_text)
	row.free()
	_word("B.14", short_line)
	_word("B.14", long_line)
	_word("B.13", header)
	for t: String in tips:
		_word("B.34", t)
	var old := tips.filter(func(t: String) -> bool: return t.contains(" item") or t.contains("the list"))
	_expect(short_line == "waiting: funds (needs 350)" and long_line.contains("funds") and header == "1 order" and old.is_empty(),
			"B6 production words: [%s] [%s] [%s], old words in %s" % [short_line, long_line, header, str(old)])


## B12: the deputy's two tips say when it takes over, truly.
func _deputy_case() -> void:
	var out := {}
	DeputyToggle.cell(Deputy.new(world, world.human_team), "deputy", out)
	var cell_tip := str(out.get("tip", ""))
	var strip_tip: String = (hud.command_view.strip._b["deputy"] as Button).tooltip_text
	_word("B.6", cell_tip)
	_word("B.5", strip_tip)
	_expect(cell_tip.contains("90 seconds") and cell_tip.contains("even with help switched off") and strip_tip.contains("90 seconds") and strip_tip.contains("even with help switched off"),
			"B12 deputy tips: card [%s], strip [%s]" % [cell_tip, strip_tip])


## B4, B9: the alert feed's refusal rows: every code in words, no wider than the row, and the list's alert names.
func _alert_cases() -> void:
	var feed: AlertFeed = hud.command_view.alert_feed
	var consts: Dictionary = (load("res://scripts/ui/rts/alert_feed.gd") as Script).get_script_constant_map()
	var words: Dictionary = consts.get("REASON_WORDS", {})
	var label: Label = feed._rows[0]._text
	var font := label.get_theme_font("font")
	var size := label.get_theme_font_size("font_size")
	var room := label.size.x
	var at := Vector2i(world.nodes[0].global_position)
	var has := feed.has_method("row_text")
	var bad := []
	var bad_whole := []
	for code: String in OrderKinds.CODES:
		var a := {"kind": "order_refused", "text": "Order refused x12", "key": "order_refused|0|%s|deputy" % code, "seat": OrderKinds.DEPUTY_SEAT, "pos": at}
		var whole := feed.alert_text(a)
		var row := str(feed.call("row_text", a)) if has else ""
		var wide := font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var word := str(words.get(code, ""))
		if not has or word == "" or wide > room or not row.contains(word):
			bad.append("%s %.0f [%s]" % [code, wide, row])
		if not (whole.contains(" x12: ") and whole.contains(" (deputy)") and whole.contains(" - ")):
			bad_whole.append("%s [%s]" % [code, whole])
		if code == "place":
			_word("B.17", whole)
			_word("B.17", row)
		elif has and not row.begins_with("Refused"):
			_word("B.17", row)
	_expect(has and bad.is_empty() and bad_whole.is_empty(), "B4 refusal rows: row_text %s, room %.0f, rows %s, whole lines %s" % [str(has), room, str(bad), str(bad_whole)])
	var one := {"kind": "order_refused", "text": "Order refused", "key": "order_refused|0|money", "seat": Rules.ADMIRAL_SEAT, "pos": null}
	var single := feed.alert_text(one)
	one["text"] = "Order refused x3"
	var triple := feed.alert_text(one)
	var built: String = AlertList.KINDS["build_done"]["text"]
	var open: String = AlertList.KINDS["seat_open"]["text"]
	_word("B.17", single)
	_word("B.17", triple)
	_word("B.16", open)
	_expect(single == "Refused: Need more funds" and triple == "Refused x3: Need more funds" and built == "Build finished"
			and open == "Admiral inactive for %ds" % int(Absence.OPEN_TICKS / 60.0),
			"B9 alert words: [%s] [%s] [%s] [%s]" % [single, triple, built, open])


## B8, B10, B11, B14: the money refusal, the map tools' lines, the unavailable words and the two key rows.
func _tool_cases() -> void:
	var view := hud.command_view
	var ts: TeamState = world.teams[view.team]
	var keep := ts.treasury
	ts.treasury = 0.0
	var poor := OrderChecks.price(ts, 100.0)
	ts.treasury = keep
	_word("B.27", poor)
	_expect(poor.begins_with("Not enough team funds") and OrderKinds.reason_code(poor) == "money", "B8 money refusal: [%s] %s" % [poor, OrderKinds.reason_code(poor)])

	var ov := view.overlay
	var waypoint: String = CommandOverlay.TOOL_TEXT["waypoint"]
	var torpedo: String = CommandOverlay.TOOL_TEXT["torpedo"]
	var keep_tool := ov.tool
	ov.tool = "torpedo"
	var empty := Vector2(1.0, 1.0)
	var clear := ov.node_at(empty, true) == null
	var wrong := ov.blocker_at(empty)
	ov.tool = keep_tool
	var done: String = Hud.RESULT_OK["waypoint"]
	_word("B.21", waypoint)
	_word("B.22", torpedo)
	_word("B.22", wrong)
	_word("B.21", done)
	_expect(clear and waypoint == "Click to set the waypoint" and torpedo == "Pick your inner or inhibitor site to build a torpedo turret"
			and wrong == "Pick your inner or inhibitor site" and done == "Waypoint set.",
			"B10 map tools: [%s] [%s] [%s] [%s], clear spot %s" % [waypoint, torpedo, wrong, done, str(clear)])

	var lines := []
	for s: Array in OrderWheel.SLICES:
		lines.append_array(s[1])
	var unbuilt: String = OrderKinds.TEXT_UNBUILT
	var end: String = OrderFeedback.NOTHING_END
	var harass: String = RtsSquadOrders.TEXT_HARASS_LATER
	_word("B.19", unbuilt)
	_word("B.19", end)
	_word("B.19", harass)
	_word("B.18", " / ".join(PackedStringArray(lines)))
	_expect(unbuilt == "Unavailable" and OrderKinds.reason_code(unbuilt) == "unbuilt" and end == ": unavailable"
			and lines.has("Hold") and not lines.has("later stage") and not harass.ends_with(end),
			"B11 unavailable words: [%s] %s [%s] %s [%s]" % [unbuilt, OrderKinds.reason_code(unbuilt), end, str(lines), harass])

	var all_label := ""
	var new_label := ""
	for r: Dictionary in KeyMapData.ROWS:
		if String(r["id"]) == "order_rally_all":
			all_label = String(r["label"])
		elif String(r["id"]) == "base_rally":
			new_label = String(r["label"])
	_word("B.23", all_label)
	_word("B.23", new_label)
	_expect(all_label == "Gather fleet" and new_label == "New ships", "B14 key rows: [%s] [%s]" % [all_label, new_label])


## B7, B13: the Admiral board's title and Defense posts note, and the research and module words with the board's search.
func _board_cases() -> void:
	var board: AdmiralBoard = hud.board
	var made := board == null
	if made:
		board = (load("res://scenes/ui/admiral_board.tscn") as PackedScene).instantiate() as AdmiralBoard
		hud.add_child(board)
		board.setup(world, hud.command_view.overlay)
	board._set_tab("Build")
	board._refresh()
	var title: String = board._title.text
	var note := ""
	for t: String in _labels(board._content):
		if t.contains("defense post launches"):
			note = t
	if made:
		board.free()
	_word("B.24", title)
	_word("B.35", note)
	_expect(title.contains("team funds") and not title.contains("treasury") and note.contains(" team funds, ") and not note.contains("credits"),
			"B7 board: title [%s], note [%s]" % [title, note])

	var module := Tech.facility_blurb("fleet")
	var ping := Tech.blurb("scoutEmp")
	var ion := Tech.blurb("ionCannons")
	var lance := Tech.blurb("msIon")
	var effect: String = TechEffects.ROWS["scout_emp"]["label"]
	var st := {"cls": "", "afford": false, "queued": false, "undone": false, "search": "shields"}
	var found := ResearchBoard.shows(world.teams[0], "msIon", st)
	st["search"] = "carves"
	var stale := ResearchBoard.shows(world.teams[0], "msIon", st)
	_word("B.29", module)
	_word("B.30", ping)
	_word("B.31", effect)
	_word("B.32", ion)
	_word("B.33", lance)
	_expect(module == "No effect this match." and ping == "Scout Ping cuts enemy thrust by 65% and blocks boost for 3s within 900 units."
			and effect == "Ping cuts thrust and blocks boost" and ion == "Unlocks the Ion Frigate. Its ion beam hits shields only."
			and lance == "Mothership: adds an ion beam that strips shields. It can't damage hull." and found and not stale,
			"B13 research words: [%s] [%s] [%s] [%s] [%s], search shields %s, carves %s" % [module, ping, effect, ion, lance, str(found), str(stale)])


## B16: a place in an alert and a defense post's name carry the player's team names.
func _place_case() -> void:
	var feed: AlertFeed = hud.command_view.alert_feed
	var node: ResourceNode = null
	var side := -1
	for n: ResourceNode in world.nodes:
		var t := -1
		for i in 2:
			if n.node_name.contains(Rules.TEAM_NAMES[i]):
				t = i
		if t >= 0 and Rules.display_label(world.place_name(n.global_position)) == Rules.display_label(n.node_name):
			node = n
			side = t
			break
	var place := ""
	if node != null:
		place = feed.alert_text({"kind": "turret_lost", "text": "Turret lost", "key": "turret_lost|0", "seat": Rules.ADMIRAL_SEAT, "pos": Vector2i(node.global_position)})
	var post: Unit = world.defense_posts.site_of(world.human_team, "mid").post
	var unit := SquadOrders.unit_name(post) if post != null else ""
	_word("B.36", place)
	_word("B.36", unit)
	_expect(node != null and place.contains(" - ") and place.contains(Rules.TEAM_DISPLAY[side]) and not place.contains(Rules.TEAM_NAMES[0])
			and not place.contains(Rules.TEAM_NAMES[1]) and unit.contains(Rules.TEAM_DISPLAY[world.human_team])
			and not unit.contains(Rules.TEAM_NAMES[0]) and not unit.contains(Rules.TEAM_NAMES[1]),
			"B16 team names: place [%s], post [%s]" % [place, unit])


## B15 (control): a queued hull still says so, and a locked hull's card press still opens the research board and is refused with "Needs".
func _queue_case() -> void:
	var view := hud.command_view
	var ts: TeamState = world.teams[view.team]
	var keep := ts.treasury
	ts.treasury = 1.0e9
	var queued := FieldOrders.queue_hull(world, view, "fighter", false, false)
	var locked := ""
	for h: String in Ships.ORDER:
		if not UnlockAll.is_unlocked(ts) and not ts.ship_unlocked(h):
			locked = h
			break
	var needs := ""
	var opened := false
	if locked != "":
		CardActions.run(view.card, "build", locked)
		opened = hud.board != null and hud.board.visible and hud.board.tab == "Research"
		needs = FieldOrders.queue_hull(world, view, locked, false, false)
	ts.treasury = keep
	hud._close_others(null)
	_word("B.15", queued)
	_word("B.15", needs)
	_expect(FieldOrders.was_queued(queued) and opened and needs.begins_with("Needs "),
			"B15 control: queued [%s], locked %s opened %s [%s]" % [queued, locked, str(opened), needs])
