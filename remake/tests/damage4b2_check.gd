extends Node
## WHAT THIS IS: the second check of what the player sees of the damage model (rule variant damage_model): the air streaking from a
## leaking ship, the death card's rows and pages for a breach death, the wing's leak sign, the words that change with the switch
## and the words for a ship that was lost with its crew, not shot down.
##
## HOW IT WORKS: it waits until the human pilot's ship flies, stops the match's physics (the HUD still runs) and works on real ships
## and the real HUD. With the switch off (no --variant) it prints what today's screens say (p1, p2, compared by hand between two
## builds) and checks that no ship streaks (p3). With the switch on it runs the other cases. New code is looked up by name, so it
## also runs (and says FAIL) on a game without it. It prints the time of 10,000 drawings of a ship with and without a breach. It
## ends with "damage4b2_check: N checks, K failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=damage4b2_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --variant=damage_model:on --test=damage4b2_check
##
## WHO USES IT: main.gd loads it for --test=damage4b2_check.

const DT := 1.0 / 60.0
const SWITCH := "damage_model"
## How many cases run with the switch on, and off.
const CASES_ON := 27
const CASES_OFF := 4
const PANEL_PATH := "res://scripts/ui/life_panel.gd"
const RECAP_PATH := "res://scripts/ui/death_recap.gd"
## How many drawings the timing case makes each way, and how many in one turn.
const DRAWS := 10000
const ROUND := 250

## The new words, as the player reads them.
const W_LEAK_RULE := "Without air the crew dies: dock or have every breach sealed."
const W_TIMES := "Breached %d s before the end. No air for the last %d s."
const W_NOBODY := "No enemy pilot was paid."
const W_MORE := "+%d more paid"
const W_ION := "Ion: drains shields only"
const W_ARC := "The arc shows ship function."
const W_SHIELDS := "leaves your armour open"
const W_REPAIR := "works on breaches first, or a small ship's cockpit up to half, then engines, guns and armour, for 10s or until shot down. One breach can take 2 or 3 kits. Repair bays are faster. Only docking brings crew back."
const W_KIT := "R: launches a repair drone that repairs your ship for 10s. The drone can be shot down."
const W_RING := "Ship function arc"
const W_SPECIAL := "8 s of drone repairs at once on allied ships within 650 (yours too at 40% crew or more); bases and repair bays get 12% of their hull"
const W_BAY := "Drones repair ships only while"

var world: World
var checks := 0
var failures := 0
var _started := false
var _hud: Hud
var _home := Vector2.ZERO
## How many times the warnings' sound was asked for.
var _warns := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_home = Vector2(MapLayout.CX, MapLayout.CY - 1400.0)


