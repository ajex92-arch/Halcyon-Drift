extends Node
## WHAT THIS IS: the exact check for catch-up pay, the rule switch "bounties": what the team that is
## behind is paid for an enemy structure, the match cap, the words the players read, and that with the
## switch off none of it is there.
##
## HOW IT WORKS: every case runs in the first tick, on a state the check sets up itself (who is behind,
## by how many turrets, what has been paid already), by calling the feature's unit-killed handler and
## the director's update(). Money is read from Events.credits_earned (reason "comeback") and the rise
## of the team's treasury. The new names of the director and the help panel are reached only by get(),
## set(), call() and the method list, so the check also runs on a game without them. It runs one of two
## groups: "on" (34 cases: k = money and rules, t = words, h = help, m = the repairs) or "off" (5 cases, o). The group
## is --swb-group=on|off when given, else it follows the switch. The last "on" case destroys turrets.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --variant=bounties:on --test=swbounties_check
##   (--variant=bounties:off runs the "off" group.)
##
## HOW TO READ THE OUTPUT: first "swbounties_check: group on|off", then one "swbounties_check: FAIL
## <case>: <what>" line for each case that failed, "swbounties_check: WORD <which>: <text>" lines with
## the words the players read, and last "swbounties_check: N checks, K failures" (with a line
## "swbounties_check: 0 failures" when K is 0).
##
## WHO USES IT: main.gd loads it for --test=swbounties_check. It is the check of the catch-up pay.

## Money and other figures may differ from the wanted amount by this much.
const EPS := 0.1
## How many cases the "on" group has.
const EXPECTED_ON := 34
## How many cases the "off" group has.
const EXPECTED_OFF := 5
## The labels of the "on" group, used to fail them all when the feature is missing.
const ON_LABELS: Array[String] = ["k1", "k2", "k3", "k4", "k5", "k6", "k7", "k8", "k9", "k10", "k11", "k12", "k13", "k14", "k15", "k16", "k17", "k18", "t1", "t2", "t3", "t4", "t5", "h1", "k19", "m1", "m2", "m3", "m4", "m5", "m6", "m7", "m8", "m9"]
## The help page that has the paragraph.
const HELP_PAGE := "The match"
## The heading of the paragraph.
const HELP_HEADING := "Catch-up pay"

## The running match (set by setup()).
var world: World
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## True once the cases have run (they all run in the first tick).
var _ran := false
## The bounties feature of the match ("on" group).
var _feature: ComebackBountiesFeature = null
## The feature's who-is-behind scorekeeper.
var _director: ComebackDirector = null
## An enemy turret of team 0 (that is, a turret of team 1).
var _turret: Turret = null
## A defense post of team 1.
var _post: DefensePost = null
## The extra pilot ship the check launches for team 0.
var _ship: Ship = null
## The brain the check gives that pilot.
var _brain: PilotAI = null
## The catch-up credits paid to pilots since the last reset.
var _sum := 0.0
## The same, for each pilot: PilotProfile -> credits.
var _per_pilot := {}
## The news feed texts since the last reset.
var _feed: Array[String] = []
## The words to print at the end: which one -> text.
var _words := {}


## main.gd calls this once, right after the World is built. Stop the minion waves.
func setup(w: World) -> void:
	world = w
	world.minion_director.next_wave = INF


