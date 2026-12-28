extends Node
## WHAT THIS IS: the check of what a player reads and sees around the Light Bomber and the Heavy Bomber: sight, help words,
## practice hint, class card, research details line and pilot strip, with the research and the purchase done for real.
## HOW IT WORKS: setup() runs seven groups (A research and purchase, B sight, C help, D hint, E class card, F details lines,
## G strip), then prints the count line. It parses on a game without the new names and is then red on its own FAIL lines.
## "bomberfeel_check: WORD" lines only print values; a run at the real-time cap prints a TIMEOUT line.
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --force-hud --seed=7 --test=bomberfeel_check
## WHO USES IT: main.gd loads it for --test=bomberfeel_check. It changes the human's hull, purse and seat, team research, the
## window size and the panels, so it is only for this check.

## How many checks one run must make.
const EXPECTED_CHECKS := 44
## The real-time cap (milliseconds since the start), under the check list's own limit of a run.
const CAP_MS := 570000
## The match time (seconds) group A waits for the research at most.
const RESEARCH_LIMIT := 150.0
## The Light Bomber's own research.
const LANCET := "lancetTorps"

## The running match (set by setup()).
var world: World
## The human's HUD (found once the match runs).
var hud: Hud
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## True once the run has ended.
var over := false


## main.gd calls this once, right after the World is built. Run the groups, print the verdict and quit.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _group_admirals()
	_group_sight()
	_follow_sight()
	await _group_help()
	_group_hint()
	_follow_hint()
	await _group_board()
	await _group_strip()
	if over:
		return
	over = true
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("bomberfeel_check: FAIL check count %d" % checks)
	print("bomberfeel_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("bomberfeel_check: 0 failures")
	get_tree().quit()


## End a run that has used up its real time, with no count line.
func _process(_dt: float) -> void:
	if not over and Time.get_ticks_msec() > CAP_MS:
		over = true
		print("bomberfeel_check: TIMEOUT, not a failure")
		get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("bomberfeel_check: FAIL %s" % what)


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## The amount the spend hook noted in physics frame `f` or the one before it: the call of `paid` if there is one, else the
## last one; -1.0 with no call.
func _spent_at(book: Array, f: int, paid: int) -> float:
	var out := -1.0
	for e: Array in book:
		if int(e[0]) == f or int(e[0]) == f - 1:
			if is_equal_approx(float(e[1]), float(paid)):
				return float(e[1])
			out = float(e[1])
	return out


## Group A: 7 checks, first, on the untouched match: both computer Admirals' research, then the card cases.
func _group_admirals() -> void:
	var books: Array = [[], []]
	var paid: Array = [-1, -1]
	var spent: Array = [-1.0, -1.0]
	var done_at: Array = [-1.0, -1.0]
	for t in 2:
		var book: Array = books[t]
		world.teams[t].spend_hook = func(amount: float) -> void: book.append([Engine.get_physics_frames(), amount])
	while true:
		for t in 2:
			var team: TeamState = world.teams[t]
			if paid[t] < 0:
				for it: Dictionary in team.production.items:
					if str(it["kind"]) == Production.RESEARCH and str(it["what"]) == LANCET and bool(it["running"]):
						paid[t] = int(it["paid"])
						spent[t] = _spent_at(books[t], Engine.get_physics_frames(), paid[t])
						break
			if done_at[t] < 0.0 and team.done.has(LANCET):
				done_at[t] = world.time
		if (done_at[0] >= 0.0 and done_at[1] >= 0.0) or world.time >= RESEARCH_LIMIT:
			break
		await get_tree().physics_frame
	for t in 2:
		world.teams[t].spend_hook = Callable()
		print("bomberfeel_check: WORD research team %d done at %.1f paid %d spent %.1f" % [t, done_at[t], paid[t], spent[t]])
	for t in 2:
		_expect(paid[t] == 250 and spent[t] == 250.0, "admirals: team %d pays 250 for the research in the running match: paid %d, spent %.1f" % [t, paid[t], spent[t]])
	for t in 2:
		_expect(done_at[t] >= 0.0, "admirals: team %d finishes the research: not done by %.1f s" % [t, world.time])
	var waited := 0
	while hud == null and waited < 600:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud == null:
			await get_tree().process_frame
			waited += 1
	_card_cases()


## The three card cases of group A: a pilot buys the Light Bomber, then is 180 short.
func _card_cases() -> void:
	var h := world.human
	var ts: TeamState = world.teams[h.team]
	var done_was: Dictionary = ts.done.duplicate()
	ts.done.clear()
	ts.done[LANCET] = true
	h.credits = 2000.0
	h.hull_id = ""
	h.modules.clear()
	h.state = "docked"
	hud._open_hangar()
	var hg: Hangar = hud.hangar
	hg._set_tab("Ships")
	hg._refresh()
	var c := hg._cards.get("ship:bomber_light") as CardButton
	var bought := false
	if c != null and not c.disabled:
		var before := float(h.credits)
		c.pressed.emit()
		bought = h.hull_id == "bomber_light" and is_equal_approx(before - float(h.credits), 280.0)
	_expect(bought, "card: a pilot buys the Light Bomber with only its research done: card %s, hull [%s], credits %.0f" % [str(c != null), h.hull_id, float(h.credits)])
	h.hull_id = ""
	h.credits = 100.0
	hg._refresh()
	var short := c != null and c.disabled and c.foot.text.contains("180 short")
	_expect(short, "card: at 100 credits it is greyed and says 180 short: foot [%s]" % ("no card" if c == null else c.foot.text))
	var refused := false
	if c != null:
		c.pressed.emit()
		refused = h.hull_id == "" and is_equal_approx(float(h.credits), 100.0)
	_expect(refused, "card: the shop refuses a pilot with 100 credits: hull [%s], credits %.0f" % [h.hull_id, float(h.credits)])
	ts.done.clear()
	ts.done.merge(done_was)
	hud._close_others(null)


## The lanes drawn_lanes() picks, in words; says so on a game without it.
func _drawn(sc: GDScript, count: int, sight: bool) -> String:
	for m: Dictionary in sc.get_script_method_list():
		if m["name"] == "drawn_lanes":
			return str(sc.call("drawn_lanes", count, sight))
	return "no drawn_lanes"


## Launch a ship of hull `id` for team 0, still, unturned and with its fan wide open.
func _launch(id: String) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[id]["label"]), 0, 20 + world.profiles.size(), false)
	p.hull_id = id
	world.profiles.append(p)
	var s := world.launch(p)
	if s != null:
		s.controller = null
		s.rotation = 0.0
		s.velocity = Vector2.ZERO
		s.fan_points = 0
	return s


