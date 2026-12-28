extends Node
## WHAT THIS IS: the check that the screen says who has which place: the scoreboard's column "Lane" (Top, Mid, Bottom or Jungle for
## every pilot's seat) and, in the Admiral's view only, the same word on the name tag of the Admiral's own computer pilots. It
## reads and draws only; nothing it looks at is read by the match.
##
## HOW IT WORKS: setup() takes the world; once the HUD exists every pilot is put in flight and the cases run in one stretch with no
## waiting. Each case builds the real scenes/ui/scoreboard.tscn or calls ShipVisual.name_label(), and finds the column by its title,
## so a tree without it prints FAIL lines and no script error. An enemy our team cannot see is made by putting its ship's
## visible_mask at 0, reading, and putting it back. The seat decides the cases: the Admiral's run holds the tag cases, the pilot's
## run holds the case of the person's own word. It prints one PASS or FAIL line per case (every label starts with the case ID), a
## REACHED line with what the match gave it, then "role1_check: N checks, M failures" and, when M is 0, "role1_check: 0 failures".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --force-hud --seed=7 --test=role1_check
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --test=role1_check
##
## WHO USES IT: main.gd loads it for --test=role1_check (it calls setup()); it is a row of the check list.

## The word each job must read, written out here and not taken from the game's code.
const WORDS := {"top": "Top", "mid": "Mid", "bot": "Bottom", "jungle": "Jungle"}
## The column's title.
const TITLE := "Lane"
## The window's smallest width in pixels, which a team's table must fit.
const WINDOW_W := 1280.0
## The width of the running bounty's column, added to the table's when that rule is on.
const FIGURE_W := 80.0
## The room a name tag has, in screen pixels at its font size (ShipVisual draws it 120 wide at size 11).
const TAG_W := 120.0
## The tag's font size in screen pixels.
const TAG_SIZE := 11

## The running match (set by setup()).
var world: World
## True once the check has started.
var _started := false
## How many cases ran.
var _checks := 0
## How many cases failed.
var _fails := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w


## Every frame: time out after 90 s of real time; start once the HUD exists.
func _process(_dt: float) -> void:
	if world == null or _started:
		return
	if Time.get_ticks_msec() > 90000:
		print("role1_check: timeout")
		get_tree().quit()
		return
	var hud := get_tree().root.find_child("Hud", true, false)
	if hud == null or world.camera == null:
		return
	_started = true
	_run(hud)


## The whole check, then the summary line and quit.
func _run(hud: Node) -> void:
	var admiral := world.human_role == "admiral"
	var flying := 0
	for p: PilotProfile in world.profiles.duplicate():
		if not p.is_crew and _fly(p):
			flying += 1
	print("role1_check: REACHED seat=%s viewer_team=%d pilots_in_flight=%d" % [world.human_role, world.viewer_team, flying])
	_r01()
	_r02()
	_r03()
	_r04()
	if admiral:
		_r06_admiral()
		_r07()
	else:
		_r05(hud)
		_r06_pilot()
	_r08()
	print("role1_check: %d checks, %d failures" % [_checks, _fails])
	if _fails == 0:
		print("role1_check: 0 failures")
	get_tree().create_timer(0.3).timeout.connect(func() -> void: get_tree().quit())