func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 400000:
		print("damage4b2_check: timeout")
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
	Events.cue.connect(func(n: String, _p: Vector2) -> void:
		if n == "life_warn":
			_warns += 1)
	var on := Game.variant_for(world.human_team, SWITCH) == "on"
	if not on:
		_p1_words()
		await _p2_card()
		await _p3_no_streaks()
		await _p4_off_reads()
	else:
		_s1_lines()
		_s2_flag()
		await _s3_who_sees()
		_s4_live()
		_s5_still()
		await _s6_time()
		await _c1_c2_slow()
		await _c3_nobody()
		await _c4_six()
		await _c5_five_paid()
		_c6_ion()
		_w1_help()
		_w2_words()
		_w3_wing()
		_s7_sealed_and_dry()
		await _r1_one_reading()
		_r2_second_breach()
		_r3_cockpit()
		_r4_low_kept()
		_r5_always_shows()
		_r6_selection_shares()
		await _c7_unseen_opener()
		await _c8_late_hit()
		_c9_to_c11_lost_crew()
	# A case that a script error cut short leaves no line: the count tells.
	var want := CASES_ON if on else CASES_OFF
	if checks != want:
		failures += 1
		print("damage4b2_check: FAIL count: %d cases ran, want %d" % [checks, want])
	print("damage4b2_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("damage4b2_check: 0 failures")
	get_tree().quit()


# --- helpers -----------------------------------------------------------------------

func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _case(case_name: String, what: String) -> void:
	checks += 1
	if what == "":
		print("damage4b2_check: PASS %s" % case_name)
	else:
		failures += 1
		print("damage4b2_check: FAIL %s: %s" % [case_name, what])


## "" when `got` equals `want`, else the two of them.
func _eq(label: String, got: Variant, want: Variant) -> String:
	return "" if str(got) == str(want) else " %s is %s, want %s;" % [label, str(got), str(want)]


## Does the script at `path` have a function `fn`?
func _has(path: String, fn: String) -> bool:
	if not ResourceLoader.exists(path):
		return false
	for m: Dictionary in (load(path) as Script).get_script_method_list():
		if String(m["name"]) == fn:
			return true
	return false


## The static function `fn` of the script at `path` with `args`, null on a game without it.
func _ask(path: String, fn: String, args: Array) -> Variant:
	return (load(path) as Script).callv(fn, args) if _has(path, fn) else null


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


## A computer pilot's ship of hull `hid` for `team`, with no controller.
func _launch(hid: String, team: int) -> Ship:
	var p := PilotProfile.new("%s%d" % [Ships.HULLS[hid]["label"], world.profiles.size()], team, 20 + world.profiles.size(), false)
	p.hull_id = hid
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = _home + Vector2(250.0, 0.0)
	world.registry.rebuild_hashes()
	return s


func _enemy() -> int:
	return 1 - world.human_team


## Open a breach in section `sec` of `s` for the attacker `uid`.
func _hole(s: Ship, sec: int, uid: int = 7, who: PilotProfile = null) -> void:
	s.armour.a_hp[sec] = 0
	s.air_crew.open_breach(sec, uid, who)


## `n` ticks of the ship `s`, with the HUD's warnings sampled after each, until it dies.
func _ticks(s: Ship, n: int) -> void:
	for i in n:
		world.time += DT
		world.tick_count += 1
		if not is_instance_valid(s) or not s.alive:
			return
		s._timers(DT)
		_hud.life_tick(DT)


## A hit of `amount` on `s` from the ship `from`.
func _tap(s: Ship, from: Ship, amount: float) -> DamageInfo:
	var d := DamageInfo.new()
	d.kind = Rules.W_BOLT
	d.pierce = 1.0
	d.amount = amount
	d.strength = amount
	d.source = from
	d.source_uid = from.uid
	d.source_team = from.team
	d.source_profile = from.profile
	d.from_pos = s.global_position + Vector2(300.0, 0.0)
	world.combat.apply_damage(s, d)
	return d


## The drawing node of ship `s`.
func _visual(s: Ship) -> ShipVisual:
	for c in s.get_children():
		if c is ShipVisual:
			return c as ShipVisual
	return null


## Ask ship `s` for a new drawing and give the count of streak points it held, "none" on a game without the count.
func _drawn_points(s: Ship) -> Variant:
	var v := _visual(s)
	if v.get("leak_points") == null:
		return "none"
	v.visible = true
	v.set("leak_points", 0)
	v.queue_redraw()
	await _frames(2)
	return v.get("leak_points")


## The streak points of `s` at match time `t`, with a hull half of (30, 14) and one world unit a pixel.
func _lines(s: Ship, t: float, still: bool) -> PackedVector2Array:
	var got: Variant = _ask(PANEL_PATH, "streak_lines", [s, Vector2(30.0, 14.0), 1.0, 0.0, t, still])
	return PackedVector2Array() if got == null else got


## Show page `page` of the death card and give its visible words: the summary's lines, or the rows as [name, badge, damage].
func _page(page: int) -> Array:
	var card := _hud.death_card
	# A pilot starts with the hangar open, and the card folds under it.
	if _hud.hangar != null:
		_hud.hangar.visible = false
	card.page = page
	card.collapsed = false
	card.refresh(true)
	var out: Array = []
	if page == 0:
		for l: Label in card._sum_labels:
			if l.visible:
				out.append(l.text)
		return out
	for r: Array in card._row_labels:
		if (r[0] as Label).visible:
			out.append([(r[0] as Label).text, (r[1] as Label).text, (r[2] as Label).text])
	return out


## "" when every visible label of the card fits its own width.
func _fits() -> String:
	var card := _hud.death_card
	var labels: Array = card._sum_labels.duplicate()
	for r: Array in card._row_labels:
		labels.append_array(r.slice(0, 3))
	var out := ""
	for l: Label in labels:
		if not l.visible:
			continue
		var w := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, l.get_theme_font_size("font_size")).x
		if w > l.size.x + 0.5:
			out += " '%s' needs %d of %d px;" % [l.text, ceili(w), int(l.size.x)]
	return out


## The "+N more paid" line's words, "" when it does not show.
func _more_words() -> String:
	var l := _hud.death_card.get("_more") as Label
	return l.text if l != null and l.visible else ""


## Every help page's words as this match shows them.
func _help_texts() -> String:
	var all := ""
	for p: String in ["The match", "Flying", "Admiral"]:
		for e: Array in HelpPanel.page_entries(p):
			all += "%s: %s\n" % [e[0], e[1]]
	return all


# --- the switch off ------------------------------------------------------------------