## Move `s` to the first spot where its sight sees no enemy; false when there is none or `s` cannot make a run.
func _quiet_spot(s: Ship) -> bool:
	if s == null or s.run_mount == null:
		return false
	var cx := MapLayout.CX
	var cy := MapLayout.CY
	for cand: Vector2 in [Vector2(cx, cy - 1400.0), Vector2(cx, cy), Vector2(cx - 6000.0, cy - 1400.0), Vector2(cx + 6000.0, cy + 1400.0)]:
		s.global_position = cand
		world.registry.rebuild_hashes()
		if not FanPaint.enemy_in_fan(s):
			return true
	return false


## Put one enemy fighter minion at `at`, ask the sight of `s`, and take the minion away again.
func _sees(s: Ship, at: Vector2) -> bool:
	var e := world.spawn_minion(1, "fighter", "mid", at)
	e.global_position = at
	world.registry.rebuild_hashes()
	var seen := FanPaint.enemy_in_fan(s)
	world.combat.kill_silently(e)
	world.registry.rebuild_hashes()
	return seen


## Take the launched ship `s` off the map.
func _retire(s: Ship) -> void:
	if s == null:
		return
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false
	world.registry.rebuild_hashes()


## One sight case: a ship of hull `id`, an enemy `f` half angles off its nose and `dist` away; seen must be `want`.
func _sight_case(id: String, f: float, dist: float, want: bool, what: String) -> void:
	var s := _launch(id)
	var ok := false
	var got := "no run mount or no quiet spot"
	if _quiet_spot(s):
		var lanes := RunFan.lanes(s.run_mount, 0)
		var from: Vector2 = lanes[lanes.size() / 2][0]
		var half := RunFan.half_angle(s.run_mount.def, 0)
		var seen := _sees(s, from + Vector2.from_angle(half * f) * dist)
		ok = seen == want
		got = "seen %s" % str(seen)
	_expect(ok, "%s: %s" % [what, got])
	_retire(s)


