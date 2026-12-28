extends Node
## WHAT THIS IS: checks that a refusal by hidden enemy ships gives no number, that a pilot held by a systems failure is told so,
## and that a shield zone holding anything draws a bar.
##
## HOW IT WORKS: once the HUD exists and the human's ship flies, three groups run: A the build refusal (enemy ships made here,
## their sight mask set by hand), B the target card's fills and bar lengths, C the banner, hangar button and death card with its
## Shop button (failure time and countdowns set by hand). Words are read in the frame they are set. A run must make
## EXPECTED_CHECKS checks (7 + 8 + 15).
##
## HOW TO RUN IT:
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --no-admiral-ai --seed=7 --test=seenfaults_check
## and a second time with --variant=buyback:on added.
##
## HOW TO READ THE OUTPUT: a "seenfaults_check: FAIL <what>" line for each difference, then "seenfaults_check: N checks, K failures"
## (and, only when K is 0, "seenfaults_check: 0 failures"); after 150 s of real time "seenfaults_check: timeout". The
## "seenfaults_check: WORD" lines are not checks: they print the words a player reads.
##
## WHO USES IT: main.gd loads it for --test=seenfaults_check.

## How many checks one run must make.
const EXPECTED_CHECKS := 30

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## True once the groups have started.
var _started := false
## The HUD, once it exists.
var _hud: Hud


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	get_tree().root.size = Vector2i(1280, 720)


## Time out after 150 s of real time; start once the HUD exists and the human's ship flies.
func _process(_dt: float) -> void:
	if world == null:
		return
	if Time.get_ticks_msec() > 150000:
		print("seenfaults_check: timeout")
		get_tree().quit()
		return
	if _started:
		return
	_hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _hud == null or world.camera == null or world.camera.followed() == null:
		return
	_started = true
	_run()


