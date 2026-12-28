extends Node
## WHAT THIS IS: the check of ten small repairs of how the screens look (LOOKMEND1): greyed cards (p1), the build list's
## "there is more" bar (p2), the selection panel's title (p3), the hint while something is armed (p4), the queue's arrows
## (p5), an alert's place name (p6), our own systems failure in the top bar (p7), the death card's enemy mark (p8), the
## danger triangle beside its own words (p9) and the sign on the small Drone cell (p10).
## HOW IT WORKS: it waits for the HUD and the command view, then runs each case on its own state and reads numbers from
## the screen's controls (a width against its box, a colour, a distance). It changes only what a case needs (queue
## orders, a mothership's failure time, the human's own state) and puts it back. It writes no user file.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-pilots
##   --no-admiral-ai --force-hud --seed=7 --test=lookmend1_check
## OUTPUT: "lookmend1_check: FAIL <case> <what>", "lookmend1_check INFO <case>: ..." with the numbers read, and last
## "lookmend1_check: N checks, K failures".
## WHO USES IT: main.gd loads it for --test=lookmend1_check.

## The real-time guard (milliseconds).
const TIMEOUT_MS := 300000
## The window most cases are run at, and the wide one.
const WINDOW := Vector2i(1280, 720)
const WIDE := Vector2i(1720, 720)

## The running match (set by setup()).
var world: World
## The HUD (found once it exists).
var hud: Hud
## The Admiral's command view.
var view: CommandView
## Our team.
var team := 0
## How many checks ran and how many failed.
var checks := 0
var fails := 0
## When the check started (real milliseconds).
var _t0 := 0


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF
	_t0 = Time.get_ticks_msec()
	_run()


## A real-time guard.
func _process(_dt: float) -> void:
	if world != null and Time.get_ticks_msec() - _t0 > TIMEOUT_MS:
		print("lookmend1_check: FAIL timeout")
		get_tree().quit()


## Count one check; print a FAIL line with `what` (it starts with the case's id) when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		fails += 1
		print("lookmend1_check: FAIL " + what)


## Print the numbers a case read.
func _info(what: String) -> void:
	print("lookmend1_check INFO " + what)


## Wait `n` drawn frames.
func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Wait for the HUD, run the cases, print the total and quit.
func _run() -> void:
	for i in 1200:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
		if hud != null and hud.command_view != null:
			break
		await get_tree().process_frame
	if hud == null or hud.command_view == null or world.human_role != "admiral":
		print("lookmend1_check: FAIL no command view (run with --role=admiral --force-hud)")
		get_tree().quit()
		return
	view = hud.command_view
	team = world.human_team
	get_tree().root.size = WINDOW
	for i in 1200:
		if view.is_showing() and view.prod != null and view.prod.visible:
			break
		await get_tree().process_frame
	view.refresh()
	await _frames(6)
	await _case_drone()
	await _case_queue()
	await _case_title()
	await _case_hint()
	await _case_alerts()
	await _case_cards()
	_case_death_mark()
	await _case_top_bar_and_banner()
	await _case_feed()
	print("lookmend1_check: %d checks, %d failures" % [checks, fails])
	get_tree().quit()


## The team's build list.
func _prod() -> Production:
	return (world.teams[team] as TeamState).production


## Take every order off the build list.
func _clear_queue() -> void:
	view.overlay.clear_selection()
	_prod().items.clear()
	view.prod._picked = ""
	view.prod._scroll = 0