## Group B: 5 checks. Which lanes are drawn, and where the sight sees.
func _group_sight() -> void:
	var sc: GDScript = load("res://scripts/entities/fan_paint.gd")
	var one := _drawn(sc, 1, true)
	_expect(one == str([0]), "sight: one lane is drawn: %s" % one)
	var three := _drawn(sc, 3, true)
	var five := _drawn(sc, 5, true)
	var run := _drawn(sc, 5, false)
	# A statement counts only as a whole line of its own: a comment or the function's own line never matches.
	var src := FileAccess.get_file_as_string("res://scripts/entities/fan_paint.gd")
	var code := Array(src.split("\n")).map(func(line: String) -> String: return line.strip_edges())
	# The lanes are walked by index and each one asked; the older loop over the list of drawn lanes is the same choice.
	var loop := code.has("if not draws_lane(lane_list.size(), k, sight):") or code.has("for k: int in drawn_lanes(lane_list.size(), sight):")
	var faint := code.has("var is_middle := k == middle and not sight")
	var edges := three == str([0, 2]) and five == str([0, 1, 3, 4]) and run == str([0, 1, 2, 3, 4])
	_expect(edges and loop and faint, "sight: three and five lanes keep their edges and draw_lines uses the choice: three %s, five %s, running %s, loop %s, faint %s" % [three, five, run, str(loop), str(faint)])
	var old_fog: bool = Game.fog_off
	Game.fog_off = true
	var heavy := _launch("bomber_heavy")
	var ok := false
	var got := "no run mount or no quiet spot"
	if _quiet_spot(heavy):
		var lanes := RunFan.lanes(heavy.run_mount, 0)
		var from: Vector2 = lanes[lanes.size() / 2][0]
		var half := RunFan.half_angle(heavy.run_mount.def, 0)
		var rest := _sees(heavy, from + Vector2.from_angle(half * 1.5) * 1100.0)
		heavy.velocity = Vector2(0.0, 300.0)
		lanes = RunFan.lanes(heavy.run_mount, 0)
		from = lanes[lanes.size() / 2][0]
		var edge: Vector2 = (lanes[lanes.size() - 1][1] as Vector2).normalized()
		var inside := _sees(heavy, from + edge.rotated(-0.05) * 1100.0)
		var outside := _sees(heavy, from + edge.rotated(0.13) * 1100.0)
		heavy.velocity = Vector2.ZERO
		ok = rest and inside and not outside
		got = "at rest %s, inside the turned edge %s, outside it %s" % [str(rest), str(inside), str(outside)]
	_expect(ok, "sight: the heavy's sight runs to its true outer lanes: %s" % got)
	_retire(heavy)
	_sight_case("bomber", 1.5, 600.0, false, "sight: the bomber's sight is as it was")
	_sight_case("bomber_light", 0.7, 600.0, true, "sight: the light bomber's sight shows inside its spread")
	Game.fog_off = old_fog


## THE LABEL MEASURE: "" when every shown label of `root` (itself and every node under it) holds its words whole, else what
## failed first.
func _label_problem(root: Node) -> String:
	var nodes: Array = [root]
	nodes.append_array(root.find_children("*", "", true, false))
	var seen := 0
	for n: Node in nodes:
		var label := n as Label
		var rich := n as RichTextLabel
		if label == null and rich == null:
			continue
		var c := n as Control
		var words: String = label.text if label != null else rich.text
		if words == "" or not c.is_visible_in_tree():
			continue
		seen += 1
		var need: float = label.get_minimum_size().y if label != null else float(rich.get_content_height())
		if need > c.size.y + 0.5:
			return "[%s] needs %.1f px of height and has %.1f" % [words.left(40), need, c.size.y]
		var rect := c.get_global_rect()
		var box := get_tree().root.get_visible_rect()
		var p := c.get_parent()
		while p != null:
			if p is ScrollContainer:
				box = (p as ScrollContainer).get_global_rect()
				break
			p = p.get_parent()
		if rect.position.x < box.position.x - 0.5 or rect.end.x > box.end.x + 0.5:
			return "[%s] spans %.1f to %.1f, outside %.1f to %.1f" % [words.left(40), rect.position.x, rect.end.x, box.position.x, box.end.x]
	return "" if seen > 0 else "no label measured"


