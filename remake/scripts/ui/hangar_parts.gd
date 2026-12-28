class_name HangarParts
extends RefCounted
## WHAT THIS IS: the Parts tab of the hangar (its button reads "Parts"): one card
## per ship part (an add-on fitted to a hull, such as an extra gun), up to
## Fit.MODULE_SLOTS.size() (2) per ship. Seven of the eight cards are shown dimmed
## with a note and cannot be bought (Parts.RETURNING); only Point defense is for
## sale. It replaces the old Modules tab library.
##
## HOW IT WORKS: build() writes a note line, the core note line (CORE_NOTE, fixed words), one line per utility slot (its kind,
## its size and the fitted part), then a grid of cards, 2 per row, in Parts.ORDER
## (all eight). row_state() is the pure rule that decides one card (no hangar
## needed, so tests call it); refresh_card() writes it to the card 4 times a
## second. It looks at the hull for the next launch, or, while flying, at the ship
## being flown. row_state's answer is one of four states:
##   - "fitted": the part is on the ship (selected, green footer, "click to sell
##     for N"); selling gives back Rules.MODULE_TRADE_IN (40%). This holds even
##     for one of the seven dimmed parts: a ship that has one keeps it and may
##     sell it, but cannot buy it back;
##   - "returning": one of the seven dimmed parts that is not fitted: dim, the
##     footer is Parts.RETURNING_NOTE alone (no price);
##   - "blocked": why it does not fit this hull, "ship already has 2 parts", or
##     the price and the shortfall, or parts cannot be changed here;
##   - "open": the price (it depends on the ship's size), ready to buy.
## Parts can be changed docked, while waiting to respawn, and not in flight, not even inside one of
## our repair bays' range ("bay" mode reads as flying: the bay swap is gone); there the cards are blocked. A
## dim card is see-through and ignores clicks. Clicking a card buys or sells the
## part (toggle()); the shop refuses a dimmed part with Parts.RETURNING_REFUSAL,
## which shows as a toast. refresh_note() keeps the note and the slot lines up to date.
## This is a "static library": plain functions with no state of their own. As a
## part of Hangar it reads the panel's fields directly.
##
## WHO USES IT: Hangar._set_tab() calls build(), and Hangar._refresh() calls
## refresh_card() for every "part:" card and refresh_note() for the "note".
## Buying and selling go through PilotProfile.toggle_module() at the
## mothership, docked or waiting to respawn, never in a repair bay's range.


## The line under the note line of the Parts tab: it names the four core kinds that a ship holds one part of each.
const CORE_NOTE := "One part per core: engine, reactor, shield, armour."


## Which hull and parts the tab shows in mode `m`: the profile's (the next
## launch), or, in flight, the ship being flown. Returns [hull id, parts array].
static func _loadout(h: Hangar, m: String) -> Array:
	var p := h.profile
	var hull := p.hull_id
	var mods: Array = p.modules
	if (m == "bay" or m == "flying") and p.ship != null and is_instance_valid(p.ship):
		hull = p.ship.hull_id
		mods = p.ship.modules
	return [hull, mods]


## The lines of the utility slots of hull `hull` holding the parts `mods`: one
## per id of Fit.MODULE_SLOTS that the hull's "slots" data holds, in that order,
## written "<Kind> slot, size <n>: <part label or empty>". With no hull, none.
## The i-th part of mods fills the i-th utility line (purchase order); no build is made,
## so the lines do not depend on where Fit places a part.
static func slot_lines(hull: String, mods: Array) -> Array:
	var out: Array = []
	if hull == "" or not Ships.HULLS.has(hull):
		return out
	# The label of utility line i comes from mods[i], the i-th part in purchase order.
	for sid: String in Fit.MODULE_SLOTS:
		for s: Dictionary in Ships.HULLS[hull]["slots"]:
			if String(s["id"]) != sid:
				continue
			var label := "empty"
			var i: int = Fit.MODULE_SLOTS.find(sid)
			if i < mods.size() and Parts.ROWS.has(String(mods[i])):
				label = String(Parts.ROWS[String(mods[i])]["label"])
			out.append("%s slot, size %d: %s" % [String(s["kind"]).capitalize(), int(s["size"]), label])
	return out


