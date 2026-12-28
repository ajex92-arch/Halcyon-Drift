class_name AdmiralBoardResearch
extends RefCounted
## WHAT THIS IS: the Research tab of the Admiral board: the mothership
## modules (facilities) the Admiral can build, and the research board of
## techs that those modules open up.
##
## HOW IT WORKS: build() makes the cards once:
##   1. a grid of the mothership modules (Tech.FACILITY_ORDER), 5 per row;
##   2. a row of 8 columns, one per research column (Tech.COLUMNS:
##      Fighter, General, Corvette, Frigate, Capital, Platform, Sensors,
##      Flagship). Each column shows its name, a "Needs the ..." line
##      while its module is missing, and one card per tech.
## The headings tell the player the limits: one module builds at a time
## with 2 queued (waiting in line), one research at a time with 3 queued.
## Clicking a card asks AdmiralCommand to build the module or research the
## tech. refresh() writes each card's footer: "Built" / "Done", progress
## or place in the queue, the price and time, or why it can't be bought
## yet. A card that can't be bought is dim (see-through, ignores clicks);
## a finished one is selected (green footer).
## A row of filters and a search box sits above the columns (ResearchBoard:
## class, can afford, queued, not done, a piece of a name or text): a card
## that does not match is hidden, never rebuilt.
## This is a "static library": plain functions with no state of their
## own. As a part of AdmiralBoard it reads the board's fields directly.
##
## WHO USES IT: AdmiralBoard._set_tab() calls build() and
## AdmiralBoard._refresh() calls refresh() for the Research tab.
## AdmiralBoardMothership also uses tech_card() and refresh() for its
## Flagship cards.


## Build the Research tab's cards on board `b` (see HOW IT WORKS).
static func build(b: AdmiralBoard) -> void:
	# Step 1: the mothership modules, 5 per row. A card is a fifth of the
	# width after the 4 gaps of 6 pixels (24).
	b._content.add_child(UiKit.heading("Mothership modules · one builds at a time, 2 can be queued"))
	var g := b._grid(5)
	var fw := floorf((b._inner_w() - 24.0) / 5.0)
	for id: String in Tech.FACILITY_ORDER:
		var d: Dictionary = Tech.FACILITIES[id]
		var fid := id
		var c := CardButton.new(String(d["label"]), "", "", fw)
		# The title and footer wrap (20 pixels inside the card, like the tech
		# cards below), so a narrow window makes the cards taller, not wider.
		c.title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiKit.pin_width(c.title, fw - 20.0)
		c.foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UiKit.pin_width(c.foot, fw - 20.0)
		# A click builds (or queues) the module, if we may give orders.
		c.pressed.connect(func() -> void:
			if b._ok():
				b.world.orders.submit(Order.make(OrderKinds.MODULE, b.team, Rules.ADMIRAL_SEAT, true, {}, [], "id", fid))
				b._refresh())
		# The details line comes through Tech.facility_blurb(), which fills
		# in this match's hyperspace spool-up.
		b._hover(c, "%s: %s" % [d["label"], Tech.facility_blurb(id)])
		g.add_child(c)
		b._cards["fac:" + id] = c
	# Step 1b: one stat card for each ship class: what research has given it so far (StatCard).
	b._content.add_child(UiKit.heading("Ship classes · what research has given each one so far"))
	StatCard.build_row(b)
	# Step 2: the research columns side by side: 8 columns share the width
	# after their 7 gaps of 6 pixels.
	b._content.add_child(UiKit.heading("Research · one at a time, 3 can be queued · each column needs its module"))
	# The filters and the search box sit above the columns (ResearchBoard).
	ResearchBoard.build_row(b)
	var row := UiKit.hbox(6)
	b._content.add_child(row)
	var cw := floorf((b._inner_w() - 7.0 * 6.0) / 8.0)
	for col: String in Tech.COLUMNS:
		# The column's name, then its "Needs the ..." line. The column is remembered as "col:<column>" so the filters can
		# hide it whole when none of its cards show.
		var cv := UiKit.vbox(4)
		cv.custom_minimum_size = Vector2(cw, 0)
		row.add_child(cv)
		b._cards["col:" + col] = cv
		var h := UiKit.label(String(Tech.COLUMN_LABEL[col]), 14, Palette.ICE)
		cv.add_child(h)
		var need := UiKit.label("", 11, Palette.MIST, true)
		UiKit.pin_width(need, cw)
		cv.add_child(need)
		b._cards["colneed:" + col] = need
		# Then one card per tech of this column, in Tech.ORDER order.
		for id: String in Tech.ORDER:
			if Tech.TECHS[id]["column"] != col:
				continue
			cv.add_child(tech_card(b, id, cw))