## G1 to G4: the heavy's outer lane while it drifts, the end of its middle lane, and a mothership's whole keel.
func _follow_sight() -> void:
	var old_fog: bool = Game.fog_off
	Game.fog_off = true
	var s := _launch("bomber_heavy")
	var quiet := _quiet_spot(s)
	var drifting := false
	var beyond := true
	var keel := false
	var turned := true
	if quiet:
		s.velocity = Vector2(0.0, 200.0)
		var lanes := RunFan.lanes(s.run_mount, 0)
		var outer: Array = lanes[lanes.size() - 1]
		drifting = _sees(s, (outer[0] as Vector2) + (outer[1] as Vector2) * 2.5)
		s.velocity = Vector2.ZERO
		lanes = RunFan.lanes(s.run_mount, 0)
		var mid: Array = lanes[lanes.size() / 2]
		var from: Vector2 = mid[0]
		var reach := (mid[1] as Vector2).length() * float(s.run_mount.def["life"]) * s.range_mult
		var probe := world.spawn_minion(1, "fighter", "mid", from)
		var r := probe.hit_radius()
		world.combat.kill_silently(probe)
		beyond = _sees(s, from + Vector2(reach + r + 10.0, 0.0))
		s.fan_points = 360
		var muzzle: Vector2 = RunFan.lanes(s.run_mount, 360)[lanes.size() / 2][0]
		for ms: Mothership in world.motherships:
			if ms == null or ms.team == s.team:
				continue
			var was_at := ms.position
			var was_rot := ms.rotation
			ms.position = muzzle + Vector2(0.0, 300.0)
			ms.rotation = 0.0
			world.registry.rebuild_hashes()
			keel = FanPaint.enemy_in_fan(s)
			ms.position = muzzle + Vector2(0.0, 300.0 + ms.half_len)
			ms.rotation = PI / 2.0
			world.registry.rebuild_hashes()
			turned = FanPaint.enemy_in_fan(s)
			ms.position = was_at
			ms.rotation = was_rot
			world.registry.rebuild_hashes()
	_expect(drifting, "G1 sight: a drifting heavy sees a ship on its outermost lane: seen %s" % str(drifting))
	_expect(quiet and not beyond, "G2 sight: at rest a target beyond the middle line's end is not seen: seen %s" % str(beyond))
	_expect(keel, "G3 sight: a mothership whose keel crosses an outer lane is seen: seen %s" % str(keel))
	_expect(quiet and not turned, "G4 sight: the same mothership turned out of the fan is not seen: seen %s" % str(turned))
	_retire(s)
	Game.fog_off = old_fog


## The "Bomber runs" paragraph as the help shows it (parts of it are made from data); the help is closed again.
func _shown_shooting() -> String:
	var out := ""
	hud._close_others(null)
	hud._toggle_help()
	await _frames(6)
	if hud.help != null and hud.help.visible:
		hud.help._show("Flying")
		await _frames(3)
		for n: Node in hud.help.find_children("*", "Label", true, false):
			if (n as Label).text.begins_with("Fly straight"):
				out = (n as Label).text
		hud._toggle_help()
	await _frames(3)
	return out


