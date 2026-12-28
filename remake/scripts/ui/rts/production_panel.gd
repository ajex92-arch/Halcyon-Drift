class_name ProductionPanel
extends Control
## WHAT THIS IS: the production panel at the top right of the command view (C1, the queue): the queue as one row per order in
## the order the team funds are paid (ships, research, modules and drones together), each with its state in words, a bar and buttons, and below it
## the choices for new ships (squadron size, repeat, rally; and in a second footer row "New <hull> join <none or F1-F8>", the group a
## newly built squadron of that hull joins, kept in the settings file by Groups). It folds to its 26 px header. It replaces the Yard tab.
##
## HOW IT WORKS: a Control of 280 x 280 with a header (the count and what the queue is short, the filters All, Ships, Research and Drones, and
## Fold), a clipped area of 16 pooled ProductionRows of which 8 show (the list scrolls with the wheel; the picked row stays in view) and a
## footer. refresh() runs on the view's 4 Hz beat: it builds one snapshot per row from the team's list (identical waiting drones stack
## into one row with a count) and writes only what changed. Every edit is an order through the order queue
## (`world.orders.submit(Order.make(kind, team, ADMIRAL_SEAT, true, settings, [], "item", id))`): CANCEL, HOLD_ITEM, MOVE_ITEM, and
## SET_REPEAT (target a hull id). Cancel of a started item asks once more for RtsUiCalls.CANCEL_STARTED_CONFIRM_S seconds ("sure? N% of the
## build lost; the funds come back in full": a started cancel gives back all it paid); an item not started cancels at once. A click picks a
## row; Up and Down (the route that needs no drag) show under the mouse and on the picked row; a drag on the grip reorders when RtsUiCalls.DRAG_REORDER_ON (one MOVE_ITEM per
## step, in order). Up, Down and the drag move the row that is seen: past the next shown row (or the row dropped on), over any
## hidden or stacked items between, counted on the list as it will be once the edits waiting in the queue have run. The state
## words: "building 60%", "needs 1,050 funds in 0:34", "waits behind Destroyer", "held 30% - keeps 1,250", "needs
## Command Systems", "waiting: fleet full" (danger colour with the triangle). A row whose edit waits in the queue (an order given in the
## command pause) says "pending".
##
## WHO USES IT: CommandView (makes it, places it, refreshes it); TopStrip and CommandCard fold and open it; tests/rts_tour.gd.

## The panel's width and the rows' height (pixels), how many rows show, and the pool.
const W := 280.0
const HEAD_H := 26.0  # HEAD H (pixels or a count)
const ROW_H := 26.0  # ROW H (pixels or a count)
const SHOWN := 8  # SHOWN (pixels or a count)
const POOL := 16  # POOL (pixels or a count)
## Where the footer starts.
const FOOT_Y := HEAD_H + 2.0 + float(SHOWN) * ROW_H + 4.0
## The footer's second row (the auto-join choice): its height, which the panel grows by, and where it starts.
const JOIN_ROW_H := 26.0
## Where the footer's second row (the auto-join choice) starts.
const JOIN_Y := FOOT_Y + 26.0

