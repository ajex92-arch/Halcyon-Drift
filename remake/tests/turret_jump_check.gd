extends Node
## WHAT THIS IS: the check of a human pilot's hyperspace jumps to a turret: the hangar's row of sites, the jump, the texts
## that name the place, the message when the site is destroyed, and the row's fit at 1280x720. It also checks that every
## lane turret site's name says the lane the site stands on.
##
## HOW IT WORKS: setup() sizes the window, gives the human's team the Hyperspace Module, places repair bays and builds or
## destroys turrets of that team, and drives the real hangar: it reads the row's buttons and presses them by their
## "pressed" signal (a mouse click is not simulated). New names are reached by name behind a guard, so the check parses on
## a game without them and is then red on its own FAIL lines. EXPECTED_CHECKS is the number of checks a run must make:
## 6 row + 8 fit + 6 jump + 4 lost site + 3 big hull + 5 words and computer + 1 lane names + 4 wing + 9 failure
## + 4 bay words + 5 refused + 2 scoreboard = 57. A different count is itself a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/; the default map):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --bot=input --force-hud --seed=7 --test=turret_jump_check
## and the same with --role=admiral. With a window and --shots=<dir> it also saves two pictures of the hangar.
##
## HOW TO READ THE OUTPUT: a "turret_jump_check: FAIL <what>" line for each difference, then "turret_jump_check: N checks,
## K failures" (and, only when K is 0, "turret_jump_check: 0 failures"). The "turret_jump_check: FIT" line is numbers.
##
## WHO USES IT: main.gd loads it for --test=turret_jump_check; a check list may run it. It changes the human pilot, the
## team's bays and turrets and, for a moment, the match's features, so it is only for this check.

## How many checks one run must make.
const EXPECTED_CHECKS := 57
## The window the fit is measured in.
const WINDOW := Vector2i(1280, 720)
## The turrets a team can own on the default map (9 lane sites and 4 jungle sites).
const MOST_TURRETS := 13
## The words the game should show (draft).
const LOST := "Your jump site was destroyed: you launched at the mothership."
const LEFT_OUT := "Turrets outside the lanes are left out for this ship."
const GONE := "The jump site is gone: you'll arrive at the mothership."
## The banner's title while a begun jump waits for the mothership's systems.
const WAIT := "Launch waits for the mothership's systems: %ds"
## The banner's line and the hangar's words when a repair bay will launch a jump whose site is gone.
const BAY_GONE := "The jump site is gone: you'll arrive at the repair bay at %s."
const BAY_STATUS := "the jump site is gone, arriving at the repair bay at %s in "
## The message after such a launch.
const BAY_NEWS := "Your jump site was destroyed: you launched from the repair bay at %s."
## Why a new jump is refused while the mothership's systems fail.
const SHUT := "The mothership is offline"