## Make the card for tech `id`, `w` pixels wide, with smaller text that
## wraps between words so long names fit a narrow column. Clicking it
## starts (or queues) that research. The card is remembered as
## "tech:<id>" for refresh(). Returns it; the caller places it.
static func tech_card(b: AdmiralBoard, id: String, w: float) -> CardButton:
	var d: Dictionary = Tech.TECHS[id]
	var tid := id
	var c := CardButton.new(String(d["label"]), "", "", w)
	# A 13-pixel title and 11-pixel footer, wrapping 20 pixels inside the card.
	c.title.add_theme_font_size_override("font_size", 13)
	c.title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiKit.pin_width(c.title, w - 20.0)
	c.foot.add_theme_font_size_override("font_size", 11)
	c.foot.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiKit.pin_width(c.foot, w - 20.0)
	# A bomber's research says on its card which bomber it unlocks.
	for hull_id: String in TechEffects.hulls_unlocked_by(id):
		if Ships.has_role(hull_id, "torpedo"):
			c.sub.add_theme_font_size_override("font_size", 11)
			UiKit.pin_width(c.sub, w - 20.0)
			c.set_lines(String(d["label"]), "Unlocks the %s" % Ships.HULLS[hull_id]["label"], "")
	# A click researches it, if we may give orders.
	c.pressed.connect(func() -> void:
		if b._ok():
			b.world.orders.submit(Order.make(OrderKinds.RESEARCH, b.team, Rules.ADMIRAL_SEAT, true, {}, [], "id", tid))
			b._refresh())
	# Details line: "Name (cost, time in seconds): blurb · the before-and-after
	# numbers". The blurb comes through Tech.blurb(), so a feature module may
	# have replaced it; the numbers change as research is done, so the line is
	# kept on the card (meta "tip") and read when the mouse arrives, and
	# refresh() rewrites it when it differs.
	c.set_meta("tip", _tip(b._ts(), id))
	c.mouse_entered.connect(func() -> void: b._detail.text = str(c.get_meta("tip")))
	b._cards["tech:" + id] = c
	return c


## The details line of research `id` for team `ts`: "Name (cost, time): blurb", then "Done" and TechEffects.lines, joined
## with " · ". An unlock the blurb says is not said again; a hull not in Ships.ORDER is said to be bought in the hangar.
static func _tip(ts: TeamState, id: String) -> String:
	var d: Dictionary = Tech.TECHS[id]
	var blurb: String = Tech.blurb(id)
	var parts: Array[String] = []
	if ts.done.has(id):
		parts.append("Done")
	var said := blurb.contains("Unlocks the ")
	for l: String in TechEffects.lines(ts, id):
		if not (said and l.begins_with(str(TechEffects.ROWS["unlock_ship"]["label"]))):
			parts.append(l)
	for hull_id: String in TechEffects.hulls_unlocked_by(id):
		if not Ships.ORDER.has(hull_id):
			parts.append("Pilots buy it in the hangar")
			break
	var line := "%s (%d, %ds): %s" % [d["label"], int(d["cost"]), int(d["time"]), blurb]
	return line if parts.is_empty() else "%s · %s" % [line, " · ".join(parts)]


## Update every research-type card on board `b`: module cards ("fac:"),
## tech cards ("tech:") and the columns' "Needs the ..." lines
## ("colneed:"). Other keys are skipped, so the Mothership tab can call
## this for its Flagship cards too.
static func refresh(b: AdmiralBoard) -> void:
	var ts := b._ts()
	for key: String in b._cards:
		var node = b._cards[key]
		if key.begins_with("fac:"):
			_refresh_facility(ts, key.substr(4), node)
		elif key.begins_with("tech:"):
			_refresh_tech(ts, key.substr(5), node)
			_refresh_tip(b, ts, key.substr(5), node)
		elif key.begins_with("class:"):
			(node as StatCard).refresh(ts)
		elif key.begins_with("colneed:"):
			_refresh_column_need(ts, key.substr(8), node)
	# Then the filters decide which research cards show (only a card whose answer changed is touched).
	ResearchBoard.apply(b)