## p1: the words of the help pages, the ion rule, the kit and the ring's parts.
func _p1_words() -> void:
	var all := _help_texts()
	all += str(DeathRecap.rule_note({"total": 100.0, "ion": 50.0}, {})) + "\n"
	all += String(Items.KIT["blurb"]) + "\n"
	for p: Dictionary in ShipRingParts.PARTS:
		all += String(p["label"]) + "\n"
	print("damage4b2_check: INFO p1 %d chars md5 %s" % [all.length(), all.md5_text()])
	_case("p1_words_off", _eq("old arc words", all.contains("The arc shows hull."), true) + _eq("new words", all.contains(W_ARC), false))


## p2: both pages of the card after a hit death with six attackers.
func _p2_card() -> void:
	var foes: Array = []
	for i in 6:
		foes.append(_launch("fighter", _enemy()))
	var s := _fly("destroyer", "off")
	await _frames(2)
	for i in range(1, 6):
		_tap(s, foes[i], 60.0 - 8.0 * float(i))
		world.time += 0.5
	world.combat.kill(s, _tap(s, foes[0], 30.0))
	await _frames(3)
	var all := str(_page(0)) + str(_page(1))
	print("damage4b2_check: INFO p2 %d chars md5 %s | %s" % [all.length(), all.md5_text(), all])
	_case("p2_card_off", "" if all.contains("others") and _more_words() == "" else " the page read " + all)


## p3: with the switch off a ship shot through streaks nothing.
func _p3_no_streaks() -> void:
	var s := _fly("destroyer", "off")
	await _frames(2)
	s.armour.a_hp[0] = 0
	_ticks(s, 5)
	var points: Variant = await _drawn_points(s)
	_case("p3_no_streaks", _eq("flag", s.get("leaking") == true, false) + _eq("points", points if str(points) != "none" else 0, 0))


# --- the streaks ---------------------------------------------------------------------

## s1: three streaks of 14 px at each open section, outside the hull and pointing away from it.
func _s1_lines() -> void:
	var s := _fly("destroyer", "on")
	var what := _eq("whole", _lines(s, 0.0, false).size(), 0)
	_hole(s, 0)
	_hole(s, 2)
	var got := _lines(s, 0.3, false)
	what += _eq("points of two breaches", got.size(), 12)
	for i in range(0, got.size() - 1, 2):
		var a := got[i]
		var b := got[i + 1]
		what += _eq("length %d" % i, snappedf(a.distance_to(b), 0.01), 14.0)
		what += _eq("outside %d" % i, pow(a.x / 30.0, 2.0) + pow(a.y / 14.0, 2.0) >= 0.999, true)
		what += _eq("outward %d" % i, b.length() > a.length() + 13.0, true)
	if got.size() == 12:
		# The middle streak of each breach stands at its section's middle.
		for n in 2:
			var span := s.armour.section_span([0, 2][n])
			var mid := Vector2.from_angle((span.x + span.y) * 0.5)
			what += _eq("middle %d" % n, got[n * 6 + 2].normalized().dot(mid) > 0.999, true)
	_case("s1_lines", what)


## s2: the ship's one flag: up while air is venting, down with the breaches sealed and with no air left.
func _s2_flag() -> void:
	var s := _fly("destroyer", "on")
	_ticks(s, 2)
	var what := _eq("whole", s.get("leaking"), false)
	_hole(s, 1)
	_ticks(s, 1)
	what += _eq("holed", s.get("leaking"), true)
	s.air_crew.seal(1)
	_ticks(s, 1)
	what += _eq("sealed", s.get("leaking"), false)
	_hole(s, 2)
	s.air_crew.air = 0
	_ticks(s, 1)
	what += _eq("no air left", s.get("leaking"), false)
	_case("s2_flag", what)


## s3: the own side's streaks are drawn; an enemy's, a spectator's and a replay's are not.
func _s3_who_sees() -> void:
	var foe := _launch("destroyer", _enemy())
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hole(s, 0)
	_hole(s, 2)
	_ticks(s, 1)
	_hole(foe, 0)
	_ticks(foe, 1)
	var own: Variant = await _drawn_points(s)
	var theirs: Variant = await _drawn_points(foe)
	var what := _eq("own", own, 12) + _eq("enemy", theirs, 0) + _eq("enemy flag", foe.get("leaking"), true)
	var role := world.human_role
	world.human_role = "spectator"
	var spectator: Variant = await _drawn_points(s)
	world.human_role = role
	world.orders.replaying = true
	var replay: Variant = await _drawn_points(s)
	world.orders.replaying = false
	what += _eq("spectator", spectator, 0) + _eq("replay", replay, 0)
	var after: Variant = await _drawn_points(s)
	what += _eq("own again", after, 12)
	_case("s3_who_sees", what)