## G6 and G7: the bombers' numbers follow the gun table (a changed copy of it here: the table itself is a constant), and
## the paragraph the help shows, `shown`, is the one page_entries() gives.
func _follow_help(shown: String) -> void:
	var raw := ""
	for row: Array in HelpPanel.PAGES["Flying"]:
		if row[0] == "Bomber runs":
			raw = str(row[1])
	var guns: Dictionary = Weapons.WEAPONS.duplicate(true)
	guns["torpedo"]["windup"] = 1.7
	guns["torpedo"]["arm"] = 250.0
	guns["heavy_salvo"]["lanes"] = 7
	guns["lancet"]["ready"] = 1.3
	var built := "no bomber_numbers"
	var sc: GDScript = load("res://scripts/ui/help_panel.gd")
	for m: Dictionary in sc.get_script_method_list():
		if m["name"] == "bomber_numbers":
			built = str(sc.call("bomber_numbers", raw, guns))
	var follows := built.contains("Heavy Bombers 7 torpedoes") and built.contains("arm after 250 units")
	_expect(follows, "G6 help: the bombers' numbers follow the gun table: [%s]" % built)
	var want := ""
	for row: Array in HelpPanel.page_entries("Flying"):
		if row[0] == "Bomber runs":
			want = str(row[1])
	_expect(shown != "" and shown == want, "G7 help: the shown paragraph is the page's: [%s]" % shown)


## G5: a Lance Fighter's trial, then a Light Bomber launched with no tick (a paused practice match): no old line.
func _follow_hint() -> void:
	var h := world.human
	var tr := PracticeTrials.new(world)
	h.hull_id = "lance"
	h.state = "docked"
	world.launch(h)
	tr.tick()
	_dock(h)
	h.hull_id = "bomber_light"
	h.state = "docked"
	world.launch(h)
	var first := PracticeStatus.text_line(tr)
	var second := PracticeStatus.score_line(tr)
	_expect(first == "This ship has no trial" and second == "", "G5 hint: a launch while paused shows no line of the old trial: [%s] [%s]" % [first, second])
	_dock(h)


## Group C: 4 checks, then G6 and G7. The "Bomber runs" paragraph of the help's Flying page, as shown.
func _group_help() -> void:
	var entry: String = await _shown_shooting()
	_follow_help(entry)
	_expect(entry.contains("Light Bombers") and entry.contains("Heavy Bombers"), "help: the bomber entry names all three bombers: [%s]" % entry)
	var missing: Array[String] = []
	for id: String in ["bomber_light", "bomber", "bomber_heavy"]:
		for m: Dictionary in Ships.HULLS[id]["mounts"]:
			var def: Dictionary = Weapons.get_def(str(m["w"]))
			if not def.has("windup"):
				continue
			var lanes := int(def.get("lanes", 3))
			var want := "%ss %s%d %s" % [Ships.HULLS[id]["label"], "fire " if id == "bomber_light" else "", lanes, "torpedo" if lanes == 1 else "torpedoes"]
			if not entry.contains(want):
				missing.append(want)
	_expect(missing.is_empty(), "help: each gun's count is the data's: missing %s" % str(missing))
	var count := entry.split(" ", false).size()
	_expect(count <= 80, "help: the short paragraph stays short: %d words" % count)
	hud._close_others(null)
	hud._toggle_help()
	await _frames(6)
	var problem := "the help did not open"
	if hud.help != null and hud.help.visible:
		hud.help._show("Flying")
		await _frames(3)
		problem = _label_problem(hud.help)
	_expect(problem == "", "help: the Flying page's words are not cut: %s" % problem)
	if hud.help != null and hud.help.visible:
		hud._toggle_help()
	await _frames(3)


## Group D: 3 checks. The words of the practice line before a launch, in a Light Bomber and in a Lance Fighter.
func _group_hint() -> void:
	var h := world.human
	var tr := PracticeTrials.new(world)
	var first := PracticeStatus.text_line(tr)
	_expect(first.begins_with("Launch"), "hint: before a launch it says to launch: [%s]" % first)
	h.hull_id = "bomber_light"
	h.state = "docked"
	world.launch(h)
	tr.tick()
	var light := PracticeStatus.text_line(tr)
	_expect(light == "This ship has no trial", "hint: a light bomber in flight has no trial: [%s]" % light)
	_dock(h)
	h.hull_id = "lance"
	h.state = "docked"
	world.launch(h)
	tr.tick()
	var lance := PracticeStatus.text_line(tr)
	_expect(lance.begins_with("Trial: "), "hint: a lance launch gives its trial: [%s]" % lance)
	_dock(h)


