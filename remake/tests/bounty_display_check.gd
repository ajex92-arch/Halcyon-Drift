extends Node
## WHAT THIS IS: the bounty display check. With the rule switch "bounties" on, a pilot carries a running bounty (their score
## above a buffer of 100 points, at most 700) that the team that kills them collects. This check pins how the display of that
## figure reads it: the feature's own reader (running_bounty) and its store of what the killing side was paid for the pilot's
## carried bounty when their ship was destroyed (death_bounty, bounty_at_death), and the figure on the kill line of the feed (the
## "Shut Down" line): "+150" in the ace colour and the words "plus 150 credits" in the line's spoken text, on a kill that ended a
## killing streak only. The figure is the bounty actually paid, after the halving (the killer's team is paid half when the
## victim's team is behind, so a carried 300 shows 150; it is paid whole, so 300 shows, when the victim's team is not behind),
## rounded UP to a whole credit when the payment is part of a credit (0.5 shows 1, 1.5 shows 2, exactly 3.0 shows 3, 0.01 shows 1),
## and no figure at all when nothing was paid (a carried 0, or less than the buffer).
##
## HOW IT WORKS: setup() takes the match's real bounty feature (world.features["bounties"], so the row must run with the variant
## bounties:on) and waits for the HUD; then it runs 16 cases, each reaching the new functions only by name (has_method, call), so
## a tree that lacks one prints a FAIL line instead of a script error. The figure cases are F01 to F07, the line cases S01 to S09
## (S07: a streak ended by no pilot at all, such as a turret, an asteroid or the Scum, shows no figure, because nobody was paid;
## S08: a streak ended with nothing paid shows no figure; F07 and S09: a part-credit payment is stored and shown rounded up).
## Every kill case uses a feed of its own (a HudFeed with the real World, never the HUD's) and, when it expects a figure, first
## sets the feed's own run of kills for the victim to Rules.ACE_KILLS (the streak the rule needs). A kill line is a flow row whose
## labels are grandchildren of the feed, so the labels are searched among all the descendants of the feed's newest child. It prints
## one PASS or FAIL line for each case, then "bounty_display_check: N checks, M failures" and, when M is 0, "bounty_display_check:
## 0 failures"; after 90 s of real time with no HUD it prints "bounty_display_check: timeout". The feature's own scores and store and
## the director's behind times are put back before it ends.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --variant=bounties:on --test=bounty_display_check
##
## WHO USES IT: main.gd loads it for --test=bounty_display_check (it calls setup()); it is a row of the check list.

## The running match (set by setup()).
var world: World
## The match's real bounty feature (set by setup(); null when the variant is off).
var _f: Object
## True once the check has started.
var _started := false
## How many checks ran.
var _checks := 0
## How many checks failed.
var _fails := 0
## Slot numbers for the pilots this check makes up, so no two share one.
var _next_slot := 190


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_f = w.features.get("bounties")


## Every frame: time out after 90 s of real time; start once the HUD exists.
func _process(_dt: float) -> void:
	if world == null or _started:
		return
	if Time.get_ticks_msec() > 90000:
		print("bounty_display_check: timeout")
		get_tree().quit()
		return
	var hud := get_tree().root.find_child("Hud", true, false)
	if hud == null or world.camera == null:
		return
	_started = true
	_run()


## The whole check, then the summary line and quit.
func _run() -> void:
	if _f == null:
		_check("F01 figure: the reader and the store exist", false, "the match has no bounties feature (run it with --variant=bounties:on)")
		_finish()
		return
	var kept_score := _dict("score").duplicate()
	var kept_store := _dict("death_bounty").duplicate()
	var director := _f.get("director") as ComebackDirector
	var kept_behind: Array = director.behind_until.duplicate()
	_f01()
	_f02()
	_f03()
	_f04()
	_f05()
	_f06()
	_f07()
	_s01()
	_s02()
	_s03()
	_s04()
	_s05()
	_s06()
	_s07()
	_s08()
	_s09()
	# Put back what the cases moved.
	_dict("score").clear()
	_dict("score").merge(kept_score)
	if _f.get("death_bounty") != null:
		_dict("death_bounty").clear()
		_dict("death_bounty").merge(kept_store)
	director.behind_until = kept_behind
	_finish()