## Count one check and print its PASS or FAIL line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	_checks += 1
	if ok:
		print("PASS ", what, ("  (" + detail + ")") if detail != "" else "")
	else:
		_fails += 1
		print("FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## True when pilot `p` is flying a ship that is there and alive; a docked pilot is launched first.
func _fly(p: PilotProfile) -> bool:
	if p.state == "docked":
		if p.hull_id == "":
			p.hull_id = "fighter"
		world.launch(p)
	return p.state == "flying" and p.ship != null and is_instance_valid(p.ship) and p.ship.alive


## A real scoreboard, in the tree and set up on the match; `embedded` as the Admiral's Pilots tab sets it.
func _board(emb: bool) -> Scoreboard:
	var sb := (load("res://scenes/ui/scoreboard.tscn") as PackedScene).instantiate() as Scoreboard
	sb.embedded = emb
	add_child(sb)
	sb.setup(world)
	return sb


## The place of the column titled `title` in grid `g`, or -1.
func _column(g: GridContainer, title: String) -> int:
	for c in mini(g.columns, g.get_child_count()):
		var l := g.get_child(c) as Label
		if l != null and l.text == title:
			return c
	return -1


## The text of pilot `p`'s cell under `title`, or "no cell".
func _cell(g: GridContainer, p: PilotProfile, title: String) -> String:
	var c := _column(g, title)
	if c < 0:
		return "no cell"
	var who := p.callsign + Scoreboard.name_tag(p)
	for r in range(1, int(g.get_child_count() / float(g.columns))):
		if (g.get_child(r * g.columns) as Label).text == who:
			return (g.get_child(r * g.columns + c) as Label).text
	return "no cell"


## The pilots of `team` that have a line (crews of bought ships have none).
func _pilots(team: int) -> Array:
	return world.profiles.filter(func(p: PilotProfile) -> bool: return p.team == team and not p.is_crew)


## R01: the column is there, second, alone and embedded.
func _r01() -> void:
	var bad: Array = []
	for emb: bool in [false, true]:
		var sb := _board(emb)
		for t in 2:
			var g: GridContainer = sb._grids[t]
			if _column(g, TITLE) != 1:
				bad.append("embedded=%s team %d: '%s' is at column %d of %d" % [emb, t, TITLE, _column(g, TITLE), g.columns])
		sb.free()
	_check("R01 board: each team's table has the column 'Lane' after 'Pilot', alone and inside the Admiral's board", bad.is_empty(), "; ".join(bad))


## R02: every pilot's cell reads the word of their seat.
func _r02() -> void:
	var sb := _board(false)
	var bad: Array = []
	var rows := 0
	var junglers := 0
	for t in 2:
		for p: PilotProfile in _pilots(t):
			if not WORDS.has(p.role):
				continue
			# An enemy is looked at while our team can see them (R04 has the other side).
			var kept := 0
			var ship: Ship = p.ship if p.ship != null and is_instance_valid(p.ship) else null
			if ship != null:
				kept = ship.visible_mask
				ship.visible_mask = 7
				sb._refresh()
			var got := _cell(sb._grids[t], p, TITLE)
			if ship != null:
				ship.visible_mask = kept
			rows += 1
			if p.role == "jungle":
				junglers += 1
			if got != String(WORDS[p.role]):
				bad.append("%s (%s) reads '%s'" % [p.callsign, p.role, got])
	sb.free()
	_check("R02 board: every pilot of both teams reads the word of their seat", bad.is_empty() and rows >= 9 and junglers >= 1, "%d rows, %d jungle rows%s" % [rows, junglers, "" if bad.is_empty() else "; " + "; ".join(bad.slice(0, 4))])


## R03: the Admiral's seat has none.
func _r03() -> void:
	var sb := _board(false)
	var got: Array = []
	for t in 2:
		for p: PilotProfile in _pilots(t):
			if p.role == "admiral":
				got.append(_cell(sb._grids[t], p, TITLE))
	sb.free()
	_check("R03 board: the Admiral's seat has no lane ('—' on both teams)", got == ["—", "—"], str(got))


## R04: an unseen enemy's lane is hidden with their ship.
func _r04() -> void:
	var vt := world.viewer_team
	var e: PilotProfile = null
	for p: PilotProfile in _pilots(Rules.enemy_of(vt)):
		if p.role == "jungle" and _fly(p):
			e = p
	if e == null:
		_check("R04 board: an unseen enemy's lane is hidden with their ship", false, "no enemy jungle pilot in flight")
		return
	var sb := _board(false)
	var g: GridContainer = sb._grids[e.team]
	var kept := e.ship.visible_mask
	e.ship.visible_mask = 0
	sb._refresh()
	var unseen := [_cell(g, e, "Ship"), _cell(g, e, TITLE), _cell(g, e, "Status")]
	e.ship.visible_mask = 7
	sb._refresh()
	var seen := [_cell(g, e, TITLE), _cell(g, e, "Status")]
	e.ship.visible_mask = kept
	sb.free()
	_check("R04 board: an unseen enemy's lane is hidden with their ship, and reads again once seen", unseen == ["?", "?", "Unseen"] and seen == ["Jungle", "Flying"], "unseen %s, seen %s" % [unseen, seen])


## R05 (pilot's seat): the person's word on the board is their own panel's.
func _r05(hud: Node) -> void:
	var h := world.human
	var kept := h.role
	var panel: HudMePanel = hud.get("me_panel")
	var bad: Array = []
	var sb := _board(false)
	for role: String in WORDS:
		h.role = role
		panel.refresh(world)
		sb._refresh()
		var line: String = (panel.get_node("Rows/Line") as Label).text
		var want := String(WORDS[role]) + ("" if role == "jungle" else " lane")
		var cell := _cell(sb._grids[h.team], h, TITLE)
		if not line.ends_with("· " + want) or cell != String(WORDS[role]):
			bad.append("%s: panel '%s', board '%s'" % [role, line.get_slice("\n", 1), cell])
	sb.free()
	h.role = kept
	panel.refresh(world)
	_check("R05 person: the board's word is the one the person's own panel shows, for each of the four seats", bad.is_empty(), "; ".join(bad))


## R06 (Admiral's seat): whose name tag carries a word.
func _r06_admiral() -> void:
	var own := 0
	var bad: Array = []
	for p: PilotProfile in world.profiles:
		if p.is_crew or not _fly(p):
			continue
		var plain := p.ship.display_name.to_upper()
		var got := ShipVisual.name_label(false, p.ship)
		var mine := p.team == world.human_team and WORDS.has(p.role)
		var want := plain + " · " + String(WORDS[p.role]).to_upper() if mine else plain
		if mine:
			own += 1
			# A bought ship's crew has a job field too and gets no word.
			p.is_crew = true
			if ShipVisual.name_label(false, p.ship) != plain:
				bad.append("a crew's tag reads '%s'" % ShipVisual.name_label(false, p.ship))
			p.is_crew = false
		if got != want:
			bad.append("'%s' (want '%s')" % [got, want])
	_check("R06 tag, Admiral's view: own computer pilots wear their word, enemies, crews and the Admiral's seat do not", bad.is_empty() and own >= 4, "%d own pilots in flight%s" % [own, "" if bad.is_empty() else "; " + "; ".join(bad.slice(0, 4))])


## R06 (pilot's seat): no name tag carries a word.
func _r06_pilot() -> void:
	var bad: Array = []
	var seen := 0
	for p: PilotProfile in world.profiles:
		if p.is_crew or p.is_human or not _fly(p):
			continue
		seen += 1
		if ShipVisual.name_label(false, p.ship) != p.ship.display_name.to_upper():
			bad.append(ShipVisual.name_label(false, p.ship))
	_check("R06 tag, a pilot's view: no name tag carries a lane word", bad.is_empty() and seen >= 4, "%d computer pilots in flight%s" % [seen, "" if bad.is_empty() else "; " + ", ".join(bad.slice(0, 4))])


## Widths only: no picture is taken, so how the tags sit beside each other is not measured here.
func _r07() -> void:
	var font := ThemeDB.fallback_font
	var widest := 0.0
	var which := ""
	for n: String in Roster.HALCYON + Roster.CINDER:
		for role: String in WORDS:
			var text := n.to_upper() + " · " + String(WORDS[role]).to_upper()
			var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, TAG_SIZE).x
			if w > widest:
				widest = w
				which = text
	_check("R07 tag: the widest name with a word fits the tag's 120 pixels", widest > 0.0 and widest <= TAG_W, "'%s' is %.0f wide" % [which, widest])


## R08: a team's table still fits the narrowest window.
func _r08() -> void:
	var sb := _board(false)
	var w := 0.0
	var box := sb.get_combined_minimum_size().x
	var figure := false
	for t in 2:
		var g: GridContainer = sb._grids[t]
		var sum := 0.0
		for c in g.columns:
			sum += (g.get_child(c) as Label).custom_minimum_size.x
		w = maxf(w, sum + float(g.get_theme_constant("h_separation") * (g.columns - 1)))
		figure = figure or _column(g, Scoreboard.FIGURE_TITLE) >= 0
	sb.free()
	# The bounty's column is there when that rule is on; else its room is added here.
	var full := maxf(w, box) + (0.0 if figure else FIGURE_W + 10.0)
	_check("R08 board: the table fits a 1280 wide window, with the bounty column", w > 0.0 and full <= WINDOW_W, "columns %.0f, box %.0f, bounty column in the table: %s, in all %.0f" % [w, box, figure, full])