## Dock the human's ship, if it flies.
func _dock(h: PilotProfile) -> void:
	if h.ship != null and is_instance_valid(h.ship):
		world.try_dock(h.ship, true)


## Groups E (3 checks) and F (8 checks), on the Admiral board's Research tab.
func _group_board() -> void:
	var small := TechEffects.tier_label("small")
	_expect(small.contains("Light Bomber") and small.contains("Heavy Bomber"), "class card: strike craft name both new ships: [%s]" % small)
	var wrong: Array[String] = []
	for tier: String in ["medium", "large", "capital"]:
		var names: Array[String] = []
		for id: String in Ships.ORDER:
			if Ships.size_of(id) == Tech.TIERS.find(tier):
				names.append(str(Ships.HULLS[id]["label"]))
		if TechEffects.tier_label(tier) != ", ".join(names):
			wrong.append("%s [%s]" % [tier, TechEffects.tier_label(tier)])
	var opened: Array = world.teams[0].unlocked_ships()
	var same := wrong.is_empty() and not opened.has("bomber_light") and not opened.has("bomber_heavy")
	_expect(same, "class card: other classes and the computer list are as before: %s, unlocked %s" % [str(wrong), str(opened)])
	hud._toggle_board()
	var shown := hud.board != null and hud.board.visible
	if shown:
		hud.board._set_tab("Research")
	await _frames(6)
	var card: StatCard = null
	if shown:
		card = hud.board._cards.get("class:small") as StatCard
	var ok := false
	var got := "no board or no card"
	if card != null:
		var problem := _label_problem(card.head)
		ok = card.head.text == TechEffects.tier_label("small") and problem == ""
		got = "head [%s] %s" % [card.head.text, problem]
		print("bomberfeel_check: WORD class card head %d lines width %.0f" % [card.head.get_line_count(), card.head.size.x])
	_expect(ok, "class card: the strike craft heading is not cut: %s" % got)
	_tip_cases()
	var bad := ""
	var seen := 0
	var most := 0
	var most_id := ""
	if shown:
		for id: String in Tech.ORDER:
			var tech := hud.board._cards.get("tech:" + id) as CardButton
			if tech == null:
				continue
			seen += 1
			tech.mouse_entered.emit()
			await _frames(2)
			var detail: Label = hud.board._detail
			var problem := _label_problem(detail)
			if problem == "" and detail.text != str(tech.get_meta("tip")):
				problem = "the details line is not the card's"
			if problem != "" and bad == "":
				bad = "%s: %s" % [id, problem]
			if detail.get_line_count() > most:
				most = detail.get_line_count()
				most_id = id
		print("bomberfeel_check: WORD longest tip %s %d lines" % [most_id, most])
	if seen == 0:
		bad = "no tech card on the board"
	_expect(bad == "", "tip: no details line is cut on the board: %s" % bad)
	if shown:
		hud._toggle_board()
	await _frames(3)


## The seven checks of the details lines' words, on team 0 with its research set by hand and put back.
func _tip_cases() -> void:
	var ts: TeamState = world.teams[0]
	var done_was: Dictionary = ts.done.duplicate()
	ts.done.clear()
	var lancet := AdmiralBoardResearch._tip(ts, LANCET)
	var sights := AdmiralBoardResearch._tip(ts, "improvedBombs")
	var fusion := AdmiralBoardResearch._tip(ts, "fusionBombs")
	_expect(lancet.count("Unlocks") == 1, "tip: Strike Torpedoes says the unlock once: [%s]" % lancet)
	_expect(lancet.contains("in the hangar"), "tip: Strike Torpedoes says the hangar: [%s]" % lancet)
	_expect(sights.count("Unlocks") == 1, "tip: Steady Sights says the unlock once: [%s]" % sights)
	_expect(sights.contains("in the hangar"), "tip: Steady Sights says the hangar: [%s]" % sights)
	_expect(fusion.count("Unlocks") == 1, "tip: Fusion Bombs says the unlock once: [%s]" % fusion)
	_expect(not fusion.contains("in the hangar"), "tip: Fusion Bombs does not say the hangar: [%s]" % fusion)
	ts.done[LANCET] = true
	var finished := AdmiralBoardResearch._tip(ts, LANCET)
	_expect(finished.contains("Done") and not finished.ends_with(" · "), "tip: a done tip says Done and ends on words: [%s]" % finished)
	ts.done.clear()
	ts.done.merge(done_was)


