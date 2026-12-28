class_name HangarShips
extends RefCounted
## WHAT THIS IS: the Ships tab of the hangar: one card per hull (ship
## type) the pilot can buy for their next launch.
##
## HOW IT WORKS: build() sorts the hulls of Ships.HANGAR_LIST (the ten of Ships.ORDER, then the two bomber hulls) into their classes (groups(): Strike craft, Corvettes, Frigates,
## Capital ships; inside a class, the order of that list) and makes a small heading and a grid of cards for each class.
## A grid takes as many columns as fit (columns_for(): up to 3, a card at least 280 pixels wide, the rows kept even), so
## two more hulls add a row only where a class has no room left.
## Each card shows the hull's name, its class (Strike craft, Corvette, ...),
## its short text (Ships.blurb, 2 to 5 words) and the published turn and stop
## times (FlightTimes.line_for) and, for a ship of the line, a line of the reach of
## each kind of gun it carries (reach_line()), and nothing else. A card is only as tall as
## those lines and its footer.
## refresh_card() writes each card's footer 4 times a second:
##   - "Locked: needs ..." while the Admiral hasn't researched it yet;
##   - "Your ship for the next launch" for the hull already chosen (the
##     card is selected, with a green footer);
##   - otherwise the price ("Free" for a Scout). If the pilot already has
##     a hull, the old one is traded in: they get back
##     Rules.HULL_TRADE_IN (half) of its price and Rules.MODULE_TRADE_IN
##     (40%) of its modules' prices, so the footer adds the price after
##     trade-in, and how much is missing if they can't afford it.
## A card that can't be bought right now is dim (see-through, ignores
## clicks). Clicking a card buys that hull (buy()).
## This is a "static library": plain functions with no state of their
## own. As a part of Hangar it reads the panel's fields directly.
##
## WHO USES IT: Hangar._set_tab() calls build() and Hangar._refresh() calls
## refresh_card() for every "ship:" card. Buying goes through
## PilotProfile.buy_hull(), which does the same trade-in sums.


## The class headings of the Ships tab, one per hull class (a hull's "size", 0 to 3): the words over each group of cards.
const CLASS_HEADINGS := ["Strike craft", "Corvettes", "Frigates", "Capital ships"]
## The most cards in one row of a group.
const MAX_COLS := 3
## The narrowest a card may be (pixels) in a group of three columns.
const MIN_CARD_W := 280.0
## The gap (pixels) between cards: the same 8 as Hangar._grid and Hangar._card_width.
const GRID_GAP := 8.0


## The classes of the hulls in `order` (hull ids): an Array of {"size": the class number 0 to 3, "heading": its heading
## words, "ids": its hull ids}, in class order, a class only when `order` holds a hull of it, its ids in the order of
## `order`. A hull id with no row in Ships.HULLS is left out. Pure.
static func groups(order: Array) -> Array:
	var out: Array = []
	for cls in CLASS_HEADINGS.size():
		var ids: Array = []
		for id: String in order:
			if Ships.HULLS.has(id) and clampi(int(Ships.HULLS[id]["size"]), 0, CLASS_HEADINGS.size() - 1) == cls:
				ids.append(id)
		if not ids.is_empty():
			out.append({"size": cls, "heading": CLASS_HEADINGS[cls], "ids": ids})
	return out


## How many columns a group of `count` cards takes in a row `room` pixels wide: as many as fit (up to MAX_COLS, each card
## at least MIN_CARD_W wide), then the fewest that keep the same number of rows, so 4 cards sit 2 and 2 and 6 sit 3 and
## 3; never fewer than 2 when 2 fit, so a lone card is as wide as its neighbours. Pure.
static func columns_for(count: int, room: float) -> int:
	var fit := clampi(int(floorf((room + GRID_GAP) / (MIN_CARD_W + GRID_GAP))), 1, MAX_COLS)
	var rows := ceili(float(count) / float(fit))
	if rows <= 0:
		return mini(2, fit)
	return maxi(ceili(float(count) / float(rows)), mini(2, fit))


## The rows the Ships tab's grids hold for the hull ids in `order` in a row `room` pixels wide (the headings are not
## counted). Pure.
static func row_count(order: Array, room: float) -> int:
	var rows := 0
	for g: Dictionary in groups(order):
		var n := (g["ids"] as Array).size()
		rows += ceili(float(n) / float(columns_for(n, room)))
	return rows


## Build the Ships tab's cards on hangar `h` (see HOW IT WORKS).
static func build(h: Hangar) -> void:
	build_list(h, Ships.HANGAR_LIST)


## Build the Ships tab's cards for the hull ids in `order` on hangar `h`: for each class of groups(), a heading and a grid
## (columns_for() columns across the hangar's card row) of that class's cards. build() calls it with Ships.HANGAR_LIST; the
## check tests/ships_grid_check.gd calls it with longer lists.
static func build_list(h: Hangar, order: Array) -> void:
	var room := h._card_width(1)
	for group: Dictionary in groups(order):
		var ids: Array = group["ids"]
		h._content.add_child(UiKit.heading(String(group["heading"])))
		_add_grid(h, ids, columns_for(ids.size(), room))