## One module card `c` for facility `id`: "Built" (selected), its progress
## or queue place, why it can't be built yet (dim), or "cost · seconds"
## with how much money we are short (dim when we can't pay).
static func _refresh_facility(ts: TeamState, id: String, c: CardButton) -> void:
	var d: Dictionary = Tech.FACILITIES[id]
	var foot := ""
	var dim := false
	var sel := false
	# Step 1: already built, or building / waiting in the queue?
	if ts.facilities.has(id):
		foot = "Built"
		sel = true
	elif ts.is_building(id):
		foot = progress_text(ts.building, id)
		if foot == "":
			foot = _list_text(ts, Production.MODULE, id)
	else:
		# Step 2: a "blocker" is the reason it can't be built yet ("" = none).
		var b := ts.facility_blocker(id)
		if b != "":
			foot = b
			dim = true
		else:
			# Step 3: price and build time, plus the shortfall if we can't pay.
			foot = "%d · %ds" % [int(d["cost"]), int(d["time"])]
			if not ts.can_afford(float(d["cost"])):
				foot += " · %d short" % int(ceil(float(d["cost"]) - ts.treasury))
				dim = true
	# Step 4: show it: green when built, grey when dim, the highlight colour otherwise.
	c.foot.text = foot
	c.foot.visible = true
	c.foot.add_theme_color_override("font_color", Palette.REPAIR if sel else (Palette.MIST if dim else UiKit.accent()))
	c.set_state(dim, sel, 0.5)


## One tech card `c` for tech `id`: "Done" (selected), its progress or
## queue place, or "cost · seconds". It is dim when it can't be researched
## yet or we can't pay. The footer then shows the reason, except when the
## column's module is missing, because the column already says so.
static func _refresh_tech(ts: TeamState, id: String, c: CardButton) -> void:
	var d: Dictionary = Tech.TECHS[id]
	var foot := ""
	var dim := false
	var sel := false
	# Step 1: already done, or researching / waiting in the queue?
	if ts.done.has(id):
		foot = "Done"
		sel = true
	elif ts.is_researching(id):
		foot = progress_text(ts.research, id)
		if foot == "":
			foot = _list_text(ts, Production.RESEARCH, id)
	else:
		var b := ts.tech_blocker(id)
		foot = "%d · %ds" % [int(d["cost"]), int(d["time"])]
		# Step 2: the column header already says which module is missing.
		var fac := Tech.column_facility(String(d["column"]))
		var column_need := not ts.facilities.has("research") or not ts.facilities.has(fac)
		if b != "":
			dim = true
			if not column_need:
				foot = b
		elif not ts.can_afford(float(d["cost"])):
			dim = true
	# Step 3: show it: green when done, grey when dim, the highlight colour otherwise.
	c.foot.text = foot
	c.foot.visible = true
	c.foot.add_theme_color_override("font_color", Palette.REPAIR if sel else (Palette.MIST if dim else UiKit.accent()))
	c.set_state(dim, sel, 0.5)


## Keep card `c`'s details line (meta "tip") right for research `id`: rewrite it only when the line differs, and put it on the
## board's details line at once when the mouse is over the card now.
static func _refresh_tip(b: AdmiralBoard, ts: TeamState, id: String, c: CardButton) -> void:
	var tip := _tip(ts, id)
	if str(c.get_meta("tip", "")) == tip:
		return
	c.set_meta("tip", tip)
	if c._hover:
		UiKit.set_text(b._detail, tip)


## Column `col`'s "Needs the ..." line `l`: first the Research Module
## (every column needs it), then the column's own module (for the Flagship
## column that is the Research Module itself). Hidden once both are built.
static func _refresh_column_need(ts: TeamState, col: String, l: Label) -> void:
	var fac := Tech.column_facility(col)
	if UnlockAll.is_unlocked(ts):
		l.text = ""
	elif not ts.facilities.has("research"):
		l.text = "Needs the Research Module"
	elif not ts.facilities.has(fac):
		l.text = "Needs the %s" % Tech.FACILITIES[fac]["label"]
	else:
		l.text = ""
	l.visible = l.text != ""


## The footer for a module or a research that waits or is on hold in the team's build
## list (`kind` is Production.MODULE or Production.RESEARCH): its state, such as
## "Waiting: ore (needs 120)" or "On hold". "" if it is not in the list.
static func _list_text(ts: TeamState, kind: String, id: String) -> String:
	for it: Dictionary in ts.production.items:
		if it["kind"] == kind and it["what"] == id:
			var text := ts.production.state_text(it)
			return text.substr(0, 1).to_upper() + text.substr(1)
	return ""


## The footer for something in a queue. `queue` is TeamState.building or
## TeamState.research: a list of {id, left, total} entries (seconds left
## and seconds in all), one entry: the item being worked on. The entry
## gets "In progress 45% (12s)". Waiting items show their state from
## _list_text, so the "Queued #n" branch below is dead. Returns "" if `id`
## isn't in the queue.
static func progress_text(queue: Array, id: String) -> String:
	for i in queue.size():
		var e: Dictionary = queue[i]
		if e["id"] == id:
			# The head of the queue: percent done and whole seconds left.
			if i == 0:
				return "In progress %d%% (%ds)" % [int(100.0 * (1.0 - float(e["left"]) / maxf(0.01, float(e["total"])))), int(ceil(float(e["left"])))]
			return "Queued #%d" % (i + 1)
	return ""