## p10: the small Drone cell of the Build page carries the refused sign exactly while a click would be refused.
func _case_drone() -> void:
	_clear_queue()
	view.card.page = "build"
	view.card.refresh()
	var cell: CardCell = null
	for i in view.card._extra.size():
		if view.card._extra_ids[i] == "drone":
			cell = view.card._extra[i]
	_expect(cell != null and cell.slim, "p10 the Build page has a small Drone cell")
	if cell == null:
		return
	var open_mark: bool = cell._mark.visible
	_expect(not open_mark, "p10 a Drone cell that takes a click has no refused sign")
	for i in RtsHulls.DEPTH_DRONES:
		_prod().add_drone("")
	view.card.refresh()
	var why: String = world.command.drone_blocker(team)
	var inside := Rect2(Vector2.ZERO, cell.size).encloses(Rect2(cell._mark.position, cell._mark.size).grow(-1.0))
	_info("p10: blocker '%s', state %s, sign shown %s at %s in a cell of %s" % [why, str(cell.data.get("state", "")), cell._mark.visible, cell._mark.position, cell.size])
	_expect(why != "" and str(cell.data.get("state", "")) == "full" and cell._mark.visible and inside, "p10 a refused Drone cell shows the sign inside itself (sign shown %s)" % cell._mark.visible)
	_clear_queue()
	view.card.refresh()
	await _frames(1)


## p2 and p5: a queue longer than the eight rows shows that it goes on; the arrows are as big as a sign.
func _case_queue() -> void:
	_clear_queue()
	(world.teams[team] as TeamState).treasury = 0.0
	for i in 16:
		_prod().add_ship("fighter", 3)
	view.prod.refresh()
	await _frames(2)
	var thumb := view.prod.get("_more_thumb") as Control
	var track := view.prod.get("_more_track") as Control
	var shown := thumb != null and track != null and thumb.visible and track.visible
	var sizes := "none" if thumb == null or track == null else "thumb %s at y %.0f, track %s at y %.0f" % [thumb.size, thumb.position.y, track.size, track.position.y]
	_info("p2: %d orders, %s" % [view.prod._entries.size(), sizes])
	_expect(shown and thumb.size.x >= 3.0 and track.size.x >= 3.0 and absf(thumb.size.y - track.size.y * 8.0 / 16.0) <= 1.0 and thumb.position.x + thumb.size.x <= view.prod.size.x, "p2 16 orders: a bar says there are more (%s)" % sizes)
	view.prod._scroll = 8
	view.prod.refresh()
	_expect(shown and absf((thumb.position.y + thumb.size.y) - (track.position.y + track.size.y)) <= 1.0, "p2 at the end of the list the thumb is at the end of the bar")
	view.prod._scroll = 0
	view.prod.refresh()
	await _frames(2)
	# The wheel (told, not judged: the order says to report it).
	var over_row: Vector2 = view.prod._rows[2].global_position + Vector2(60.0, 12.0)
	var over_head: Vector2 = view.prod.global_position + Vector2(60.0, 12.0)
	var moved: Array = []
	for p: Vector2 in [over_row, over_head]:
		view.prod._scroll = 0
		view.prod.refresh()
		await _wheel(p)
		moved.append(view.prod._scroll)
	_info("p2 wheel: one notch down over a row moves the list by %d, over the header by %d" % [moved[0], moved[1]])
	view.prod._scroll = 0
	view.prod.refresh()
	_arrows()
	_clear_queue()
	for i in 3:
		_prod().add_ship("fighter", 3)
	view.prod.refresh()
	_expect(thumb != null and track != null and not thumb.visible and not track.visible, "p2 three orders: no bar")
	_clear_queue()
	view.prod.refresh()


## One notch of the wheel down with the mouse at HUD point `p`, as real events.
func _wheel(p: Vector2) -> void:
	var at := get_viewport().get_final_transform() * p
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	await _frames(2)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
		await _frames(2)