## The command view (set by setup()).
var view: CommandView
## True while the panel is folded to its header.
var folded := false
## The filter: "all", "ships", "research" or "drones".
var filter := "all"
## The picked item's id ("" for none).
var _picked := ""
## The first row shown (the scroll, in rows).
var _scroll := 0
## The header's words, the filter buttons, the Fold button.
var _count: Label
var _filters := {}  # the filters
var _fold: Button  # the fold
## The clipped area and the rows in it.
var _area: Control
var _rows: Array[ProductionRow] = []  # the rows
## The thin bar beside the rows that says the list goes on: its whole length, and the part that shows.
var _more_track: ColorRect
var _more_thumb: ColorRect
## The entries the rows stand for now: {ids, index (place in the whole list), it}.
var _entries: Array = []
## The footer's buttons.
var _sizes: Array[Button] = []
var _repeat: Button  # the repeat
var _rally := {}  # the rally
## The auto-join row: the words, the hull button, the group button, and the hull the row is showing now.
var _join_new: Label
## The word "join" in the auto-join row.
var _join_word: Label
## The button that picks the hull whose new squadrons join a group.
var _join_hull: Button
## The button that picks the group those squadrons join.
var _join_group: Button
## The id of the hull the auto-join row is showing now.
var _join_hull_id := Ships.DEFAULT_HULL
## The item whose started Cancel is asked again, and until when (real milliseconds).
var _confirm_id := ""
var _confirm_until := 0  # the confirm until
## The row index where a drag of the grip is now (-1 for none).
var _drag_to := -1
## The id of the item whose grip is held ("" for none): the drop moves that item, wherever the list has put it since.
var _drag_id := ""
## The ids the row under a held x stood for when the button went down ([] when none is held): the list can move before it
## is let go.
var _held_ids: Array = []
## The pick already scrolled into view, and the place (in the whole list) the picked item is about to be moved from (-1 none).
var _seen_pick := ""
var _own_move := -1
## The item of the row the left button was last pressed on.
var _pressed_id := ""
## The build pick this panel saw last.
var _build_seen := ""
## The item an arrow moved last, the screen place (in rows) of that arrow, which arrow it was (-1 up, 1 down), and when it
## was pressed (milliseconds).
var _arrow_id := ""
## The screen place of that arrow.
var _arrow_place := -1
## Which of the row's two arrows it was.
var _arrow_dir := 0
## When it was pressed.
var _arrow_at := 0


## Make the parts and remember the view.
func setup(v: CommandView) -> void:
	view = v
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	_count = UiKit.label("", 10, Palette.ICE)
	_count.clip_text = true
	add_child(_count)
	for f: String in ["all", "ships", "research", "drones"]:
		var b := _small(f.capitalize(), "Show %s." % ("every order" if f == "all" else f), func() -> void: _set_filter(f))
		_filters[f] = b
	_fold = _small("-", "Fold the production panel to its header.", func() -> void: set_folded(not folded))
	_area = Control.new()
	_area.clip_contents = true
	_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_area)
	for i in POOL:
		var r := ProductionRow.new()
		r.setup()
		r.mouse_force_pass_scroll_events = false
		var idx := i
		r.picked.connect(func() -> void:
			_pick(idx)
			_pressed_id = _picked
			_drag_id = _picked if r._dragging else "")
		r.clicked.connect(_click_row)
		r.repeat_pressed.connect(func() -> void: _repeat_row(idx))
		r.hold_pressed.connect(func() -> void: _hold_row(idx))
		r.cancel_pressed.connect(func() -> void: _cancel_row(idx))
		r.cancel_down.connect(func() -> void: _held_ids = (_entry(idx).get("ids", []) as Array).duplicate())
		r.up_pressed.connect(func() -> void: _move_row(idx, -1))
		r.down_pressed.connect(func() -> void: _move_row(idx, 1))
		r.grip_moved.connect(func(y: float) -> void: _drag_to = clampi(_scroll + floori(y / ROW_H), 0, maxi(0, _entries.size() - 1)))
		r.grip_dropped.connect(func() -> void: _drop(idx))
		_area.add_child(r)
		_rows.append(r)
	_more_track = _bar_part(Palette.with_alpha(Palette.MIST, 0.25))
	_more_thumb = _bar_part(Palette.MIST)
	for n in [1, 2, 3]:
		var count: int = n
		_sizes.append(_small(str(n), "Ships in a squadron: %d (small hulls)." % n, func() -> void: view.yard["count"] = count))
	_repeat = _small("Repeat", "Repeat: when a build of the hull you buy is done, the same order is queued again if the queue and the fleet have room.", func() -> void: view.yard["repeat"] = not bool(view.yard["repeat"]))
	for kind: String in ["mothership", "lane", "point"]:
		var k := kind
		_rally[kind] = _small({"mothership": "Base", "lane": "Lane", "point": "Spot"}[kind], "Where new ships gather: %s." % {"mothership": "ahead of the mothership", "lane": "on the lane you push", "point": "at a spot you pick on the map"}[kind], func() -> void: _pick_rally(k))
	# The second footer row: New <hull> join <group>. Two buttons that step through their choices (a left click each).
	_join_new = UiKit.label("New", 10, Palette.MIST)
	add_child(_join_new)
	_join_word = UiKit.label("join", 10, Palette.MIST)
	add_child(_join_word)
	_join_hull = _small("", "The hull whose new squadrons join a group. Click for the next hull.", func() -> void: _step_join_hull())
	_join_group = _small("", "", func() -> void: _step_join_group())


