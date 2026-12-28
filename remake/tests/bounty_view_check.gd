extends Node
## WHAT THIS IS: the check of the two places that show a pilot's running bounty besides the kill line: the Tab list (the table of
## both teams' pilots, which gets one more column titled Scoreboard.FIGURE_TITLE, "Bounty") and the minimap (a ring with the
## figure beside a ship that carries one). With the rule switch "bounties" on, a pilot carries a running bounty (their score above a
## buffer of 100 points, at most 700); the feature's own reader running_bounty gives it, and a score of 400 reads 300. Both displays
## read that number and write nothing in the match, and with the switch off the table keeps its 7 columns and the minimap its marks.
##
## HOW IT WORKS: setup() takes the match's real bounty feature (world.features["bounties"], so the row must run with the variant
## bounties:on) and waits for the HUD; then it runs 12 cases in one stretch with no waiting, each reaching the new names only by
## name (has_method, get, call), so a tree that lacks one prints a FAIL line instead of a script error. The Tab cases are T01 to T06:
## each builds the real scenes/ui/scoreboard.tscn (add_child first, then setup, as the difficulty check does), reads the title cells
## of a team's grid (its first row) and the cells of a pilot's row. The map cases are M01 to M06 (M05 is the restore, run last; M06 puts a stand-in blackout feature in the match): the feature's hook
## minimap_marks(vt) is read for a viewer team, and the drawing code of the minimap is read as text. The pilots are the match's own
## (world.profiles); a case that needs a ship in flight launches a docked pilot the way world.launch does. An enemy ship our team
## cannot see is made by putting that ship's visible_mask at 0, reading, and putting it back, all in one stretch. It prints one PASS
## or FAIL line for each case (every label starts with the case ID), then "bounty_view_check: N checks, M failures" and, when M is
## 0, "bounty_view_check: 0 failures"; after 90 s of real time with no HUD it prints "bounty_view_check: timeout". The feature's
## own scores are put back before it ends.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --variant=bounties:on --test=bounty_view_check
##
## WHO USES IT: main.gd loads it for --test=bounty_view_check (it calls setup()); it is a row of the check list.

## The titles of the first eight columns of a team's table, as today.
const TITLES := ["Pilot", "Lane", "Ship", "K / D / A", "Minions", "Scum shares", "Earned", "Status"]
## The widths of those eight columns in pixels, as today.
const WIDTHS := [150.0, 60.0, 150.0, 90.0, 70.0, 80.0, 80.0, 185.0]
## The window's smallest width in pixels, which the nine columns must fit.
const WINDOW_W := 1280.0

## A stand-in for a feature that blacks a contact out of the minimap, the way the beacons variant does: it hides one ship.
class Blackout extends RefCounted:
	## The one ship this blackout hides.
	var ship: Unit = null


	## The hook the minimap asks of every feature that has it: true for that one ship.
	func minimap_hides(u: Unit, _vt: int) -> bool:
		return u == ship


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


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	_f = w.features.get("bounties")


## Every frame: time out after 90 s of real time; start once the HUD exists.
func _process(_dt: float) -> void:
	if world == null or _started:
		return
	if Time.get_ticks_msec() > 90000:
		print("bounty_view_check: timeout")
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
		_check("T01 tab: with the feature on each team's table has the eighth title Scoreboard.FIGURE_TITLE", false, "the match has no bounties feature (run it with --variant=bounties:on)")
		_finish()
		return
	var kept_score := _dict("score").duplicate()
	var kept_profiles := world.profiles.size()
	_dict("score").clear()
	_t01()
	_t02()
	_t03()
	_t04()
	_t05()
	_t06()
	_m01()
	_m02()
	_m03()
	_m04()
	_m06()
	# Put back what the cases moved.
	_dict("score").clear()
	_dict("score").merge(kept_score)
	_m05(kept_score, kept_profiles)
	_finish()