## s4: a leaking own ship with nothing else moving on it is drawn every frame, a whole one is not.
func _s4_live() -> void:
	var s := _launch("logistics", world.human_team)
	var v := _visual(s)
	v.ship = s
	# No turning gun's head, so nothing but the leak asks for a drawing.
	v._mounts_seen = s.mounts
	v._mounts_n = s.mounts.size()
	v._has_heads = false
	_ticks(s, 1)
	var whole: bool = v._wants_live(0.001)
	_hole(s, 0)
	_ticks(s, 1)
	var holed: bool = v._wants_live(0.001)
	_case("s4_live", _eq("whole", whole, false) + _eq("leaking", holed, true))


## s5: the streaks slide by the match time, and stand still under reduced motion.
func _s5_still() -> void:
	var s := _fly("destroyer", "on")
	_hole(s, 0)
	var moving := _lines(s, 0.0, false) != _lines(s, 0.2, false) and _lines(s, 0.0, false).size() > 0
	var still := _lines(s, 0.0, true) == _lines(s, 0.2, true) and _lines(s, 0.0, true).size() > 0
	_case("s5_still", _eq("slides", moving, true) + _eq("still under reduced motion", still, true))


## s6: the time of DRAWS drawings of one ship without and with its two breaches venting (printed, not judged: timing depends
## on the machine's load). The drawings are made inside the ship's own draw notification, in turns of ROUND drawings each way, so that a change
## of the load falls on both.
func _s6_time() -> void:
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hole(s, 0)
	_hole(s, 2)
	_ticks(s, 1)
	var v := _visual(s)
	v.visible = true
	# [without, with]: the sum of each way's turns and its fastest turn, in microseconds.
	var sum := [0, 0]
	var best := [1 << 60, 1 << 60]
	v.draw.connect(func() -> void:
		for turn in DRAWS / ROUND:
			for way in 2:
				s.set("leaking", way == 1)
				var from := Time.get_ticks_usec()
				for i in ROUND:
					v._draw()
				var took := int(Time.get_ticks_usec() - from)
				sum[way] += took
				best[way] = mini(best[way], took), CONNECT_ONE_SHOT)
	v.queue_redraw()
	await _frames(3)
	var points: Variant = v.get("leak_points")
	print("damage4b2_check: INFO draws %d without a breach %d us, with two breaches %d us; fastest turn of %d: %d us, %d us" % [DRAWS, sum[0], sum[1], ROUND, best[0], best[1]])
	_case("s6_time", _eq("both were timed", [sum[0] > 0, sum[1] > 0], [true, true]) + _eq("the breached one streaked", points, 12))


## s7: a sealed ship and a ship with no air left are drawn without streaks.
func _s7_sealed_and_dry() -> void:
	var s := _fly("destroyer", "on")
	_hole(s, 0)
	s.air_crew.seal(0)
	var what := _eq("sealed", _lines(s, 0.0, false).size(), 0)
	_hole(s, 2)
	what += _eq("open", _lines(s, 0.0, false).size(), 6)
	s.air_crew.air = 0
	what += _eq("dry", _lines(s, 0.0, false).size(), 0)
	_case("s7_sealed_and_dry", what)


# --- the cost and the warnings -------------------------------------------------------

## One second of the screens: 60 ticks of the warnings' watch with two drawn frames of the ring and the readout after each.
## Gives the full meter readings made in it.
func _screen_reads() -> int:
	var before := ShipMeter.reads
	for i in 60:
		world.time += DT
		world.tick_count += 1
		_hud.life_tick(DT)
		for frame in 2:
			_hud.ship_ring.queue_redraw()
			_hud.status.queue_redraw()
			await get_tree().process_frame
	return ShipMeter.reads - before


## p4: with the switch off a second of the screens reads the meter not at all.
func _p4_off_reads() -> void:
	_fly("destroyer", "off")
	await _frames(2)
	var made: int = await _screen_reads()
	print("damage4b2_check: INFO off meter readings a second %d" % made)
	_case("p4_off_reads", _eq("readings", made, 0))


## r1: with the switch on the watch, the ring and the readout make at most one reading a tick between them.
func _r1_one_reading() -> void:
	var s := _fly("destroyer", "on")
	_hole(s, 0)
	await _frames(2)
	var made: int = await _screen_reads()
	print("damage4b2_check: INFO on meter readings a second %d (60 ticks, 120 frames)" % made)
	_case("r1_one_reading", _eq("readings, some and at most one a tick", [made > 0, made <= 60], [true, true]))


## The words on the screen's hint box, "" while none shows.
func _toast() -> String:
	return _hud.toast_box._label.text if _hud.toast_box.visible else ""


## The breach warning's words for the air `s` has left now.
func _breach_words(s: Ship) -> String:
	var secs := int(ceil(float(s.air_crew.air) / float(s.air_crew.open.size()) / float(ShipCrew.TICKS_PER_S)))
	return Rules.display_label("Breach: air for %d s. Dock, or find a repair drone." % secs)