## The running match (set by setup()).
var world: World
## The HUD and its hangar.
var hud: Hud
var hg: Hangar
## The human's team.
var team := 0
## Every toast shown since setup().
var toasts: Array = []
## The hangar's launch script.
var lib: Script
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF
	lib = load("res://scripts/ui/hangar_launch.gd") as Script
	get_tree().root.size = WINDOW
	await _frames(30)
	hud = get_tree().root.find_child("Hud", true, false) as Hud
	_expect(hud != null and world.human != null, "seat: no HUD or no human seat")
	if hud != null and world.human != null:
		team = world.human.team
		Events.toast.connect(func(text: String) -> void: toasts.append(text))
		HumanCmd.run(world, "buy_hull", ["fighter"])
		await _group_row()
		await _group_fit()
		await _group_jump()
		await _group_lost()
		await _group_big()
		_group_words()
		_group_control()
		_group_names()
		await _group_wing()
		await _group_failure()
		await _group_bay_words()
		await _group_refused()
		await _group_board()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("turret_jump_check: FAIL count: %d checks, %d expected" % [checks, EXPECTED_CHECKS])
	print("turret_jump_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("turret_jump_check: 0 failures")
	get_tree().quit()


func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("turret_jump_check: FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _physics(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


## Open the hangar if it is closed, bring it up to date and let it lay out.
func _show() -> void:
	var ts: TeamState = world.teams[team]
	ts.treasury = 0.0
	hud._open_hangar()
	hg = hud.hangar
	hg._refresh()
	await _frames(4)


## The row's buttons, in order.
func _buttons() -> Array[Button]:
	var out: Array[Button] = []
	var row := hg.get("_bay_row") as Container
	for c in row.get_children():
		if c is Button and not c.is_queued_for_deletion():
			out.append(c as Button)
	return out


func _texts() -> Array:
	var out: Array = []
	for b: Button in _buttons():
		out.append(b.text)
	return out


func _first(prefix: String) -> Button:
	for b: Button in _buttons():
		if b.text.begins_with(prefix):
			return b
	return null


func _label(text: String) -> bool:
	var row := hg.get("_bay_row") as Container
	for c in row.get_children():
		if c is Label and not c.is_queued_for_deletion() and (c as Label).text == text:
			return true
	return false


func _place(u: Unit) -> String:
	return Rules.display_label(world.place_name(u.global_position))


## Our finished turrets, the one nearest the enemy mothership's start first.
func _turrets() -> Array:
	var out: Array = []
	for t: Turret in world.turrets:
		if t.alive and t.team == team and t.is_built():
			out.append(t)
	var aim: Vector2 = world.map.mothership_pos[1 - team]
	var nearer := func(x: Turret, y: Turret) -> bool:
		return x.global_position.distance_squared_to(aim) < y.global_position.distance_squared_to(aim)
	out.sort_custom(nearer)
	return out


func _bays() -> Array:
	var out: Array = []
	for b: RepairBay in world.bays:
		if b.team == team and b.alive and b.is_anchored():
			out.append(b)
	return out


func _has(name_of: String) -> bool:
	for m: Dictionary in lib.get_script_method_list():
		if str(m["name"]) == name_of:
			return true
	return false


## The texts the row should show: one per repair bay, then one per turret of `turrets`.
func _want(turrets: Array) -> Array:
	var out: Array = []
	for b: RepairBay in _bays():
		out.append("Repair bay at %s" % _place(b))
	var names: Array = []
	for t: Turret in turrets:
		names.append(_place(t))
	if _has("turret_texts"):
		out.append_array(lib.call("turret_texts", names))
	else:
		for n: String in names:
			out.append("Turret at %s" % n)
	return out


## An anchored repair bay of ours at our inner turret site of `lane`.
func _add_bay(lane: String) -> void:
	for n: ResourceNode in world.nodes:
		if n.node_kind == "inner" and n.side == team and n.node_id.ends_with("_%s_inner" % lane):
			var at := n.global_position
			var b := world.spawn_bay(team, at)
			b.global_position = at
			b.anchor = at
			b.state = "anchored"
			return


## A finished turret of ours on every free site we may build on.
func _fill_sites() -> void:
	for n: ResourceNode in world.nodes:
		if n.free_slot() >= 0 and n.build_blocker(team, "pd") == "":
			world.spawn_turret(team, n, n.free_slot(), "pd", true)


## Destroy our turrets beyond the first `keep` of the row's order.
func _keep_turrets(keep: int) -> void:
	var list := _turrets()
	for i in range(keep, list.size()):
		world.combat.kill_silently(list[i])
	await _physics(3)


## Put the human back in the dock: take the ship away without a death.
func _home() -> void:
	var p := world.human
	if p.ship != null and is_instance_valid(p.ship):
		world.combat.kill_silently(p.ship)
	p.ship = null
	p.state = "docked"
	p.respawn_t = 0.0
	p.spool_bay = null
	p.spool_site = null
	if p.role == "admiral":
		var ts: TeamState = world.teams[team]
		ts.admiral_docked = true
	await _physics(3)


## With a window and --shots=<dir>: save the screen as <dir>/turretjump_<seat>_<what>.png.
func _shot(what: String) -> void:
	var dir: Variant = Game.opt("shots")
	if not (dir is String) or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "%s/turretjump_%s_%s.png" % [dir, world.human_role, what]
	get_viewport().get_texture().get_image().save_png(path)
	print("turret_jump_check: PICTURE ", path)


## R1, R2: what the row lists.
func _group_row() -> void:
	var ts: TeamState = world.teams[team]
	_add_bay("top")
	ts.facilities.erase("hyperspace")
	await _show()
	_expect(_buttons().is_empty(), "row off: no module, %d buttons" % _buttons().size())
	ts.facilities["hyperspace"] = true
	await _show()
	var all := _want(_turrets())
	_expect(_turrets().size() == 9 and _texts() == all, "row sites: %s" % str(_texts()))
	var half: Turret = null
	for n: ResourceNode in world.nodes:
		if n.node_kind == "jungle_team" and n.side == team and n.free_slot() >= 0:
			half = world.spawn_turret(team, n, n.free_slot(), "pd", false)
			break
	await _show()
	_expect(half != null and not half.is_built() and _texts() == all, "row unfinished: %s" % str(_texts()))
	if half != null:
		world.combat.kill_silently(half)
		await _physics(3)
	var rule: Variant = world.features["redeploy"]
	world.features.erase("redeploy")
	hg._refresh()
	var plain := _texts()
	world.features["redeploy"] = rule
	hg._refresh()
	await _frames(4)
	_expect(plain == _want([]), "row no rule: %s" % str(plain))
	var first: Turret = _turrets()[0]
	world.combat.kill_silently(first)
	await _physics(3)
	await _show()
	_expect(_turrets().size() == 8 and _texts() == _want(_turrets()), "row turret dies: %s" % str(_texts()))


## R3: the fit.
func _group_fit() -> void:
	await _keep_turrets(0)
	await _show()
	var one := hg.get_global_rect()
	_add_bay("mid")
	_fill_sites()
	await _keep_turrets(3)
	await _show()
	var small := _texts()
	_expect(small == _want(_turrets()) and small.size() == 5, "row two bays three turrets: %s" % str(small))
	await _shot("2bays3turrets")
	_add_bay("bot")
	_fill_sites()
	await _show()
	var full := hg.get_global_rect()
	var vp := get_tree().root.get_visible_rect()
	var scroll := hg.get_node_or_null("Col/BayScroll") as ScrollContainer
	var cards := hg.get_node("Col/Scroll") as ScrollContainer
	var list := _buttons()
	var row_size: Vector2 = scroll.size if scroll != null else Vector2.ZERO
	print("turret_jump_check: FIT window %s hangar one line %s, full %s, row %s, cards %s, buttons %d" % [str(vp.size), str(one), str(full), str(row_size), str(cards.size), list.size()])
	_expect(_turrets().size() == MOST_TURRETS and list.size() == MOST_TURRETS + 3, "fit sites: %d turrets, %d buttons" % [_turrets().size(), list.size()])
	_expect(full.end.y <= one.end.y + 0.5, "fit height: %.1f over %.1f" % [full.end.y, one.end.y])
	_expect(full.end.x <= minf(one.end.x, vp.end.x) + 0.5 and full.position.x >= one.position.x - 0.5, "fit width: %s against %s" % [str(full), str(one)])
	_expect(row_size.y > 30.5 and row_size.y <= 102.5, "fit wrap: the row is %s" % str(row_size))
	var outside := 0
	if scroll != null:
		var box := scroll.get_global_rect()
		for b: Button in list:
			var r := b.get_global_rect()
			if r.position.x < box.position.x - 0.5 or r.end.x > box.end.x + 0.5:
				outside += 1
	_expect(scroll != null and outside == 0, "fit inside: %d buttons past the row's edge" % outside)
	var below := true
	if scroll != null and not list.is_empty():
		scroll.scroll_vertical = 100000
		await _frames(2)
		var last: Button = list.back()
		below = last.get_global_rect().end.y > scroll.get_global_rect().end.y + 0.5
		scroll.scroll_vertical = 0
		await _frames(2)
	_expect(not below, "fit last: the last button cannot be scrolled into view")
	_expect(cards.size.y >= 167.5, "fit cards: the card area is %.1f" % cards.size.y)
	await _shot("most")


## R2 press and R5.
func _group_jump() -> void:
	await _home()
	await _show()
	var target: Turret = _turrets()[0]
	var place := _place(target)
	var p := world.human
	var b := _first("Turret at ")
	if b != null:
		b.pressed.emit()
	_expect(p.state == "spooling" and p.spool_site == target and p.respawn_t > 3.9 and p.respawn_t <= 4.0 and not hg.visible, "jump starts: %s %.2f" % [p.state, p.respawn_t])
	await _show()
	var sub := hg.get("_sub") as Label
	_expect(sub.text.begins_with("Hyperspace drive spooling: jumping to the turret at %s in " % place), "status turret: %s" % sub.text)
	hud.banner.refresh()
	var line := hud.banner.get("_sub") as Label
	_expect(line.text == "You'll arrive beside the turret at %s." % place, "banner turret: %s" % line.text)
	if p.state == "spooling":
		p.respawn_t = 0.05
	await _physics(8)
	var near: float = INF
	if p.ship != null and is_instance_valid(p.ship):
		near = p.ship.global_position.distance_to(target.global_position)
	_expect(p.state == "flying" and near < 450.0, "jump lands: %s, %.0f from the turret" % [p.state, near])
	await _home()
	await _show()
	var bay: RepairBay = _bays()[0]
	var bay_place := _place(bay)
	var bb := _first("Repair bay at %s" % bay_place)
	if bb != null:
		bb.pressed.emit()
	await _show()
	_expect(sub.text.begins_with("Hyperspace drive spooling: jumping to the repair bay at %s in " % bay_place), "status bay: %s" % sub.text)
	hud.banner.refresh()
	_expect(line.text == "You'll arrive beside the repair bay at %s." % bay_place, "banner bay: %s" % line.text)


## R6: the site is destroyed while the drive spools.
func _group_lost() -> void:
	await _home()
	await _show()
	var p := world.human
	var target: Turret = _turrets()[0]
	var before := toasts.count(LOST)
	var b := _first("Turret at ")
	if b != null:
		b.pressed.emit()
	var pressed := p.state == "spooling" and p.spool_site == target
	if pressed:
		world.combat.kill_silently(target)
	await _physics(3)
	await _show()
	hud.banner.refresh()
	var line := hud.banner.get("_sub") as Label
	var sub := hg.get("_sub") as Label
	_expect(pressed and line.text == GONE, "gone banner: %s" % line.text)
	_expect(pressed and sub.text.contains("the jump site is gone"), "gone status: %s" % sub.text)
	if p.state == "spooling":
		p.respawn_t = 0.05
	await _physics(8)
	_expect(pressed and p.state == "flying" and toasts.count(LOST) == before + 1, "lost message: %s, %d" % [p.state, toasts.count(LOST) - before])
	await _home()
	var redeploy := world.features["redeploy"] as RedeployFeature
	var cpu := PilotProfile.new("turretjump-cpu", team, 3, false)
	cpu.hull_id = "fighter"
	cpu.role = "mid"
	world.profiles.append(cpu)
	world.pilot_ai[cpu] = PilotAI.new(world, cpu)
	var other: Turret = _turrets()[0]
	before = toasts.count(LOST)
	var why := redeploy.start(cpu, other)
	world.combat.kill_silently(other)
	await _physics(3)
	cpu.respawn_t = 0.05
	await _physics(8)
	_expect(why == "" and cpu.state == "flying" and toasts.count(LOST) == before, "cpu silent: '%s' %s, %d messages" % [why, cpu.state, toasts.count(LOST) - before])


## R4: a hull that needs the open lanes.
func _group_big() -> void:
	await _home()
	_fill_sites()
	var p := world.human
	p.hull_id = "destroyer"
	await _show()
	var all := _turrets()
	var open: Array = []
	for t: Turret in all:
		if world.map.in_open_lane(t.global_position):
			open.append(t)
	_expect(open.size() < all.size() and _texts() == _want(open), "big row: %s" % str(_texts()))
	_expect(_label(LEFT_OUT), "big says so: no line")
	p.hull_id = "fighter"
	await _show()
	_expect(_texts() == _want(all) and not _label(LEFT_OUT) and all.size() == MOST_TURRETS, "small row: %s" % str(_texts()))


## R2's tie names and R6's words.
func _group_words() -> void:
	var got: Array = []
	if _has("turret_texts"):
		got = lib.call("turret_texts", ["A", "B", "A"])
	_expect(got == ["Turret at A (1)", "Turret at B", "Turret at A (2)"], "tie names: %s" % str(got))
	var why := HumanCmd.run(world, "hyperspace", [-5])
	_expect(why == "That repair bay or turret is gone", "refusal: %s" % why)
	var card := Tech.facility_blurb("hyperspace")
	_expect(card.contains("repair bay or turret"), "card text: %s" % card)


func _site_text(u: Unit) -> String:
	if u == null:
		return "none"
	return "%s at %s" % ["bay" if u is RepairBay else "turret", _place(u)]


## R7: the computer's own choice. With its team defending at our farthest jungle turret, a strike craft picks that
## turret and a larger hull does not.
func _group_control() -> void:
	var redeploy := world.features["redeploy"] as RedeployFeature
	var ts: TeamState = world.teams[team]
	var ms := world.mothership(team)
	var far: Turret = null
	for t: Turret in _turrets():
		if world.map.in_open_lane(t.global_position):
			continue
		if far == null or t.global_position.distance_to(ms.global_position) > far.global_position.distance_to(ms.global_position):
			far = t
	var cpu := PilotProfile.new("turretjump-pick", team, 3, false)
	cpu.hull_id = "fighter"
	cpu.role = "mid"
	var brain := PilotAI.new(world, cpu)
	ts.defend_point = far.global_position if far != null else Vector2.INF
	ts.defend_until = world.time + 60.0
	var small := redeploy.pick_site(brain)
	_expect(far != null and small == far, "control small: %s" % _site_text(small))
	cpu.hull_id = "destroyer"
	var big := redeploy.pick_site(brain)
	_expect(far != null and big != far and (big == null or world.map.in_open_lane(big.global_position)), "control big: %s" % _site_text(big))


## Every lane turret site's shown name, both teams, says the lane the site stands on. The lane comes from the place, not
## from the name or the node's own lane field: world.map.lane_for(p) returns the id ("top", "mid" or "bot") of the lane
## whose centre line is nearest to p, so it also serves a site that stands beside its lane. 9 sites a team: 18.
func _group_names() -> void:
	var looked := 0
	var wrong: Array = []
	for n: ResourceNode in world.nodes:
		if not MapLayout.LANE_SITE_LABELS.has(n.node_kind):
			continue
		looked += 1
		var lane: String = world.map.lane_for(n.global_position)
		var label := str(MapLayout.LANES[lane]["label"]).trim_suffix(" lane")
		var shown := Rules.display_label(n.node_name)
		if not shown.contains(" %s " % label):
			wrong.append("%s stands on the %s lane" % [shown, label])
	_expect(looked == 18 and wrong.is_empty(), "names lane: %d sites, %d wrong: %s" % [looked, wrong.size(), str(wrong.slice(0, 3))])


## Team `t`'s mothership systems fail for `secs` seconds (0: they work again).
func _fail(t: int, secs: float) -> void:
	world.mothership(t).failure_t = secs


## Pilot `q`'s jump finishes now, as MatchRules does it at the end of the spool.
func _land(q: PilotProfile) -> void:
	q.state = "docked"
	q.respawn_t = 0.0
	(world.features["redeploy"] as RedeployFeature).finish(q)


## A test pilot of team `t`. The world drives a docked computer pilot on the next tick, so start its jump before any await.
func _pilot(label: String, t: int, slot: int = 8) -> PilotProfile:
	var q := PilotProfile.new(label, t, slot, false)
	q.hull_id = "fighter"
	q.role = "mid"
	world.profiles.append(q)
	world.pilot_ai[q] = PilotAI.new(world, q)
	return q


## The farthest any wingman of `q` stands from its slot (of the shape flown at the leader's place), INF when the leader has no
## ship, when the wing does not hold exactly `want_n` wingmen, or when one of them did not fly with the leader.
func _off_slot(q: PilotProfile, want_n: int) -> float:
	var lead := Squads.lead_record(world, q.team, q.slot)
	if q.ship == null or not is_instance_valid(q.ship) or lead == null or Squads.wingmen_of(world, q).size() != want_n:
		return INF
	var shape := SquadEngine.effective_formation(lead.formation, SquadEngine.in_jungle(world, q.ship.global_position))
	var worst := 0.0
	for rec: Squad in Squads.wingmen_of(world, q):
		var c := Squads.crew_of(world, rec)
		if c == null or c.state != "flying" or c.ship == null or not is_instance_valid(c.ship) or absf(angle_difference(c.ship.rotation, q.ship.rotation)) > 0.01:
			return INF
		var want := SquadEngine.slot_target(q.ship.global_position, q.ship.velocity, q.ship.rotation, shape, rec.slot_index, SquadEngine.spacing(q.ship.radius))
		worst = maxf(worst, c.ship.global_position.distance_to(want))
	return worst


## The scoreboard's status cell of pilot `q`.
func _status_of(q: PilotProfile) -> String:
	for g: GridContainer in hud.scoreboard.get("_grids"):
		for i in range(0, g.get_child_count(), g.columns):
			if (g.get_child(i) as Label).text == q.callsign:
				return (g.get_child(i + Scoreboard.BASE_COLUMNS - 1) as Label).text
	return ""


## How far `q`'s ship is from the place `at`, INF when `q` flies none.
func _near(q: PilotProfile, at: Vector2) -> float:
	if q.ship == null or not is_instance_valid(q.ship):
		return INF
	return q.ship.global_position.distance_to(at)


## Put pilot `q` back in the dock without a death: the profile lets go of the ship first, then the ship goes.
func _take(q: PilotProfile) -> void:
	var s := q.ship
	q.ship = null
	q.state = "docked"
	q.respawn_t = 0.0
	q.spool_bay = null
	q.spool_site = null
	if s != null and is_instance_valid(s):
		world.combat.kill_silently(s)


## The human back in the dock with their wing, for the next case.
func _dock_home() -> void:
	var p := world.human
	_wing_home(p)
	_take(p)
	if p.hull_id == "":
		p.hull_id = "fighter"
	if p.role == "admiral":
		var ts: TeamState = world.teams[team]
		ts.admiral_docked = true
	await _physics(3)


## Every wingman of `q` back in the dock.
func _wing_home(q: PilotProfile) -> void:
	for rec: Squad in Squads.wingmen_of(world, q):
		var c := Squads.crew_of(world, rec)
		if c != null:
			_take(c)


## A test pilot leaves the match, with their wing.
func _drop(q: PilotProfile) -> void:
	_wing_home(q)
	for rec: Squad in Squads.wingmen_of(world, q):
		var c := Squads.crew_of(world, rec)
		if c != null:
			world.profiles.erase(c)
	_take(q)
	world.pilot_ai.erase(q)
	world.profiles.erase(q)


## Team `t` loses every repair bay.
func _no_bays(t: int) -> void:
	for b: RepairBay in world.bays.duplicate():
		if b.team == t:
			world.combat.kill_silently(b)
	await _physics(3)


## W1 to W4: the pilot's wing comes along on a jump, to a turret as to a repair bay; a wingman already out stays.
func _group_wing() -> void:
	var p := world.human
	var redeploy := world.features["redeploy"] as RedeployFeature
	await _dock_home()
	Squads.make_wing(world, p, PackedStringArray(["scout", "fighter"]))
	var site: Unit = _turrets()[0]
	var why := redeploy.start(p, site)
	_land(p)
	var near := _near(p, site.global_position)
	var off := _off_slot(p, 2)
	_expect(why == "" and p.state == "flying" and near < 450.0 and off < 1.0, "W1 wing turret: '%s' %s, %.0f from the turret, wing %.1f off its slots" % [why, p.state, near, off])
	await _dock_home()
	await _no_bays(team)
	_add_bay("top")
	site = _bays()[0]
	why = redeploy.start(p, site)
	_land(p)
	near = _near(p, site.global_position)
	off = _off_slot(p, 2)
	_expect(why == "" and p.state == "flying" and near < 450.0 and off < 1.0, "W2 wing bay: '%s' %s, %.0f from the bay, wing %.1f off its slots" % [why, p.state, near, off])
	await _dock_home()
	world.launch(p)
	var crews: Array = []
	for rec: Squad in Squads.wingmen_of(world, p):
		crews.append(Squads.crew_of(world, rec))
	var first: PilotProfile = crews[0] if crews.size() > 0 else null
	var second: PilotProfile = crews[1] if crews.size() > 1 else null
	var both := crews.size() == 2 and first != null and second != null and first.state == "flying" and second.state == "flying"
	why = "not tried"
	near = INF
	var moved := INF
	if both:
		_take(second)
		_take(p)
		var at := first.ship.global_position
		site = _turrets()[0]
		why = redeploy.start(p, site)
		_land(p)
		near = _near(p, site.global_position)
		moved = first.ship.global_position.distance_to(at)
	_expect(both and why == "" and p.state == "flying" and near < 450.0 and moved < 0.01, "W3 wing out: both %s, '%s' %s, %.0f from the turret, the wingman moved %.1f" % [str(both), why, p.state, near, moved])
	var q := _pilot("jumpfix-wing", team)
	Squads.make_wing(world, q, PackedStringArray(["scout"]))
	site = _turrets()[0]
	why = redeploy.start(q, site)
	_land(q)
	near = _near(q, site.global_position)
	off = _off_slot(q, 1)
	var st := q.state
	_drop(q)
	_expect(why == "" and st == "flying" and near < 450.0 and off < 1.0, "W4 wing computer: '%s' %s, %.0f from the turret, wing %.1f off its slots" % [why, st, near, off])


## L1 to L6: a jump that was begun is finished although the mothership's systems fail during the spool.
func _group_failure() -> void:
	var p := world.human
	var redeploy := world.features["redeploy"] as RedeployFeature
	await _dock_home()
	await _no_bays(team)
	var site: Unit = _turrets()[0]
	var why := redeploy.start(p, site)
	_fail(team, 30.0)
	p.respawn_t = 0.05
	await _physics(8)
	var near := _near(p, site.global_position)
	var bay := world.best_bay(team, site.global_position)
	_expect(why == "" and bay == null and p.state == "flying" and near < 450.0, "L1 failure turret: '%s' bay %s, %s, %.0f from the turret" % [why, str(bay), p.state, near])
	_fail(team, 0.0)
	await _no_bays(team)
	var q := _pilot("jumpfix-fail", team)
	site = _turrets()[0]
	why = redeploy.start(q, site)
	_fail(team, 30.0)
	q.respawn_t = 0.05
	await _physics(8)
	near = _near(q, site.global_position)
	bay = world.best_bay(team, site.global_position)
	var st := q.state
	_drop(q)
	_expect(why == "" and bay == null and st == "flying" and near < 450.0, "L2 failure computer: '%s' bay %s, %s, %.0f from the turret" % [why, str(bay), st, near])
	await _dock_home()
	_fail(team, 0.0)
	site = _turrets()[0]
	why = redeploy.start(p, site)
	_fail(team, 30.0)
	_land(p)
	near = _near(p, site.global_position)
	var off := _off_slot(p, 2)
	_expect(why == "" and p.state == "flying" and near < 450.0 and off < 1.0, "L3 failure wing: '%s' %s, %.0f from the turret, wing %.1f off its slots" % [why, p.state, near, off])
	_fail(team, 0.0)
	await _dock_home()
	var gone: Unit = _turrets()[0]
	var lost_before := int(Game.usage.get("redeploy_site_lost", 0))
	var news_before := toasts.count(LOST)
	why = redeploy.start(p, gone)
	world.combat.kill_silently(gone)
	await _physics(3)
	_fail(team, 30.0)
	await _show()
	hud.banner.refresh()
	var title := hud.banner.get("_title") as Label
	var line := hud.banner.get("_sub") as Label
	var status := hg.get("_sub") as Label
	print("turret_jump_check: WORD forecast title: %s" % title.text)
	print("turret_jump_check: WORD forecast hangar: %s" % status.text)
	_expect(why == "" and title.text == WAIT % 30 and status.text.contains(WAIT % 30), "L4a forecast: '%s' title '%s', hangar '%s'" % [why, title.text, status.text])
	p.respawn_t = 0.05
	await _physics(8)
	hud.banner.refresh()
	print("turret_jump_check: WORD waiting title: %s" % title.text)
	print("turret_jump_check: WORD waiting line: %s" % line.text)
	var lost := int(Game.usage.get("redeploy_site_lost", 0)) - lost_before
	var news := toasts.count(LOST) - news_before
	_expect(p.state == "spooling" and line.text == GONE and news == 0 and lost == 0, "L4 waiting: %s, line '%s', %d messages, %d counted" % [p.state, line.text, news, lost])
	_expect(title.text == WAIT % 30, "L4b waiting title: %s" % title.text)
	_add_bay("top")
	hud.banner.refresh()
	print("turret_jump_check: WORD bay came title: %s" % title.text)
	print("turret_jump_check: WORD bay came line: %s" % line.text)
	_expect(line.text == BAY_GONE % _place(_bays()[0]) and not title.text.begins_with("Launch waits"), "L4c bay came: title '%s', line '%s'" % [title.text, line.text])
	_fail(team, 0.0)
	await _physics(8)
	lost = int(Game.usage.get("redeploy_site_lost", 0)) - lost_before
	news = toasts.count(LOST) - news_before
	_expect(p.state == "flying" and news == 1 and lost == 1, "L5 systems back: %s, %d messages, %d counted" % [p.state, news, lost])
	await _no_bays(team)
	_fail(team, 0.0)
	q = _pilot("jumpfix-wait", team)
	gone = _turrets()[0]
	why = redeploy.start(q, gone)
	world.combat.kill_silently(gone)
	await _physics(3)
	_fail(team, 30.0)
	q.respawn_t = 0.05
	await _physics(8)
	var mid := q.state
	_fail(team, 0.0)
	await _physics(8)
	st = q.state
	_drop(q)
	_expect(why == "" and mid == "spooling" and st == "flying", "L6 computer waits: '%s', %s while the systems fail, then %s" % [why, mid, st])
	_fail(team, 0.0)


## N1 to N4: when a repair bay launches the ship in the mothership's place the words name that bay.
func _group_bay_words() -> void:
	var p := world.human
	var redeploy := world.features["redeploy"] as RedeployFeature
	await _dock_home()
	await _no_bays(team)
	_add_bay("top")
	var place := _place(_bays()[0])
	_fail(team, 0.0)
	var gone: Unit = _turrets()[0]
	var why := redeploy.start(p, gone)
	world.combat.kill_silently(gone)
	await _physics(3)
	_fail(team, 30.0)
	await _show()
	hud.banner.refresh()
	var line := hud.banner.get("_sub") as Label
	var status := hg.get("_sub") as Label
	print("turret_jump_check: WORD bay banner: %s" % line.text)
	print("turret_jump_check: WORD bay hangar: %s" % status.text)
	_expect(why == "" and line.text == BAY_GONE % place, "N1 bay banner: '%s' %s" % [why, line.text])
	_expect(why == "" and status.text.contains(BAY_STATUS % place), "N2 bay status: '%s' %s" % [why, status.text])
	p.respawn_t = 0.05
	var before := toasts.count(BAY_NEWS % place)
	await _physics(8)
	var more := toasts.count(BAY_NEWS % place) - before
	_expect(why == "" and p.state == "flying" and more == 1, "N3 bay news: '%s' %s, %d messages" % [why, p.state, more])
	await _dock_home()
	_fail(team, 0.0)
	gone = _turrets()[0]
	why = redeploy.start(p, gone)
	world.combat.kill_silently(gone)
	await _physics(3)
	_fail(team, 1.0)
	p.respawn_t = 3.0
	hud.banner.refresh()
	_expect(why == "" and line.text == GONE, "N4 failure ends first: '%s' %s" % [why, line.text])
	_fail(team, 0.0)


## J1 to J5: no new jump begins while the mothership's systems fail; a launch from a repair bay stays.
func _group_refused() -> void:
	var p := world.human
	var redeploy := world.features["redeploy"] as RedeployFeature
	await _dock_home()
	await _no_bays(team)
	var site: Unit = _turrets()[0]
	_fail(team, 30.0)
	var why := HumanCmd.run(world, "hyperspace", [site.uid])
	_expect(why == SHUT and p.state == "docked", "J1 shut human: '%s' %s" % [why, p.state])
	p.state = "docked"
	p.spool_site = null
	p.respawn_t = 0.0
	var q := _pilot("jumpfix-shut", team)
	why = redeploy.start(q, site)
	_expect(why == SHUT and q.state == "docked", "J2 shut computer: '%s' %s" % [why, q.state])
	q.state = "docked"
	q.spool_site = null
	_fill_sites()
	_fail(team, 0.0)
	var ts: TeamState = world.teams[team]
	var ms := world.mothership(team)
	var far: Turret = null
	for t: Turret in _turrets():
		if world.map.in_open_lane(t.global_position):
			continue
		if far == null or t.global_position.distance_to(ms.global_position) > far.global_position.distance_to(ms.global_position):
			far = t
	ts.defend_point = far.global_position if far != null else Vector2.INF
	ts.defend_until = world.time + 60.0
	var brain: PilotAI = world.pilot_ai[q]
	var open_site := redeploy.pick_site(brain)
	_fail(team, 30.0)
	var shut_site := redeploy.pick_site(brain)
	_expect(open_site != null and shut_site == null, "J3 shut choice: %s with working systems, %s during the failure" % [_site_text(open_site), _site_text(shut_site)])
	brain.shop_t = 0.0
	brain.update_docked(0.1)
	var tried := q.state
	_add_bay("top")
	await _physics(65)
	var near := _near(q, (_bays()[0] as RepairBay).global_position)
	_expect(tried == "docked" and q.state == "flying" and near < 1000.0, "J4 computer waits for a bay: %s after the first try, then %s, %.0f from the bay" % [tried, q.state, near])
	await _dock_home()
	why = HumanCmd.run(world, "launch")
	var st := p.state
	_drop(q)
	_expect(why == "" and st == "flying", "J5 bay launch stays: '%s' %s" % [why, st])
	_fail(team, 0.0)


## S1, S2: the scoreboard shows an enemy's countdown alone; our own team's rows keep the wait for the systems.
func _group_board() -> void:
	await _no_bays(team)
	await _no_bays(1 - team)
	var foe := _pilot("jumpfix-foe", 1 - team)
	var mate := _pilot("jumpfix-mate", team, 7)
	for q: PilotProfile in [foe, mate]:
		q.state = "dead"
		q.respawn_t = 1.0
	_fail(team, 30.0)
	_fail(1 - team, 30.0)
	hud._show_scoreboard(true)
	hud.scoreboard._refresh()
	var a := _status_of(foe)
	var m := _status_of(mate)
	await _physics(60)
	hud.scoreboard._refresh()
	var state_b := foe.state
	var b := _status_of(foe)
	await _physics(60)
	hud.scoreboard._refresh()
	var state_c := foe.state
	var c := _status_of(foe)
	_expect(state_b == "dead" and state_c == "dead" and a == "Respawn in 1s" and b == "Respawn in 1s" and c == "Respawn in 1s", "S1 enemy countdown: '%s' then '%s' (%s) then '%s' (%s)" % [a, b, state_b, c, state_c])
	_expect(m == "Respawn in 30s", "S2 own countdown: %s" % m)
	hud._show_scoreboard(false)
	_fail(team, 0.0)
	_fail(1 - team, 0.0)
	_drop(foe)
	_drop(mate)
