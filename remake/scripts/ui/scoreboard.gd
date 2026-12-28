class_name Scoreboard
extends PanelContainer
## WHAT THIS IS: the table of both teams' pilots: who they are, their lane (Top,
## Mid, Bottom or Jungle), their ship, K/D/A (kills / deaths / assists), minion
## last hits, Scum bounties collected, credits earned and what they are doing now.
##
## HOW IT WORKS: the layout is the scene scenes/ui/scoreboard.tscn: a box
## (the "ScoreLook" look) holding a scroll area, Scroll, with one column in
## it, Col > HalcyonHead, Halcyon, CinderHead, Cinder (T-126a: _ready() moves each heading into a row with a 12 px team mark
## before it, TeamMarks). Each team has a
## heading line and a grid (a table)
## whose first row is the column titles (Pilot, Lane, Ship, K / D / A, Minions,
## Scum shares, Earned, Status); each title's minimum width in the scene is
## its column's width in pixels. The box is as tall as its table, unless
## `max_height` is smaller (a short window): then the table scrolls inside
## the box. Twice a second while it is on screen,
## _refresh() rewrites the headings (team kills, turrets destroyed,
## mothership hull (the enemy's as last seen, "not seen" before), and for the enemy team in a match with a human seat the level it
## is played at: "Very hard: earns 150%" or "Hard: normal income", from Difficulty) and one row per pilot, best first (kills count 3,
## assists 1). Rows are added or removed so each grid always has exactly
## one per pilot; a new cell is as wide as the title at the top of its
## column. An enemy's ship and lane are shown only while our team can see the
## ship ("?" and "Unseen" otherwise). Your own row is in the interface's highlight colour,
## dead pilots grey.
##
## With the rule switch "bounties" on (the feature has running_bounty), each table has a ninth column, FIGURE_TITLE ("Bounty"):
## the running bounty the pilot carries, "+300" in the ace colour, and an empty cell for a pilot who carries nothing. It is written
## for every pilot, an unseen enemy included, as the Earned column is. The title is made in code when the feature is there (the
## grid keeps 8 columns and the scene's titles without it), put at index 8 of the grid, and the old cells are rebuilt at the new size.
##
## WHO USES IT: HudPanels makes it from scenes/ui/scoreboard.tscn for
## pilots (shown while Tab is held). AdmiralBoard makes one from the same
## scene for its Pilots tab, setting `embedded` first.

## The title of the last column, the running bounty a pilot carries (only with the rule switch "bounties" on).
const FIGURE_TITLE := "Bounty"
## The width of that column in pixels, as wide as its neighbours Minions and Earned.
const FIGURE_WIDTH := 80.0
## The columns a table has without the feature (Pilot to Status); one more is the figure.
const BASE_COLUMNS := 8

## The game world (set by setup()).
var world: World
## True when shown inside another panel (the Admiral board): then it has no
## background box of its own and lets the mouse pass through. Must be set
## before the node joins the scene.
var embedded := false
## The tallest the box may be, in pixels (HudPanels sets it from the window's
## height). A taller table scrolls inside the box. Ignored when embedded,
## where the Admiral board scrolls the table itself.
var max_height := INF:
	set(v):
		max_height = v
		_fit()
## Seconds until the next refresh (counts down from 0.5).
var _t := 0.0
## The scroll area that holds the table.
@onready var _scroll: ScrollContainer = $Scroll
## The table's column (headings and grids).
@onready var _col: VBoxContainer = $Scroll/Col
## One grid per team (index = team: 0 Aurelian, 1 Vhorr). Its first row is
## the column titles.
@onready var _grids: Array[GridContainer] = [$Scroll/Col/Halcyon, $Scroll/Col/Cinder]
## One heading label per team.
@onready var _heads: Array[Label] = [$Scroll/Col/HalcyonHead, $Scroll/Col/CinderHead]


## Called once when the node joins the scene: inside the Admiral board,
## drop our box and let the mouse pass through (and do not scroll: the board
## does); give each team's heading the team's colour.
func _ready() -> void:
	if embedded:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	for t in 2:
		_heads[t].add_theme_color_override("font_color", Palette.team(t))
		# T-126a: a 12 px team mark (TeamMarks) before the heading, 4 px gap: the label moves into a row with it, in the same
		# place of the column.
		var head := _heads[t]
		var col := head.get_parent()
		var at := head.get_index()
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 0)
		col.add_child(row)
		col.move_child(row, at)
		head.reparent(row, false)
		head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(TeamMarks.View.new(t, 12.0, ThemeDB.fallback_font.get_height(17)))
		row.move_child(row.get_child(row.get_child_count() - 1), 0)