## Add one grid of `cols` columns to hangar `h`, holding the cards of the hull ids `ids`.
static func _add_grid(h: Hangar, ids: Array, cols: int) -> void:
	# One card per hull of the group. The card's description is made by
	# card_text(): the class, the hull's short text and the turn and stop times.
	var g := h._grid(cols)
	var w := h._card_width(cols)
	for id: String in ids:
		var d: Dictionary = Ships.HULLS[id]
		var hid := id
		h._make_card(g, "ship:" + id, String(d["label"]), card_text(id), w, func() -> void: buy(h, hid))


## The description of hull `id`'s card: its class name, its short text and, when
## the hull has them, the published turn and stop times (FlightTimes.line_for),
## one line each.
static func card_text(id: String) -> String:
	var d: Dictionary = Ships.HULLS[id]
	# The hull's "size" (0..3) picks its class name.
	var size_label: String = ["Strike craft", "Corvette", "Frigate", "Capital ship"][int(d["size"])]
	var sub := "%s\n%s" % [size_label, Ships.blurb(id)]
	var times := FlightTimes.line_for(id)
	var text := sub if times == "" else "%s\n%s" % [sub, times]
	# A ship of the line also shows how far each kind of gun it carries reaches.
	if bool(d.get("side_battery", false)):
		text += "\n" + reach_line(id)
	return text


## The reach line of hull `id`'s card: "Reach: heavy 1,500 - ion 1,600 - chaser 735 - flak 675 - PD 512",
## only the guns the hull carries, each number the weapon's own reach (Weapons.reach) with a thousands comma.
static func reach_line(id: String) -> String:
	var names := {"heavy_cannon": "heavy", "ion_turret": "ion", "light_turret": "chaser", "flak_auto": "flak", "pd_gun": "PD"}
	var parts: Array[String] = []
	for wid: String in names:
		var carried := false
		for row: Dictionary in Ships.HULLS[id]["mounts"]:
			if String(row["w"]) == wid:
				carried = true
				break
		if carried:
			parts.append("%s %s" % [names[wid], _with_comma(int(round(Weapons.reach(Weapons.get_def(wid)))))])
	return "Reach: " + " - ".join(parts)


## `n` written with a comma before the last three digits (1353 becomes "1,353").
static func _with_comma(n: int) -> String:
	var s := str(n)
	return s if s.length() <= 3 else "%s,%s" % [s.substr(0, s.length() - 3), s.substr(s.length() - 3)]


## Write the footer of card `c` for hull `id` on hangar `h` (see HOW IT
## WORKS). `shop` = the pilot may buy right now (Hangar.can_shop); `ts` =
## our team's state, which says which hulls are unlocked.
static func refresh_card(h: Hangar, c: CardButton, id: String, shop: bool, ts: TeamState) -> void:
	var p := h.profile
	var d: Dictionary = Ships.HULLS[id]
	var owned := p.hull_id == id
	var foot := ""
	var blocked := false
	# Step 1: locked, already ours, or for sale?
	if not p.hull_unlocked(id, ts):
		foot = "Locked: needs %s (the Admiral researches it)" % Tech.ship_unlock_label(id)
		blocked = true
	elif owned:
		foot = "Your ship for the next launch"
	else:
		# Step 2: what the current hull and its modules would trade in for.
		var refund := 0.0
		if p.hull_id != "":
			refund = float(Ships.HULLS[p.hull_id]["price"]) * Rules.HULL_TRADE_IN
			for mid: String in p.modules:
				refund += Modules.price_for(mid, p.hull_id) * Rules.MODULE_TRADE_IN
		# Step 3: the price, the price after trade-in (or the money back
		# when the trade-in is worth more), and any shortfall.
		var price := p.pay_price(float(d["price"]))
		var net := price - refund
		foot = "Free" if price <= 0.0 else "%d credits" % int(price)
		if refund > 0.0:
			foot += " (%s after trade-in)" % (("%d" % int(net)) if net > 0.0 else "you get %d back" % int(-net))
		if p.credits + refund < price:
			foot += "  ·  %d short" % int(ceil(price - p.credits - refund))
			blocked = true
	# Step 4: away from the shop, every hull but ours is blocked.
	if not shop and not owned:
		blocked = true
	# Step 5: show it: green when ours, grey when blocked, the highlight colour otherwise.
	c.foot.text = foot
	c.foot.visible = true
	c.foot.add_theme_color_override("font_color", Palette.REPAIR if owned else (Palette.MIST if blocked else UiKit.accent()))
	c.set_state(blocked, owned, 0.55)


## A ship card was clicked: buy hull `id` for hangar `h`'s pilot (only
## where we may shop). A refusal shows as a toast (a short message on
## screen); a purchase plays the "buy" sound (Events.cue). A click on the hull they
## already have buys nothing and plays none (the command is still sent: a recording
## keeps its line). Then refresh.
static func buy(h: Hangar, id: String) -> void:
	if not h.can_shop():
		return
	var mine := h.profile.hull_id == id
	var err := HumanCmd.run(h.world, "buy_hull", [id])
	if err != "":
		Events.toast.emit(err)
	elif not mine:
		Events.cue.emit("buy", Vector2.ZERO)
	h._refresh()