## Run every case in the first tick, print the result and quit.
func _physics_process(_dt: float) -> void:
	if _ran or world == null:
		return
	_ran = true
	var group := str(Game.opt("swb-group", ""))
	if group == "":
		group = "on" if Game.variant("bounties") != "off" else "off"
	print("swbounties_check: group %s" % group)
	if group == "on":
		_run_on()
	else:
		_run_off()
	var expected := EXPECTED_ON if group == "on" else EXPECTED_OFF
	if checks != expected:
		fails += 1
		print("swbounties_check: FAIL count: %d cases ran, %d wanted" % [checks, expected])
	print("swbounties_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("swbounties_check: 0 failures")
	get_tree().quit()


## The "on" group: the money, the rules, the words, the help and the real path, in this order.
func _run_on() -> void:
	var found: Variant = world.features.get("bounties")
	if found == null:
		for label in ON_LABELS:
			_expect(false, "%s: the match has no bounties feature" % label)
		return
	_feature = found as ComebackBountiesFeature
	_director = _feature.get("director") as ComebackDirector
	Events.credits_earned.connect(_on_paid)
	Events.feed.connect(_on_feed)
	_turret = _first_turret(1)
	_post = _first_post(1)
	var used_up := _money_cases()
	_rule_cases()
	_word_cases(used_up)
	_help_case()
	_repair_cases()
	_real_path_case()
	_print_words()


## The "off" group: with the switch off there is no feature, director, help paragraph or change of pay.
func _run_off() -> void:
	_expect(not world.features.has("bounties"), "o1: the match has the bounties feature")
	_expect(not world.has_meta("comeback_director"), "o2: the match has a comeback director")
	var held := false
	for entry: Array in _help_entries():
		if str(entry[0]) == HELP_HEADING:
			held = true
	_expect(not held, "o3: the help page '%s' holds '%s'" % [HELP_PAGE, HELP_HEADING])
	_expect(not Game.tunables.has("shutdown_per_streak"), "o4: the streak bonus is set to %s" % str(Game.tunables.get("shutdown_per_streak")))
	_expect(world.bounty_hooks.is_empty(), "o5: %d bounty hooks are installed" % world.bounty_hooks.size())


## Cases k1 to k12: the figures, the match cap and what follows from it. Returns the news of k4's payment.
func _money_cases() -> Array[String]:
	_setup(3, 0.0)
	_money("k1: 3 turrets behind", _pay(_turret), 316.667, 158.333)
	_setup(12, 0.0)
	_money("k2: 12 turrets behind", _pay(_turret), 666.667, 333.333)
	_setup(0, 0.0)
	_money("k3: no turret behind", _pay(_turret), 166.667, 83.333)
	_setup(12, 3800.0)
	_feed.clear()
	_money("k4: 200 left of the cap", _pay(_turret), 133.333, 66.667)
	var used_up: Array[String] = _feed.duplicate()
	_setup(12, 4000.0)
	_money("k5: the cap is spent", _pay(_turret), 0.0, 0.0)
	_setup(12, 0.0)
	var total := 0.0
	for i in 6:
		var got := _pay(_turret)
		total += float(got[0]) + float(got[1])
	_expect(_near(total, 4000.0), "k6: six structures paid %.3f in all, wanted 4000" % total)
	_setup(3, 0.0)
	_director.behind_until = [-1.0, -1.0]
	_money("k7: not behind", _pay(_turret), 0.0, 0.0)
	_setup(3, 0.0)
	_money("k8: a defense post pays nothing", _pay(_post), 0.0, 0.0)
	_setup(3, 0.0)
	var open := _director.bounty_structures(0).size()
	_expect(open > 0, "k9: no structure is marked while behind (%d)" % open)
	_setup(3, 4000.0)
	var marked := _director.bounty_structures(0).size()
	_expect(marked == 0, "k10: %d structures are still marked with the cap spent" % marked)
	_setup(3, 4000.0)
	_launch_ship()
	var weighed: float = _feature._push_weight(_ship, _turret, 100.0)
	_expect(_near(weighed, 100.0), "k11: the push score with the cap spent is %.3f, wanted 100" % weighed)
	var before := int(Game.usage.get("bounty_structure_credits_0", 0))
	_setup(3, 0.0)
	_pay(_turret)
	var rose := int(Game.usage.get("bounty_structure_credits_0", 0)) - before
	_expect(rose == 475, "k12: the usage count of team 0 rose by %d, wanted 475" % rose)
	return used_up


## Cases k13 to k18: each person's share, the difficulty, the phase, whose kills count, sight and refresh.
func _rule_cases() -> void:
	var five := _team_pilots(0)
	var a: PilotProfile = five[0]
	var b: PilotProfile = five[1]
	_setup(3, 0.0)
	_turret.damage_log = {90001: [70.0, world.time, a], 90002: [30.0, world.time, b]}
	_pay(_turret)
	var shares: Array[String] = []
	var ok := five.size() == 5
	for i in five.size():
		var want: float = 120.333 if i < 2 else 25.333
		var was: float = float(_per_pilot.get(five[i], 0.0))
		shares.append("%.3f/%.3f" % [was, want])
		ok = ok and _near(was, want)
	_expect(ok, "k13: each pilot's payment (got/wanted) %s" % ", ".join(shares))
	_turret.damage_log = {}
	world.teams[0].income_mult = 2.0
	for p: PilotProfile in five:
		p.income_mult = 2.0
	_setup(3, 0.0)
	_money("k14: a difficulty of 2.0 multiplies nothing", _pay(_turret), 316.667, 158.333)
	world.teams[0].income_mult = 1.0
	for p: PilotProfile in five:
		p.income_mult = 1.0
	world.phase = "end"
	_setup(3, 0.0)
	_money("k15: the match is over", _pay(_turret), 0.0, 0.0)
	world.phase = "play"
	_crew_kill_case()
	_sight_cases()


## Case k16: a bought ship's crew counts as no kill; a pilot's kill counts.
func _crew_kill_case() -> void:
	var crew := PilotProfile.new("SWBC", 1, 191, false)
	crew.is_crew = true
	var blow := DamageInfo.new()
	blow.source_profile = crew
	_director.kill_log = [[], []]
	_director._on_unit_killed(_ship, blow)
	var by_crew := (_director.kill_log[1] as Array).size()
	blow.source_profile = _team_pilots(1)[0]
	_director._on_unit_killed(_ship, blow)
	var by_pilot := (_director.kill_log[1] as Array).size()
	_expect(by_crew == 0 and by_pilot == 1, "k16: a crew's kill counted %d (wanted 0), then a pilot's made it %d (wanted 1)" % [by_crew, by_pilot])
	_director.kill_log = [[], []]


## Cases k17 and k18: a computer pilot flies only to a structure its team sees, and lets it go once the cap is spent.
func _sight_cases() -> void:
	_setup(3, 0.0)
	var p: PilotProfile = _ship.profile
	p.role = "flex"
	_brain = PilotAI.new(world, p)
	world.pilot_ai[p] = _brain
	_brain.state = "lane"
	_ship.global_position = _turret.global_position + Vector2(1500.0, 0.0)
	for t: Turret in world.turrets:
		if t.alive and t.team == 1:
			t.visible_mask &= ~1
	for bay: RepairBay in world.bays:
		if bay.alive and bay.team == 1:
			bay.visible_mask &= ~1
	_feature._divert(_ship, _brain)
	var hidden: bool = _brain.lock_target == null
	_turret.visible_mask |= 1
	_feature._divert(_ship, _brain)
	var seen: bool = _brain.lock_target == _turret
	_expect(hidden and seen, "k17: left a hidden structure alone %s, flew to a seen one %s" % [hidden, seen])
	_setup(3, 3800.0)
	_pay(_turret)
	var dropped: bool = _brain.lock_target == null and not _feature.diverting.has(p)
	_expect(dropped, "k18: after the cap was spent the pilot still flies at it (locked %s, diverting %s)" % [_brain.lock_target != null, _feature.diverting.has(p)])


## Cases t1 to t5: the news, the banner and the used-up line. `used_up` is the news of k4's payment.
func _word_cases(used_up: Array[String]) -> void:
	var news := ""
	for text in _news_after(0.0):
		if text.begins_with("Catch-up pay:"):
			news = text
	_words["news"] = news
	_expect(news.contains("1,000") and news.contains("4,000") and not news.contains("600"), "t1: the news is '%s'" % news)
	_setup(0, 0.0)
	var banner := _banner()
	_words["banner"] = banner
	_expect(banner.contains("up to 1,000") and banner.contains("4,000") and not banner.contains("250"), "t2: the banner is '%s'" % banner)
	_setup(0, 4000.0)
	var spent := _banner()
	_words["used up"] = spent
	_expect(spent.contains("used up"), "t3: the banner with the cap spent is '%s'" % spent)
	var line := ""
	for text in used_up:
		if text.contains("used up") and text.contains("for this match"):
			line = text
	_words["feed"] = line
	_expect(line != "", "t4: no news line says the bounties are used up for this match: %s" % str(used_up))
	var promised := ""
	for text in _news_after(4000.0):
		if text.begins_with("Catch-up pay:"):
			promised = text
	_expect(promised == "", "t5: a team with its cap spent is promised extra pay: '%s'" % promised)


## Case h1: the help page's paragraph names the four figures.
func _help_case() -> void:
	var paragraph := ""
	for entry: Array in _help_entries():
		if str(entry[0]) == HELP_HEADING:
			paragraph = str(entry[1])
	_words["help"] = paragraph
	var ok := paragraph.contains("250") and paragraph.contains("75") and paragraph.contains("1,000") and paragraph.contains("4,000")
	_expect(ok, "h1: the help paragraph '%s' is '%s'" % [HELP_HEADING, paragraph])


## Cases m1 to m9: whose hit pays, a team without pilots, the cap during a payment, the running bounty's end and figure,
## a named order, the banner after a payment, and (the control) a loss nobody is known to have caused.
func _repair_cases() -> void:
	_scum_case()
	_no_pilots_case()
	_reentry_case()
	_running_cases()
	_order_case()
	_banner_case()
	_setup(3, 0.0)
	_sum = 0.0
	var before: float = world.teams[0].treasury
	_feature._on_unit_killed(_turret, DamageInfo.new())
	_money("m9: a loss with no known attacker", [_sum, float(world.teams[0].treasury) - before], 316.667, 158.333)


## Case m1: a repair bay destroyed by a Scum ship pays nobody and spends nothing.
func _scum_case() -> void:
	var bay := world.spawn_bay(1, _turret.global_position + Vector2(0.0, 4000.0))
	var blow := DamageInfo.new()
	blow.source_uid = 90100  # a ship that is there, of neither team
	_setup(3, 0.0)
	_sum = 0.0
	var before: float = world.teams[0].treasury
	_feature._on_unit_killed(bay, blow)
	var rose: float = world.teams[0].treasury - before
	var whole := _near(_director.left(0), 4000.0)
	_expect(_near(_sum, 0.0) and _near(rose, 0.0) and whole, "m1: a Scum ship's blow paid pilots %.3f and treasury %.3f, %.3f left" % [_sum, rose, _director.left(0)])


## Case m2: a team without a pilot gets its treasury's third, and only that counts toward the cap.
func _no_pilots_case() -> void:
	var kept := world.profiles.duplicate()
	for p: PilotProfile in _team_pilots(0):
		world.profiles.erase(p)
	_setup(3, 0.0)
	var got := _pay(_turret)
	var counted: float = 4000.0 - _director.left(0)
	world.profiles.assign(kept)
	var ok := _near(float(got[0]), 0.0) and _near(float(got[1]), 158.333) and _near(counted, 158.333)
	_expect(ok, "m2: no pilot: pilots %.3f, treasury %.3f, counted %.3f, wanted 0, 158.333, 158.333" % [got[0], got[1], counted])


## Case m3: a listener that destroys a second structure during the first payment cannot spend the same rest twice.
func _reentry_case() -> void:
	var second := world.spawn_bay(1, _turret.global_position + Vector2(0.0, 6000.0))
	_setup(12, 3500.0)
	var again := func(_p: RefCounted, _amount: float, reason: String) -> void:
		if reason == "comeback":
			_feature._on_unit_killed(second, null)
	Events.credits_earned.connect(again, CONNECT_ONE_SHOT)
	var got := _pay(_turret)
	var money: float = float(got[0]) + float(got[1])
	_expect(_near(money, 500.0), "m3: with 500 left, two structures in one payment paid %.3f" % money)


## Cases m4 to m6: the running bounty on a pilot: nothing after the match's end, and the figure is what was credited.
func _running_cases() -> void:
	_setup(3, 0.0)
	var late := _target("SWB4", 193)
	_feature.score[late.profile] = 400.0
	world.phase = "end"
	var pay: float = _feature._accrued_bounty(late.profile, late)
	world.phase = "play"
	var figure := _feature.bounty_at_death(late.profile)
	_expect(_near(pay, 0.0) and figure == 0, "m4: after the match's end the running bounty paid %.3f and shows %d" % [pay, figure])
	var kept_log: Array = _director.kill_log.duplicate(true)
	# m5: half of a carried 300, collected by a computer pilot whose income counts twice (as on Extreme).
	var hunter: PilotProfile = _team_pilots(1)[0]
	var kept_mult := hunter.income_mult
	hunter.income_mult = 2.0
	var victim := _target("SWB5", 194)
	var base: float = float(Rules.tune("kill_base", Rules.KILL_BASE)) + victim.bounty_value() * float(Rules.tune("kill_value_share", Rules.KILL_VALUE_SHARE))
	var mult: float = hunter.gear_stats().mul("bounty_pct")
	var had: float = hunter.earned
	_feature.score[victim.profile] = 400.0
	_shoot_down(victim, hunter)
	var got: float = hunter.earned - had - base * mult * 2.0
	figure = _feature.bounty_at_death(victim.profile)
	_expect(_near(got, 300.0 * mult) and figure == ceili(got - 0.001), "m5: %.3f of the running bounty was credited, the figure shows %d" % [got, figure])
	hunter.income_mult = kept_mult
	# m6: a bought ship's crew ends a pilot nobody else hit: nobody is credited.
	var crew := PilotProfile.new("SWB6", 1, 195, false)
	crew.is_crew = true
	var prey := _target("SWB7", 196)
	_feature.score[prey.profile] = 400.0
	_shoot_down(prey, crew)
	figure = _feature.bounty_at_death(prey.profile)
	_expect(figure == 0, "m6: a crew ended a pilot without helpers and the figure shows %d" % figure)
	_director.kill_log = kept_log


## Case m7: a computer pilot with an accepted order keeps its point although a gold structure is nearer.
func _order_case() -> void:
	_setup(3, 0.0)
	_ship.global_position = _turret.global_position + Vector2(1500.0, 0.0)
	_turret.visible_mask |= 1
	var book := world.pings[0] as PingBook
	if book == null:
		_expect(false, "m7: the match has no ping book")
		return
	var order := Ping.new()
	order.id = 90200
	order.seat = 5
	order.to = _ship.profile.slot
	order.point = _turret.global_position + Vector2(6000.0, 6000.0)
	order.born = world.tick_count
	order.state = PingData.STATE_ACCEPTED
	book.add(order)
	_brain.state = "lane"
	_brain.lock_target = null
	_feature.diverting.clear()
	PilotPings.think(world, _ship, _brain)
	_feature._divert(_ship, _brain)
	var kept: bool = _brain.goal.is_equal_approx(order.point) and _brain.lock_target == null
	_expect(kept, "m7: the ordered pilot's goal is %s, the order's point %s, locked %s" % [str(_brain.goal), str(order.point), _brain.lock_target != null])
	book.pings.clear()


## Case m8: after one payment of 475 out of the last 600, the banner and the amount left say 125.
func _banner_case() -> void:
	_setup(3, 3400.0)
	_director.refresh()
	_pay(_turret)
	var shown := str(_director.get("banner_line"))
	var ok := shown.contains("pays up to 125 extra, the last of this match") and _near(_director.left(0), 125.0)
	_expect(ok, "m8: with 125 left the banner line is '%s'" % shown)


## Launch a Fighter for one more pilot of team 0 (no field pilot: the structure pay does not count them).
func _target(callsign: String, slot: int) -> Ship:
	var p := PilotProfile.new(callsign, 0, slot, false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	return world.launch(p)


## Destroy `ship` through Combat, the last hit by pilot `by` (no helpers).
func _shoot_down(ship: Ship, by: PilotProfile) -> void:
	var blow := DamageInfo.new()
	blow.source_profile = by
	blow.source_team = by.team
	blow.source_is_pilot = true
	ship.damage_log = {}
	world.combat.kill(ship, blow)


## Case k19: the real path. Three turrets of team 0 fall, the director works out the gap, and the enemy
## turret, repair bay and defense post are destroyed through Combat.
func _real_path_case() -> void:
	var kept_time: float = world.time
	var kept_since: Array = _director.d_since.duplicate()
	var kept_log: Array = _director.kill_log.duplicate(true)
	var own: Array[Turret] = []
	for u: Turret in world.turrets:
		if u.alive and u.team == 0:
			own.append(u)
	for i in 3:
		world.combat.kill(own[i], DamageInfo.new())
	var bay := world.spawn_bay(1, _turret.global_position + Vector2(0.0, 2000.0))
	world.time = 1000.0
	_director.d_since = [900.0, -1.0]
	_director.behind_until = [-1.0, -1.0]
	_director.kill_log = [[], []]
	_director.update()
	_director.set("paid", [3400.0, 0.0])
	_turret.damage_log = {}
	var sums: Array[float] = []
	var fallen: Array[Unit] = [_turret, bay, _post]
	for u in fallen:
		_sum = 0.0
		world.combat.kill(u, DamageInfo.new())
		sums.append(_sum)
	_expect(_near(sums[0], 316.667) and _near(sums[1], 83.333) and _near(sums[2], 0.0), "k19: the turret, bay and post paid %.3f, %.3f, %.3f, wanted 316.667, 83.333, 0" % [sums[0], sums[1], sums[2]])
	world.time = kept_time
	_director.d_since = kept_since
	_director.kill_log = kept_log


## Print the words the players read, when the game has them.
func _print_words() -> void:
	if not _director.has_method("banner_text"):
		return
	for which: String in _words:
		print("swbounties_check: WORD %s: %s" % [which, _words[which]])


## Count one case; print a FAIL line with `text` (label and what) when `ok` is false.
func _expect(ok: bool, text: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("swbounties_check: FAIL " + text)


## True when `got` is `want` within EPS.
func _near(got: float, want: float) -> bool:
	return absf(got - want) <= EPS


## One case of money: `got` is [credits to pilots, rise of the treasury].
func _money(text: String, got: Array, pilots: float, treasury: float) -> void:
	_expect(_near(float(got[0]), pilots) and _near(float(got[1]), treasury), "%s: pilots and treasury got %.3f and %.3f, wanted %.3f and %.3f" % [text, got[0], got[1], pilots, treasury])


## Set who is behind: team 0, `gap` turrets behind, `paid` already received, team 1 not behind.
func _setup(gap: int, paid: float) -> void:
	_director.behind_until = [world.time + 1000.0, -1.0]
	_director.d = [3.0, -3.0]
	_director.set("gap", [gap, -gap])
	_director.set("paid", [paid, 0.0])


## Team 0 destroys `u`: returns [catch-up credits to pilots, rise of the treasury].
func _pay(u: Unit) -> Array:
	_sum = 0.0
	_per_pilot.clear()
	var before: float = world.teams[0].treasury
	_feature._on_unit_killed(u, null)
	return [_sum, float(world.teams[0].treasury) - before]


## A pilot was paid: add a catch-up payment to the sums.
func _on_paid(p: RefCounted, amount: float, reason: String) -> void:
	if reason != "comeback":
		return
	_sum += amount
	_per_pilot[p] = float(_per_pilot.get(p, 0.0)) + amount


## Keep the news feed texts.
func _on_feed(text: String, _tone: String, _team: int) -> void:
	_feed.append(text)


## Make the director see team 0 become behind with `paid` already received, and return the news it sends.
## The match time and the director's records are put back afterwards.
func _news_after(paid: float) -> Array[String]:
	var kept_time: float = world.time
	var kept_since: Array = _director.d_since.duplicate()
	var kept_log: Array = _director.kill_log.duplicate(true)
	var kills: Array = []
	for i in 12:
		kills.append(1000.0)
	world.time = 1000.0
	_director.behind_until = [-1.0, -1.0]
	_director.d_since = [900.0, -1.0]
	_director.kill_log = [[], kills]
	_director.set("paid", [paid, 0.0])
	_feed.clear()
	_director.update()
	var news: Array[String] = _feed.duplicate()
	world.time = kept_time
	_director.d_since = kept_since
	_director.kill_log = kept_log
	return news


## The banner line for team 0 as things stand, or "" when the game has none.
func _banner() -> String:
	if not _director.has_method("banner_text"):
		return ""
	return str(_director.call("banner_text", 0))


## The entries of the help page HELP_PAGE as this match shows them.
func _help_entries() -> Array:
	var panel: Script = load("res://scripts/ui/help_panel.gd") as Script
	for m: Dictionary in panel.get_script_method_list():
		if str(m["name"]) == "page_entries":
			return panel.call("page_entries", HELP_PAGE)
	return panel.get_script_constant_map()["PAGES"][HELP_PAGE]


## Launch a still Fighter for a new computer pilot of team 0.
func _launch_ship() -> void:
	var p := PilotProfile.new("SWB", 0, 190, false)
	p.hull_id = "fighter"
	world.profiles.append(p)
	_ship = world.launch(p)


## The five field pilots of `team`.
func _team_pilots(team: int) -> Array[PilotProfile]:
	var out: Array[PilotProfile] = []
	for p: PilotProfile in world.profiles:
		if p.team == team and p.role != "admiral" and p.slot < Rules.PILOTS_PER_TEAM:
			out.append(p)
	return out


## The first living turret of `team`.
func _first_turret(team: int) -> Turret:
	for t: Turret in world.turrets:
		if t.alive and t.team == team:
			return t
	return null


## The first living defense post of `team`.
func _first_post(team: int) -> DefensePost:
	for p: DefensePost in world.posts:
		if p.alive and p.team == team:
			return p
	return null