## Remember the world and fill the table once.
func setup(w: World) -> void:
	world = w
	_refresh()


## Make the scroll area as tall as the table, but no taller than the box may
## be (max_height less the box's own padding). A scroll area asks for only
## the height it is given, so this is what makes a tall table scroll
## instead of making the box taller than the window.
func _fit() -> void:
	if embedded or _col == null:
		return
	var room := max_height - get_theme_stylebox("panel").get_minimum_size().y
	var h := minf(_col.get_combined_minimum_size().y, room)
	if absf(_scroll.custom_minimum_size.y - h) > 0.5:
		_scroll.custom_minimum_size = Vector2(0, h)


## Every frame: while on screen, refresh twice a second (every 0.5 s).
func _process(dt: float) -> void:
	if not is_visible_in_tree() or world == null:
		return
	_t -= dt
	if _t <= 0.0:
		_t = 0.5
		_refresh()


## Rewrite both teams' headings and rows (see HOW IT WORKS).
func _refresh() -> void:
	if world == null or _grids.is_empty():
		return
	var vt := world.viewer_team
	# The enemy team's heading ends with the level ("  ·  Hard: normal income") in a match
	# with a human seat (Difficulty.tag_mult() is -1 when the match names no level).
	var enemy_mult := Difficulty.tag_mult(world)
	for t in 2:
		# Step 1: the heading.
		var ts := world.teams[t]
		var ms := world.mothership(t)
		var level := "  ·  " + Difficulty.heading_tag(enemy_mult, Difficulty.tag_level(world)) if enemy_mult >= 0.0 and t == Rules.enemy_of(world.human_team) else ""
		var ms_words := "mothership %d%%" % int(ms.hull_frac() * 100.0)
		if (vt == 0 or vt == 1) and vt != t:
			# An enemy's hull reads as it was last seen (the top bar's record).
			var bar := HudTopBar.of(self)
			var rec: Dictionary = bar.sighting(world, t) if bar != null else {}
			ms_words = "mothership %d%%" % int(float(rec["hull"]) * 100.0) if bool(rec.get("seen", false)) else "mothership not seen"
		UiKit.set_text(_heads[t], "%s  ·  %d kills  ·  %d turrets destroyed  ·  %s%s%s" % [Rules.TEAM_DISPLAY[t], ts.kills, ts.turrets_destroyed, ms_words, _feature_notes(t), level])
		# Step 2: this team's pilots, best score first. The crew of a bought
		# ship is not a pilot and gets no line.
		var rows: Array = []
		for p: PilotProfile in world.profiles:
			if p.team == t and not p.is_crew:
				rows.append(p)
		rows.sort_custom(func(a: PilotProfile, b: PilotProfile) -> bool: return a.kills * 3 + a.assists > b.kills * 3 + b.assists)
		# Step 3: make the grid exactly the right size: the title row plus
		# one row per pilot (each row is one label per column). A new cell
		# copies the size of the title at the top of its column.
		var g := _grids[t]
		if g.columns == BASE_COLUMNS and _figure_feature() != null:
			_add_figure_column(g)
		var need := (rows.size() + 1) * g.columns
		while g.get_child_count() < need:
			var title: Label = g.get_child(g.get_child_count() % g.columns)
			var l := UiKit.label("", 13, Palette.ICE)
			l.custom_minimum_size = title.custom_minimum_size
			l.clip_text = true
			g.add_child(l)
		while g.get_child_count() > need:
			var last := g.get_child(g.get_child_count() - 1)
			g.remove_child(last)
			last.queue_free()
		# Step 4: fill each pilot's row.
		for r in rows.size():
			var p: PilotProfile = rows[r]
			_fill_row(g, r, p, t, vt)
	# Step 5: the table may now be taller or shorter.
	_fit()


## The bounty feature when this match has it and it can say what a pilot carries (running_bounty), else null.
func _figure_feature() -> Object:
	var f: Object = world.features.get("bounties")
	if f != null and f.has_method("running_bounty"):
		return f
	return null