## r2: a second breach inside the 10 s changes the shown seconds and gives no second sound; with the air gone it says nothing new.
func _r2_second_breach() -> void:
	var s := _fly("destroyer", "on")
	_ticks(s, 1)
	_warns = 0
	_hole(s, 0)
	_ticks(s, 1)
	var what := _eq("first words", _toast(), _breach_words(s))
	_ticks(s, 60)
	_hole(s, 2)
	_ticks(s, 1)
	what += _eq("second words", _toast(), _breach_words(s))
	what += _eq("sounds", _warns, 1)
	s.air_crew.air = 0
	_ticks(s, 1)
	var dry := _toast()
	_hole(s, 1)
	_ticks(s, 1)
	what += _eq("words with no air", _toast(), dry)
	# A breach soon after a sealing: the danger is new, so the "safe" words give way to the warning with its sound.
	s = _fly("destroyer", "on")
	_ticks(s, 1)
	_warns = 0
	_hole(s, 0)
	_ticks(s, 1)
	s.air_crew.seal(0)
	_ticks(s, 1)
	_hole(s, 2)
	_ticks(s, 1)
	what += _eq("words after a sealing", _toast(), _breach_words(s))
	what += _eq("dress and sounds", [_hud.toast_box._danger, _warns], [true, 2])
	_case("r2_second_breach", what)


## The words of a further breach on a ship whose crew is at a quarter or less: both the crew and the air.
func _both_words(s: Ship) -> String:
	var secs := int(ceil(float(s.air_crew.air) / float(s.air_crew.open.size()) / float(ShipCrew.TICKS_PER_S)))
	var pct := ShipMeter.pct(float(s.air_crew.alive) / float(s.air_crew.full))
	return Rules.display_label("Crew at %d%%, another breach: air for %d s. Dock now." % [pct, secs])


## r4: once the crew is low, a further breach never takes the low line away: the words carry both, soon or late.
func _r4_low_kept() -> void:
	var s := _fly("destroyer", "on")
	_ticks(s, 1)
	_warns = 0
	_hole(s, 0)
	_ticks(s, 1)
	s.air_crew.set_alive(s.air_crew.full * 22 / 100)
	_ticks(s, 1)
	var what := _eq("the low line came", _toast().begins_with("Crew at "), true)
	_ticks(s, 30)
	_hole(s, 2)
	_ticks(s, 1)
	what += _eq("soon", _toast(), _both_words(s)) + _eq("sounds soon", _warns, 2)
	world.time += 11.0
	_hole(s, 1)
	_ticks(s, 1)
	what += _eq("later", _toast(), _both_words(s)) + _eq("sounds later", _warns, 3)
	_case("r4_low_kept", what)


## r5: a further breach inside the 10 s always shows: for its full time and brightness while the last words still show, and as a
## new pop-up without the sound once they are gone.
func _r5_always_shows() -> void:
	var s := _fly("destroyer", "on")
	_ticks(s, 1)
	_warns = 0
	_hole(s, 0)
	_ticks(s, 1)
	_hud.toast_box.tick(3.3)
	_hole(s, 2)
	_ticks(s, 1)
	var what := _eq("words", _toast(), _breach_words(s))
	what += _eq("time and brightness", [_hud.toast_box._t, _hud.toast_box.modulate.a], [3.5, 1.0])
	_hud.toast_box.tick(10.0)
	world.time += 1.0
	_hole(s, 1)
	_ticks(s, 1)
	what += _eq("after it was gone", _toast(), _breach_words(s)) + _eq("sounds", _warns, 1)
	_case("r5_always_shows", what)


## r6: the selection panel takes the tick's one meter reading too.
func _r6_selection_shares() -> void:
	var s := _fly("destroyer", "on")
	_ask(PANEL_PATH, "meter", [s])
	var before := ShipMeter.reads
	var ships: Array[Ship] = [s]
	_ask("res://scripts/ui/rts/selection_panel.gd", "mean_of", [ships, {}, true])
	_case("r6_selection_shares", _eq("new readings", ShipMeter.reads - before, 0))


## A hit of one point from `from`, so that the card's log sees who opened what; `seen` says whether the human's team can see them.
func _opened_by(s: Ship, from: Ship, sec: int, seen: bool) -> void:
	from.visible_mask = (1 << world.human_team) if seen else 0
	_hole(s, sec, from.uid, from.profile)
	_tap(s, from, 1.0)