## Group G: 7 checks. The strip at 1280x720, at 1920x720 with the longest words, and the pause card at 1280x720.
func _group_strip() -> void:
	hud._close_others(null)
	var strip: PilotStrip = hud.pilot_strip
	get_tree().root.size = Vector2i(1280, 720)
	await _frames(12)
	await _strip_cases(strip, false)
	get_tree().root.size = Vector2i(1920, 720)
	await _frames(12)
	strip.set_process(false)
	await _longest_words(strip)
	await _strip_cases(strip, true)
	strip.set_process(true)
	get_tree().root.size = Vector2i(1280, 720)
	await _frames(12)
	await _pause_case(strip)


## Put the longest words the strip can get on it and place it (its own process is off).
func _longest_words(strip: PilotStrip) -> void:
	var prod: Production = world.teams[0].production
	var items: Array = []
	for id: String in Ships.HULLS:
		items.append({"kind": Production.SHIP, "what": id, "count": 3, "refit": true})
	for fid: String in Tech.FACILITIES:
		items.append({"kind": Production.MODULE, "what": fid})
	var building := ""
	for it: Dictionary in items:
		var words := str(prod.label(it))
		if words.length() > building.length():
			building = words
	var research := ""
	for tid: String in Tech.TECHS:
		var words := str(Tech.TECHS[tid]["label"])
		if words.length() > research.length():
			research = words
	strip.text = "%s | %s | 99/99" % [building, research]
	if strip.has_method("_place"): strip.call("_place")
	await _frames(3)


## Which of the top bar, the "me" panel and the kill feed the strip lies on ("" for none); a hidden one is skipped.
func _covers(strip: Control) -> String:
	var out: Array[String] = []
	for pair: Array in [[hud.top_bar, "top bar"], [hud.me_panel, "me panel"], [hud.feed, "feed"]]:
		var c: Control = pair[0]
		if c.is_visible_in_tree() and strip.get_global_rect().intersects(c.get_global_rect()):
			out.append("%s %s" % [pair[1], str(c.get_global_rect())])
	return "" if out.is_empty() else "strip %s on %s" % [str(strip.get_global_rect()), ", ".join(out)]