## The answer for one card: part `id` on hull `hull` carrying `mods`, in mode
## `mode` (Hangar.mode), with `credits` to spend; `free` is true for a pilot who
## pays nothing. Pure: it reads data and changes nothing. Returns {"state":
## "fitted" | "returning" | "blocked" | "open", "dim": bool (the card is
## see-through and ignores clicks), "foot": the footer text, "reason": why not
## ("" when it fits or is fitted), "delta": the part's stats (not printed),
## "price": the list price, "pay": what this pilot pays}. The size rule ("Corvettes and larger only") is asked of Fit.validate (_fit_reason); the held part, the two-part cap, the mode and the credits stay rules of this function.
static func row_state(hull: String, mods: Array, id: String, mode: String, credits: float, free: bool) -> Dictionary:
	var price := Parts.price_for(id, hull)
	var pay := 0.0 if free else price
	var out := {"state": "open", "dim": false, "foot": "", "reason": "", "delta": Parts.ROWS[id]["stats"], "price": price, "pay": pay}
	var installed := mods.has(id)
	var editable := mode == "dock" or mode == "dead"
	# Fitted: kept and sellable where parts can be changed, whether or not it is
	# still for sale.
	if installed:
		out["state"] = "fitted"
		out["foot"] = "Installed"
		if editable:
			out["foot"] = "Installed  ·  click to sell for %d" % int(floorf(price * Rules.MODULE_TRADE_IN))
		out["dim"] = not editable
		return out
	# One of the seven dimmed parts: the note alone, no price.
	if not Parts.for_sale(id):
		out["state"] = "returning"
		out["dim"] = true
		out["foot"] = Parts.RETURNING_NOTE
		out["reason"] = Parts.RETURNING_NOTE
		return out
	# For sale: a "blocker" is a reason it can't be fitted ("" = none).
	var blocked := not editable
	var foot := ""
	var fit := _fit_reason(hull, id)
	if fit != "":
		foot = fit
		out["reason"] = fit
		blocked = true
	elif mods.size() >= Fit.MODULE_SLOTS.size():
		foot = "%d credits  ·  ship already has %d parts" % [int(pay), Fit.MODULE_SLOTS.size()]
		blocked = true
	else:
		# The price (0 for an unlocked pilot), plus the shortfall if we can't pay.
		foot = "%d credits" % int(pay)
		if credits < pay:
			foot += "  ·  %d short" % int(ceil(pay - credits))
			blocked = true
	out["state"] = "blocked" if blocked else "open"
	out["dim"] = blocked
	out["foot"] = foot
	return out


## "" when part id, fitted alone on hull hull, passes the size rule of the one validity check (Fit.validate); else the text the
## card shows for it (Parts.fit_blocker's, word for word). The decision is validate's: its error too_small_hull on the build that
## holds only this part. The part is asked alone on purpose: with the held parts in the build a part that finds no free slot gets
## no size error, and the card's words would change. Only the errors list is read: a warning (no_gun) never dims a card. Pure.
static func _fit_reason(hull: String, id: String) -> String:
	var errs: Array = Fit.validate(Fit.build_from_modules(hull, [id]))["errors"]
	for e: Dictionary in errs:
		if String(e["code"]) == "too_small_hull":
			return Parts.fit_blocker(id, hull)
	return ""


## True when hull `hull` carries no part of `mods` and there is no part for sale that fits it: the note then says so.
static func nothing_to_fit(hull: String, mods: Array) -> bool:
	for id: String in Parts.ORDER:
		if mods.has(id) or (Parts.for_sale(id) and _fit_reason(hull, id) == ""):
			return false
	return true