## Print the result and end the run.
func _finish() -> void:
	print("bounty_display_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("bounty_display_check: 0 failures")
	get_tree().create_timer(0.3).timeout.connect(func() -> void: get_tree().quit())


## Count one check and print its PASS or FAIL line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("PASS ", what)
	else:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## The feature's dictionary called `key` (its own, not a copy), or an empty one the caller may not rely on when the feature has none.
func _dict(key: String) -> Dictionary:
	var d: Variant = _f.get(key)
	if d is Dictionary:
		return d as Dictionary
	return {}


## True when `obj` has a method called `what`.
func _has(obj: Object, what: String) -> bool:
	return obj != null and obj.has_method(what)


## Give pilot `p` a running score of `points` in the feature's own record.
func _set_score(p: PilotProfile, points: float) -> void:
	var s := _dict("score")
	s[p] = points

## The feature's reading of pilot `p` through `fn` ("running_bounty" or "bounty_at_death"), or -1 when the feature has no such reader.
func _read(fn: String, p: PilotProfile) -> int:
	if not _has(_f, fn):
		return -1
	return int(_f.call(fn, p))


## Make team `team` the one that is behind for the next 1000 seconds (-1: no team is behind).
func _behind(team: int) -> void:
	var director := _f.get("director") as ComebackDirector
	director.behind_until = [-1.0, -1.0]
	if team >= 0:
		director.behind_until[team] = world.time + 1000.0


## A pilot of `team`: the match's own pilot number `n` of that team when there is one (a pilot with a profile that is not a bought
## ship's crew), else one made up here.
func _pilot(team: int, n: int) -> PilotProfile:
	var found := 0
	for p: PilotProfile in world.profiles:
		if p.team == team and not p.is_crew and p.slot < Rules.PILOTS_PER_TEAM:
			if found == n:
				return p
			found += 1
	_next_slot += 1
	return PilotProfile.new("V%d" % _next_slot, team, _next_slot, false)


## A pilot nobody has seen: made up here, on `team`.
func _stranger(team: int) -> PilotProfile:
	_next_slot += 1
	return PilotProfile.new("N%d" % _next_slot, team, _next_slot, false)


## Pilot `victim` dies carrying `points` of score, with team `behind_team` behind: the pay hook runs as the economy runs it.
## Returns what the hook pays.
func _die(victim: PilotProfile, points: float, behind_team: int) -> float:
	_behind(behind_team)
	_set_score(victim, points)
	return float(_f.call("_accrued_bounty", victim, null))


## A feed of its own, with the real World, in the tree.
func _fresh() -> HudFeed:
	var feed := HudFeed.new()
	feed.world = world
	add_child(feed)
	return feed


## The ship of `victim` is shot down by `killer`'s bolt and the feed hears it.
func _kill(feed: HudFeed, killer: PilotProfile, victim: PilotProfile) -> void:
	var s := Ship.new()
	s.hull_id = String(Ships.HULLS.keys()[0])
	s.team = victim.team
	s.profile = victim
	var info := DamageInfo.from_unit(null, 10.0, Rules.W_BOLT, Vector2.ZERO)
	info.source_profile = killer
	feed.on_unit_killed(s, info)
	s.free()


## Every Label under `n` (all the descendants) whose text starts with a plus sign: the figure labels.
func _figures(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if c is Label and (c as Label).text.begins_with("+"):
			out.append(c)
		out.append_array(_figures(c))
	return out


## True when one of the descendants of `n` is a Label of the text `text` in the ace colour.
func _has_figure(n: Node, text: String) -> bool:
	for l: Label in _figures(n):
		if l.text == text and l.get_theme_color("font_color") == Palette.ACE:
			return true
	return false


## The feed's newest line.
func _newest(feed: HudFeed) -> Node:
	return feed.get_child(feed.get_child_count() - 1)


## F01: the reader and the store exist.
func _f01() -> void:
	var ok := _has(_f, "running_bounty") and _has(_f, "bounty_at_death") and _f.get("death_bounty") != null
	_check("F01 figure: the reader and the store exist", ok, "running_bounty %s, bounty_at_death %s, death_bounty %s" % [str(_has(_f, "running_bounty")), str(_has(_f, "bounty_at_death")), str(_f.get("death_bounty") != null)])


## F02: the running bounty is the score above 100, whole credits rounded down, at most 700.
func _f02() -> void:
	var p := _stranger(1)
	var got: Array = []
	var want := [300, 0, 0, 700, 150]
	for points: float in [400.0, 100.0, 50.0, 2000.0, 250.9]:
		_set_score(p, points)
		got.append(_read("running_bounty", p))
	_check("F02 figure: the running bounty is the score above 100, whole credits rounded down, at most 700", got == want, "got %s, want %s" % [str(got), str(want)])


## F03: the bounty at death is the paid half when the victim's team is behind.
func _f03() -> void:
	var victim := _pilot(1, 0)
	# Team 1 (the victim's team) is behind, so the killer's team is paid half of 300: the store holds the 150 that was paid.
	var pay := _die(victim, 400.0, 1)
	var paid := _read("bounty_at_death", victim)
	_check("F03 figure: the bounty at death is the paid half when the victim's team is behind", is_equal_approx(pay, 150.0) and paid == 150, "paid %s (want 150), store reads %d (want 150)" % [str(pay), paid])


## F04: a pilot who carried nothing reads 0 and the next death overwrites the last.
func _f04() -> void:
	var p := _stranger(1)
	var seen := _read("bounty_at_death", p)
	var nothing := _read("running_bounty", p)
	_die(p, 400.0, -1)
	var first := _read("bounty_at_death", p)
	_die(p, 200.0, -1)
	var second := _read("bounty_at_death", p)
	_dict("score").erase(p)
	_behind(-1)
	_f.call("_accrued_bounty", p, null)
	var third := _read("bounty_at_death", p)
	_check("F04 figure: a pilot who carried nothing reads 0 and the next death overwrites the last", seen == 0 and nothing == 0 and first == 300 and second == 100 and third == 0, "never seen %d, no score %d, deaths read %d, %d, %d (want 0, 0, 300, 100, 0)" % [seen, nothing, first, second, third])


## F06: the bounty at death is the whole carried amount when the victim's team is not behind (nobody behind, or the killing team is).
func _f06() -> void:
	var victim := _pilot(1, 0)
	var got: Array = []
	var pays: Array = []
	for behind_team: int in [-1, 0]:
		pays.append(_die(victim, 400.0, behind_team))
		got.append(_read("bounty_at_death", victim))
	_check("F06 figure: the bounty at death is the whole 300 when the victim's team is not behind", got == [300, 300] and is_equal_approx(float(pays[0]), 300.0) and is_equal_approx(float(pays[1]), 300.0), "paid %s (want [300, 300]), store reads %s (want [300, 300])" % [str(pays), str(got)])


## F07: a part-credit payment is stored rounded up to a whole credit, and the real pay the hook returns is not rounded.
## Each row is [carried score, team behind, the pay the hook returns, the figure the store holds]: carried 1 halved is 0.5 and
## stores 1; carried 3 halved is 1.5 and stores 2; carried 6 halved is exactly 3.0 and stores 3; carried 0.02 halved is 0.01 and
## stores 1; carried 24.4 halved is 12.2 and stores 13; carried 0 pays nothing and stores 0.
func _f07() -> void:
	var bad: Array = []
	var rows: Array = [[101.0, 1, 0.5, 1], [103.0, 1, 1.5, 2], [106.0, 1, 3.0, 3], [100.02, 1, 0.01, 1], [124.4, 1, 12.2, 13], [100.0, 1, 0.0, 0], [60.0, -1, 0.0, 0]]
	for row: Array in rows:
		var victim := _stranger(1)
		var pay := _die(victim, float(row[0]), int(row[1]))
		var stored := _read("bounty_at_death", victim)
		if not (is_equal_approx(pay, float(row[2])) and stored == int(row[3])):
			bad.append("carried score %s: paid %s (want %s), store reads %d (want %d)" % [str(row[0]), str(pay), str(row[2]), stored, int(row[3])])
	_check("F07 figure: a part-credit payment is stored rounded up (0.5 -> 1, 1.5 -> 2, 3.0 -> 3, 0.01 -> 1, nothing -> 0)", bad.is_empty(), "; ".join(bad))


## The state a reader must not change: every pilot's credits, kills, deaths, streak and kill times, both treasuries, and the
## feature's own dictionaries.
func _state() -> Array:
	var out: Array = []
	for p: PilotProfile in world.profiles:
		out.append([p.credits, p.kills, p.deaths, p.streak, p.kill_times.duplicate()])
	for t in 2:
		out.append(float(world.teams[t].treasury))
	out.append(_dict("score").duplicate())
	out.append(_dict("diverting").duplicate())
	out.append(_dict("death_bounty").duplicate())
	return out


## F05: the readers exist and write nothing.
func _f05() -> void:
	var feed := _fresh()
	var missing: Array = []
	for fn in ["running_bounty", "bounty_at_death"]:
		if not _has(_f, fn):
			missing.append("feature." + fn)
	for fn in ["figure_for", "with_figure"]:
		if not feed.has_method(fn):
			missing.append("feed." + fn)
	if not missing.is_empty():
		_check("F05 figure: the readers exist and write nothing", false, "missing " + ", ".join(missing))
		feed.queue_free()
		return
	var p := _pilot(1, 0)
	_die(p, 400.0, -1)
	_set_score(p, 400.0)
	var before := _state()
	var parts: Array = ["Ash", {"icon": 1}]
	_f.call("running_bounty", p)
	_f.call("bounty_at_death", p)
	feed.call("figure_for", p)
	feed.call("with_figure", parts, 300)
	_check("F05 figure: the readers exist and write nothing", before == _state() and parts.size() == 2, "the state changed or the pieces were changed")
	feed.queue_free()


## S01: a streak-ending kill whose victim carried 300 ends with the figure piece and a +300 label in ACE.
func _s01() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	var killer := _pilot(0, 0)
	_die(victim, 400.0, -1)
	feed._run[victim] = Rules.ACE_KILLS
	var before := feed.get_child_count()
	_kill(feed, killer, victim)
	var rose := feed.get_child_count() == before + 1
	var shown := rose and _has_figure(_newest(feed), "+300")
	var piece_ok := false
	if feed.has_method("with_figure"):
		var parts: Array = ["Ash", {"icon": 1}]
		var r: Array = feed.call("with_figure", parts, 300)
		piece_ok = r.size() == parts.size() + 1 and r[r.size() - 1] == {"figure": 300}
	_check("S01 line: a streak-ending kill whose victim carried 300 ends with the figure piece and a +300 label in ACE", rose and shown and piece_ok, "line added %s, +300 label in ACE %s, figure piece %s" % [str(rose), str(shown), str(piece_ok)])
	feed.queue_free()


## S02: no figure piece when the figure is 0 or less.
func _s02() -> void:
	var feed := _fresh()
	var ok := false
	if feed.has_method("with_figure"):
		var parts: Array = ["Ash", {"icon": 1}, "Wren"]
		ok = feed.call("with_figure", parts, 0) == parts and feed.call("with_figure", parts, -5) == parts
	_check("S02 line: no figure piece when the figure is 0 or less", ok, "with_figure is missing or added a piece")
	feed.queue_free()


## S03: the spoken text holds plus 300 credits.
func _s03() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	var killer := _pilot(0, 0)
	_die(victim, 400.0, -1)
	feed._run[victim] = Rules.ACE_KILLS
	var before := feed.get_child_count()
	_kill(feed, killer, victim)
	var said := ""
	if feed.get_child_count() == before + 1:
		said = String(_newest(feed).get_meta("text", ""))
	_check("S03 line: the spoken text holds plus 300 credits", said.contains("plus 300 credits"), "the line's text is \"%s\"" % said)
	feed.queue_free()


## S04: the figure is the paid half (a carried 300 shows +150) and the spoken text says plus 150 credits.
func _s04() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	var killer := _pilot(0, 0)
	# The victim's team is behind: the pay hook gives the killer's team half of 300.
	var pay := _die(victim, 400.0, 1)
	feed._run[victim] = Rules.ACE_KILLS
	var before := feed.get_child_count()
	_kill(feed, killer, victim)
	var rose := feed.get_child_count() == before + 1
	var shown := rose and _has_figure(_newest(feed), "+150")
	var not_carried := rose and not _has_figure(_newest(feed), "+300")
	var said := String(_newest(feed).get_meta("text", "")) if rose else ""
	_check("S04 line: the figure is the paid half, +150 for a carried 300", is_equal_approx(pay, 150.0) and shown and not_carried and said.contains("plus 150 credits"), "paid %s (want 150), +150 label in ACE %s, no +300 label %s, text \"%s\"" % [str(pay), str(shown), str(not_carried), said])
	feed.queue_free()


## S05: with no bounties feature the line is as before.
func _s05() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	var killer := _pilot(0, 0)
	_die(victim, 400.0, -1)
	feed._run[victim] = Rules.ACE_KILLS
	world.features.erase("bounties")
	var before := feed.get_child_count()
	_kill(feed, killer, victim)
	world.features["bounties"] = _f
	var rose := feed.get_child_count() == before + 1
	var plain := rose and _figures(_newest(feed)).is_empty()
	_check("S05 line: with no bounties feature the line is as before", rose and plain, "line added %s, no figure label %s" % [str(rose), str(plain)])
	feed.queue_free()


## S06: a kill that ended no streak of a victim carrying 300 shows no figure.
func _s06() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	var killer := _pilot(0, 0)
	_die(victim, 400.0, -1)
	feed._run[victim] = 0
	var before := feed.get_child_count()
	_kill(feed, killer, victim)
	var rose := feed.get_child_count() == before + 1
	var plain := rose and _figures(_newest(feed)).is_empty()
	_check("S06 line: a kill that ended no streak of a victim carrying 300 shows no figure", rose and plain, "line added %s, no figure label %s" % [str(rose), str(plain)])
	feed.queue_free()

## S07: a streak ended by no pilot (the blow has no source profile) shows no figure: nobody was paid the bounty.
func _s07() -> void:
	var feed := _fresh()
	var victim := _pilot(1, 0)
	_die(victim, 400.0, -1)
	feed._run[victim] = Rules.ACE_KILLS
	var before := feed.get_child_count()
	_kill(feed, null, victim)
	var rose := feed.get_child_count() == before + 1
	var plain := rose and _figures(_newest(feed)).is_empty()
	_check("S07 line: a streak ended by no pilot shows no figure", rose and plain, "line added %s, no figure label %s" % [str(rose), str(plain)])
	feed.queue_free()


## S08: a streak-ending kill where nothing was paid shows no figure: a victim who carried 0, one whose score is under the buffer,
## and one who carried 0 while their team is behind (the half of nothing is nothing).
func _s08() -> void:
	var bad: Array = []
	for row: Array in [["carried 0", 100.0, -1], ["score under the buffer", 40.0, -1], ["carried 0, team behind", 100.0, 1]]:
		var feed := _fresh()
		var victim := _pilot(1, 0)
		var killer := _pilot(0, 0)
		var pay := _die(victim, float(row[1]), int(row[2]))
		feed._run[victim] = Rules.ACE_KILLS
		var before := feed.get_child_count()
		_kill(feed, killer, victim)
		var rose := feed.get_child_count() == before + 1
		var plain := rose and _figures(_newest(feed)).is_empty()
		var said := String(_newest(feed).get_meta("text", "")) if rose else ""
		if not (rose and plain and pay < 1.0 and not said.contains(" plus ")):
			bad.append("%s: line added %s, no figure label %s, paid %s, text \"%s\"" % [str(row[0]), str(rose), str(plain), str(pay), said])
		feed.queue_free()
	_check("S08 line: a streak ended with nothing paid shows no figure", bad.is_empty(), "; ".join(bad))


## S09: a streak-ending kill where a part of a credit was paid shows the figure rounded up, with its label in ACE and in the
## spoken text: 0.5 shows +1, 1.5 shows +2, exactly 3.0 shows +3, 0.01 shows +1, 12.2 shows +13 (never a decimal).
func _s09() -> void:
	var bad: Array = []
	for row: Array in [[101.0, 0.5, 1], [103.0, 1.5, 2], [106.0, 3.0, 3], [100.02, 0.01, 1], [124.4, 12.2, 13]]:
		var feed := _fresh()
		var victim := _pilot(1, 0)
		var killer := _pilot(0, 0)
		var pay := _die(victim, float(row[0]), 1)
		feed._run[victim] = Rules.ACE_KILLS
		var before := feed.get_child_count()
		_kill(feed, killer, victim)
		var rose := feed.get_child_count() == before + 1
		var want := int(row[2])
		var shown := rose and _has_figure(_newest(feed), "+%d" % want)
		var only_one := rose and _figures(_newest(feed)).size() == 1
		var said := String(_newest(feed).get_meta("text", "")) if rose else ""
		if not (is_equal_approx(pay, float(row[1])) and shown and only_one and said.contains("plus %d credits" % want)):
			bad.append("paid %s (want %s): line added %s, +%d label in ACE %s, one figure label %s, text \"%s\"" % [str(pay), str(row[1]), str(rose), want, str(shown), str(only_one), said])
		feed.queue_free()
	_check("S09 line: a part-credit payment shows the figure rounded up (0.5 -> +1, 1.5 -> +2, 3.0 -> +3, 0.01 -> +1, 12.2 -> +13)", bad.is_empty(), "; ".join(bad))
