class_name SelectionPanel
extends Control
## WHAT THIS IS: the Admiral's selection panel at the bottom centre of the command view: with nothing selected a one-line
## hint, with a selection a header (what is selected and the buttons Add, the same class on screen or on the map, every
## squadron) and a tag for each selected squadron (name and state, a pip for each ship alive, a hull bar, an x). The
## mothership, when selected, has a tag of its own. Past twelve squadrons the tags beyond the twelfth merge into one
## class tag per hull ("Fighter x7"), and the tags get smaller, so 21 squadrons show as 12 tags plus class tags. With exactly one squadron selected a row of chips under its tag shows
## its order list: the running order, each waiting order numbered 1 to 6 with an x that takes it off, and its goal last.
##
## HOW IT WORKS: a plain Control (no container, so its size is exactly what CommandView gives it) that draws its own
## box in the shared "row" look and holds the header, a pool of 24 SelectionTags and the hint label. refresh() runs
## on the view's 4 Hz beat: it asks the overlay for the selected squadron records, builds one snapshot per tag
## (`_tag_data`) and writes only what changed. A click on a tag narrows the selection to it when
## RtsUiCalls.CHIP_CLICK_NARROWS (else it does nothing); Shift+click and the x take it out. Add is the sticky Shift
## for a mouse-only player (the overlay's `add_mode`). The buttons "On screen" and "On map" take every squadron of
## the first selected squadron's hull inside the view or on the whole map (the double-click routes), All takes every
## squadron (the M key). Every selection change goes through the overlay. A double-click on a tag jumps the camera to
## what the tag stands for (the second press is taken in _input(), before a tag or a chip that moved under it).
## The chips stand in one row inside the panel: each as wide as its words while the row fits, else the widest are cut to one
## common width; a cut chip loses letters of its words and keeps its x (the tooltip holds the words).
##
## With damage_model on the header and the tags say the mean ship function; the tag of a single selected squadron says
## the three readings too (the header has no room for them). A refresh asks the switch once and reads each ship once.
##
## WHO USES IT: CommandView (makes it, sizes it, calls refresh()); tests/rts_tour.gd.

## The most squadrons that get a tag of their own; the rest merge into class tags.
const MAX_SINGLE := 12
## The tags in the pool (twelve squadrons plus up to ten class tags, with room to spare).
const POOL := 24
## Tag sizes: [normal, compact] (pixels).
const TAG_NORMAL := Vector2(102.0, 38.0)
const TAG_COMPACT := Vector2(50.0, 26.0)  # TAG COMPACT (pixels or a count)
## The step from one row of compact tags to the next (pixels).
const COMPACT_STEP := 29.0
## The gap between tags (pixels).
const TAG_GAP := 4.0
## The chips of the order list under the tag of a single selected squadron (the standing order, up to six waiting orders, the goal).
const CHIP_POOL := 8
## The height of a chip (pixels).
const CHIP_H := 22.0
## The gap between chips (pixels).
const CHIP_GAP := 4.0
## A second press within this many milliseconds and pixels of the press on a tag is that tag's double-click.
const TWICE_MS := 500
const TWICE_PX := 6.0
## What a squad's state number says (Squad.state).
const STATE_WORDS := ["idle", "moving", "fighting", "retreating", "docked", "refitting", "launching"]

## The command view this belongs to (set by setup()).
var view: CommandView
## The header's words: what is selected.
var _head: Label
## The selection the header speaks of; the selection and width its size was chosen for, that size and whether it needs
## two lines (they only shrink for them, see _fit_head()).
var _head_of := ""
var _fit_key := ""
var _head_px := 12
var _head_two := false
## The hint line shown with nothing selected.
var _hint: Label
## The buttons of the header.
var _add: Button
var _screen: Button  # the screen
var _map: Button  # the map
var _all: Button  # the all
## The pooled tags and the squad ids each stands for (an empty list for a hidden tag, [-1] for the mothership).
var _tags: Array[SelectionTag] = []
var _tag_ids: Array = []  # the tag ids
## The pooled chips of the order list and the entry number each one takes off (0 the running order, 1 to 6 a waiting one, -1 none).
var _chips: Array[Button] = []
## The entry number each chip takes off when it is clicked.
var _chip_n: Array[int] = []
## Each chip's words in full, without the x: a narrow chip shows fewer of their letters.
var _chip_words: Array[String] = []
## What each chip stands for: [squadron id, that order's own Dictionary], or [] for none (the goal's chip, or no chip).
var _chip_ref: Array = []
## What the chip under the left button stood for when it went down, for the click that follows.
var _held_ref: Array = []
## What the chips show now, so an unchanged list writes nothing.
var _chip_sig := ""
## True when a selection is shown (else the hint line).
var _has := false
## What the last refresh made, so an unchanged snapshot writes nothing.
var _sig := ""
## How many times a refresh has asked the damage_model switch (the check reads it).
var switch_checks := 0
## How many ship readings the refreshes have taken (the check reads it).
var readings_taken := 0
## True when this refresh found damage_model on for our team.
var _meter_on := false
## This refresh's readings, so each ship is read once: uid -> ShipMeter.shown().
var _read := {}
## True when exactly one squadron is selected: its tag then says the three readings.
var _one := false
## The last left press on a tag without Shift: {"ids", "at" (mouse place), "ms"}, {} for none.
var _noted := {}