## Give grid `g` its ninth column: make the title Label (FIGURE_TITLE, the look and the width of its neighbours), put it at index
## BASE_COLUMNS of the grid (right after the eight titles), throw away every cell after it (the old eight-column rows, which
## _refresh rebuilds at the new size) and only then say the grid has 9 columns, so the title row never lacks a cell.
func _add_figure_column(g: GridContainer) -> void:
	var title := Label.new()
	title.text = FIGURE_TITLE
	title.theme_type_variation = &"MistText"
	title.add_theme_font_size_override("font_size", 12)
	title.custom_minimum_size = Vector2(FIGURE_WIDTH, 0)
	g.add_child(title)
	g.move_child(title, BASE_COLUMNS)
	for i in range(g.get_child_count() - 1, BASE_COLUMNS, -1):
		var old := g.get_child(i)
		g.remove_child(old)
		old.queue_free()
	g.columns = BASE_COLUMNS + 1


## Feature hook: the extra heading text of team `t`: whatever the feature
## modules in World.features that have scoreboard_note(team) -> String say
## (FeatsFeature lists the team's feats). "" when no feature is on. It goes
## through Rules.display_label(), in case a note names a team by its
## internal label.
func _feature_notes(t: int) -> String:
	var out := ""
	if world.features.is_empty():
		return out
	for f: Object in world.features.values():
		if f.has_method("scoreboard_note"):
			out += str(f.call("scoreboard_note", t))
	return Rules.display_label(out)


## The tag after a pilot's callsign: "" for a computer pilot, " (you)" for the human, " (you, deputy)" while the deputy flies
## the human's ship (Deputy.mark): the row stays yours and says who is at the controls.
static func name_tag(p: PilotProfile) -> String:
	if not p.is_human:
		return ""
	if p.state == "flying" and p.ship != null and is_instance_valid(p.ship) and Deputy.mark(p.ship) == "deputy":
		return " (you, deputy)"
	return " (you)"


## Write pilot `p` (of team `t`) into row `r` of grid `g` (row 0 is the
## first pilot, just under the titles). `vt` is the team we see as
## (-1 = a spectator who sees everything).
func _fill_row(g: GridContainer, r: int, p: PilotProfile, t: int, vt: int) -> void:
	# Step 1: the ship, the lane and the status, by what the pilot is doing. The lane is the seat's word ("—" for the
	# Admiral's seat, which has none); an enemy's is hidden with their ship, in every state: a pilot with no ship in space
	# is not seen.
	var ship := "—"
	var status := ""
	var visible_to_us := vt < 0 or FogOff.is_on() or t == vt or (p.ship != null and is_instance_valid(p.ship) and p.ship.visible_to(vt))
	var place := HudMePanel.place_word(p.role)
	if place == "":
		place = "—"
	elif not visible_to_us:
		place = "?"
	match p.state:
		"flying":
			ship = String(Ships.HULLS[p.ship.hull_id]["label"]) if visible_to_us and p.ship != null and is_instance_valid(p.ship) else "?"
			status = "Flying" if visible_to_us else "Unseen"
		"docked":
			status = "At the mothership"
		"spooling":
			status = "Hyperspace jump"
		"dead":
			# An enemy's row shows the countdown alone: the wait for their mothership would tell whether they own a repair bay.
			var held := HudBanner.launch_wait(world, p) if vt < 0 or t == vt else 0.0
			status = "Respawn in %ds" % int(ceil(maxf(p.respawn_t, held)))
	if p.role == "admiral":
		status = "Admiral · " + status
	# Step 2: the cells, left to right, and the row's colour.
	var vals := [p.callsign + Scoreboard.name_tag(p), place, ship, p.kda(), str(p.minion_kills), str(p.monster_kills), Util.money(p.earned), status]
	# With the bounty feature the ninth value is the running bounty the pilot carries ("+300"), empty when they carry nothing; it is
	# written for every pilot, an unseen enemy included, as the Earned total is.
	var figure := 0
	var feature := _figure_feature()
	if feature != null:
		figure = int(feature.call("running_bounty", p))
	if g.columns > BASE_COLUMNS:
		vals.append("+%d" % figure if figure > 0 else "")
	for c in g.columns:
		var l: Label = g.get_child((r + 1) * g.columns + c)
		UiKit.set_text(l, vals[c])
		l.add_theme_color_override("font_color", UiKit.accent() if p.is_human else (Palette.MIST if p.state == "dead" else Palette.ICE))
	# Step 3: the figure cell's colour, after the loop above has set every cell's: the ace colour for a pilot who carries a bounty,
	# the row's usual colour for one who carries nothing.
	if g.columns > BASE_COLUMNS and figure > 0:
		(g.get_child((r + 1) * g.columns + BASE_COLUMNS) as Label).add_theme_color_override("font_color", Palette.ACE)