## The three groups, the count line and quit.
func _run() -> void:
	for i in 3:
		await get_tree().process_frame
	_group_build()
	_group_card()
	await _group_banner()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("seenfaults_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("seenfaults_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("seenfaults_check: 0 failures")
	get_tree().quit()


## Count one check; say what failed.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("seenfaults_check: FAIL %s" % what)


## A pilot ship of `team` standing at `pos`, without a driver.
func _ship(team: int, pos: Vector2) -> Ship:
	var p := PilotProfile.new("Seen%d" % world.profiles.size(), team, 20 + world.profiles.size(), false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	var s := world.launch(p)
	s.controller = null
	s.global_position = pos
	s.velocity = Vector2.ZERO
	return s


## Set whether the human's team sees `u` right now.
func _seen(u: Unit, on: bool) -> void:
	var bit := 1 << world.human_team
	if on:
		u.visible_mask |= bit
	else:
		u.visible_mask &= ~bit


## True if `s` holds any digit.
func _has_digit(s: String) -> bool:
	for c in "0123456789":
		if s.contains(c):
			return true
	return false


## Group A: 7 checks, the reason a turret build is refused, at two sites far apart.
func _group_build() -> void:
	var me: int = world.human_team
	var foe: int = Rules.enemy_of(me)
	var a: ResourceNode = null
	var b: ResourceNode = null
	for n: ResourceNode in world.nodes:
		if n.free_slot() < 0 or n.build_blocker(me, "pd") != "":
			continue
		if a == null:
			a = n
		elif b == null and n.global_position.distance_to(a.global_position) > float(a.site.build_radius) + float(n.site.build_radius) + 400.0:
			b = n
	_expect(a != null and b != null, "clean site: two sites far apart where we may build")
	if a == null or b == null:
		return
	var a1 := _ship(foe, a.global_position + Vector2(300.0, 0.0))
	var b1 := _ship(foe, b.global_position + Vector2(400.0, 0.0))
	var b2 := _ship(foe, b.global_position + Vector2(100.0, 0.0))
	var b3: Minion = world.spawn_minion(foe, "fighter", b.lane, b.global_position + Vector2(0.0, 200.0))
	b3.global_position = b.global_position + Vector2(0.0, 200.0)
	world.registry.rebuild_hashes()
	for u: Unit in [a1, b1, b2, b3]:
		_seen(u, false)
	var one := a.build_blocker(me, "pd")
	var three := b.build_blocker(me, "pd")
	print("seenfaults_check: WORD hidden build: %s" % one)
	_expect(one.begins_with("Enemy ships are too close") and not _has_digit(one), "hidden one: no number ('%s')" % one)
	_expect(three == one and not _has_digit(three), "hidden three: reads as one does ('%s')" % three)
	var desk := world.command.turret_blocker(me, a.node_id, "pd")
	_expect(desk.begins_with("Enemy ships are too close") and not _has_digit(desk), "command desk: the same words ('%s')" % desk)
	_expect(desk != "" and OrderKinds.reason_code(desk) == "time", "still refused: code time ('%s')" % OrderKinds.reason_code(desk))
	_seen(a1, true)
	var seen := a.build_blocker(me, "pd")
	print("seenfaults_check: WORD seen build: %s" % seen)
	_expect(seen.begins_with("Enemy ships are too close: 1 pilot ship within "), "seen one: counted ('%s')" % seen)
	_seen(b1, true)
	var mixed := b.build_blocker(me, "pd")
	var want: String = "Enemy ships are too close: 1 pilot ship within %s, nearest %s" % [Util.money(b.site.build_radius), Util.money(b1.global_position.distance_to(b.global_position))]
	_expect(mixed == want, "seen among hidden: only the seen one ('%s', wanted '%s')" % [mixed, want])
	for u: Unit in [a1, b1, b2, b3]:
		world.combat.kill_silently(u)
	world.registry.rebuild_hashes()


## Group B: 8 checks, the target card's shield bars: nothing, a tiny amount, one 64th, half, then full, and the drawn lengths.
func _group_card() -> void:
	var card: TargetCard = null
	for c in _hud.get_children():
		if c is TargetCard:
			card = c
	var mine: Ship = world.camera.followed()
	var foe := _ship(Rules.enemy_of(world.human_team), mine.global_position + Vector2(500.0, 0.0))
	var sh := foe.shields
	_seen(foe, true)
	mine.controls.target_id = foe.uid
	sh.values[0] = 0.0
	sh.values[1] = sh.cap(1) * 0.001
	sh.values[2] = sh.cap(2) * 1.001 / 64.0
	sh.values[3] = sh.cap(3) * 0.501
	card._process(0.0)
	_expect(sh.cap(0) > 0.0 and float(card._fills[0]) == 0.0, "empty zone: no bar (%.4f)" % float(card._fills[0]))
	_expect(is_equal_approx(float(card._fills[1]), 1.0 / 64.0), "tiny zone: the smallest bar (%.4f)" % float(card._fills[1]))
	_expect(is_equal_approx(float(card._fills[2]), 1.0 / 64.0), "one step: the smallest bar (%.4f)" % float(card._fills[2]))
	_expect(is_equal_approx(float(card._fills[3]), 0.5), "half zone: half (%.4f)" % float(card._fills[3]))
	sh.values[3] = sh.cap(3) * 1.001
	card._process(0.0)
	_expect(is_equal_approx(float(card._fills[3]), 1.0), "full zone: full (%.4f)" % float(card._fills[3]))
	mine.controls.target_id = -1
	world.combat.kill_silently(foe)
	_bar_lengths(card)


## 3 checks of the half length the frame draws (TargetCard.bar_half) at the smallest frame, for all four sides. It is asked
## by name, so a card without it fails these checks and does not break the script.
func _bar_lengths(card: TargetCard) -> void:
	var known: bool = card.has_method("bar_half")
	var h: float = TargetCard.FRAME_MIN * 0.5
	var least := 1000.0
	var full_ok := known
	var none_ok := known
	for k in 4:
		if not known:
			least = 0.0
			break
		var upright: bool = k == Rules.ZONE_FRONT or k == Rules.ZONE_REAR
		var reach: float = h * tan(TargetCard.front_half_angle()) if upright else h
		least = minf(least, float(card.call("bar_half", k, h, 1.0 / 32.0)))
		full_ok = full_ok and float(card.call("bar_half", k, h, 1.0)) == reach - TargetCard.CORNER_GAP
		none_ok = none_ok and float(card.call("bar_half", k, h, 0.0)) == 0.0
	_expect(least >= 1.5, "short bar: a 32nd can be seen (half length %.3f)" % least)
	_expect(full_ok, "full bar: as long as before")
	_expect(none_ok, "no bar: nothing has no length")


## True when the death card's Shop button is shut and says why.
func _shop_shut() -> bool:
	var b: Button = _hud.death_card._shop
	return b.disabled and b.tooltip_text == "The hangar is shut while our mothership's systems fail."


## True when the death card's Shop button works, with its everyday tooltip.
func _shop_open() -> bool:
	var b: Button = _hud.death_card._shop
	return not b.disabled and b.tooltip_text == "Open the hangar and shop while you wait."


## Set the mothership's failure time and both dead pilots' countdowns, then refresh the banner, the hangar and the death card.
func _times(fail_s: float, count_s: float, mate: PilotProfile) -> void:
	world.mothership(world.human.team).failure_t = fail_s
	world.human.respawn_t = count_s
	mate.respawn_t = count_s
	_hud.banner.refresh()
	if _hud.hangar != null:
		_hud.hangar._refresh()
	_hud.death_card.refresh(true)


## The death card's button of teammate `mate`, or null.
func _mate_button(mate: PilotProfile) -> Button:
	var i: int = _hud.death_card._mates.find(mate)
	if i < 0 or i >= _hud.death_card._mate_btns.size():
		return null
	return _hud.death_card._mate_btns[i]


## Group C: 15 checks, what is read while the human and a teammate are dead and the mothership's systems are down.
func _group_banner() -> void:
	var h: PilotProfile = world.human
	var ms: Mothership = world.mothership(h.team)
	var mate: PilotProfile = null
	for p: PilotProfile in world.profiles:
		if p != h and p.team == h.team and not p.is_crew and p.role != "admiral":
			mate = p
			break
	world.combat.kill(h.ship, DamageInfo.new())
	if mate.ship != null and is_instance_valid(mate.ship) and mate.ship.alive:
		world.combat.kill(mate.ship, DamageInfo.new())
	mate.state = "dead"
	_hud._open_hangar()
	_times(0.0, 20.0, mate)
	var shop_before := _shop_open()
	_expect(_hud.banner._title.text == "Respawning in 20s", "before: the countdown as ever ('%s')" % _hud.banner._title.text)
	_times(30.0, 1.0, mate)
	var title: String = _hud.banner._title.text
	var sub: String = _hud.banner._sub.text
	print("seenfaults_check: WORD held title: %s" % title)
	print("seenfaults_check: WORD held line: %s" % sub)
	_expect(title.begins_with("Launch waits") and title.ends_with(": 30s"), "waiting title: the failure's seconds ('%s')" % title)
	_expect(not sub.contains("shop while you wait") and not sub.contains("Respawn in"), "waiting words: no shopping or countdown ('%s')" % sub)
	_expect(sub.contains("no repair bay is ready") and not sub.contains("we have no repair bay"), "held words: no bay is ready ('%s')" % sub)
	var shop: Button = _hud.death_card._shop
	print("seenfaults_check: WORD held shop tip: %s" % shop.tooltip_text)
	var shut_held := _shop_shut()
	_expect(shut_held, "held shop: shut, and says why (disabled %s, '%s')" % [shop.disabled, shop.tooltip_text])
	var launch_words: String = _hud.hangar._launch.text if _hud.hangar != null else ""
	_expect(launch_words != "" and not launch_words.begins_with("Respawn"), "waiting hangar: no countdown on the button ('%s')" % launch_words)
	var btn := _mate_button(mate)
	_expect(btn != null and btn.text.ends_with(" 30s") and btn.tooltip_text.ends_with("back in 30 s"), "waiting death card: counts the failure ('%s')" % (btn.tooltip_text if btn != null else "no button"))
	# The scoreboard's status of both held pilots (the human and the teammate) counts the failure too.
	_hud._show_scoreboard(true)
	var held_rows := 0
	if _hud.scoreboard != null:
		_hud.scoreboard._refresh()
		for n: Node in _hud.scoreboard.find_children("*", "Label", true, false):
			if (n as Label).text == "Respawn in 30s":
				held_rows += 1
	_expect(held_rows >= 2, "waiting scoreboard: both held pilots count the failure (%d rows read Respawn in 30s)" % held_rows)
	_hud._show_scoreboard(false)
	_times(10.0, 20.0, mate)
	_expect(_hud.banner._title.text == "Respawning in 20s", "countdown outlasts: holds nobody ('%s')" % _hud.banner._title.text)
	var bay: RepairBay = world.spawn_bay(h.team, ms.global_position + Vector2(600.0, 0.0))
	bay.state = "anchored"
	_times(30.0, 8.0, mate)
	_expect(_hud.banner._title.text == "Respawning in 8s", "with a bay: the countdown stays ('%s')" % _hud.banner._title.text)
	var bay_sub: String = _hud.banner._sub.text
	print("seenfaults_check: WORD bay line: %s" % bay_sub)
	var hangar_mode: String = _hud.hangar.mode() if _hud.hangar != null else ""
	var bay_words: bool = bay_sub.contains("Gear is kept. The hangar is shut until our mothership's systems are back.") and not bay_sub.contains("press B to shop") and not bay_sub.contains("Buyback")
	_expect(not ms.available() and hangar_mode == "offline" and bay_words, "bay words: the hangar is shut, no shop or buyback (hangar %s, '%s')" % [hangar_mode, bay_sub])
	var shut_bay := _shop_shut()
	_expect(shut_bay, "bay shop: shut, and says why (disabled %s, '%s')" % [shop.disabled, shop.tooltip_text])
	world.combat.kill_silently(bay)
	_times(0.0, 1.0, mate)
	_expect(shop_before and shut_held and shut_bay and _shop_open(), "shop again: open with a working mothership, shut in between (before %s, now disabled %s)" % [shop_before, shop.disabled])
	btn = _mate_button(mate)
	_expect(_hud.banner._title.text == "Respawning in 1s" and btn != null and btn.text.ends_with(" 1s"), "after: the countdown reads again ('%s')" % _hud.banner._title.text)
	if _hud.hangar != null:
		_hud.hangar.visible = false
	_times(30.0, 0.01, mate)
	for i in 3:
		await get_tree().physics_frame
	_expect(h.state == "dead" and h.respawn_t > 0.9 and h.respawn_t <= 1.0, "rule unchanged: checked again after 1 s (%s, %.3f)" % [h.state, h.respawn_t])