## Make the parts (once) and remember the view.
func setup(v: CommandView) -> void:
	view = v
	mouse_filter = Control.MOUSE_FILTER_STOP
	_hint = UiKit.label("", 12, Palette.MIST)
	_hint.clip_text = true
	add_child(_hint)
	_head = UiKit.label("", 12, Palette.ICE)
	_head.clip_text = true
	add_child(_head)
	_add = _button("Add", "Add on: every click or box adds to the selection (the Shift key for the mouse). Click again to switch off.", func() -> void: _toggle_add())
	_screen = _button("On screen", "Select every squadron of this kind that you can see (double-click a ship).", func() -> void: _same_class(false))
	_map = _button("On map", "Select every squadron of this kind on the whole map (Ctrl and double-click a ship).", func() -> void: _same_class(true))
	_all = _button("All", "Select every squadron (the M key).", func() -> void: view.overlay.select_all_squadrons())
	for i in POOL:
		var t := SelectionTag.new()
		t.setup()
		var idx := i
		t.pressed.connect(func() -> void: _tag_pressed(idx))
		t.remove_pressed.connect(func() -> void: _tag_removed(idx))
		t.gui_input.connect(func(e: InputEvent) -> void: _note_press(idx, e))
		add_child(t)
		_tags.append(t)
		_tag_ids.append([])
	for i in CHIP_POOL:
		var chip := Button.new()
		chip.focus_mode = Control.FOCUS_NONE
		chip.theme_type_variation = &"RtsCell"
		chip.add_theme_font_size_override("font_size", 11)
		chip.visible = false
		var idx := i
		chip.pressed.connect(func() -> void: _chip_pressed(idx))
		chip.button_down.connect(func() -> void: _held_ref = _chip_ref[idx])
		add_child(chip)
		_chips.append(chip)
		_chip_n.append(-1)
		_chip_words.append("")
		_chip_ref.append([])


