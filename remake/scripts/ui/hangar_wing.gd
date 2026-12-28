class_name HangarWing
extends RefCounted
## WHAT THIS IS: the Wing tab of the hangar, the wing shop's screen (stage 4 part 2, slice 2): the pilot's wing places and
## one card for each hull a pilot may buy as a wingman (Squads.WING_HULLS). The tab shows only while the rule variant
## wing_shop is on (Hangar._set_tab(), Squads.shop_on()).
##
## HOW IT WORKS: build() makes a small heading and a grid of place cards (one for each place of the wing, places()), then a
## heading and a grid of hull cards, 2 per row like the Ships tab. A place card is keyed "place:<n>" and a hull card
## "wing:<hull id>". refresh_card() writes each card's lines 4 times a second (Hangar._refresh()): a place card says who
## sits in it and what a sale gives back; a hull card says its price and, in the order the command itself checks them
## (Squads.buy_wingman()), why it cannot be bought now: the shop is shut (not at the mothership, the mothership out of
## action), the hull is locked, the wing is full, or the pilot is short of credits. A card that cannot be used now is dim
## (see-through, ignores clicks). A click on a hull card buys that wingman (buy()) and a click on a place that holds a
## docked wingman sells it (sell()), both through HumanCmd.run(), the one door a recording replays; a refusal shows as a
## toast (a short message on screen), a purchase or a sale plays the "buy" sound (Events.cue). Then everything refreshes.
## This is a "static library": plain functions with no state of its own. As a part of Hangar it reads the panel's fields
## directly.
##
## WHO USES IT: Hangar._set_tab() calls build() and Hangar._refresh() calls refresh_card() for every "place:" and "wing:"
## card. tests/wing_tab_check.gd checks it.

## The start of a place card's key ("place:0" is the first place of the wing).
const KEY_PLACE := "place:"
## The start of a hull card's key ("wing:fighter" is the Fighter's card).
const KEY_HULL := "wing:"


## How many places the Wing tab shows for pilot `pilot`: the places the pilot's wing has now (Squads.wing_slots()), or one
## more than the highest place a wingman sits in when that is more (a test wing), never more than Squads.WING_MAX.
static func places(w: World, pilot: PilotProfile) -> int:
	var n := Squads.wing_slots(w, pilot)
	for rec: Squad in Squads.wingmen_of(w, pilot):
		n = maxi(n, rec.slot_index + 1)
	return mini(n, Squads.WING_MAX)


## The record of the live wingman in place `place` of pilot `pilot`'s wing, or null when the place is empty.
static func wingman_at(w: World, pilot: PilotProfile, place: int) -> Squad:
	for rec: Squad in Squads.wingmen_of(w, pilot):
		if rec.slot_index == place:
			return rec
	return null


## Build the Wing tab's cards on hangar `h` (see HOW IT WORKS).
static func build(h: Hangar) -> void:
	var w := h._card_width(2)
	h._content.add_child(UiKit.heading("Your wing"))
	var place_grid := h._grid(2)
	for i in places(h.world, h.profile):
		var place := i
		h._make_card(place_grid, KEY_PLACE + str(i), "Place %d" % (i + 1), "", w, func() -> void: sell(h, place))
	h._content.add_child(UiKit.heading("Wingmen for sale"))
	var hull_grid := h._grid(2)
	for hull: String in Squads.WING_HULLS:
		var hid := hull
		h._make_card(hull_grid, KEY_HULL + hull, String(Ships.HULLS[hull]["label"]), Ships.blurb(hull), w, func() -> void: buy(h, hid))


## Write the lines of card `c` (key `key`) on hangar `h` (see HOW IT WORKS).
static func refresh_card(h: Hangar, c: CardButton, key: String) -> void:
	var why := Squads.shop_blocker(h.world, h.profile)
	if key.begins_with(KEY_PLACE):
		_refresh_place(h, c, int(key.substr(KEY_PLACE.length())), why)
	else:
		_refresh_hull(h, c, key.substr(KEY_HULL.length()), why)


## Write place card `c` for place `place`: empty, or the wingman in it and what a sale gives back. `why` is
## Squads.shop_blocker(), the reason the pilot may not shop now ("" when it may).
static func _refresh_place(h: Hangar, c: CardButton, place: int, why: String) -> void:
	var title := "Place %d" % (place + 1)
	var rec := wingman_at(h.world, h.profile, place)
	if rec == null:
		_show(c, title, "Empty", why if why != "" else "Buy a wingman below", true)
		return
	var crew := Squads.crew_of(h.world, rec)
	var docked := crew != null and crew.state == "docked"
	var label := String(Ships.HULLS[rec.hull_id]["label"])
	var back := int(Ledger.refund(maxi(rec.paid, 0), rec.flown))
	var foot := why
	if foot == "":
		foot = ("Click to sell for %d credits" % back) if docked else Squads.TEXT_WING_OUT
	_show(c, title, "%s, %s" % [label, "docked" if docked else "flying"], foot, why != "" or not docked)


## Write hull card `c` for hull `hull`: its price, or why it cannot be bought now, in the order Squads.buy_wingman() checks
## them: the shop is shut (`why`), the hull is locked, the wing is full, the pilot is short of credits.
static func _refresh_hull(h: Hangar, c: CardButton, hull: String, why: String) -> void:
	var p := h.profile
	var w := h.world
	var foot := why
	var blocked := why != ""
	if not blocked:
		if not p.hull_unlocked(hull, w.teams[p.team]):
			foot = "Locked: needs %s" % Tech.ship_unlock_label(hull)
			blocked = true
		elif Squads.wingmen_of(w, p).size() >= Squads.wing_slots(w, p):
			foot = Squads.TEXT_WING_FULL
			blocked = true
		else:
			var price := Squads.wing_price(p, hull)
			foot = "Free" if price <= 0 else "%d credits" % price
			if p.credits < float(price):
				foot += "  ·  %d short" % int(ceil(float(price) - p.credits))
				blocked = true
	_show(c, String(Ships.HULLS[hull]["label"]), Ships.blurb(hull), foot, blocked)


## Put the three lines on card `c`, colour its footer, and dim the card (see-through, no clicks) when `blocked`.
static func _show(c: CardButton, title: String, sub: String, foot: String, blocked: bool) -> void:
	c.set_lines(title, sub, foot)
	c.foot.add_theme_color_override("font_color", Palette.MIST if blocked else UiKit.accent())
	c.set_state(blocked, false, 0.55)


## A hull card was clicked: buy that wingman for hangar `h`'s pilot (only where we may shop). A refusal shows as a toast; a
## purchase plays the "buy" sound (Events.cue). Then refresh.
static func buy(h: Hangar, hull: String) -> void:
	if not h.can_shop():
		return
	var err := HumanCmd.run(h.world, "buy_wing", [hull])
	if err != "":
		Events.toast.emit(err)
	else:
		Events.cue.emit("buy", Vector2.ZERO)
	h._refresh()


## A place card was clicked: sell the wingman in that place (only where we may shop). The same answers as buy().
static func sell(h: Hangar, place: int) -> void:
	if not h.can_shop():
		return
	var err := HumanCmd.run(h.world, "sell_wing", [place])
	if err != "":
		Events.toast.emit(err)
	else:
		Events.cue.emit("buy", Vector2.ZERO)
	h._refresh()
