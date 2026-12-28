extends Node
## WHAT THIS IS: the check of the warnings, of what a side's screen knows about the enemy and of the lone human's surrender vote.
## Cases w, s, t, b and v run in the pilot's seat (25), cases a, m, g, x and f in the Admiral's (26).
## HOW IT WORKS: it waits for the HUD, then runs the cases of its seat once. New members and functions are looked up by name, so it
## also runs (and says FAIL) on a game without them. Cases that need a still match pause the tree; no visible_mask is set and read
## across a frame. The last v cases run without a frame between them, because a passed vote ends the run at the end of that frame.
## HOW TO RUN IT, once for each seat: godot --headless --path remake --fixed-fps 60 -- --auto --force-hud --seed=7
##   --test=uifix2a_check, with --role=pilot, or with --role=admiral --bot=input --no-pilots --no-admiral-ai.
## OUTPUT: "REACHED <group>" and "FAIL <id> <what>" lines, last "uifix2a_check: N checks, K failures". main.gd loads it.

## How many cases each seat makes.
const EXPECTED_PILOT := 25
const EXPECTED_ADMIRAL := 26
## The words the alert's x shows.
const HIDE_WORDS := "Hide this one. The next one shows after a short break."
## The words a lone human's prompt says with no answer.
const LONE_WORDS := "Your No fails the vote."

## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## The HUD's torpedo ring and turn cues.
var ring: ShipRing
var cues: TurnCues
## How many cases were made, and how many failed.
var checks := 0
var fails := 0
## Frames seen so far, the real time the check began and whether the cases have started.
var _seen := 0
var _began := 0
var _started := false
## The cues heard by name since the last _listen().
var _heard := {}
## The torpedo slots this check made.
var _slots: Array = []


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	get_tree().root.size = Vector2i(1280, 720)
	_began = Time.get_ticks_msec()
	if world.human_role == "admiral" and world.human != null:
		world.teams[world.human_team].facilities["frigate"] = true
		world.human.credits = 6000.0
		var err := world.human.buy_hull("fighter", world.teams[world.human_team])
		if err != "":
			print("uifix2a_check: FAIL setup the Admiral could not buy a Fighter: " + err)


## Wait for the HUD (and, for the Admiral, its command view) and 10 frames, then run the cases.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() - _began > 300000:
		print("uifix2a_check: FAIL timeout")
		get_tree().quit()
		return
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or hud == null or world.camera == null:
		return
	if world.human_role == "admiral" and hud.command_view == null:
		return
	if world.human_role != "admiral" and (world.human == null or world.human.ship == null or not world.human.ship.alive or world.human.state != "flying"):
		return
	_seen += 1
	if _seen < 10:
		return
	_started = true
	_run()


## Find the ring and the cues, run the seat's cases, print the count and quit.
func _run() -> void:
	for c in hud.get_children():
		if c is ShipRing:
			ring = c
		elif c is TurnCues:
			cues = c
	Events.cue.connect(_on_cue)
	var was_preset := Game.ring_preset
	var was_card := Game.card_preset
	var was_off := Game.ring_parts_off
	Game.ring_preset = ShipRingParts.PRESET_FULL
	Game.card_preset = 0
	Game.ring_parts_off = PackedStringArray()
	var want := EXPECTED_ADMIRAL if world.human_role == "admiral" else EXPECTED_PILOT
	print("uifix2a_check: seat %s" % world.human_role)
	if world.human_role == "admiral":
		await _admiral()
		_finish(want, was_preset, was_card, was_off)
	else:
		await _pilot(want, was_preset, was_card, was_off)