## Build the Parts tab's cards on hangar `h` (see HOW IT WORKS).
static func build(h: Hangar) -> void:
	var w := h._card_width(2)
	# Step 1: the note line, as wide as the tab (refresh_note fills it).
	var note := UiKit.label("", 13, Palette.MIST, true)
	UiKit.pin_width(note, h._card_width(1))
	h._content.add_child(note)
	h._cards["note"] = note
	# Step 1b: the core note line: fixed words, so nothing refreshes it (the hangar's refresh skips what is not a card).
	var core_note := UiKit.label(CORE_NOTE, 13, Palette.MIST, true)
	UiKit.pin_width(core_note, h._card_width(1))
	h._content.add_child(core_note)
	h._cards["core_note"] = core_note
	# Step 2: one line per utility slot (refresh_note fills them).
	for sid: String in Fit.MODULE_SLOTS:
		var line := UiKit.label("", 13, Palette.MIST, true)
		UiKit.pin_width(line, h._card_width(1))
		h._content.add_child(line)
		h._cards["slot:" + sid] = line
	# Step 3: one card per part, all eight, 2 per row.
	var g := h._grid(2)
	for id: String in Parts.ORDER:
		var d: Dictionary = Parts.ROWS[id]
		var pid := id
		h._make_card(g, "part:" + id, String(d["label"]), String(d["blurb"]), w, func() -> void: toggle(h, pid))


## Write the footer of card `c` for part `id` on hangar `h` in mode `m`
## (Hangar.mode) (see HOW IT WORKS).
static func refresh_card(h: Hangar, c: CardButton, id: String, m: String) -> void:
	var p := h.profile
	var lo := _loadout(h, m)
	var hull: String = lo[0]
	var mods: Array = lo[1]
	if hull == "":
		c.foot.text = "Pick a ship first"
		c.foot.visible = true
		c.set_state(true, false)
		return
	var r := row_state(hull, mods, id, m, p.credits, UnlockAll.is_unlocked(p))
	var state: String = r["state"]
	c.foot.text = String(r["foot"])
	c.foot.visible = true
	var col := UiKit.accent()
	if state == "fitted":
		col = Palette.REPAIR
	elif state == "blocked" or state == "returning":
		col = Palette.MIST
	c.foot.add_theme_color_override("font_color", col)
	c.set_state(bool(r["dim"]), state == "fitted", 0.55)


## Write hangar `h`'s note line `note` for mode `m`, and the slot lines: "Pick a
## ship first" while there is no hull and we are not flying; otherwise the part
## rules (2 per ship, lost with the ship, sold back for 40%).
static func refresh_note(h: Hangar, note: Label, m: String) -> void:
	var lo := _loadout(h, m)
	var lo_hull: String = lo[0]
	var lo_mods: Array = lo[1]
	if h.profile.hull_id == "" and m != "flying" and m != "bay":
		note.text = "Pick a ship first; parts are fitted to it. Prices scale with ship size."
	elif lo_hull != "" and nothing_to_fit(lo_hull, lo_mods):
		note.text = "No parts for this ship right now."
	else:
		var sold := " Click an installed part to sell it for 40%." if m == "dock" or m == "dead" else ""
		note.text = "Up to %d parts per ship. They are lost if your ship is destroyed.%s Prices scale with ship size." % [Fit.MODULE_SLOTS.size(), sold]
	var lines := slot_lines(lo_hull, lo_mods)
	for i in Fit.MODULE_SLOTS.size():
		var key: String = "slot:" + String(Fit.MODULE_SLOTS[i])
		if not h._cards.has(key):
			continue
		var l: Label = h._cards[key]
		l.visible = i < lines.size()
		l.text = String(lines[i]) if i < lines.size() else ""


## A part card was clicked: buy part `id`, or sell it if it is fitted.
## Docked or waiting to respawn this goes through PilotProfile.toggle_module
## (the next launch's ship); anywhere else, a repair bay's range included (the
## bay swap is gone), it is refused. A refusal shows as a toast (a short message on
## screen); success plays the "buy" sound (Events.cue). Then refresh.
static func toggle(h: Hangar, id: String) -> void:
	var m := h.mode()
	var err := ""
	if m == "dock" or m == "dead":
		err = HumanCmd.run(h.world, "toggle_module", [id])
	else:
		err = "Dock to change parts"
	if err != "":
		Events.toast.emit(err)
	else:
		Events.cue.emit("buy", Vector2.ZERO)
	h._refresh()