## p5: the arrows of a queue row are a line really drawn on the button, of a readable size in the words' colour, in the
## box R, H and x have (so it answers the pointer as theirs does), and the two boxes do not overlap.
func _arrows() -> void:
	var row: ProductionRow = view.prod._rows[0]
	for pair: Array in [[row._up, "up"], [row._down, "down"]]:
		var b: Button = pair[0]
		var line: Line2D = null
		for c in b.get_children():
			if c is Line2D and (c as Line2D).visible:
				line = c as Line2D
		var box := Rect2()
		var col := Color.TRANSPARENT
		var pts := PackedVector2Array()
		if line != null and line.points.size() > 1:
			pts = line.points
			col = line.default_color
			box = Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				box = box.expand(p)
		_info("p5 %s: button %s, arrow drawn %s, colour %s, look %s" % [pair[1], b.size, box.size, col, b.theme_type_variation])
		_expect(box.size.x >= 8.0 and box.size.y >= 4.0 and col == Palette.ICE and line.width >= 1.5 and Rect2(Vector2.ZERO, b.size).encloses(box), "p5 the %s arrow is %s in a button of %s" % [pair[1], box.size, b.size])
		_expect(pts.size() > 1 and (pts[1].y < pts[0].y) == (pair[1] == "up"), "p5 the %s arrow points %s" % [pair[1], pair[1]])
		var same := true
		for mode: String in ["normal", "hover", "pressed"]:
			same = same and b.get_theme_stylebox(mode) == row._cancel.get_theme_stylebox(mode)
		_expect(same and b.get_theme_stylebox("hover") != b.get_theme_stylebox("normal"), "p5 the %s arrow's box answers hover and press as R, H and x do" % pair[1])
	_expect(not row._up.get_rect().intersects(row._down.get_rect()), "p5 the two arrows do not overlap (%s and %s)" % [row._up.get_rect(), row._down.get_rect()])


## Is all of label `l`'s text on screen (one line inside its width, or wrapped lines inside its height)?
func _whole(l: Label) -> bool:
	var px := l.get_theme_font_size("font_size")
	var font := l.get_theme_font("font")
	if l.autowrap_mode == TextServer.AUTOWRAP_OFF:
		return font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x <= l.size.x
	var need := font.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, l.size.x, px)
	return need.y <= l.size.y and l.get_line_count() <= 2