## Print the result and end the run.
func _finish() -> void:
	print("bounty_view_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("bounty_view_check: 0 failures")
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


## The names among `fns` that the feature does not have, written "feature.<name>".
func _missing(fns: Array) -> Array:
	var out: Array = []
	for fn: String in fns:
		if not _has(_f, fn):
			out.append("feature." + fn)
	return out


## The match's own pilot number `n` of `team` (not a bought ship's crew, not the admiral's seat), or null when there is none.
func _real(team: int, n: int) -> PilotProfile:
	var found := 0
	for p: PilotProfile in world.profiles:
		if p.team == team and not p.is_crew and p.role != "admiral" and p.slot < Rules.PILOTS_PER_TEAM:
			if found == n:
				return p
			found += 1
	return null


## True when pilot `p` is flying a ship that is there and alive; a docked pilot is launched first, the way world.launch does it
## (a pilot with no hull picked gets a fighter, as the drone check's own pilots do).
func _fly(p: PilotProfile) -> bool:
	if p == null:
		return false
	if p.state == "docked":
		if p.hull_id == "":
			p.hull_id = "fighter"
		world.launch(p)
	return p.state == "flying" and p.ship != null and is_instance_valid(p.ship) and p.ship.alive


## The text of the constant Scoreboard.FIGURE_TITLE, or "" when the script has no such constant.
func _figure_title() -> String:
	var scr := load("res://scripts/ui/scoreboard.gd") as GDScript
	if scr == null:
		return ""
	var consts: Dictionary = scr.get_script_constant_map()
	return str(consts.get("FIGURE_TITLE", ""))


## A real scoreboard scene, in the tree and set up on the match (the grids are @onready, so the scene joins the tree first), with
## `embedded` as the Admiral's Pilots tab sets it.
func _board(emb: bool) -> Scoreboard:
	var sb := (load("res://scenes/ui/scoreboard.tscn") as PackedScene).instantiate() as Scoreboard
	sb.embedded = emb
	add_child(sb)
	sb.setup(world)
	return sb


## How many of the first `g.columns` cells of grid `g` (its title row) are Labels.
func _title_labels(g: GridContainer) -> int:
	var n := 0
	for i in mini(g.columns, g.get_child_count()):
		if g.get_child(i) is Label:
			n += 1
	return n


## True when grid `g` has the figure's column: nine columns and nine title Labels.
func _has_eighth(g: GridContainer) -> bool:
	return g.columns == 9 and _title_labels(g) >= 9


## The row (1 is the first pilot under the titles) of pilot `p` in grid `g`, or -1 when the grid has no line for them.
func _row_of(g: GridContainer, p: PilotProfile) -> int:
	var who := p.callsign + Scoreboard.name_tag(p)
	var rows := int(g.get_child_count() / float(g.columns))
	for r in range(1, rows):
		var l := g.get_child(r * g.columns) as Label
		if l != null and l.text == who:
			return r
	return -1


## The cell in column `c` of pilot `p`'s row in grid `g`, or null when there is none.
func _cell(g: GridContainer, p: PilotProfile, c: int) -> Label:
	var r := _row_of(g, p)
	if r < 0 or r * g.columns + c >= g.get_child_count():
		return null
	return g.get_child(r * g.columns + c) as Label


## T01: with the feature on each team's table has the ninth title Scoreboard.FIGURE_TITLE ("Bounty").
func _t01() -> void:
	var label := "T01 tab: with the feature on each team's table has the ninth title Scoreboard.FIGURE_TITLE"
	var title := _figure_title()
	if title == "":
		_check(label, false, "missing Scoreboard.FIGURE_TITLE")
		return
	var sb := _board(false)
	var bad: Array = []
	for t in 2:
		var g: GridContainer = sb._grids[t]
		if not _has_eighth(g):
			bad.append("team %d has %d columns and %d title labels" % [t, g.columns, _title_labels(g)])
		elif (g.get_child(8) as Label).text != title:
			bad.append("team %d ninth title reads '%s'" % [t, (g.get_child(8) as Label).text])
	_check(label, bad.is_empty() and title == "Bounty", "%s; the constant reads '%s' (want 'Bounty')" % ["; ".join(bad), title])
	sb.free()


## T02: a pilot carrying 300 shows +300 in ACE, one carrying nothing shows an empty cell.
func _t02() -> void:
	var label := "T02 tab: a pilot carrying 300 shows +300 in ACE, one carrying nothing shows an empty cell"
	var sb := _board(false)
	var g: GridContainer = sb._grids[0]
	if not _has_eighth(g):
		_check(label, false, "no eighth column (%d columns, %d title labels)" % [g.columns, _title_labels(g)])
		sb.free()
		return
	var missing := _missing(["running_bounty"])
	var a := _real(0, 0)
	var b := _real(0, 1)
	if not missing.is_empty() or a == null or b == null:
		_check(label, false, "missing " + ", ".join(missing) if not missing.is_empty() else "the match has no two pilots on team 0")
		sb.free()
		return
	_set_score(a, 400.0)
	sb._refresh()
	var la := _cell(g, a, 8)
	var lb := _cell(g, b, 8)
	var ok := la != null and lb != null and la.text == "+300" and la.get_theme_color("font_color") == Palette.ACE and lb.text == ""
	_check(label, ok, "carrier cell '%s', idle cell '%s'" % [la.text if la != null else "none", lb.text if lb != null else "none"])
	sb.free()


## T03: an enemy ship our team cannot see still shows its figure (the ship cell says "?" and the status "Unseen").
func _t03() -> void:
	var label := "T03 tab: an enemy ship our team cannot see still shows its figure"
	var sb := _board(false)
	var g: GridContainer = sb._grids[1]
	if not _has_eighth(g):
		_check(label, false, "no eighth column (%d columns, %d title labels)" % [g.columns, _title_labels(g)])
		sb.free()
		return
	var missing := _missing(["running_bounty"])
	var e := _real(1, 0)
	if not missing.is_empty() or not _fly(e):
		_check(label, false, "missing " + ", ".join(missing) if not missing.is_empty() else "SKIP: no enemy ship in flight to hide")
		sb.free()
		return
	_set_score(e, 400.0)
	# One stretch with no waiting: the sight mask is rewritten on every refresh of the match, so it is put back before anything runs.
	var kept := e.ship.visible_mask
	e.ship.visible_mask = 0
	sb._refresh()
	var fig := _cell(g, e, 8)
	var status := _cell(g, e, 7)
	e.ship.visible_mask = kept
	var unseen := status != null and status.text == "Unseen"
	var ok := unseen and fig != null and fig.text == "+300"
	_check(label, ok, "status '%s' (want Unseen), figure '%s' (want +300), viewer team %d" % [status.text if status != null else "none", fig.text if fig != null else "none", world.viewer_team])
	sb.free()


## T04: with no feature the table has 8 columns, the titles and the widths of today (the feature is taken out of the match for the
## case and put back after it).
func _t04() -> void:
	var label := "T04 tab: with no feature the table has 8 columns, the titles and the widths of today"
	world.features.erase("bounties")
	var sb := _board(false)
	world.features["bounties"] = _f
	var bad: Array = []
	for t in 2:
		var g: GridContainer = sb._grids[t]
		if g.columns != 8 or _title_labels(g) != 8 or g.get_child_count() % 8 != 0:
			bad.append("team %d has %d columns, %d title labels, %d cells" % [t, g.columns, _title_labels(g), g.get_child_count()])
			continue
		for c in 8:
			var l := g.get_child(c) as Label
			if l.text != TITLES[c] or not is_equal_approx(l.custom_minimum_size.x, float(WIDTHS[c])):
				bad.append("team %d title %d reads '%s' at %.0f" % [t, c, l.text, l.custom_minimum_size.x])
	_check(label, bad.is_empty(), "; ".join(bad))
	sb.free()


## T05: the nine widths of one team's table sum to 945 and fit 1280 (the widths come from the title Labels, never a constant).
func _t05() -> void:
	var label := "T05 tab: the nine widths of one team's table sum to 945 and fit 1280"
	var sb := _board(false)
	var g: GridContainer = sb._grids[0]
	if not _has_eighth(g):
		_check(label, false, "no eighth column (%d columns, %d title labels)" % [g.columns, _title_labels(g)])
		sb.free()
		return
	var sum := 0.0
	for c in 9:
		sum += (g.get_child(c) as Label).custom_minimum_size.x
	var total := sum + float(g.get_theme_constant("h_separation") * 8)
	_check(label, is_equal_approx(sum, 945.0) and total <= WINDOW_W, "the widths sum to %.0f (want 945), with the gaps %.0f (at most %.0f)" % [sum, total, WINDOW_W])
	sb.free()


## T06: the same scene with `embedded = true` (the Admiral's Pilots tab) has the column too.
func _t06() -> void:
	var label := "T06 tab: the same scene with `embedded = true` (the Admiral's Pilots tab) has the column too"
	var sb := _board(true)
	var bad: Array = []
	for t in 2:
		var g: GridContainer = sb._grids[t]
		if not _has_eighth(g):
			bad.append("team %d has %d columns and %d title labels" % [t, g.columns, _title_labels(g)])
	if not bad.is_empty():
		_check(label, false, "no eighth column: " + "; ".join(bad))
		sb.free()
		return
	var title := _figure_title()
	var a := _real(0, 0)
	if title == "" or a == null or not _has(_f, "running_bounty"):
		_check(label, false, "missing Scoreboard.FIGURE_TITLE or feature.running_bounty, or no pilot on team 0")
		sb.free()
		return
	_set_score(a, 400.0)
	sb._refresh()
	var g0: GridContainer = sb._grids[0]
	var fig := _cell(g0, a, 8)
	var ok := sb.embedded and (g0.get_child(8) as Label).text == title and fig != null and fig.text == "+300"
	_check(label, ok, "embedded %s, ninth title '%s', figure '%s'" % [str(sb.embedded), (g0.get_child(8) as Label).text, fig.text if fig != null else "none"])
	sb.free()


## The marks the feature gives for viewer team `vt` (an empty list when it has no minimap_marks).
func _marks(vt: int) -> Array:
	if not _has(_f, "minimap_marks"):
		return []
	var out: Array = _f.call("minimap_marks", vt)
	return out


## The marks of `marks` that sit at world point `pos`.
func _marks_at(marks: Array, pos: Vector2) -> Array:
	var out: Array = []
	for mk: Dictionary in marks:
		var at: Vector2 = mk.get("pos", Vector2(INF, INF))
		if at.is_equal_approx(pos):
			out.append(mk)
	return out


## M01: one mark for a pilot with 300 whose ship the viewer's team sees: text +300, colour ACE, shape ring (the pilot is our own
## ship, never an enemy).
func _m01() -> void:
	var label := "M01 map: one mark for a pilot with 300 whose ship the viewer's team sees: text +300, colour ACE, shape ring"
	var missing := _missing(["running_bounty", "minimap_marks"])
	if not missing.is_empty():
		_check(label, false, "missing " + ", ".join(missing))
		return
	var own := _real(0, 0)
	if not _fly(own):
		_check(label, false, "SKIP: no own ship in flight")
		return
	_dict("score").clear()
	_set_score(own, 400.0)
	var marks := _marks(0)
	var mine := _marks_at(marks, own.ship.global_position)
	var ok := marks.size() == 1 and mine.size() == 1
	var detail := "%d marks in all, %d at the ship" % [marks.size(), mine.size()]
	if ok:
		var mk: Dictionary = mine[0]
		ok = str(mk.get("text", "")) == "+300" and mk.get("color", Color.BLACK) == Palette.ACE and str(mk.get("shape", "")) == "ring"
		detail = "text '%s', colour %s, shape '%s'" % [str(mk.get("text", "")), str(mk.get("color", "none")), str(mk.get("shape", ""))]
	_check(label, ok, detail)


## M02: no mark for a pilot with nothing, none for an enemy ship our team cannot see, one for our own ship, and all of them for a
## spectator (vt -1); the unseen enemy is read again with its mask set so our team sees it, and then has its mark, so the negative
## never passes for the wrong reason.
func _m02() -> void:
	var label := "M02 map: no mark for a pilot with nothing, none for an enemy ship our team cannot see, one for our own ship, and all of them for a spectator (vt -1)"
	var missing := _missing(["running_bounty", "minimap_marks"])
	if not missing.is_empty():
		_check(label, false, "missing " + ", ".join(missing))
		return
	var own := _real(0, 0)
	var idle := _real(0, 1)
	var enemy := _real(1, 0)
	if not _fly(own) or not _fly(idle) or not _fly(enemy):
		_check(label, false, "SKIP: not all three ships (own, idle, enemy) are in flight")
		return
	_dict("score").clear()
	_set_score(own, 400.0)
	_set_score(enemy, 400.0)
	# One stretch with no waiting (see T03): the enemy's sight mask is changed, read, and put back.
	var kept := enemy.ship.visible_mask
	enemy.ship.visible_mask = 0
	var unseen := _marks(0)
	enemy.ship.visible_mask = 1 << 0
	var seen := _marks(0)
	enemy.ship.visible_mask = kept
	var spectator := _marks(-1)
	var ok := unseen.size() == 1 and _marks_at(unseen, own.ship.global_position).size() == 1 and _marks_at(unseen, idle.ship.global_position).is_empty() and _marks_at(unseen, enemy.ship.global_position).is_empty()
	ok = ok and seen.size() == 2 and _marks_at(seen, enemy.ship.global_position).size() == 1
	ok = ok and spectator.size() == 2 and _marks_at(spectator, enemy.ship.global_position).size() == 1 and _marks_at(spectator, idle.ship.global_position).is_empty()
	_check(label, ok, "unseen enemy: %d marks (want 1); enemy seen: %d (want 2); spectator: %d (want 2)" % [unseen.size(), seen.size(), spectator.size()])


## M03: the minimap code draws a mark's text through _note and still draws a mark without text as before (the check reads the body of
## _draw_feature_marks as text; the picture itself is for a person to look at).
func _m03() -> void:
	var label := "M03 map: the minimap code draws a mark's text through _note and still draws a mark without text as before"
	var f := FileAccess.open("res://scripts/ui/minimap.gd", FileAccess.READ)
	if f == null:
		_check(label, false, "cannot open scripts/ui/minimap.gd")
		return
	var src := f.get_as_text()
	f.close()
	var at := src.find("func _draw_feature_marks(")
	if at < 0:
		_check(label, false, "no func _draw_feature_marks in scripts/ui/minimap.gd")
		return
	var end := src.find("\nfunc ", at + 10)
	var body := src.substr(at) if end < 0 else src.substr(at, end - at)
	var ok := body.contains("_note(") and body.contains("\"text\"") and body.contains("draw_arc(") and body.contains("draw_colored_polygon(")
	_check(label, ok, "in the body of _draw_feature_marks: _note( %s, \"text\" %s, draw_arc( %s, draw_colored_polygon( %s" % [str(body.contains("_note(")), str(body.contains("\"text\"")), str(body.contains("draw_arc(")), str(body.contains("draw_colored_polygon("))])


## M04: never more than one mark per pilot, never more marks than pilots (every pilot of both teams carries 400, as many as can fly
## are flying, and each viewer team and the spectator are read).
func _m04() -> void:
	var label := "M04 map: never more than one mark per pilot, never more marks than pilots"
	var missing := _missing(["running_bounty", "minimap_marks"])
	if not missing.is_empty():
		_check(label, false, "missing " + ", ".join(missing))
		return
	_dict("score").clear()
	var pilots: Array = []
	var flying: Array = []
	for p: PilotProfile in world.profiles:
		if p.is_crew:
			continue
		pilots.append(p)
		_set_score(p, 400.0)
		if p.role != "admiral" and p.slot < Rules.PILOTS_PER_TEAM and _fly(p):
			flying.append(p)
	if flying.size() < 2:
		_check(label, false, "SKIP: fewer than two pilots in flight")
		return
	var bad: Array = []
	for vt: int in [0, 1, -1]:
		var marks := _marks(vt)
		if marks.size() > pilots.size():
			bad.append("viewer %d: %d marks for %d pilots" % [vt, marks.size(), pilots.size()])
		for p: PilotProfile in flying:
			var n := _marks_at(marks, p.ship.global_position).size()
			if n > 1:
				bad.append("viewer %d: %d marks at one ship" % [vt, n])
	_check(label, bad.is_empty(), "; ".join(bad))


## M06: a ship a blackout feature hides gets no mark while a visible enemy still does (two enemy ships our team sees; a stand-in
## blackout feature hides one of them; read again without it, both have their mark, so the negative never passes for the wrong
## reason; the stand-in is taken out of the match and the sight masks are put back in the same stretch).
func _m06() -> void:
	var label := "M06 map: a ship a blackout feature hides gets no mark while a visible enemy still does"
	var missing := _missing(["running_bounty", "minimap_marks"])
	if not missing.is_empty():
		_check(label, false, "missing " + ", ".join(missing))
		return
	var hidden := _real(1, 0)
	var shown := _real(1, 1)
	if not _fly(hidden) or not _fly(shown):
		_check(label, false, "SKIP: not both enemy ships are in flight")
		return
	_dict("score").clear()
	_set_score(hidden, 400.0)
	_set_score(shown, 400.0)
	var kept_hidden := hidden.ship.visible_mask
	var kept_shown := shown.ship.visible_mask
	hidden.ship.visible_mask = 1 << 0
	shown.ship.visible_mask = 1 << 0
	var blackout := Blackout.new()
	blackout.ship = hidden.ship
	world.features["blackout_stub"] = blackout
	var with_it := _marks(0)
	world.features.erase("blackout_stub")
	var without := _marks(0)
	hidden.ship.visible_mask = kept_hidden
	shown.ship.visible_mask = kept_shown
	var ok := with_it.size() == 1 and _marks_at(with_it, shown.ship.global_position).size() == 1 and _marks_at(with_it, hidden.ship.global_position).is_empty() and without.size() == 2
	_check(label, ok, "with the blackout: %d marks (want 1, the visible enemy's); without it: %d (want 2)" % [with_it.size(), without.size()])


## M05: the feature, the scores and the match are as before the check (the feature is the one in the match, its scores are those it
## had, no pilot was added, and no scoreboard of the check is left in the tree).
func _m05(kept_score: Dictionary, kept_profiles: int) -> void:
	var ok: bool = world.features.get("bounties") == _f and _dict("score") == kept_score and world.profiles.size() == kept_profiles and get_child_count() == 0
	_check("M05 restore: the feature, the scores and the match are as before the check", ok, "feature %s, scores %s, pilots %d (want %d), scenes left %d" % [str(world.features.get("bounties") == _f), str(_dict("score") == kept_score), world.profiles.size(), kept_profiles, get_child_count()])