## A header button in the plain cell look.
func _button(text: String, tip: String, on_press: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.theme_type_variation = &"RtsCell"
	b.add_theme_font_size_override("font_size", 11)
	b.pressed.connect(on_press)
	add_child(b)
	return b


## Is a selection being shown (not the hint line)?
func has_selection() -> bool:
	return _has


## The size the panel wants inside `room_w` pixels of width: the hint line is 24 px tall, with a selection it is 112 px.
func wanted_size(room_w: float) -> Vector2:
	var w := minf(CommandView.SEL_W, room_w)
	return Vector2(w, CommandView.SEL_H if _has else CommandView.SEL_HINT_H)


## Draw the box (the shared row look).
func _draw() -> void:
	draw_style_box(RtsTheme.look("row"), Rect2(Vector2.ZERO, size))


## Put the header, the hint and the tags where the panel's size says (called when the size or the tag count changes).
func relayout() -> void:
	_hint.position = Vector2(8.0, 4.0)
	_hint.size = Vector2(maxf(40.0, size.x - 16.0), 16.0)
	# The header: the text at the left, the buttons right to left.
	var x := size.x - 6.0
	for pair: Array in [[_all, 34.0], [_map, 52.0], [_screen, 66.0], [_add, 40.0]]:
		var b: Button = pair[0]
		var w: float = pair[1]
		x -= w
		b.position = Vector2(x, 3.0)
		b.size = Vector2(w, 20.0)
		x -= 4.0
	_head.position = Vector2(8.0, 5.0)
	_head.size = Vector2(maxf(40.0, x - 8.0), 16.0)
	_fit_head()
	_place_tags()
	_place_chips()


## Keep the header's words whole beside the buttons: 12 px, else 11, else 10, and at 10 on two lines. While the same
## selection stands in the same width it only gets smaller, so it does not jump as the numbers in it change. Called
## when the words, the selection or the width change, never every frame.
func _fit_head() -> void:
	var font := _head.get_theme_font("font")
	var key := "%s|%.0f" % [_head_of, _head.size.x]
	if key != _fit_key:
		_fit_key = key
		_head_px = 12
		_head_two = false
	var need := font.get_string_size(_head.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _head_px).x
	while need > _head.size.x and _head_px > 10:
		_head_px -= 1
		need = font.get_string_size(_head.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, _head_px).x
	_head_two = _head_two or need > _head.size.x
	var two := _head_two
	_head.add_theme_font_size_override("font_size", _head_px)
	_head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if two else TextServer.AUTOWRAP_OFF
	_head.add_theme_constant_override("line_spacing", -2 if two else 3)
	_head.position.y = 0.0 if two else 5.0
	_head.size.y = 28.0 if two else 16.0


## Lay out the visible tags in rows (a tag is hidden when it has no squadrons). Big tags while they fit in two rows, else
## small ones in up to three, as narrow as the panel needs.
func _place_tags() -> void:
	var shown := 0
	for i in POOL:
		if not (_tag_ids[i] as Array).is_empty():
			shown += 1
	var cols := maxi(1, int((size.x - 12.0 + TAG_GAP) / (TAG_NORMAL.x + TAG_GAP)))
	var compact := shown > 2 * cols
	var ts := TAG_NORMAL
	var step := TAG_NORMAL.y + TAG_GAP
	if compact:
		cols = maxi(maxi(1, int((size.x - 8.0) / (TAG_COMPACT.x + TAG_GAP))), ceili(float(shown) / 3.0))
		ts = Vector2(minf(TAG_COMPACT.x, floorf((size.x - 12.0 - float(cols - 1) * TAG_GAP) / float(cols))), TAG_COMPACT.y)
		step = COMPACT_STEP
	var n := 0
	for i in POOL:
		var t := _tags[i]
		if (_tag_ids[i] as Array).is_empty():
			continue
		t.fit(ts, compact)
		t.position = Vector2(6.0 + float(n % cols) * (ts.x + TAG_GAP), 28.0 + float(floori(float(n) / float(cols))) * step)
		n += 1


## Rebuild the snapshot from the overlay's selection (4 times a second).
func refresh() -> void:
	var ov := view.overlay
	var recs := ov.selected_records()
	var has := not recs.is_empty() or ov.sel_base
	if has != _has:
		_has = has
		view.layout(view.get_viewport_rect().size)
	_hint.visible = not has
	_head.visible = has
	for b: Button in [_add, _screen, _map, _all]:
		b.visible = has
	if not has:
		RtsBeat.set_if_changed(_hint, _hint_text())
		_hide_tags(0)
		_refresh_chips([])
		return
	# The one look at the switch of this refresh: with it off, no ship is read.
	switch_checks += 1
	_meter_on = Game.variant_for(view.team, "damage_model") == "on"
	_read.clear()
	_one = recs.size() == 1
	var items := _items(recs, ov.sel_base)
	var sig := "%s|%s|%s" % [str(items.map(func(it: Dictionary) -> Variant: return it["ids"])), ov.add_mode, ov.sel_base]
	var text := _head_text(recs, ov.sel_base)
	readings_taken += _read.size()
	var selection := "%s|%s" % [str(recs.map(func(rec: Squad) -> int: return rec.id)), ov.sel_base]
	if _head.text != text or _head_of != selection:
		_head.text = text
		_head_of = selection
		_fit_head()
	_add.theme_type_variation = &"RtsRowPicked" if ov.add_mode else &"RtsCell"
	_screen.disabled = recs.is_empty()
	_map.disabled = recs.is_empty()
	var changed_shape := sig != _sig
	_sig = sig
	var n := mini(items.size(), POOL)
	for i in POOL:
		if i < n:
			_tag_ids[i] = items[i]["ids"]
			_tags[i].visible = true
			_tags[i].show_data(items[i])
		else:
			_tag_ids[i] = []
			_tags[i].visible = false
	if changed_shape:
		_place_tags()
		for i in n:
			_tags[i]._shown = ""
			_tags[i].show_data(items[i])
		_chip_sig = ""
	_refresh_chips(recs)


## Show the chips of the order list under the tag when exactly one squadron is selected (the standing order, each waiting order
## numbered, the goal last with a ring mark), else hide them; written only when the list changed. A chip's click takes its order
## off the list (the goal's chip has no x and does nothing).
func _refresh_chips(recs: Array) -> void:
	var items: Array = []
	if recs.size() == 1 and not view.overlay.sel_base:
		items = OrderLines.chip_items(view.world, recs[0] as Squad)
	# What each chip stands for is written on every refresh: the list can change while the chips' words stay.
	for i in CHIP_POOL:
		var n := int((items[i] as Dictionary)["n"]) if i < items.size() else -1
		if n < 0:
			_chip_ref[i] = []
			continue
		var rec := recs[0] as Squad
		_chip_ref[i] = [rec.id, rec.order if n == 0 else rec.order_list[n - 1]]
	var sig :="%s|%s" % [str(recs[0].id) if recs.size() == 1 else "", str(items)]
	if sig == _chip_sig:
		return
	_chip_sig = sig
	for i in CHIP_POOL:
		var chip := _chips[i]
		if i >= items.size():
			chip.visible = false
			_chip_n[i] = -1
			continue
		var it: Dictionary = items[i]
		_chip_n[i] = int(it["n"])
		_chip_words[i] = str(it["text"])
		chip.tooltip_text = str(it["tip"])
		chip.disabled = int(it["n"]) < 0
		chip.visible = true
	_place_chips()


## Put the chips that show in one row and write their words (with the x on every chip that can be clicked). Each is 8 pixels
## a letter wide (at least 56) while the row ends inside the panel; else the widest are cut to one common width, so that the
## row just fits, and their words lose letters (see _fitted()).
func _place_chips() -> void:
	var shown: Array[int] = []
	var widths: Array[float] = []
	var tails: Array[String] = []
	for i in CHIP_POOL:
		if _chips[i].visible:
			shown.append(i)
			tails.append("" if _chip_n[i] < 0 else "  x")
			widths.append(maxf(56.0, 8.0 * float(_chip_words[i].length() + tails.back().length()) + 16.0))
	var cap := _chip_cap(widths, size.x - 12.0 - CHIP_GAP * float(maxi(0, shown.size() - 1)))
	var x := 6.0
	var y := 28.0 + TAG_NORMAL.y + TAG_GAP
	for k in shown.size():
		var chip := _chips[shown[k]]
		var w := minf(widths[k], cap)
		var words := _chip_words[shown[k]]
		# Clipped words let the button be narrower than its words; set before the size.
		chip.clip_text = w < widths[k]
		chip.text = _fitted(chip, words, tails[k], w) if chip.clip_text else words + tails[k]
		chip.position = Vector2(x, y)
		chip.size = Vector2(w, CHIP_H)
		x += w + CHIP_GAP


## The text of `chip` at width `w`: `words` then `tail`; when that is too wide, letters come off the words, never the tail.
static func _fitted(chip: Button, words: String, tail: String, w: float) -> String:
	var font := chip.get_theme_font("font")
	var font_size := chip.get_theme_font_size("font_size")
	var box := chip.get_theme_stylebox("disabled" if chip.disabled else "normal")
	var room := w - box.get_margin(SIDE_LEFT) - box.get_margin(SIDE_RIGHT)
	var out := words
	while out != "" and font.get_string_size(out.strip_edges(false) + tail, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x > room:
		out = out.left(-1)
	return out.strip_edges(false) + tail


## The width no chip may pass so that chips of `widths` take at most `room` pixels together (INF when they already do).
static func _chip_cap(widths: Array[float], room: float) -> float:
	var sorted := widths.duplicate()
	sorted.sort()
	var left := room
	for i in sorted.size():
		if sorted[i] * float(sorted.size() - i) > left:
			return floorf(left / float(sorted.size() - i))
		left -= sorted[i]
	return INF


## A chip was clicked: take its order off the squadron's list (a Stop with the entry number). The order is the one the chip
## showed when it went down: nothing is sent when its squadron is no longer the one selected, or the order is off the list.
func _chip_pressed(i: int) -> void:
	var ref: Array = _held_ref if not _held_ref.is_empty() else _chip_ref[i]
	_held_ref = []
	var recs := view.overlay.selected_records()
	if ref.is_empty() or recs.size() != 1 or recs[0].id != int(ref[0]):
		return
	var n := RtsSquadOrders.place_of(recs[0], ref[1])
	if n < 0:
		return
	RtsSquadOrders.remove_entry(view.overlay, recs[0].id, n)
	_chip_sig = ""


## Hide every tag from index `from` on and forget what they stood for.
func _hide_tags(from: int) -> void:
	for i in range(from, POOL):
		_tag_ids[i] = []
		_tags[i].visible = false
	_sig = ""


## The hint line for an empty selection; with a build row picked, what a right click does then; nothing while a tool is
## armed.
func _hint_text() -> String:
	# While something is armed (a repair bay being placed) a right click cancels, and the words at the mouse say what holds.
	if view.overlay.tool != "":
		return ""
	if view.overlay.build_pick != "":
		return "Right-click gives the ships you picked their first order."
	return "Click a ship or drag a box to select squadrons, %s selects them all, right-click sends them to Move." % KeyMap.first_key("shared", "all_squadrons")


## The header: "3 squadrons selected" (and "and the mothership").
func _head_text(recs: Array[Squad], base: bool) -> String:
	var ships := 0
	var all: Array[Ship] = []
	for rec in recs:
		var of_rec := RtsSelect.ships_of(view.world, rec)
		ships += of_rec.size()
		if _meter_on:
			all.append_array(of_rec)
	return head_words(recs.size(), ships, base, int(mean_of(all, _read, true).get("function", -1)))


## The header's words for `squads` squadrons of `ships` ships, the mothership when `base`, and their mean ship function
## `meter` in whole percent (-1 for none).
static func head_words(squads: int, ships: int, base: bool, meter: int) -> String:
	var parts: Array[String] = []
	if squads > 0:
		parts.append("%s selected (%s)" % [RtsSquadOrders.squads_word(squads), ships_word(ships)])
	if base:
		parts.append("the mothership" if squads == 0 else "and the mothership")
	var line := " ".join(parts)
	return line if meter < 0 else "Ship function %d%%  ·  %s" % [meter, line]


## "3 ships" / "1 ship".
static func ships_word(n: int) -> String:
	return "%d ship%s" % [n, "" if n == 1 else "s"]


## The snapshots of every tag, in order: the mothership first, then the squadrons (the first twelve one by one, the
## rest merged into one class tag per hull).
func _items(recs: Array[Squad], base: bool) -> Array:
	var out: Array = []
	if base:
		out.append(_base_item())
	var singles := mini(recs.size(), MAX_SINGLE)
	for i in singles:
		out.append(_squad_item(recs[i]))
	var classes := {}
	var order: Array[String] = []
	for i in range(singles, recs.size()):
		var hull := recs[i].hull_id
		if not classes.has(hull):
			classes[hull] = []
			order.append(hull)
		(classes[hull] as Array).append(recs[i])
	for hull in order:
		out.append(_class_item(hull, classes[hull]))
	return out


## The snapshot of the mothership's tag.
func _base_item() -> Dictionary:
	var ms := view.world.mothership(view.team)
	var frac := ms.hull_frac() if ms != null and is_instance_valid(ms) else 0.0
	return {"ids": [-1], "text": "Mothership  %d%%" % int(frac * 100.0), "tiny": "Base", "ships": 1, "pips": 1, "hull": frac, "on": false,
		"tip": "Your mothership, hull %d%%. Click to select only it. Squadron orders do not go to it." % int(frac * 100.0)}


## The snapshot of one squadron's tag.
func _squad_item(rec: Squad) -> Dictionary:
	var ships := RtsSelect.ships_of(view.world, rec)
	var frac := _hull_of(ships)
	var state := str(STATE_WORDS[clampi(rec.state, 0, STATE_WORDS.size() - 1)])
	var short := Formations.short_hull(rec.hull_id)
	var d := {"ids": [rec.id], "text": "%s  %s" % [short, state], "tiny": short.left(4), "ships": ships.size(), "pips": mini(3, rec.max_members), "hull": frac, "on": false, "badge": _badge_of([rec.id]),
		"tip": "%s: %d of %s, hull %d%%, %s. Click to select only this squadron; Shift+click or the x takes it out." % [str(Ships.HULLS[rec.hull_id]["label"]), ships.size(), ships_word(rec.max_members), int(frac * 100.0), state]}
	return _with_meter(d, ships)


## The snapshot of a class tag: every merged squadron of hull `hull`.
func _class_item(hull: String, recs: Array) -> Dictionary:
	var ids: Array = []
	var ships := 0
	var frac := 0.0
	var all: Array[Ship] = []
	for rec: Squad in recs:
		ids.append(rec.id)
		var s := RtsSelect.ships_of(view.world, rec)
		ships += s.size()
		frac += _hull_of(s)
		if _meter_on:
			all.append_array(s)
	frac /= float(maxi(1, recs.size()))
	var label := str(Ships.HULLS[hull]["label"])
	var d := {"ids": ids, "text": "%s x%d" % [Formations.short_hull(hull), recs.size()], "tiny": "%s x%d" % [Formations.short_hull(hull).left(3), recs.size()], "ships": mini(3, ships), "pips": 3, "hull": frac, "on": false, "badge": _badge_of(ids),
		"tip": "%d %s %s (%s), hull %d%%. Click to select only these; Shift+click or the x takes them out." % [recs.size(), label, "squadron" if recs.size() == 1 else "squadrons", ships_word(ships), int(frac * 100.0)]}
	return _with_meter(d, all)


## The badge of a tag standing for squadrons `ids`: the key label of their group (from the key map, "F1") when they are all
## in the same group, "" when one is in none or they are in different groups.
func _badge_of(ids: Array) -> String:
	var n := 0
	for id: int in ids:
		var gn := view.groups.group_of(id)
		if gn == 0 or (n != 0 and gn != n):
			return ""
		n = gn
	return KeyMap.first_key("shared", "group_%d" % n) if n > 0 else ""


## The mean ship function of `ships` in whole percent, -1 when none of them has a meter (damage_model off).
static func meter_percent(ships: Array[Ship]) -> int:
	return int(mean_of(ships, {}).get("function", -1))


## The mean readings of `ships`, ship by ship, in whole percent ("function", "mobility", "firepower", "survival"), {} when
## none has a meter. `seen` keeps each ship's reading (uid -> ShipMeter.shown()), so a ship is read once.
## `checked`: the caller has asked the switch for these ships' team already.
static func mean_of(ships: Array[Ship], seen: Dictionary, checked := false) -> Dictionary:
	var sum := {}
	var n := 0
	for s in ships:
		if not seen.has(s.uid):
			# With the switch asked already, the tick's one reading, shared with the screens of the pilot.
			seen[s.uid] = LifePanel.meter(s) if checked else ShipMeter.shown(s)
		var m: Dictionary = seen[s.uid]
		if m.is_empty():
			continue
		n += 1
		for key: String in m:
			sum[key] = float(sum.get(key, 0.0)) + float(m[key])
	for key: String in sum:
		sum[key] = ShipMeter.pct(float(sum[key]) / float(n))
	return sum


## The words for the crews of `ships` in a tooltip: their mean crew and how many of them have an open breach, "" when none of
## them has a crew.
static func crew_words(ships: Array[Ship]) -> String:
	var sum := 0.0
	var n := 0
	var leaking_n := 0
	for s in ships:
		if s.air_crew == null:
			continue
		n += 1
		sum += s.air_crew.share()
		if not s.air_crew.open.is_empty():
			leaking_n += 1
	if n == 0:
		return ""
	var out := ", crew %d%%" % ShipMeter.pct(sum / float(n))
	return out if leaking_n == 0 else out + ", %d breached" % leaking_n


## Tag snapshot `d` with the meter of `ships` added: the "meter" entry (SelectionTag redraws on it) and the words in the tooltip,
## before the hull; with one squadron selected the three readings follow. Ships that all die by function have no hull of their
## own to say: the ship function and the crews' words (crew_words()) take its place. Unchanged when there is no meter.
func _with_meter(d: Dictionary, ships: Array[Ship]) -> Dictionary:
	if not _meter_on:
		return d
	var m := mean_of(ships, _read, true)
	if m.is_empty():
		return d
	var words := "ship function %d%%" % m["function"]
	if _one:
		words += " (Mobility %d%%, Firepower %d%%, Survival %d%%)" % [m["mobility"], m["firepower"], m["survival"]]
	d["meter"] = m["function"]
	if ships.all(func(s: Ship) -> bool: return s.by_function):
		d["tip"] = str(d["tip"]).replace(", hull %d%%" % int(float(d["hull"]) * 100.0), ", " + words + crew_words(ships))
	else:
		d["tip"] = str(d["tip"]).replace(", hull ", ", %s, hull " % words)
	return d


## The mean hull of `ships` (0 with none).
func _hull_of(ships: Array[Ship]) -> float:
	if ships.is_empty():
		return 0.0
	var sum := 0.0
	for s in ships:
		sum += s.hull_frac()
	return sum / float(ships.size())


# --- the clicks ----------------------------------------------------------------------------------

## The Add toggle.
func _toggle_add() -> void:
	view.overlay.add_mode = not view.overlay.add_mode
	refresh()


## "On screen" / "On map": every squadron of the first selected squadron's hull.
func _same_class(whole_map: bool) -> void:
	var recs := view.overlay.selected_records()
	if recs.is_empty():
		return
	var area := Rect2() if whole_map else RtsSelect.view_rect(view.world)
	view.overlay.set_selection(RtsSelect.same_hull(view.world, view.team, recs[0].hull_id, area), false, view.overlay.add_mode)
	refresh()


## A left press on tag `i` without Shift: note what it stands for, where and when (the tag's x takes its own presses).
func _note_press(i: int, e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not mb.shift_pressed:
		_noted = {"ids": (_tag_ids[i] as Array).duplicate(), "at": mb.global_position, "ms": Time.get_ticks_msec()}


## The second press of a double-click on a noted tag: taken here, so that nothing under the pointer gets it (the tags move
## after the first click and a chip may lie there now, whose press would take an order off), and the camera jumps.
func _input(e: InputEvent) -> void:
	var mb := e as InputEventMouseButton
	if mb == null or not mb.pressed or not mb.double_click or mb.button_index != MOUSE_BUTTON_LEFT or _noted.is_empty() or not is_visible_in_tree():
		return
	# A second press with Shift or Ctrl is another wish: it goes to whatever lies there.
	if mb.shift_pressed or mb.ctrl_pressed:
		return
	# The noted place is in the picture's units, and so is the position of an event here (the window may be stretched).
	if Time.get_ticks_msec() - int(_noted["ms"]) > TWICE_MS or mb.position.distance_to(_noted["at"]) > TWICE_PX:
		return
	var ids: Array = _noted["ids"]
	_noted = {}
	if not view.overlay.select_allowed():
		return
	get_viewport().set_input_as_handled()
	_centre_on_tag(ids)


## Put the camera on the middle of what a tag stands for: the mothership, or the squadrons of `ids` that still have a
## living ship. With no ship alive nothing moves.
func _centre_on_tag(ids: Array) -> void:
	var sum := Vector2.ZERO
	var n := 0
	if ids.has(-1):
		var ms := view.world.mothership(view.team)
		if ms != null and is_instance_valid(ms):
			sum += ms.global_position
			n += 1
	var squads: Array[int] = []
	squads.assign(ids)
	for id in RtsSelect.live_ids(view.world, view.team, squads):
		sum += RtsSelect.centre_of(view.world, view.world.squads[id])
		n += 1
	if n > 0:
		Groups.centre_on(view.world, sum / float(n))


## A tag was clicked: narrow the selection to it (RtsUiCalls.CHIP_CLICK_NARROWS), or take it out with Shift.
func _tag_pressed(i: int) -> void:
	var ids: Array = _tag_ids[i]
	if ids.is_empty():
		return
	if Input.is_key_pressed(KEY_SHIFT):
		_tag_removed(i)
		return
	if not RtsUiCalls.CHIP_CLICK_NARROWS:
		return
	var squads: Array[int] = []
	for id: int in ids:
		if id >= 0:
			squads.append(id)
	view.overlay.set_selection(squads, ids.has(-1))
	refresh()


## A tag's x (or Shift+click): take the squadrons of the tag out of the selection.
func _tag_removed(i: int) -> void:
	var ids: Array = _tag_ids[i]
	for id: int in ids:
		if id < 0:
			if view.overlay.sel_base:
				view.overlay.toggle_base()
		else:
			view.overlay.remove_squad(id)
	refresh()