## p3: a long title of the selection panel, made the way a player makes it (a selection, then the panel's refresh), is
## whole at 1280 and at 1720; while the same selection stands it does not grow again when its words get shorter.
func _case_title() -> void:
	for i in 20:
		(world.teams[team] as TeamState).production.spawn_now("fighter", 3)
	await _frames(4)
	var ids: Array[int] = []
	for rec: Squad in RtsSelect.our_squads(world, team):
		ids.append(rec.id)
	var sel := view.sel
	for size: Vector2i in [WINDOW, WIDE]:
		get_tree().root.size = size
		await _frames(6)
		view.overlay.clear_selection()
		sel.refresh()
		sel._head.text = ""
		view.overlay.set_selection(ids, false)
		view.overlay.sel_base = true
		sel.refresh()
		var px := sel._head.get_theme_font_size("font_size")
		var need := sel._head.get_theme_font("font").get_string_size(sel._head.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
		_info("p3 at %d: '%s' needs %.0f px at size %d, its box is %s" % [size.x, sel._head.text, need, px, sel._head.size])
		_expect(sel._head.text.begins_with("Ship function") and _whole(sel._head), "p3 at %d the whole title shows after a refresh (needs %.0f px at size %d, box %.0f)" % [size.x, need, px, sel._head.size.x])
		sel._head.text = "1 squadron selected (1 ship)"
		sel.relayout()
		_expect(px < 12 and sel._head.get_theme_font_size("font_size") == px, "p3 at %d with the same selection the size stays %d (now %d)" % [size.x, px, sel._head.get_theme_font_size("font_size")])
		view.overlay.clear_selection()
		sel.refresh()
		var one: Array[int] = [ids[0]]
		view.overlay.set_selection(one, false)
		sel.refresh()
		_expect(sel._head.get_theme_font_size("font_size") == 12, "p3 at %d another selection starts at 12 again (%d)" % [size.x, sel._head.get_theme_font_size("font_size")])
		view.overlay.clear_selection()
		sel.refresh()
	get_tree().root.size = WINDOW
	await _frames(6)


## p4: while something is armed the lower bar says nothing; without it the old line is back.
func _case_hint() -> void:
	view.overlay.clear_selection()
	view.sel.refresh()
	var before: String = view.sel._hint.text
	view.overlay.arm("bay")
	view.sel.refresh()
	var armed: String = view.sel._hint.text
	_info("p4: armed '%s', the line '%s'" % [view.overlay.tool, armed])
	_expect(view.overlay.tool == "bay" and armed == "", "p4 while a repair bay is placed the lower bar is empty ('%s')" % armed)
	view.overlay.disarm()
	view.sel.refresh()
	_expect(before.begins_with("Click a ship") and view.sel._hint.text == before, "p4 after it the old line is back")
	await _frames(1)


## p6: an alert with any place name of the map and a two-figure count is whole, its row clear of the top bar.
func _case_alerts() -> void:
	var feed := view.alert_feed
	var row: AlertFeed.AlertRow = feed._rows[0]
	var places: Array[String] = ["the jungle"]
	for lane: String in MapLayout.LANE_ORDER:
		places.append(str(MapLayout.LANES[lane]["label"]))
	for n in world.nodes:
		places.append(n.node_name)
	var cut: Array[String] = []
	var widest := 0.0
	var tried := 0
	for place: String in places:
		for kind: String in ["build_done", "ship_lost", "turret_lost", "post_lost", "cap_full", "squadron_lost", "squadron_under_attack", "structure_under_attack"]:
			var words := Rules.display_label("%s x96 - %s" % [AlertList.KINDS[kind]["text"], place])
			row.visible = true
			row.show_data({"text": words, "age": "12:34", "glyph": "check", "bar": false, "dim": false, "tip": words})
			if feed.has_method("_share_width"):
				feed.call("_share_width")
			tried += 1
			var px := row._text.get_theme_font_size("font_size")
			var need := row._text.get_theme_font("font").get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
			# The words must fit their box and end before the age's own words start (the age is right-aligned in its box, and
			# the two boxes overlap by 2 pixels by design); the age ends left of the x.
			var age_px := row._age.get_theme_font_size("font_size")
			var age_wide := row._age.get_theme_font("font").get_string_size(row._age.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, age_px).x
			var age_from := row._age.position.x + row._age.size.x - age_wide
			if need > row._text.size.x or row._text.position.x + need > age_from or row._age.position.x + row._age.size.x > row.size.x - AlertFeed.HIDE_W:
				cut.append(words)
			widest = maxf(widest, row.global_position.x + row.size.x)
	var bar_left := hud.top_bar.get_global_rect().position.x
	_info("p6: %d lines over %d places, %d cut (first '%s'), the widest row ends at x %.0f, the top bar starts at %.0f" % [tried, places.size(), cut.size(), "" if cut.is_empty() else cut[0], widest, bar_left])
	_expect(cut.is_empty(), "p6 every line is whole (%d of %d cut, first '%s')" % [cut.size(), tried, "" if cut.is_empty() else cut[0]])
	_expect(widest <= bar_left, "p6 no row reaches the top bar (%.0f, %.0f)" % [widest, bar_left])
	row.shown = ""
	feed.refresh()
	await _frames(1)
	await _two_rows()
	await _grows_under()


## Put the pointer at HUD point `p`, as a real event.
func _pointer_to(p: Vector2) -> void:
	var at := get_viewport().get_final_transform() * p
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	Input.parse_input_event(move)
	await _frames(2)


## One click at HUD point `p` with the left button, as real events.
func _click(p: Vector2) -> void:
	var at := get_viewport().get_final_transform() * p
	await _pointer_to(p)
	for down: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = down
		ev.position = at
		ev.global_position = at
		Input.parse_input_event(ev)
		await _frames(2)


## p6: rows of different length are one width, so their x stands in one column; two clicks at the same spot hide two
## alerts, and the width goes back only once the pointer has left the feed.
func _two_rows() -> void:
	var feed := view.alert_feed
	var list := world.alerts[team] as AlertList
	list._live.clear()
	list.recent.clear()
	var long_at := Vector2.ZERO
	var long_name := ""
	for n in world.nodes:
		if n.node_name.length() > long_name.length():
			long_name = n.node_name
			long_at = n.global_position
	world.events_rts.push({"kind": "structure_under_attack", "team": team, "pos": Vector2i(long_at), "data": {}})
	world.events_rts.push({"kind": "ship_lost", "team": team, "pos": Vector2i(world.mothership(team).global_position), "data": {}})
	feed.refresh()
	await _frames(2)
	var first: AlertFeed.AlertRow = feed._rows[0]
	var second: AlertFeed.AlertRow = feed._rows[1]
	var one := first.alert
	var two := second.alert
	_info("p6 two rows: '%s' is %.0f wide, '%s' is %.0f wide" % [first._text.text, first.size.x, second._text.text, second.size.x])
	_expect(not one.is_empty() and not two.is_empty() and first.size.x == second.size.x and first.size.x > AlertFeed.W, "p6 two rows of different length have one width (%.0f and %.0f)" % [first.size.x, second.size.x])
	var cam_at := world.camera.global_position
	var spot := first.global_position + Vector2(first.size.x - 7.0, 10.0)
	await _click(spot)
	await _click(spot)
	var live: Array = []
	for r in feed._rows:
		if r.visible:
			live.append(r.alert)
	_expect(not live.has(one) and not live.has(two), "p6 two clicks at the same spot hide both (%s, %s left)" % [live.has(one), live.has(two)])
	_expect(world.camera.global_position.distance_to(cam_at) < 1.0, "p6 the two clicks did not move the camera")
	var away := InputEventMouseMotion.new()
	away.position = get_viewport().get_final_transform() * (get_viewport().get_visible_rect().size * 0.5)
	away.global_position = away.position
	Input.parse_input_event(away)
	await _frames(40)
	list._live.clear()
	list.recent.clear()
	world.events_rts.push({"kind": "ship_lost", "team": team, "pos": Vector2i(world.mothership(team).global_position), "data": {}})
	feed._hidden.clear()
	feed.refresh()
	_expect(first.visible and first.size.x == AlertFeed.W and first.on_hide(Vector2(first.size.x - 7.0, 10.0)), "p6 with the pointer away a short line leaves the row %d wide (%.0f)" % [int(AlertFeed.W), first.size.x])


## The alerts the feed's rows show now.
func _shown_alerts() -> Array:
	var out: Array = []
	for r in view.alert_feed._rows:
		if r.visible:
			out.append(r.alert)
	return out


## p6: with more alerts alive than rows, the alert that moves up is the longest: the rows do not grow while the pointer is
## on the column of the x, so a second click on the same spot meets the next x, and the long words are cut short of
## their x until the pointer leaves that column. The same holds when a count takes one more digit (x9 to x10) and the
## click lands on the left part of the x.
func _grows_under() -> void:
	var feed := view.alert_feed
	var list := world.alerts[team] as AlertList
	var mute := list.mute.duplicate()
	for kind: String in ["cap_full", "module_done", "research_done", "drone_wait", "squadron_idle", "siege_empty"]:
		list.mute[kind] = true
	var long_at := Vector2.ZERO
	var long_name := ""
	for n in world.nodes:
		if n.node_name.length() > long_name.length():
			long_name = n.node_name
			long_at = n.global_position
	var home := Vector2i(world.mothership(team).global_position)
	var centre := get_viewport().get_visible_rect().size * 0.5
	if not world.camera.free:
		world.camera.toggle_free()
	world.camera.look_at_point(world.mothership(1 - team).global_position)
	await _pointer_to(centre)
	list._live.clear()
	list.recent.clear()
	feed._hidden.clear()
	world.events_rts.push({"kind": "build_done", "team": team, "pos": Vector2i(long_at), "data": {}})
	for kind: String in ["mothership_under_attack", "squadron_under_attack", "ship_lost", "turret_lost", "squadron_lost"]:
		world.events_rts.push({"kind": kind, "team": team, "pos": home, "data": {}})
	feed.refresh()
	await _frames(20)
	var first: AlertFeed.AlertRow = feed._rows[0]
	var narrow := first.size.x
	var one := first.alert
	var two: Dictionary = (feed._rows[1] as AlertFeed.AlertRow).alert
	var waiting := _shown_alerts().all(func(a: Dictionary) -> bool: return str(a["kind"]) != "build_done")
	_info("p6 more alerts than rows: %d rows %.0f wide, the longest waits %s" % [feed.row_cap(), narrow, waiting])
	_expect(_shown_alerts().size() == 5 and waiting, "p6 six alerts, five rows: the longest waits behind the others")
	feed._has_origin = false
	var aim := world.camera._free_pos  # (the camera slides to its aim over many frames; a jump sets the aim at once)
	var spot := first.global_position + Vector2(narrow - 7.0, 10.0)
	await _click(spot)
	await _click(spot)
	var left := _shown_alerts()
	_expect(not left.has(one) and not left.has(two), "p6 the longest moving up, two clicks on the same spot hide both (%s, %s left)" % [left.has(one), left.has(two)])
	_info("p6 the longest moving up: jumped %s, the camera's aim moved %.0f" % [feed._has_origin, world.camera._free_pos.distance_to(aim)])
	_expect(not feed._has_origin and world.camera._free_pos.distance_to(aim) < 1.0, "p6 the longest moving up, no jump")
	var long_row: AlertFeed.AlertRow = null
	for r in feed._rows:
		if r.visible and str(r.alert["kind"]) == "build_done":
			long_row = r
	var row_wide := -1.0 if long_row == null else long_row.size.x
	var words_need := -1.0 if long_row == null else long_row.need
	var short_of_x := long_row != null and long_row._text.clip_text and long_row._text.position.x + long_row._text.size.x <= long_row.size.x - AlertFeed.HIDE_W
	_expect(row_wide == narrow and words_need > narrow + AlertFeed.HIDE_W and short_of_x, "p6 the long line is cut short of its x while the pointer stays (row %.0f, words need %.0f)" % [row_wide, words_need])
	await _pointer_to(first.global_position + Vector2(40.0, 10.0))
	feed.refresh()
	_expect(long_row != null and long_row.size.x == long_row.need, "p6 off the column of the x the row grows to its words")
	await _pointer_to(centre)
	list._live.clear()
	list.recent.clear()
	feed._hidden.clear()
	for i in 9:
		world.events_rts.push({"kind": "structure_under_attack", "team": team, "pos": Vector2i(long_at), "data": {}})
	feed.refresh()
	await _frames(2)
	var nine := first.size.x
	var counted := first.alert
	var x_left := first.global_position + Vector2(nine - AlertFeed.HIDE_W + 1.0, 10.0)
	await _pointer_to(x_left)
	world.events_rts.push({"kind": "structure_under_attack", "team": team, "pos": Vector2i(long_at), "data": {}})
	feed.refresh()
	await _frames(2)
	_expect(first._text.text.contains("x10") and first.need > nine and first.size.x == nine, "p6 x9 to x10 under the pointer: the row keeps its width (%.0f, was %.0f, words need %.0f)" % [first.size.x, nine, first.need])
	feed._has_origin = false
	await _click(x_left)
	_expect(not _shown_alerts().has(counted) and not feed._has_origin, "p6 x10: a click on the left part of the x hides the row, no jump")
	await _pointer_to(centre)
	list.mute = mute
	list._live.clear()
	list.recent.clear()
	feed._hidden.clear()
	feed.refresh()


## How solid `c` is on screen: its own see-through amount times that of everything above it.
func _solid(c: CanvasItem) -> float:
	var a := 1.0
	var n: Node = c
	while n is CanvasItem and n != hud:
		a *= (n as CanvasItem).modulate.a
		n = n.get_parent()
	return a


## p1: a greyed card's footer is as solid and as bright as the screen's notes; its title still says it is locked.
func _case_cards() -> void:
	var card := CardButton.new("Title", "Sub", "800  ·  30s")
	hud.add_child(card)
	for locked: bool in [true, false]:
		card.set_state(locked, false, 0.55)
		var col := card.foot.get_theme_color("font_color")
		if locked:
			_expect(_solid(card.foot) >= 0.99 and col == Palette.MIST and _solid(card.title) <= 0.7, "p1 a locked card: footer %.2f %s, title %.2f" % [_solid(card.foot), col, _solid(card.title)])
		else:
			_expect(_solid(card.foot) >= 0.99 and col == card.accent and _solid(card.title) >= 0.99, "p1 an open card: footer %.2f %s, title %.2f" % [_solid(card.foot), col, _solid(card.title)])
	card.queue_free()
	hud.panels.open_board_at("Research")
	await _frames(10)
	var seen := 0
	var faint: Array[String] = []
	var least := 1.0
	for key: String in hud.board._cards:
		var c := hud.board._cards[key] as CardButton
		if c == null or not c.disabled or not c.is_visible_in_tree() or not c.foot.visible:
			continue
		seen += 1
		var col := c.foot.get_theme_color("font_color")
		least = minf(least, _solid(c.foot) * col.a)
		if _solid(c.foot) * col.a < 0.99 or col == c.accent or _solid(c.title) > 0.7:
			faint.append(key)
	_info("p1: %d greyed cards on the board, the faintest footer is %.2f solid" % [seen, least])
	_expect(seen > 0 and faint.is_empty(), "p1 every greyed card's footer is solid (%d cards, %d faint)" % [seen, faint.size()])
	hud._close_others(null)
	await _frames(6)


## p8: the death card's Attackers page draws a Vhorr attacker's mark as the triangle that points down, others as a dot.
func _case_death_mark() -> void:
	var card := hud.death_card
	var was: Dictionary = card.recap.death
	card.recap.death = {}
	var groups: Array = []
	for t: int in [Rules.CINDER, Rules.HALCYON, Rules.NEUTRAL]:
		groups.append({"label": "Attacker %d" % t, "team": t, "killer": false, "paid": false, "amount": 10.0, "mask": 0, "share": 0.3})
	card._attackers_page({"groups": groups})
	var marks: Array[Polygon2D] = []
	for c in card.get_children():
		if c is Polygon2D and (c as Polygon2D).visible:
			marks.append(c as Polygon2D)
	card.recap.death = was
	var corners: Array = marks.map(func(m: Polygon2D) -> int: return m.polygon.size())
	_info("p8: marks drawn on three attacker lines, corners %s" % str(corners))
	var good := marks.size() == 3
	if good:
		var p := marks[0].polygon
		good = p.size() == 3 and p[2].y > p[0].y and p[2].y > p[1].y and marks[1].polygon.size() > 6 and marks[2].polygon.size() > 6
		good = good and marks[0].color == Palette.team(Rules.CINDER) and marks[1].color == Palette.team(Rules.HALCYON)
	_expect(good, "p8 the Vhorr attacker's line has the triangle that points down (marks %s)" % str(corners))


## How far the banner's triangle stands from the first letter of label `l`: {gap (from its right side), off (up or down)}.
func _beside(l: Label) -> Dictionary:
	var mark: DangerMark = hud.banner._mark
	# Where the label itself draws its first letter.
	var letter := l.get_character_bounds(0)
	var left := l.global_position.x + letter.position.x
	var mid := l.global_position.y + letter.position.y + letter.size.y * 0.5
	var centre := mark.global_position + mark.size * 0.5
	return {"gap": left - (centre.x + mark.side * 0.5), "off": centre.y - mid}


## One banner case: the triangle stands directly before the first letter of `l`.
func _banner_case(l: Label, what: String) -> void:
	var at := _beside(l)
	_info("p9 banner %s: '%s', triangle %.0f px before the text, %.0f px off its line" % [what, l.text, at["gap"], at["off"]])
	_expect(hud.banner._mark.visible and at["gap"] >= 0.0 and at["gap"] <= 12.0 and absf(at["off"]) <= 4.0, "p9 the banner's triangle stands before its %s (gap %.0f, off %.0f)" % [what, at["gap"], at["off"]])


## p7 and p9's banner: our own systems failure is in the danger colour (the enemy's stays), and the banner's triangle
## stands beside its sentence, with the small line alone and with a title.
func _case_top_bar_and_banner() -> void:
	var ours: Mothership = world.mothership(team)
	var theirs: Mothership = world.mothership(1 - team)
	var own_label: Label = hud.top_bar._ms_labels[team]
	var foe_label: Label = hud.top_bar._ms_labels[1 - team]
	ours.failure_t = 60.0
	theirs.failure_t = 60.0
	await _frames(20)
	var col := own_label.get_theme_color("font_color")
	_info("p7: our line '%s' in %s, theirs '%s' in %s" % [own_label.text, col, foe_label.text, foe_label.get_theme_color("font_color")])
	_expect(own_label.text.contains("SYSTEMS FAILURE") and col == Palette.DANGER, "p7 our own failure is in the danger colour (%s)" % col)
	_expect(foe_label.get_theme_color("font_color") == Palette.team(1 - team), "p7 the enemy's line keeps its colour")
	_expect(hud.banner._title.text == "" and hud.banner._sub.text != "", "p9 the failure shows as the banner's small line ('%s')" % hud.banner._sub.text)
	_banner_case(hud.banner._sub, "small line")
	ours.failure_t = 0.0
	theirs.failure_t = 0.0
	var h := world.human
	var state := h.state
	var left := h.respawn_t
	h.state = "dead"
	h.respawn_t = 500.0
	await _frames(20)
	_banner_case(hud.banner._title, "title")
	h.state = state
	h.respawn_t = left
	await _frames(20)
	_expect(own_label.get_theme_color("font_color") == Palette.team(team), "p7 after it our line is the team colour again")


## p9 in the feed: the triangle of a bad-news line stands directly before its first word, whatever the line's length.
func _case_feed() -> void:
	var feed := hud.feed
	for c in feed.get_children():
		feed.remove_child(c)
		c.queue_free()
	feed.add_line("Lost", Palette.DANGER)
	feed.add_line("Our bottom inner turret and the defense post beside it were destroyed by the enemy's whole fleet", Palette.DANGER)
	feed.add_parts([1, "Wren shot down your Fighter"], Palette.DANGER)
	await _frames(6)
	var long_line := feed.get_child(1) as Label
	_expect(long_line.get_line_count() >= 2, "p9 the long feed line wraps (%d lines)" % long_line.get_line_count())
	var gaps: Array[float] = []
	var offs: Array[float] = []
	for line in feed.get_children():
		var mark: DangerMark = null
		var text_left := 0.0
		var text_mid := 0.0
		if line is Label:
			var l := line as Label
			mark = l.get_child(0) as DangerMark
			var letter := l.get_character_bounds(0)
			text_left = l.global_position.x + letter.position.x
			text_mid = l.global_position.y + letter.position.y + letter.size.y * 0.5
		else:
			var row := line.get_child(0) as HFlowContainer
			mark = line.get_child(1).get_child(0) as DangerMark
			var first := row.get_child(0) as Control
			text_left = first.global_position.x
			text_mid = first.global_position.y + first.size.y * 0.5
		var centre := mark.global_position + mark.size * 0.5
		gaps.append(text_left - (centre.x + mark.side * 0.5))
		offs.append(centre.y - text_mid)
	_info("p9 feed: triangle to text %s px, off the line %s px" % [gaps, offs])
	for i in gaps.size():
		_expect(gaps[i] >= 0.0 and gaps[i] <= 8.0 and absf(offs[i]) <= 4.0, "p9 feed line %d: its triangle stands before its first word (gap %.0f, off %.0f)" % [i, gaps[i], offs[i]])
	_expect(gaps.size() == 3, "p9 three feed lines were measured (%d)" % gaps.size())