## A small panel button (the plain cell look, 10 px words).
func _small(text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"RtsCell"
	b.add_theme_font_size_override("font_size", 10)
	b.pressed.connect(on_press)
	add_child(b)
	return b


## Fold the panel to its header, or open it again.
func set_folded(on: bool) -> void:
	folded = on
	if view != null:
		# A picked row that is folded away takes no more orders.
		if folded:
			view.overlay.drop_pick()
		view.layout(view.get_viewport_rect().size)
		refresh()


## Place the header, the rows and the footer for the panel's size.
func relayout() -> void:
	var x := W - 4.0
	_fold.size = Vector2(20.0, 20.0)
	x -= 20.0
	_fold.position = Vector2(x, 3.0)
	var widths := {"all": 24.0, "ships": 34.0, "research": 50.0, "drones": 38.0}
	for f: String in ["drones", "research", "ships", "all"]:
		var b: Button = _filters[f]
		x -= 2.0 + float(widths[f])
		b.position = Vector2(x, 3.0)
		b.size = Vector2(float(widths[f]), 20.0)
	_count.position = Vector2(6.0, 6.0)
	_count.size = Vector2(maxf(30.0, x - 8.0), 14.0)
	_area.position = Vector2(2.0, HEAD_H + 2.0)
	_area.size = Vector2(W - 4.0, float(SHOWN) * ROW_H)
	for r in _rows:
		r.fit(W - 4.0)
	var fx := 4.0
	for b in _sizes:
		b.position = Vector2(fx, FOOT_Y + 2.0)
		b.size = Vector2(22.0, 22.0)
		fx += 24.0
	_repeat.position = Vector2(fx + 2.0, FOOT_Y + 2.0)
	_repeat.size = Vector2(48.0, 22.0)
	fx += 54.0
	for kind: String in ["mothership", "lane", "point"]:
		var b: Button = _rally[kind]
		b.position = Vector2(fx + 4.0, FOOT_Y + 2.0)
		b.size = Vector2(38.0, 22.0)
		fx += 40.0
	_join_new.position = Vector2(6.0, JOIN_Y + 6.0)
	_join_new.size = Vector2(26.0, 14.0)
	_join_hull.position = Vector2(32.0, JOIN_Y + 2.0)
	_join_hull.size = Vector2(104.0, 22.0)
	_join_word.position = Vector2(142.0, JOIN_Y + 6.0)
	_join_word.size = Vector2(26.0, 14.0)
	_join_group.position = Vector2(170.0, JOIN_Y + 2.0)
	_join_group.size = Vector2(58.0, 22.0)
	queue_redraw()


## Draw the panel's box (the shared row look).
func _draw() -> void:
	draw_style_box(RtsTheme.look("row"), Rect2(Vector2.ZERO, size))


## The wheel scrolls the list.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var b := (event as InputEventMouseButton).button_index
		if b == MOUSE_BUTTON_WHEEL_UP:
			_scroll = maxi(0, _scroll - 1)
			accept_event()
		elif b == MOUSE_BUTTON_WHEEL_DOWN:
			_scroll = mini(maxi(0, _entries.size() - SHOWN), _scroll + 1)
			accept_event()


## Choose the filter `f`.
func _set_filter(f: String) -> void:
	filter = f
	_scroll = 0
	_arrow_place = -1  # the list shows other items: a press on an arrow's place is a new one
	# So does one the filter hides (scrolled out of sight by the wheel it stays picked).
	var picked_item := _prod().find(view.overlay.build_pick)
	if not picked_item.is_empty() and not _passes(picked_item):
		view.overlay.drop_pick()
	refresh()


## Does item `it` pass the filter?
func _passes(it: Dictionary) -> bool:
	match filter:
		"ships":
			return it["kind"] == Production.SHIP
		"research":
			return it["kind"] == Production.RESEARCH or it["kind"] == Production.MODULE
		"drones":
			return it["kind"] == Production.DRONE
	return true


## The team's build list.
func _prod() -> Production:
	return (view.world.teams[view.team] as TeamState).production


## Rebuild the rows from the team's list (the view's beat).
func refresh() -> void:
	var p := _prod()
	var shown := not folded
	for c: Control in [_area, _repeat, _join_new, _join_word, _join_hull, _join_group]:
		c.visible = shown
	for b in _sizes:
		b.visible = shown
	for k: String in _rally:
		(_rally[k] as Button).visible = shown
	for f: String in _filters:
		(_filters[f] as Button).theme_type_variation = &"RtsRowPicked" if f == filter else &"RtsCell"
	_refresh_join()
	RtsBeat.set_if_changed(_fold, "+" if folded else "-")
	_fold.tooltip_text = "Open the production panel." if folded else "Fold the production panel to its header."
	# The header: how many orders and what the queue is still short of.
	var total := 0.0
	for it: Dictionary in p.items:
		if not bool(it["started"]):
			total += float(it["price"])
	var need := total - (view.world.teams[view.team] as TeamState).treasury
	RtsBeat.set_if_changed(_count, ("%d  short %s" % [p.items.size(), Util.money(need)]) if need > 0.0 else "%d order%s" % [p.items.size(), "" if p.items.size() == 1 else "s"])
	if not shown:
		_show_more(false)
		return
	# A build pick that has ended takes its row's highlight with it (no other highlight is touched).
	if _build_seen != "" and view.overlay.build_pick != _build_seen and _picked == _build_seen:
		_picked = ""
	_build_seen = view.overlay.build_pick
	# The entries (stacking identical waiting drones), the pending edits, the picked row in view.
	_entries = _build_entries(p)
	var pending := _pending_ids()
	# The rows as they will be, for Up and Down.
	var ahead := _build_entries_of(_items_ahead())
	var found := false
	for i in _entries.size():
		if (_entries[i]["ids"] as Array).has(_picked):
			found = true
			# Scrolled into view once: when newly picked, and when the player's own move has taken it to another place.
			if _picked != _seen_pick or (_own_move >= 0 and int(_entries[i]["index"]) != _own_move):
				_seen_pick = _picked
				_own_move = -1
				if i < _scroll:
					_scroll = i
				elif i >= _scroll + SHOWN:
					_scroll = i - SHOWN + 1
	if not found:
		_picked = ""
	_scroll = clampi(_scroll, 0, maxi(0, _entries.size() - SHOWN))
	_show_more(_entries.size() > SHOWN)
	for i in POOL:
		var r := _rows[i]
		r.visible = i < _entries.size()
		if i < _entries.size():
			r.position = Vector2(0.0, float(i - _scroll) * ROW_H)
			r.show_data(_snapshot(p, _entries[i], pending, ahead))
	for i in _sizes.size():
		_sizes[i].theme_type_variation = &"RtsRowPicked" if int(view.yard["count"]) == i + 1 else &"RtsCell"
	_repeat.theme_type_variation = &"RtsRowPicked" if bool(view.yard["repeat"]) else &"RtsCell"
	for k: String in _rally:
		(_rally[k] as Button).theme_type_variation = &"RtsRowPicked" if str(view.yard["rally"]) == k else &"RtsCell"


## One part of the "there is more" bar (it takes no mouse).
func _bar_part(col: Color) -> ColorRect:
	var part := ColorRect.new()
	part.color = col
	part.mouse_filter = Control.MOUSE_FILTER_IGNORE
	part.visible = false
	add_child(part)
	return part


## Show the bar at the rows' right edge while the list is longer than the rows: the thumb is as long as the share of the
## list that shows, and as far down as the list is scrolled.
func _show_more(more: bool) -> void:
	RtsBeat.flag(_more_track, more)
	RtsBeat.flag(_more_thumb, more)
	if not more:
		return
	var full := _area.size.y
	var n := float(_entries.size())
	_more_track.position = Vector2(W - 4.0, _area.position.y)
	_more_track.size = Vector2(3.0, full)
	_more_thumb.position = Vector2(W - 4.0, _area.position.y + full * float(_scroll) / n)
	_more_thumb.size = Vector2(3.0, full * float(SHOWN) / n)


## The entries of the list after the filter: {ids, index, it}; identical waiting drones stack into the first one.
func _build_entries(p: Production) -> Array:
	return _build_entries_of(p.items)


## The entries of the items `items`, in their order (see _build_entries()).
func _build_entries_of(items: Array) -> Array:
	var out: Array = []
	var stacks := {}
	for i in items.size():
		var it: Dictionary = items[i]
		if not _passes(it):
			continue
		if it["kind"] == Production.DRONE and not bool(it["started"]) and not bool(it["held"]):
			var key := "%s|%s" % [it["kind"], it["what"]]
			if stacks.has(key):
				((stacks[key] as Dictionary)["ids"] as Array).append(str(it["id"]))
				continue
			var e := {"ids": [str(it["id"])], "index": i, "it": it}
			stacks[key] = e
			out.append(e)
			continue
		out.append({"ids": [str(it["id"])], "index": i, "it": it})
	return out


## The ids of the items an order in the queue (given in the command pause) is about.
func _pending_ids() -> Dictionary:
	var out := {}
	var w := view.world
	for o: Dictionary in w.orders.queue:
		if bool(o.get("human", false)) and OrderKinds.PRODUCTION_KINDS.has(str(o["kind"])) and int(o["apply_tick"]) > w.tick_count:
			out[str(o["target"])] = true
	return out


## The team's list as it will be: a copy of its order with the edits waiting in the queue made on it, in queue order (a
## Cancel takes its item out, a move swaps it one place). They run before any building goes on. The list is not touched.
func _items_ahead() -> Array:
	var items: Array = _prod().items.duplicate()
	var w := view.world
	for o: Dictionary in w.orders.queue:
		var kind := str(o["kind"])
		if int(o["team"]) != view.team or int(o["apply_tick"]) <= w.tick_count or (kind != OrderKinds.CANCEL and kind != OrderKinds.MOVE_ITEM):
			continue
		var at := _place_of(items, str(o["target"]))
		if at < 0:
			continue
		if kind == OrderKinds.CANCEL:
			items.remove_at(at)
		else:
			_swap(items, at, int((o["settings"] as Dictionary).get("dir", 0)))
	return items


## The place of item `id` in `items`, or -1.
static func _place_of(items: Array, id: String) -> int:
	for i in items.size():
		if str((items[i] as Dictionary)["id"]) == id:
			return i
	return -1


## Swap the item at `at` with the one `dir` places from it; at an end of the list nothing happens (as Production.move()).
static func _swap(items: Array, at: int, dir: int) -> void:
	var to := at + dir
	if to < 0 or to >= items.size():
		return
	var it: Variant = items[at]
	items[at] = items[to]
	items[to] = it


## The row of `entries` that holds item `id`, or -1.
static func _row_in(entries: Array, id: String) -> int:
	for i in entries.size():
		if (entries[i]["ids"] as Array).has(id):
			return i
	return -1


## The moves ([item id, -1 or 1], each one place) that take the row holding item `id` to the next shown row in direction
## `dir`, or, with `on` (a drop), to the side of the row holding item `on` that the screen showed: above it for `dir` -1,
## below it for 1 (see _goal_row()). All is counted on the list as it will be, updated after each move. Up, the row's
## first item goes to the place of the other row's first; down, every item of the row that stands before that one goes past
## it, the last of them first. [] when there is no such row, an item named is already cancelled, or the row already
## stands there.
func _moves(id: String, dir: int, on: String = "") -> Array:
	var items := _items_ahead()
	var rows := _build_entries_of(items)
	var from := _row_in(rows, id)
	if from < 0:
		return []
	var to := from + dir if on == "" else _goal_row(rows, dir, on)
	if to < 0 or to >= rows.size() or (to - from) * dir <= 0:
		return []
	var step := dir
	var ids: Array = rows[from]["ids"]
	var movers: Array = [ids[0]] if step < 0 else ids.duplicate()
	movers.reverse()
	var target := str((rows[to]["ids"] as Array)[0])
	var out: Array = []
	for m: String in movers:
		var at := _place_of(items, m)
		var goal := _place_of(items, target)
		if step > 0 and at > goal:
			continue
		for n in absi(goal - at):
			out.append([m, step])
			_swap(items, at, step)
			at += step
	return out


## The row of `rows` (the list as it will be) where a row dropped on the shown row of item `on` goes, coming from below
## (`dir` -1) or from above (1); -1 when `on` is cancelled. The screen may still show the order from before the moves that
## wait, so two things are asked: the dropped row ends on that side of the target, and at least as far that way as the
## place the pointer was at (the shown rows before the target that are still there).
func _goal_row(rows: Array, dir: int, on: String) -> int:
	var target := _row_in(rows, on)
	if target < 0:
		return -1
	var place := 0
	for e: Dictionary in _entries:
		if (e["ids"] as Array).has(on):
			break
		if (e["ids"] as Array).any(func(k: String) -> bool: return _row_in(rows, k) >= 0):
			place += 1
	return mini(place, target) if dir < 0 else maxi(mini(place, rows.size() - 1), target)


## Send the moves of _moves() as MOVE_ITEM orders, one by one; a refusal is said and ends it.
func _send_moves(moves: Array) -> void:
	for m: Array in moves:
		var why: String = view.world.orders.submit(Order.make(OrderKinds.MOVE_ITEM, view.team, Rules.ADMIRAL_SEAT, true, {"dir": int(m[1])}, [], "item", str(m[0])))
		if why != "":
			view.overlay.say(why, false)
			break
	refresh()


## The snapshot of the row for `e`. Its "seat" is the seat that bought the item (the row's "deputy" mark reads it). Up and
## Down are on when `ahead`, the rows as they will be, has a row above or below (worked out here when not given).
func _snapshot(p: Production, e: Dictionary, pending: Dictionary, ahead: Array = []) -> Dictionary:
	var it: Dictionary = e["it"]
	var ids: Array = e["ids"]
	if ahead.is_empty():
		ahead = _build_entries_of(_items_ahead())
	var row := _row_in(ahead, str(ids[0]))
	var kind := str(it["kind"])
	var title := p.label(it)
	if ids.size() > 1:
		title += " x%d" % ids.size()
	var state := _state_text(p, it)
	var danger := str(it["why"]) == "room" and not bool(it["running"]) and not bool(it["held"])
	var id := str(ids[0])
	var sure := ""
	if _confirm_id == id and Time.get_ticks_msec() < _confirm_until:
		sure = sure_text(p.percent(it))
	# A ship item that is not a refit takes a first order: its word, counting one that still waits in the queue (a pause).
	var ship := kind == Production.SHIP and not bool(it.get("refit", false))
	var first := RtsSquadOrders.first_word(RtsSquadOrders.first_ahead(view.world, view.team, it)) if ship else ""
	return {"n": int(e["index"]) + 1, "name": title, "price": Util.money(float(it["price"]) * float(ids.size())), "state": state, "danger": danger,
		"ship": ship, "first": first,
		"frac": float(p.percent(it)) / 100.0 if bool(it["started"]) else 0.0,
		"color": str(_kind_color(kind).to_html()), "held": bool(it["held"]), "started": bool(it["started"]), "picked": ids.has(_picked),
		"can_repeat": kind == Production.SHIP and not bool(it.get("refit", false)), "repeat": bool(p.repeat.get(str(it["what"]), false)),
		"refit": bool(it.get("refit", false)),
		"up_ok": row > 0, "down_ok": row >= 0 and row < ahead.size() - 1, "pending": ids.any(func(k: String) -> bool: return pending.has(k)), "sure": sure,
		"seat": int(it.get("seat", Rules.ADMIRAL_SEAT))}


## The colour of the kind mark.
func _kind_color(kind: String) -> Color:
	match kind:
		Production.RESEARCH:
			return Palette.VEIL
		Production.MODULE:
			return Palette.REPAIR
		Production.DRONE:
			return Palette.ORE
	return Palette.ICE


## The state of item `it` in words (see the top).
func _state_text(p: Production, it: Dictionary) -> String:
	if bool(it["held"]):
		var keeps := "  keeps %s" % Util.money(float(it["paid"])) if int(it["paid"]) > 0 else ""
		return "held %d%%%s" % [p.percent(it), keeps] if bool(it["started"]) else "held"
	if bool(it["running"]):
		return p.state_text(it)
	match str(it["why"]):
		"ore":
			var inc: float = view.strip.income / 60.0
			var when := " in %s" % Util.clock(float(it["need"]) / inc) if inc > 0.01 else ""
			return "needs %s funds%s" % [Util.money(float(it["need"])), when]
		"turn":
			for other: Dictionary in p.items:
				if str(other["why"]) == "ore":
					return "waits behind %s" % p.label(other)
			return "waiting: turn"
		"unlock":
			return "needs %s" % str(it["need_text"])
	return p.state_text(it)


# --- the auto-join row ----------------------------------------------------------------------------

## The hulls the row steps through: the ones that can be bought (every hull but the scout).
static func join_hulls() -> Array[String]:
	var out: Array[String] = []
	for h: String in Ships.ORDER:
		if h != Ships.FREE_HULL:
			out.append(h)
	return out


## Write the row from the groups' choices: the hull's name, and the group (the key label from the key map) or "none".
func _refresh_join() -> void:
	var n := view.groups.join_of(_join_hull_id)
	RtsBeat.set_if_changed(_join_hull, Formations.short_hull(_join_hull_id))
	var word := KeyMap.first_key("shared", "group_%d" % n) if n > 0 else "none"
	RtsBeat.set_if_changed(_join_group, word)
	_join_group.theme_type_variation = &"RtsRowPicked" if n > 0 else &"RtsCell"
	_join_group.tooltip_text = "A new %s squadron joins %s when it is built (click for the next choice: none, then each group). Kept for your next match." % [str(Ships.HULLS[_join_hull_id]["label"]), "group %d" % n if n > 0 else "no group"]


## The hull button: the next hull of the row.
func _step_join_hull() -> void:
	var list := join_hulls()
	var i := list.find(_join_hull_id)
	_join_hull_id = list[(i + 1) % list.size()]
	_refresh_join()


## The group button: the next choice for the shown hull (none, then group 1 to 8, then none again); the choice is saved.
func _step_join_group() -> void:
	var n := (view.groups.join_of(_join_hull_id) + 1) % (Groups.COUNT + 1)
	view.groups.set_join(_join_hull_id, n)
	_refresh_join()


# --- the clicks ------------------------------------------------------------------------------------

## The entry of pool row `i` ({} when there is none).
func _entry(i: int) -> Dictionary:
	return _entries[i] if i < _entries.size() else {}


## Send an order about an item through the queue; a refusal is said on the card's result line.
func _send(kind: String, settings: Dictionary, target: String, target_kind: String = "item") -> void:
	var why: String = view.world.orders.submit(Order.make(kind, view.team, Rules.ADMIRAL_SEAT, true, settings, [], target_kind, target))
	if why != "":
		view.overlay.say(why, false)
	refresh()


## A press on row `i`: pick it. A press on another row than the picked build ends that pick.
func _pick(i: int) -> void:
	_arrow_place = -1  # a press on a row's body ends what the last arrow press meant
	var e := _entry(i)
	if not e.is_empty():
		_picked = str((e["ids"] as Array)[0])
		if view.overlay.build_pick != _picked:
			view.overlay.drop_pick()
		refresh()


## A click (the button up) on the row pressed last: a ship item that is still listed takes orders now. A research, drone or
## refit row does nothing, so the map selection stays.
func _click_row() -> void:
	var it := _prod().find(_pressed_id)
	if it.is_empty() or it["kind"] != Production.SHIP or bool(it.get("refit", false)):
		return
	view.overlay.pick_build(_pressed_id)
	refresh()


## Repeat for the hull of row `i`.
func _repeat_row(i: int) -> void:
	var e := _entry(i)
	if e.is_empty():
		return
	var hull := str((e["it"] as Dictionary)["what"])
	_send(OrderKinds.SET_REPEAT, {"repeat": 0 if bool(_prod().repeat.get(hull, false)) else 1}, hull, "id")


## Hold or Resume row `i`.
func _hold_row(i: int) -> void:
	var e := _entry(i)
	if not e.is_empty():
		_send(OrderKinds.HOLD_ITEM, {"hold": 0 if bool((e["it"] as Dictionary)["held"]) else 1}, str((e["ids"] as Array)[0]))


## Cancel row `i`: at once for an item not started; a started one asks once more for CANCEL_STARTED_CONFIRM_S seconds.
## The row is the one the x stood for when it went down (the row's own now, with no press): of a drone stack the last
## drone. Nothing is sent when none is left, or while a Cancel of the row (of a stack: of any drone in it) waits in the
## command pause: a second click there is the same wish, not one more.
func _cancel_row(i: int) -> void:
	var ids: Array = _held_ids if not _held_ids.is_empty() else _entry(i).get("ids", [])
	_held_ids = []
	var items := _items_ahead()
	var now: Array = _prod().items
	if ids.any(func(k: String) -> bool: return _place_of(now, k) >= 0 and _place_of(items, k) < 0):
		return
	var there := ids.filter(func(k: String) -> bool: return _place_of(items, k) >= 0)
	if there.is_empty():
		return
	var id := str(there.back())
	var started := bool((items[_place_of(items, id)] as Dictionary)["started"])
	if started and ask_started(id):
		return
	_confirm_id = ""
	_send(OrderKinds.CANCEL, {}, id)


## The words under a started item that a Cancel was asked for once (the row breaks them at "|").
static func sure_text(pct: int) -> String:
	return "sure? %d%% of the build lost;|the funds come back in full" % pct


## A Cancel of the started item `id`: true when it has to be asked again (its row now says so), false when it was asked in
## time, or no second press is wanted, and it may go.
func ask_started(id: String) -> bool:
	if RtsUiCalls.CANCEL_STARTED_CONFIRM_S > 0.0 and not (_confirm_id == id and Time.get_ticks_msec() < _confirm_until):
		_confirm_id = id
		_confirm_until = Time.get_ticks_msec() + int(RtsUiCalls.CANCEL_STARTED_CONFIRM_S * 1000.0)
		refresh()
		return true
	_confirm_id = ""
	return false


## Move row `i` past the next shown row above (-1) or below (1) it. A second press on the same arrow (the same screen
## place and the same direction) within a second means the item that arrow just moved, though the list has been drawn anew
## and another one stands there; when that item has left the list, nothing moves.
func _move_row(i: int, dir: int) -> void:
	var e := _entry(i)
	var now := Time.get_ticks_msec()
	if i - _scroll == _arrow_place and dir == _arrow_dir and now - _arrow_at < 1000:
		if _row_of(_arrow_id) < 0:
			return
		e = _entry(_row_of(_arrow_id))
	if not e.is_empty():
		_arrow_id = str((e["ids"] as Array)[0])
		_arrow_place = i - _scroll
		_arrow_dir = dir
		_arrow_at = now
		if (e["ids"] as Array).has(_picked):
			_own_move = int(e["index"])
		_send_moves(_moves(str((e["ids"] as Array)[0]), dir))


## The row of the entries that holds item `id`, or -1.
func _row_of(id: String) -> int:
	for i in _entries.size():
		if (_entries[i]["ids"] as Array).has(id):
			return i
	return -1


## The grip of row `i` was let go: move the row of the item that was grabbed (the row's own, for a drop with no press) to
## the row under the pointer, one MOVE_ITEM per step, in order (see _moves()).
func _drop(i: int) -> void:
	refresh()
	var from := _row_of(_drag_id) if _drag_id != "" else i
	_drag_id = ""
	var to := _drag_to
	_drag_to = -1
	if from < 0:
		return
	var e := _entry(from)
	if e.is_empty() or to < 0 or to >= _entries.size() or to == from:
		return
	if (e["ids"] as Array).has(_picked):
		_own_move = int(e["index"])
	_send_moves(_moves(str((e["ids"] as Array)[0]), signi(to - from), str((_entries[to]["ids"] as Array)[0])))


## A rally button: choose where new ships gather. "point" only arms the map tool: the next click picks the spot, and only
## then do new ships gather there. Another choice puts that tool away.
func _pick_rally(kind: String) -> void:
	if kind == "point":
		view.overlay.arm("rally")
		return
	view.yard["rally"] = kind
	if view.overlay.tool == "rally":
		view.overlay.disarm()