## The three cases of one window width: the plain view, the bar at its lowest, the hangar.
func _strip_cases(strip: PilotStrip, wide: bool) -> void:
	var size_name := "1920" if wide else "1280"
	var wave: Control = hud.top_bar.get_node("Row/Middle/Wave")
	var diff: Control = hud.top_bar.get_node("Row/Middle/DiffTag")
	var vr := get_tree().root.get_visible_rect()
	var why := ""
	if not strip.visible:
		why = "the strip is hidden"
	elif not (wave.visible and diff.visible):
		why = "wave line shown %s, difficulty word shown %s" % [str(wave.visible), str(diff.visible)]
	elif wide and vr.size.x <= 1280.5:
		why = "the window lays out %.0f wide" % vr.size.x
	else:
		why = _covers(strip)
		var r := strip.get_global_rect()
		if why == "" and wide and (r.position.x < 0.0 or r.end.x > vr.size.x):
			why = "strip %s leaves the window's width %.0f" % [str(r), vr.size.x]
	var tall := hud.top_bar.get_global_rect().size.y
	_expect(why == "", "strip %s: clear of the top bar, me panel and feed: %s" % [size_name, why])
	hud.set_process(false)
	wave.visible = false
	diff.visible = false
	await _frames(6)
	hud.layout.apply()
	if wide and strip.has_method("_place"): strip.call("_place")
	await _frames(6)
	var bar := hud.top_bar.get_global_rect()
	var gap := strip.get_global_rect().position.y - bar.end.y
	why = ""
	if not strip.visible:
		why = "the strip is hidden"
	elif bar.size.y >= tall:
		why = "the bar is %.1f tall, not less than %.1f" % [bar.size.y, tall]
	else:
		why = _covers(strip)
		if why == "" and (gap < 0.0 or gap > 4.0):
			why = "the strip starts %.1f px under the bar's end" % gap
	_expect(why == "", "strip %s: clear with the wave line and difficulty word hidden: %s" % [size_name, why])
	wave.visible = true
	diff.visible = true
	hud.set_process(true)
	if wide and strip.has_method("_place"): strip.call("_place")
	await _frames(6)
	world.human.state = "docked"
	hud._open_hangar()
	await _frames(6)
	# With the HUD's process off, only the strip's own call can move the hangar.
	hud.set_process(false)
	strip.set_process(false)
	strip.visible = false
	hud.layout.apply()
	await _frames(2)
	strip.set_process(true)
	await _frames(2)
	why = ""
	if not strip.visible:
		why = "the strip is hidden"
	elif hud.hangar == null or not hud.hangar.visible:
		why = "the hangar is hidden"
	elif strip.get_global_rect().intersects(hud.hangar.get_global_rect()):
		why = "strip %s on hangar %s" % [str(strip.get_global_rect()), str(hud.hangar.get_global_rect())]
	_expect(why == "", "strip %s: the hangar is clear of it on the first frame the strip shows: %s" % [size_name, why])
	var hangar_rect := "none" if hud.hangar == null else str(hud.hangar.get_global_rect())
	print("bomberfeel_check: WORD rects %sx720 strip %s bar %s hangar %s window %.0f" % [size_name, str(strip.get_global_rect()), str(hud.top_bar.get_global_rect()), hangar_rect, get_tree().root.get_visible_rect().size.x])
	if wide:
		strip.set_process(false)
		await _longest_words(strip)
	hud.set_process(true)
	hud._close_others(null)
	await _frames(3)


## The pause card of a flying pilot has the room it has without the strip.
func _pause_case(strip: PilotStrip) -> void:
	hud._close_others(null)
	var h := world.human
	h.hull_id = "fighter"
	h.state = "docked"
	world.launch(h)
	await _frames(6)
	var ok := false
	var got := "the strip is hidden"
	if strip.visible:
		hud._toggle_pause_menu()
		await _frames(6)
		hud.layout.apply()
		await _frames(2)
		var pm: Control = hud.pause_menu
		var want: float = hud.top_bar.offset_top + hud.top_bar.get_combined_minimum_size().y + 8.0
		var top: float = pm._center.offset_top
		var bottom: float = pm._center.offset_bottom
		var room_h: float = get_viewport().get_visible_rect().size.y - top + bottom
		var card_h: float = pm._card.get_combined_minimum_size().y
		strip.set_process(false)
		strip.visible = false
		hud.layout.apply()
		await _frames(2)
		var top_without: float = pm._center.offset_top
		var bottom_without: float = pm._center.offset_bottom
		strip.set_process(true)
		ok = absf(top - want) <= 0.5 and absf(top_without - top) <= 0.5 and absf(bottom_without - bottom) <= 0.5
		got = "top %.1f (want %.1f, without the strip %.1f), bottom %.1f (without %.1f)" % [top, want, top_without, bottom, bottom_without]
		print("bomberfeel_check: WORD pause room top %.1f bottom %.1f bar end %.1f card %.0f room %.0f" % [top, bottom, hud.top_bar.get_global_rect().end.y, card_h, room_h])
		for down: bool in [true, false]:
			var ev := InputEventKey.new()
			ev.physical_keycode = KEY_ESCAPE
			ev.keycode = KEY_ESCAPE
			ev.pressed = down
			get_viewport().push_input(ev)
		await _frames(2)
	_expect(ok, "pause card: a flying pilot's card has the room it has without the strip: %s" % got)
	_dock(h)