## Put the settings back, print the count line and quit.
func _finish(want: int, was_preset: int, was_card: int, was_off: PackedStringArray) -> void:
	Game.ring_preset = was_preset
	Game.card_preset = was_card
	Game.ring_parts_off = was_off
	if checks != want:
		fails += 1
		print("uifix2a_check: FAIL count: %d cases ran, %d wanted" % [checks, want])
	print("uifix2a_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


# --- small helpers ---------------------------------------------------------------------------------------

## Count one case; print a FAIL line when `ok` is false.
func _expect(ok: bool, id: String, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("uifix2a_check: FAIL %s %s" % [id, what])


## One group's line of numbers from the match.
func _reached(group: String, numbers: String) -> void:
	print("uifix2a_check REACHED %s: %s" % [group, numbers])


## Does `script` have a function named `fn`?
func _has(script: Script, fn: String) -> bool:
	return script.get_script_method_list().any(func(m: Dictionary) -> bool: return str(m["name"]) == fn)


## Wait `n` frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Count the cues of the game.
func _on_cue(cue_name: String, _pos: Vector2) -> void:
	_heard[cue_name] = int(_heard.get(cue_name, 0)) + 1


## Start counting cues again.
func _listen() -> void:
	_heard.clear()


## How many times the cue `cue_name` was heard since _listen().
func _count_of(cue_name: String) -> int:
	return int(_heard.get(cue_name, 0))


## A live unit of the team other than the human's, or null.
func _enemy_unit() -> Unit:
	var other := Rules.enemy_of(world.human_team)
	for i in world.units.size():
		var o: Variant = world.units[i]
		if o != null and is_instance_valid(o) and (o as Unit).alive and (o as Unit).team == other:
			return o as Unit
	return null


## A direction from `at` with no rock out to 1500 units and the team's sight at 800 and 1500 units.
func _lane(at: Vector2) -> Vector2:
	for ang: float in [0.0, 90.0, 180.0, 270.0, 45.0, 135.0, 225.0, 315.0]:
		var d := Vector2.from_angle(deg_to_rad(ang))
		if world.asteroids.segment_hit(at + d * 1500.0, at, 8.0).is_empty() and world.vision.is_visible(world.human_team, at + d * 1500.0) and world.vision.is_visible(world.human_team, at + d * 800.0):
			return d
	return Vector2.ZERO


## Make a torpedo `dist` units from ship `s` along `dir`, flying at it at `speed`.
func _torp(s: Ship, dir: Vector2, dist: float, speed: float) -> void:
	var at := CameraRig.pos(s) + dir * dist
	_slots.append(world.projectiles.spawn(at, -dir * speed, maxf(5.0, dist / speed + 2.0), 10.0, Rules.W_TORP, {"radius": 5.0, "arm": 0.0}, _enemy_unit(), null))


## Take the check's torpedoes away again.
func _kill_all() -> void:
	var proj := world.projectiles
	for slot: int in _slots:
		if proj.live[slot] == 1:
			proj._kill(slot)
		var at := proj.active.find(slot)
		while at >= 0:
			proj.active.remove_at(at)
			at = proj.active.find(slot)
	_slots.clear()


## Launch a second ship of hull `hid` for `team`, with nobody flying it.
func _second(hid: String, team: int) -> Ship:
	var p := PilotProfile.new(str(Ships.HULLS[hid]["label"]), team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	if s == null:
		return null
	s.controller = null
	s.velocity = Vector2.ZERO
	s.fill_energy()
	world.registry.rebuild_hashes()
	return s


## Put a second ship away and take its pilot off the list.
func _retire(s: Ship) -> void:
	s.global_position = Vector2(-5000.0, -5000.0)
	s.alive = false
	world.profiles.erase(s.profile)
	world.registry.rebuild_hashes()


## Start the torpedo run of Bomber `s`: the fire button down for one look at the buttons.
func _start_run(s: Ship) -> void:
	s.fan_points = int(s.run_mount.def.get("fan_points", 360))
	s.controls.fire = true
	s._requests()


# --- the pilot's seat ------------------------------------------------------------------------------------

## Cases w, s, t, b, then v6 to v9 and v1 to v5.
func _pilot(want: int, was_preset: int, was_card: int, was_off: PackedStringArray) -> void:
	var ship: Ship = world.human.ship
	await _frames(3)
	get_tree().paused = true
	await _frames(3)
	await _w_cases(ship)
	_s_cases(ship)
	await _t_cases(ship)
	_b_cases(ship)
	await _vote_cases(want, was_preset, was_card, was_off)


## Take the torpedoes away, wait, and give back the ring's drawing count; cues are counted from here.
func _quiet() -> int:
	_kill_all()
	Game.ring_parts_off = PackedStringArray()
	await _frames(3)
	_listen()
	return ring.drawn


## w1 to w4: the torpedo warning with its parts switched off and on.
func _w_cases(ship: Ship) -> void:
	var dir := _lane(CameraRig.pos(ship))
	var hr := ship.hit_radius()
	var base: int = await _quiet()
	Game.ring_parts_off = PackedStringArray(["warning_marks"])
	_torp(ship, dir, hr + 200.0, 400.0)
	await _frames(3)
	_expect(_count_of("torp_warn") == 1 and ring.marks.size() == 1 and ring.drawn == base + 1, "w1", "warning off: one beep, one mark, the number only (cues %d, marks %d, drawn %d, base %d)" % [_count_of("torp_warn"), ring.marks.size(), ring.drawn, base])
	base = await _quiet()
	Game.ring_parts_off = PackedStringArray(["impact_number"])
	_torp(ship, dir, hr + 760.0, 400.0)
	await _frames(3)
	_expect(ring.drawn == base + 1, "w2", "number off: the arrowhead only (drawn %d, base %d)" % [ring.drawn, base])
	base = await _quiet()
	_torp(ship, dir, 1400.0, 300.0)
	await _frames(3)
	_expect(ring.drawn == base + 1, "w3", "more than 3 s out: the arrowhead and no number (drawn %d, base %d)" % [ring.drawn, base])
	var far_drawn := ring.drawn - base
	base = await _quiet()
	_torp(ship, dir, 800.0, 400.0)
	await _frames(3)
	_expect(ring.drawn == base + 2, "w4", "about 2 s out: the arrowhead and the number (drawn %d, base %d)" % [ring.drawn, base])
	_reached("w", "lane %s, hit radius %.1f, ring base %d, far torpedo adds %d, near adds %d" % [dir != Vector2.ZERO, hr, base, far_drawn, ring.drawn - base])
	_kill_all()
	await _frames(3)


## s1 and s2: the refill wait's share and the grey of the growing arc.
func _s_cases(ship: Ship) -> void:
	var sh := ship.shields
	var was_bonus := ship.shield_delay_bonus
	var was_since := sh.since_hit
	ship.shield_delay_bonus = 3.0
	sh.since_hit = sh.delay
	var share: float = -1.0
	if ring.has_method("refill_share"):
		share = float(ring.call("refill_share", ship))
	_expect(is_equal_approx(share, sh.delay / (sh.delay + 3.0)), "s1", "the refill share counts the delay bonus (%.3f, delay %.2f)" % [share, sh.delay])
	ship.shield_delay_bonus = was_bonus
	sh.since_hit = was_since
	var consts: Dictionary = (ring.get_script() as Script).get_script_constant_map()
	_expect(consts.has("REGROW_COL") and consts["REGROW_COL"] == Palette.MIST, "s2", "the growing arc is grey")
	_reached("s", "delay %.2f s, regen %.2f, share read %.3f" % [sh.delay, sh.regen, share])


## Is `aim` a vector within 0.05 rad of angle `want`?
func _aims(aim: Variant, want: float) -> bool:
	return aim is Vector2 and absf(angle_difference((aim as Vector2).angle(), want)) < 0.05


## t1 to t4: the tick and the arc aim where the hull turns.
func _t_cases(ship: Ship) -> void:
	var was_mouse: Variant = world.test_mouse
	var was_vel := ship.velocity
	var was_face := ship.controls.face_point
	ship.velocity = Vector2.from_angle(CameraRig.rot(ship)) * 200.0
	ship.controls.face_point = CameraRig.pos(ship) + Vector2(0.0, 600.0)
	world.test_mouse = CameraRig.pos(ship) + Vector2(600.0, 0.0)
	cues.queue_redraw()
	await _frames(2)
	var aim: Variant = cues.get("aim_now")
	_expect(_aims(aim, PI * 0.5), "t1", "the cues follow the hull's point, not the pointer (%s)" % str(aim))
	ship.controls.face_point = CameraRig.pos(ship) + Vector2(600.0, 0.0)
	world.test_mouse = CameraRig.pos(ship) + Vector2(0.0, 600.0)
	cues.queue_redraw()
	await _frames(2)
	aim = cues.get("aim_now")
	_expect(_aims(aim, 0.0), "t2", "the cues follow the hull's point to the side (%s)" % str(aim))
	var hud_speed := ship.velocity.length()
	world.test_mouse = was_mouse
	ship.velocity = was_vel
	ship.controls.face_point = was_face
	var was_human := world.human
	var other := Rules.enemy_of(was_human.team)
	var bomber := _second("bomber", other)
	bomber.rotation = 0.0
	bomber.velocity = Vector2(200.0, 0.0)
	bomber.controls.face_point = bomber.global_position + Vector2.from_angle(CameraRig.rot(bomber) + PI * 0.5) * 600.0
	_start_run(bomber)
	world.human = bomber.profile
	var own := TurnCues.new()
	own.world = world
	own._process(0.0)
	aim = own.get("aim_now")
	var on_run := bomber.run_on()
	_expect(on_run and _aims(aim, CameraRig.rot(bomber)) and absf((aim as Vector2).length() - 600.0) < 1.0, "t3", "a torpedo run aims along the nose (run %s, %s)" % [on_run, str(aim)])
	own.free()
	world.human = was_human
	_retire(bomber)
	var line := _second("destroyer", other)
	line.rotation = 0.0
	line.velocity = Vector2(200.0, 0.0)
	line.kick_keys = true
	line.controls.strafe = 1.0
	line.controls.forward = 0.0
	line.controls.face_point = line.global_position + Vector2.from_angle(CameraRig.rot(line) + PI * 0.5) * 600.0
	world.human = line.profile
	own = TurnCues.new()
	own.world = world
	own._process(0.0)
	aim = own.get("aim_now")
	var is_line := line.f_line
	_expect(is_line and _aims(aim, CameraRig.rot(line) - PI * 0.5), "t4", "a kick aims to the side the nose spins to (line %s, %s)" % [is_line, str(aim)])
	own.free()
	world.human = was_human
	_retire(line)
	_reached("t", "speed %.0f, bomber on a run %s, destroyer a ship of the line %s" % [hud_speed, on_run, is_line])


## b1 to b6: the Bomber alarm asks sight, and where its triangle stands.
func _b_cases(ship: Ship) -> void:
	var at := ship.global_position
	var back := -Vector2.from_angle(ship.rotation)
	var from_dir := back
	for k in 8:
		var d := back.rotated(float(k) * PI * 0.25)
		if world.asteroids.segment_hit(at + d * 300.0, at, 8.0).is_empty():
			from_dir = d
			break
	var bomber := _second("bomber", Rules.enemy_of(ship.team))
	bomber.global_position = at + from_dir * 300.0
	bomber.rotation = (-from_dir).angle()
	_start_run(bomber)
	world.registry.rebuild_hashes()
	var bit := 1 << ship.team
	var alarm := HudAlarm.new()
	alarm.world = world
	_listen()
	bomber.visible_mask &= ~bit
	alarm._look()
	var marks: Array = alarm.get("_marks")
	_expect(marks.is_empty() and _count_of("alarm") == 0, "b1", "an unseen Bomber gives no alarm and no mark (marks %d, cues %d)" % [marks.size(), _count_of("alarm")])
	bomber.visible_mask |= bit
	alarm._look()
	marks = alarm.get("_marks")
	_expect(marks.size() == 1 and _count_of("alarm") == 1, "b2", "a seen Bomber gives one mark and one alarm (marks %d, cues %d)" % [marks.size(), _count_of("alarm")])
	var seen_marks := marks.size()
	ship.global_position = at + from_dir.orthogonal() * 5000.0
	alarm._look()
	marks = alarm.get("_marks")
	_expect(marks.is_empty(), "b3", "a lane that no longer crosses takes the mark away (marks %d)" % marks.size())
	ship.global_position = at
	alarm._look()
	marks = alarm.get("_marks")
	_expect(marks.size() == 1 and _count_of("alarm") == 1, "b4", "the mark comes back and the alarm does not sound twice (marks %d, cues %d)" % [marks.size(), _count_of("alarm")])
	var placed := false
	var got := ""
	if _has(alarm.get_script() as Script, "bomber_mark"):
		var screen := Vector2(1280.0, 720.0)
		var on_screen: Dictionary = alarm.call("bomber_mark", Vector2(300.0, 200.0), screen)
		var off_screen: Dictionary = alarm.call("bomber_mark", Vector2(2000.0, 360.0), screen)
		var top: Dictionary = alarm.call("bomber_mark", Vector2(300.0, 10.0), screen)
		got = "%s %s %s" % [str(on_screen), str(off_screen), str(top)]
		placed = (on_screen["at"] as Vector2).is_equal_approx(Vector2(300.0, 170.0)) and on_screen["dir"] == Vector2.DOWN \
			and (off_screen["at"] as Vector2).is_equal_approx(Vector2(1250.0, 360.0)) and top["dir"] == Vector2.UP
	_expect(placed, "b5", "the triangle stands above a Bomber on the screen and at the edge for one off it (%s)" % got)
	alarm.free()
	var second := HudAlarm.new()
	second.world = world
	bomber.visible_mask |= bit
	second._look()
	var first_marks: int = (second.get("_marks") as Array).size()
	bomber.visible_mask &= ~bit
	second.set("_t", 1.0)
	second._process(0.0)
	var left: int = (second.get("_marks") as Array).size()
	_expect(first_marks == 1 and left == 0, "b6", "the mark goes in the frame sight is lost (marks %d, then %d)" % [first_marks, left])
	second.free()
	_reached("b", "bomber on a run %s, %.0f units off, marks when seen %d, alarms %d" % [bomber.run_on(), bomber.global_position.distance_to(ship.global_position), seen_marks, _count_of("alarm")])
	_retire(bomber)


## Does any label under `n` read `words`?
func _says(n: Node, words: String) -> bool:
	if n is Label and (n as Label).text == words:
		return true
	for c in n.get_children():
		if _says(c, words):
			return true
	return false


## Close the vote and put the match back to playing, so a case starts clean.
func _fresh_vote(sf: SurrenderFeature) -> void:
	sf.vote_end = [0.0, 0.0]
	sf.human_vote = [0, 0]
	sf.ai_yes = [0, 0]
	world.phase = "play"
	world.winner = -1


## Open a vote, let `ai` computer seats say yes, give the human's answer (`answer`: 1 yes, -1 no, 0 none) and count it.
func _vote(sf: SurrenderFeature, team: int, ai: int, answer: int) -> void:
	_fresh_vote(sf)
	sf._open(team)
	sf.ai_yes[team] = ai
	if answer != 0:
		sf.cast_vote(team, answer > 0)
	sf._count(team)


## v6 to v9 (the prompt and the plate under it), then v1 to v5 (the count), then the count line.
func _vote_cases(want: int, was_preset: int, was_card: int, was_off: PackedStringArray) -> void:
	var team := world.human.team
	hud._close_others(null)
	var sf := SurrenderFeature.new()
	sf.world = world
	var layer := CanvasLayer.new()
	add_child(layer)
	# A forced HUD builds the match's own vote box (Surrender.install). The plate stands under that one, and a real game has no
	# second: the cases use it, with their own feature, and give it back. With none built they build one.
	var prompt := get_tree().get_first_node_in_group("surrender_prompt") as SurrenderPrompt
	var matchs: SurrenderFeature = null
	if prompt == null:
		prompt = SurrenderPrompt.new()
		prompt.setup(sf)
		layer.add_child(prompt)
	else:
		matchs = prompt.feature
		prompt.feature = sf
	sf.vote_end[team] = world.time + 30.0
	prompt.refresh()
	var lone := _says(prompt, LONE_WORDS)
	var mate: PilotProfile = null
	for p: PilotProfile in world.profiles:
		if p.team == team and not p.is_crew and p != world.human:
			mate = p
			break
	var two := true
	if mate != null:
		var was_h := mate.is_human
		mate.is_human = true
		prompt.refresh()
		two = _says(prompt, LONE_WORDS)
		mate.is_human = was_h
		prompt.refresh()
	_expect(lone and mate != null and not two, "v6", "a lone human is told the No fails the vote, one of two is not (lone %s, with a second %s)" % [lone, two])
	await _frames(3)
	var rect := prompt.panel.get_global_rect()
	var bar_end := hud.top_bar.get_global_rect().end.y
	var strip_end := hud.pilot_strip.get_global_rect().end.y if hud.pilot_strip.visible else 0.0
	var banner_top := hud.banner.get_global_rect().position.y
	_expect(rect.position.y >= bar_end and rect.position.y >= strip_end and rect.end.y <= banner_top and rect.end.y <= 210.0, "v7", "the question stands under the top bar and above the centre message (%.0f to %.0f; bar %.0f, strip %.0f, message %.0f)" % [rect.position.y, rect.end.y, bar_end, strip_end, banner_top])
	var plate := EconBanner.new()
	world.add_child(plate)
	plate._put("comeback", "test line")
	await _frames(3)
	var box: Control = plate.get("_box")
	var prompt_end := prompt.panel.get_global_rect().end.y
	var box_top := box.get_global_rect().position.y
	var under := box.visible and box_top >= prompt_end
	# With a big panel open the question turns into a column in the top right corner: it still shows, and the plate is hidden
	# then, so it cannot lie on it.
	var covered := PackedStringArray()
	var opens := {"hangar": hud._open_hangar, "board": hud._toggle_board, "help": hud._toggle_help,
		"controls": hud._toggle_controls, "scores": hud._show_scoreboard.bind(true)}
	for big: String in opens:
		hud._close_others(null)
		(opens[big] as Callable).call()
		await _frames(3)
		if not prompt.panel.is_visible_in_tree() or (box.is_visible_in_tree() and box.get_global_rect().intersects(prompt.panel.get_global_rect())):
			covered.append(big)
		# The panel closes while the vote runs: the plate is back and clear of the question on each of the next 5 frames.
		hud._close_others(null)
		for i in 5:
			await get_tree().process_frame
			if not box.is_visible_in_tree() or box.get_global_rect().intersects(prompt.panel.get_global_rect()):
				covered.append("%s closed, frame %d" % [big, i + 1])
	await _frames(3)
	_expect(under and covered.is_empty(), "v8", "the gold plate stands under the question (plate %.0f, question ends %.0f), and with a panel open or just closed does not lie on it (bad: %s)" % [box_top, prompt_end, ", ".join(covered)])
	sf.vote_end[team] = 0.0
	await _frames(3)
	_expect(not prompt.visible and box.visible, "v9", "with the vote closed the question goes and the plate stays")
	plate.queue_free()
	layer.queue_free()
	if matchs != null:
		prompt.feature = matchs
	# From here there is no await: the first passed vote ends the run at the end of this frame.
	var seats := sf.seats_of(team)
	var need := sf.needed(team)
	_vote(sf, team, 5, -1)
	_expect(world.phase == "play", "v1", "a lone human's No fails a vote five computer seats pass (%s)" % world.phase)
	_vote(sf, team, 4, 1)
	_expect(world.phase == "end", "v2", "four computer seats and the human's Yes pass (%s)" % world.phase)
	_vote(sf, team, 5, 0)
	_expect(world.phase == "end", "v3", "five computer seats and no answer pass (%s)" % world.phase)
	var was_mate := mate.is_human
	mate.is_human = true
	_vote(sf, team, 5, -1)
	_expect(world.phase == "end", "v4", "with two humans five computer seats pass over one No (%s)" % world.phase)
	mate.is_human = was_mate
	var was_human := world.human
	world.human = null
	_vote(sf, team, 5, 0)
	_expect(world.phase == "end", "v5", "with no human five computer seats pass (%s)" % world.phase)
	world.human = was_human
	_reached("v", "seats %d, needed %d, top bar ends %.0f, strip ends %.0f, message starts %.0f, question %.0f to %.0f" % [seats, need, bar_end, strip_end, banner_top, rect.position.y, rect.end.y])
	_finish(want, was_preset, was_card, was_off)


# --- the Admiral's seat ----------------------------------------------------------------------------------

## Cases a, m and g, x, f.
func _admiral() -> void:
	var ship: Ship = world.launch(world.human)
	if ship == null:
		print("uifix2a_check: FAIL setup the Admiral did not launch")
		return
	hud._close_others(null)
	await _frames(30)
	get_tree().paused = true
	await _frames(3)
	await _a_cases(ship)
	_m_cases()
	_x_cases()
	_f_cases()


## Take the torpedoes away, shut the view and wait; cues are counted from here.
func _shut() -> void:
	_kill_all()
	world.view_open = false
	await _frames(3)
	_listen()


## a1 to a6: the warning while the Admiral is away from the ship's controls.
func _a_cases(ship: Ship) -> void:
	var dir := _lane(CameraRig.pos(ship))
	var near := ship.hit_radius() + 200.0
	await _shut()
	world.view_open = true
	_torp(ship, dir, near, 400.0)
	await _frames(3)
	var away_cues := _count_of("torp_warn")
	_expect(away_cues >= 1, "a1", "with the view open a torpedo beeps (cues %d)" % away_cues)
	await _shut()
	world.view_open = true
	_torp(ship, dir, near, 400.0)
	await _frames(3)
	_expect(hud.status.visible and hud.status.fire_edge_on(), "a2", "with the view open the readout's edge shows the torpedo (visible %s, edge %s)" % [hud.status.visible, hud.status.fire_edge_on()])
	await _shut()
	world.view_open = true
	_torp(ship, dir, near, 400.0)
	await _frames(3)
	_expect(not ring.visible and ring.drawn == 0, "a3", "the ring itself stays hidden with the view open (drawn %d)" % ring.drawn)
	await _shut()
	world.view_open = true
	await _frames(3)
	_expect(_count_of("torp_warn") == 0 and not hud.status.fire_edge_on(), "a4", "no torpedo, no beep and no edge (cues %d)" % _count_of("torp_warn"))
	await _shut()
	_torp(ship, dir, near, 400.0)
	await _frames(3)
	_expect(_count_of("torp_warn") >= 1 and not hud.status.fire_edge_on(), "a5", "at the controls it beeps and the edge stays off (cues %d, edge %s)" % [_count_of("torp_warn"), hud.status.fire_edge_on()])
	await _shut()
	var t0 := world.time
	_torp(ship, dir, near, 400.0)
	await _frames(3)
	world.view_open = true
	await _frames(3)
	world.view_open = false
	await _frames(3)
	_expect(world.time == t0 and _count_of("torp_warn") == 1, "a6", "opening and shutting the view does not beep a second time (cues %d)" % _count_of("torp_warn"))
	_reached("a", "lane %s, ship %s, cues with the view open %d, match time %.2f" % [dir != Vector2.ZERO, str(ship.global_position.round()), away_cues, world.time])
	await _shut()


## The minimap's pose of mothership `ms`, or an empty Dictionary on a game without it.
func _pose(ms: Mothership) -> Dictionary:
	if not hud.minimap.has_method("ms_pose"):
		return {}
	return hud.minimap.call("ms_pose", ms)


## Is pose `p` the place `at` and the facing `rot`?
func _is_pose(p: Dictionary, at: Vector2, rot: float) -> bool:
	return p.has("at") and p.has("rot") and (p["at"] as Vector2).is_equal_approx(at) and is_equal_approx(float(p["rot"]), rot)


## The top bar's record of team `t`, or an empty Dictionary on a game without it.
func _sighting(t: int) -> Dictionary:
	if not hud.top_bar.has_method("sighting"):
		return {}
	return hud.top_bar.call("sighting", world, t)


## The board's heading of team `t`, rewritten now.
func _heading(t: int) -> String:
	hud.scoreboard._refresh()
	var heads: Array = hud.scoreboard.get("_heads")
	return (heads[t] as Label).text


## m1 to m9 and g1 to g3: the enemy mothership is where it was last seen.
func _m_cases() -> void:
	var team := world.human_team
	var foe := Rules.enemy_of(team)
	var ems := world.mothership(foe)
	var own := world.mothership(team)
	var bit := 1 << team
	var start: Vector2 = world.map.mothership_pos[foe]
	var start_rot := float(world.map.mothership_facing[foe])
	var was_pos := ems.global_position
	var was_rot := ems.rotation
	var was_hull := ems.hull
	var was_mask := ems.visible_mask
	ems.visible_mask &= ~bit
	ems.global_position = was_pos + Vector2(1500.0, 0.0)
	var p := _pose(ems)
	_expect(_is_pose(p, start, start_rot), "m1", "never seen: the map draws it at its starting place (%s)" % str(p))
	var rec := _sighting(foe)
	_expect(rec.has("t") and float(rec["t"]) < 0.0, "m2", "the top bar's record says never seen (%s)" % str(rec))
	ems.global_position = was_pos
	hud.panels.show_scoreboard(true)
	var head := _heading(foe)
	_expect(head.contains("mothership not seen"), "g1", "the board says not seen (%s)" % head)
	var seen_at := was_pos + Vector2(700.0, 0.0)
	ems.global_position = seen_at
	ems.visible_mask |= bit
	ems.hull = ems.hull_max * 0.625
	_sighting(foe)
	ems.visible_mask &= ~bit
	ems.global_position = seen_at + Vector2(1500.0, 0.0)
	ems.rotation = was_rot + 1.0
	ems.hull = ems.hull_max * 0.3
	p = _pose(ems)
	_expect(_is_pose(p, seen_at, was_rot), "m3", "out of sight it stays where it was seen (%s)" % str(p))
	rec = _sighting(foe)
	_expect(rec.has("at") and (rec["at"] as Vector2).is_equal_approx(seen_at) and is_equal_approx(float(rec["hull"]), 0.625), "m4", "the record keeps the seen place and hull (%s)" % str(rec))
	head = _heading(foe)
	_expect(head.contains("mothership 62%"), "g2", "the board keeps the last seen hull (%s)" % head)
	ems.visible_mask |= bit
	p = _pose(ems)
	_expect(_is_pose(p, ems.global_position, ems.rotation), "m5", "in sight it is drawn live (%s)" % str(p))
	ems.visible_mask &= ~bit
	var own_was := own.global_position
	own.global_position = own_was + Vector2(500.0, 0.0)
	p = _pose(own)
	_expect(_is_pose(p, own.global_position, own.rotation), "m6", "our own mothership is drawn live (%s)" % str(p))
	own.global_position = own_was
	var was_fog := Game.fog_off
	Game.fog_off = true
	p = _pose(ems)
	_expect(_is_pose(p, ems.global_position, ems.rotation), "m7", "with No fog on it is drawn live (%s)" % str(p))
	Game.fog_off = was_fog
	var was_phase := world.phase
	world.phase = "end"
	p = _pose(ems)
	_expect(_is_pose(p, ems.global_position, ems.rotation), "m8", "once the match is over it is drawn live (%s)" % str(p))
	world.phase = was_phase
	ems.alive = false
	p = _pose(ems)
	_expect(_is_pose(p, ems.global_position, ems.rotation), "m9", "a destroyed one is drawn live (%s)" % str(p))
	ems.alive = true
	var own_words := "mothership %d%%" % int(own.hull_frac() * 100.0)
	head = _heading(team)
	_expect(head.contains(own_words), "g3", "our own hull reads live (%s)" % head)
	hud.panels.show_scoreboard(false)
	ems.global_position = was_pos
	ems.rotation = was_rot
	ems.hull = was_hull
	ems.visible_mask = was_mask
	_reached("m", "enemy start %s, facing %.2f, seen at %s" % [str(start.round()), start_rot, str(seen_at.round())])
	_reached("g", "enemy team %d, own heading words '%s'" % [foe, own_words])


## Do the rows of `feed` hold the record `rec`?
func _in_rows(feed: AlertFeed, rec: Dictionary) -> bool:
	var rows: Array = feed.get("_rows")
	return rows.any(func(r: AlertFeed.AlertRow) -> bool: return is_same(r.alert, rec))


## Is the record `rec` anywhere on the feed: a row, a drop-down row, the older list or the chain?
func _on_feed(feed: AlertFeed, rec: Dictionary) -> bool:
	var drop: Array = feed.get("_drop")
	var older: Array = feed.get("_older_list")
	return _in_rows(feed, rec) or drop.any(func(r: AlertFeed.AlertRow) -> bool: return is_same(r.alert, rec)) \
		or (older + feed.chain()).any(func(a: Dictionary) -> bool: return is_same(a, rec))


## x1 to x5: the x of an alert hides that one only.
func _x_cases() -> void:
	var team := world.human_team
	var feed: AlertFeed = hud.command_view.alert_feed
	var list: AlertList = world.alerts[team]
	var now := world.tick_count
	var ev := {"kind": "turret_lost", "team": team, "pos": Vector2i(30000, 14000), "data": {}}
	_expect(AlertFeed.HIDE_TIP == HIDE_WORDS, "x1", "the x says what it does (%s)" % AlertFeed.HIDE_TIP)
	feed.set_process(false)
	var rec: Dictionary = list.on_event(ev, now - 100)
	feed.refresh()
	var shown := _in_rows(feed, rec)
	feed.hide_alert(rec)
	var again: Dictionary = list.on_event(ev, now)
	feed.refresh()
	_expect(shown and not _on_feed(feed, again), "x2", "the hidden alert stays hidden while it is renewed (shown before %s)" % shown)
	again["expires"] = now
	var fresh: Dictionary = list.on_event(ev, now)
	feed.refresh()
	_expect(not is_same(fresh, rec) and _in_rows(feed, fresh), "x3", "the next one shows again (new record %s)" % (not is_same(fresh, rec)))
	var marks: Array = hud.minimap.alert_marks()
	_expect(marks.any(func(a: Dictionary) -> bool: return is_same(a, fresh)), "x4", "the next one has its ring on the minimap (%d rings)" % marks.size())
	_expect(not _on_feed(feed, rec), "x5", "the old one is nowhere on the feed")
	feed.set_process(true)
	_reached("x", "tick %d, first record raised %d, next raised %d" % [now, int(rec["raised"]), int(fresh["raised"])])


## f1 to f3: the order ring gives no place of an unseen enemy.
func _f_cases() -> void:
	var team := world.human_team
	var bit := 1 << team
	var foe_ship := _second("fighter", Rules.enemy_of(team))
	foe_ship.global_position = world.mothership(team).global_position + Vector2(6000.0, 0.0)
	var fb := OrderFeedback.for_overlay(hud.overlay)
	var order := {"target_kind": "unit", "target": foe_ship.uid}
	foe_ship.visible_mask &= ~bit
	var p: Variant = fb._target_point(world, order)
	_expect(p == null, "f1", "an unseen enemy gives no place (%s)" % str(p))
	foe_ship.visible_mask |= bit
	p = fb._target_point(world, order)
	_expect(p is Vector2, "f2", "a seen enemy gives its place (%s)" % str(p))
	foe_ship.visible_mask &= ~bit
	var was_fog := Game.fog_off
	Game.fog_off = true
	p = fb._target_point(world, order)
	_expect(p is Vector2, "f3", "with No fog on an unseen enemy gives its place (%s)" % str(p))
	Game.fog_off = was_fog
	_reached("f", "enemy ship uid %d, hull %s" % [foe_ship.uid, foe_ship.profile.hull_id])
	_retire(foe_ship)