## c7: the card names an opener only if the human's team could see them as the breach opened; the killer keeps the name.
func _c7_unseen_opener() -> void:
	var killer := _launch("fighter", _enemy())
	var known := _launch("fighter", _enemy())
	var hidden := _launch("fighter", _enemy())
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	_opened_by(s, killer, 0, false)
	_opened_by(s, killer, 2, false)
	_opened_by(s, known, 1, true)
	_opened_by(s, hidden, 3, false)
	# Being seen later changes nothing of what was remembered.
	known.visible_mask = 0
	s.air_crew.air = 0
	_hud.life_tick(DT)
	_ticks(s, 9000)
	await _frames(3)
	_hud.death_card.refresh(true)
	var names: Array = _page(1).map(func(r: Array) -> String: return r[0])
	var what := _eq("the killer", names[0] if names.size() > 0 else "", killer.profile.callsign)
	what += _eq("seen, unseen, hidden name", [names.has(known.profile.callsign), names.has("an unseen attacker"), names.has(hidden.profile.callsign)], [true, true, false])
	_case("c7_unseen_opener", what)


## c8: a pilot paid for a long beam that began before the card's window and ended inside it has their damage on their line.
func _c8_late_hit() -> void:
	var early := _launch("fighter", _enemy())
	var killer := _launch("fighter", _enemy())
	var s := _fly("fighter", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	early.visible_mask = 1 << world.human_team
	for i in 15:
		_tap(s, early, 2.0)
		world.time += 0.2
	world.time += 13.0
	world.combat.kill(s, _tap(s, killer, 30.0))
	await _frames(3)
	_hud.death_card.refresh(true)
	var rows := _page(1)
	var line: Array = []
	for r: Array in rows:
		if String(r[0]).begins_with(early.profile.callsign):
			line = r
	var what := _eq("paid, with a number", [line.size() > 0 and line[1] == "assist paid", line.size() > 0 and line[2] != ""], [true, true])
	_case("c8_late_hit", what)


## r3: a small craft is warned once when its cockpit falls to a quarter, and once more only after it was mended above that.
func _r3_cockpit() -> void:
	var s := _fly("fighter", "on")
	_ticks(s, 1)
	var i: int = s.parts.cockpit
	var top := int((s.parts.rows[i] as Dictionary)["hp_max"])
	_warns = 0
	s.parts.hp[i] = top / 4
	_ticks(s, 1)
	var pct := ShipMeter.pct(float(top / 4) / float(top))
	var what := _eq("words", _toast(), Rules.display_label("Cockpit at %d%%. At 0%% you die with the ship. Dock, or use a repair kit." % pct))
	s.parts.hp[i] = top / 5
	_ticks(s, 30)
	what += _eq("sounds while low", _warns, 1)
	s.parts.hp[i] = top / 2
	_ticks(s, 1)
	s.parts.hp[i] = top / 5
	_ticks(s, 1)
	what += _eq("sounds after a mending", _warns, 2)
	_case("r3_cockpit", what)


# --- the death card ------------------------------------------------------------------

## c1 and c2: a slow death by two attackers: the Attackers page's rows, then the Summary's times and rule.
func _c1_c2_slow() -> void:
	var killer := _launch("fighter", _enemy())
	var helper := _launch("fighter", _enemy())
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	_opened_by(s, killer, 0, true)
	_opened_by(s, killer, 2, true)
	_opened_by(s, helper, 1, true)
	var holed_at := world.time
	_hud.life_tick(DT)
	_ticks(s, 2)
	world.time += 44.0
	s.air_crew.air = 0
	var dry_at := world.time
	_hud.life_tick(DT)
	var crew := s.air_crew
	_ticks(s, 9000)
	await _frames(3)
	var lost_k := int(crew.lost_by.get(killer.uid, 0))
	var lost_h := int(crew.lost_by.get(helper.uid, 0))
	var total := float(maxi(1, lost_k + lost_h))
	_hud.death_card.refresh(true)
	var rows := _page(1)
	var what := _eq("has a page", _hud.death_card.has_data, true)
	what += _eq("rows", rows, [[killer.profile.callsign, "opened the breach", "%d%% crew" % roundi(float(lost_k) / total * 100.0)],
			[helper.profile.callsign, "assist paid", "%d%% crew" % roundi(float(lost_h) / total * 100.0)]])
	var drawn: Array = _hud.death_card._rows
	what += _eq("bar is the share", drawn.size() == 2 and is_equal_approx(float(drawn[0]["share"]), float(lost_k) / total), true)
	what += _fits()
	_case("c1_slow_rows", what)
	var lines := _page(0)
	var died_at := float(_hud.death_card.recap.death.get("t", -1.0))
	what = _eq("lines", lines, [W_TIMES % [roundi(died_at - holed_at), roundi(died_at - dry_at)], W_LEAK_RULE])
	what += _eq("no hit bar", _hud.death_card._segs.size(), 0) + _fits()
	_case("c2_slow_summary", what)


## c3: a breach no pilot is paid for: the card still opens, and says so.
func _c3_nobody() -> void:
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	_hole(s, 0, 9999, null)
	s.air_crew.air = 0
	_hud.life_tick(DT)
	_ticks(s, 9000)
	await _frames(3)
	_hud.death_card.refresh(true)
	var what := _eq("has a page", _hud.death_card.has_data, true) + _eq("rows", _page(1), [])
	what += _eq("words", _hud.death_card._sum_labels.filter(func(l: Label) -> bool: return l.visible).map(func(l: Label) -> String: return l.text), [W_NOBODY])
	what += _eq("rule", _page(0).has(W_LEAK_RULE), true)
	_case("c3_nobody", what)


## c4: a hit death with six attackers: the killer and every paid pilot keep a line, a paid one with no hit among them.
func _c4_six() -> void:
	var foes: Array = []
	for i in 6:
		foes.append(_launch("fighter", _enemy()))
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	_hole(s, 4, foes[1].uid, foes[1].profile)
	world.time += 30.0
	var amounts := [0.0, 0.0, 50.0, 40.0, 2.0, 2.0]
	for i in range(2, 6):
		_tap(s, foes[i], amounts[i])
		world.time += 0.5
	world.combat.kill(s, _tap(s, foes[0], 30.0))
	await _frames(3)
	_hud.death_card.refresh(true)
	var rows := _page(1)
	# Whose line each is (an attacker the human's team cannot see is not named on it).
	var whose: Array = _hud.death_card._rows.map(func(g: Dictionary) -> String: return g["key"])
	var badges: Array = rows.map(func(r: Array) -> String: return r[1])
	var want: Array = [0, 1, 2, 3].map(func(i: int) -> String: return "p:" + foes[i].profile.callsign)
	var what := _eq("lines of", whose, want)
	what += _eq("badges", badges, ["killing blow", "assist paid", "assist paid", "assist paid"])
	what += _eq("the pilot with no hit", rows[1][2] if rows.size() > 1 else "", "100% crew")
	what += _eq("no more line", _more_words(), "") + _fits()
	var lines := _page(0)
	what += _eq("got through", str(lines).contains("got through") and not str(lines).contains("reached the hull"), true)
	_case("c4_six", what)


## c5: five paid attackers: four rows and "+1 more paid" for the fifth, in the card.
func _c5_five_paid() -> void:
	var foes: Array = []
	for i in 5:
		foes.append(_launch("fighter", _enemy()))
	var s := _fly("destroyer", "on")
	await _frames(2)
	_hud.death_card.refresh(true)
	for i in 5:
		_hole(s, i, foes[i].uid, foes[i].profile)
	s.air_crew.air = 0
	_hud.life_tick(DT)
	_ticks(s, 9000)
	await _frames(3)
	_hud.death_card.refresh(true)
	var rows := _page(1)
	var what := _eq("rows", rows.size(), 4) + _eq("first", rows[0][1] if rows.size() > 0 else "", "opened the breach")
	what += _eq("more", _more_words(), W_MORE % 1) + _fits()
	var more := _hud.death_card.get("_more") as Label
	if more != null:
		var last := _hud.death_card._row_labels[3][0] as Label
		what += _eq("under the last row", more.position.y >= last.position.y + 14.0, true)
		what += _eq("above the buttons", more.position.y + more.size.y <= _hud.death_card.size.y - HudDeathCard.BTN_H - 2.0 + 0.5, true)
	_case("c5_five_paid", what)


## c6: the ion rule's words for a ship that dies by function, and today's for another.
func _c6_ion() -> void:
	var s := {"total": 100.0, "ion": 50.0}
	var what := _eq("model", DeathRecap.rule_note(s, {"model": true})["text"], W_ION)
	what += _eq("today", DeathRecap.rule_note(s, {})["text"], "Ion: drains shields only, your hull is safe")
	_case("c6_ion", what)


# --- the words and the wing ------------------------------------------------------------

## w1: the three help sentences that change with the switch.
func _w1_help() -> void:
	Game.variants[SWITCH] = "on"
	var all := _help_texts()
	var what := _eq("new", [all.contains(W_ARC), all.contains(W_SHIELDS), all.contains(W_REPAIR)], [true, true, true])
	what += _eq("old", [all.contains("The arc shows hull."), all.contains("exposes your hull"), all.contains("repairs your hull")], [false, false, false])
	_case("w1_help", what)


## w2: the kit, the ring's part, the logistics special and the repair bay, with the switch on and off.
func _w2_words() -> void:
	var what := _eq("kit", _ask("res://scripts/data/items.gd", "kit_blurb", [true]), W_KIT)
	what += _eq("kit off", _ask("res://scripts/data/items.gd", "kit_blurb", [false]), Items.KIT["blurb"])
	what += _eq("ring", _ask("res://scripts/data/ship_ring_parts.gd", "label_of", ["hull_arc", true]), W_RING)
	what += _eq("ring off", _ask("res://scripts/data/ship_ring_parts.gd", "label_of", ["hull_arc", false]), "Hull arc")
	for hid: String in Ships.HULLS:
		if String(Ships.HULLS[hid].get("special", "")) == "emergency_repair":
			what += _eq("special", _ask("res://scripts/data/ships.gd", "special_info", [hid, true]), W_SPECIAL)
			what += _eq("special off", _ask("res://scripts/data/ships.gd", "special_info", [hid, false]), Ships.HULLS[hid]["special_info"])
	var bay_on := str(_ask("res://scripts/ui/admiral_board_build.gd", "bay_words", [true]))
	var bay_off := str(_ask("res://scripts/ui/admiral_board_build.gd", "bay_words", [false]))
	what += _eq("bay", bay_on.contains(W_BAY), true)
	what += _eq("bay off", bay_off.contains("Drones heal hull only while"), true)
	what += _eq("bay repairs", bay_on.contains("Its repair drones repair nearby friendly ships."), true)
	what += _eq("bay off heals", bay_off.contains("Its repair drones heal nearby friendly ships."), true)
	_case("w2_words", what)


## w3: a wingman with an open breach gets the chip's sign, a whole one does not.
func _w3_wing() -> void:
	var strip: WingStrip = null
	for c in _hud.status.get_children():
		if c is WingStrip:
			strip = c as WingStrip
	var s := _launch("flak", world.human_team)
	var rec := Squad.new()
	rec.team = world.human_team
	rec.owner_seat = world.human.slot
	rec.slot_index = 0
	rec.hull_id = "flak"
	s.profile.slot = Squads.CREW_SLOT_BASE + rec.owner_seat * 10
	s.profile.is_crew = true
	var whole: Dictionary = strip._chip_of(world, rec)
	_hole(s, 0)
	var holed: Dictionary = strip._chip_of(world, rec)
	_case("w3_wing", _eq("chip", [whole.get("state", ""), holed.get("state", "")], ["flying", "flying"]) + _eq("sign", [whole.get("leak", false), holed.get("leak", false)], [false, true]))


# --- a ship lost with its crew -----------------------------------------------------

## c9 to c11: two teammates lose their ships, one with its crew gone and no last shot (ShipLife.slow_note) and one to a shot.
## The words above the death card while watching, the teammate button's tip and the feed line for an Admiral's ship say
## the first lost its crew and the second was shot down.
func _c9_to_c11_lost_crew() -> void:
	var first := _launch("destroyer", world.human_team)
	var second := _launch("destroyer", world.human_team)
	var lost := first.profile
	var shot := second.profile
	# The first two seats of the button row.
	lost.slot = -2
	shot.slot = -1
	world.combat.kill(first, ShipLife.slow_note(first))
	var hit := DamageInfo.new()
	hit.source_team = _enemy()
	world.combat.kill(second, hit)
	var card := _hud.death_card
	var above: Array = []
	for p: PilotProfile in [lost, shot]:
		world.camera.watch_info = {"name": p.callsign, "hull": "Destroyer", "profile": p}
		card._watch_words()
		above.append(card._watch_label.text)
	world.camera.watch_info = {}
	_case("c9_watch_words", _eq("lost", above[0], "%s lost the crew" % lost.callsign) + _eq("shot", above[1], "%s was shot down" % shot.callsign))
	card._teammate_row()
	var tips: Array = []
	var want: Array = []
	for p: PilotProfile in [lost, shot]:
		var i := card._mates.find(p)
		tips.append(card._mate_btns[i].tooltip_text if i >= 0 and i < card._mate_btns.size() else "no button")
		var back := int(ceil(maxf(p.respawn_t, HudBanner.launch_wait(world, p))))
		want.append("%s: %s, back in %d s" % [p.callsign, "crew lost" if p == lost else "shot down", back])
	_case("c10_button_tip", _eq("lost", tips[0], want[0]) + _eq("shot", tips[1], want[1]))
	var said: Array = []
	var ear := func(text: String, _tone: String, _team: int) -> void:
		said.append(text)
	var field := AdmiralField.new(world, world.human_team)
	Events.feed.connect(ear)
	for p: PilotProfile in [lost, shot]:
		field.profile = p
		field.on_trip = true
		field.trip = {"start": world.time, "reason": "defend", "hull": "destroyer", "resupplies": 0}
		field._end("destroyed")
	Events.feed.disconnect(ear)
	var side: String = Rules.TEAM_DISPLAY[world.human_team]
	_case("c11_admiral_feed", _eq("lines", said, ["The %s admiral's ship lost its crew." % side, "The %s admiral's ship was shot down." % side]))
