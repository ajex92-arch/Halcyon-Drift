class_name HangarGear
extends RefCounted
## WHAT THIS IS: the Gear tab of the hangar (its button reads "Pilot Gear"),
## and the row of the pilot's 6 gear slots at the bottom of the hangar. Gear
## is equipment for the pilot (not the ship): a flight suit, helmet, stick,
## cockpit layout, chair and implant. It stays with the pilot when their ship
## is destroyed.
##
## HOW IT WORKS: build() makes one heading per gear category
## (Items.CATEGORIES) with a grid of that category's items under it, 4
## cards per row. refresh_card() writes each card's footer 4 times a
## second: the price, then "Owned" for an item the pilot has (selected,
## green footer) or the reason it can't be bought (one item per category,
## all slots full, not enough credits). A card that can't be bought is dim
## (see-through, ignores clicks). Clicking a card buys the item (buy()).
## refresh_slots() shows what is in each of the 6 slots and what it sells
## for; clicking a slot sells it (sell_slot()) for Rules.SELL_BACK (half)
## of its price. Gear can only be bought and sold at the mothership.
## This is a "static library": plain functions with no state of their
## own. As a part of Hangar it reads the panel's fields directly.
##
## WHO USES IT: Hangar._set_tab() calls build(); Hangar._refresh() calls
## refresh_card() for every "gear:" card and refresh_slots(); the slot
## cards, which Hangar._ready() makes in the scene's Slots row, call
## sell_slot(). Buying and selling go through PilotProfile (buy_gear,
## gear_blocker, sell_slot).


## Build the Gear tab's cards on hangar `h` (see HOW IT WORKS).
static func build(h: Hangar) -> void:
	var w := h._card_width(4)
	for cat: String in Items.CATEGORIES:
		# A heading with the category's name, then its items, 4 per row.
		h._content.add_child(UiKit.heading(Items.CATEGORY_LABEL[cat]))
		var g := h._grid(4)
		for id: String in Items.by_category(cat):
			var d: Dictionary = Items.ITEMS[id]
			var iid := id
			h._make_card(g, "gear:" + id, String(d["label"]), String(d["blurb"]), w, func() -> void: buy(h, iid))


## Write the footer of card `c` for gear item `id` on hangar `h`. `shop` =
## the pilot may buy right now (Hangar.can_shop); away from the shop every
## card the pilot doesn't own is blocked.
static func refresh_card(h: Hangar, c: CardButton, id: String, shop: bool) -> void:
	var d: Dictionary = Items.ITEMS[id]
	var owned := h.profile.has_item(id)
	var foot := "%d credits" % int(h.profile.pay_price(float(d["price"])))
	var blocked := not shop
	# Step 1: owned, or the price plus the reason it can't be bought.
	if owned:
		foot = "Owned"
		# With Mk II gear (GearMk2Feature) an owned item can be upgraded.
		if GearMk2Feature.is_on():
			var slot := GearMk2Feature.slot_of(h.profile, id)
			if (h.profile.inventory[slot] as Dictionary).has("mk"):
				foot = "Owned  ·  Mk II"
			else:
				foot = "Upgrade to Mk II: %d credits" % int(h.profile.pay_price(GearMk2Feature.upgrade_price(id)))
				var ub := GearMk2Feature.upgrade_blocker(h.profile, slot)
				if ub != "":
					foot += "  ·  " + ub
	else:
		var b := h.profile.gear_blocker(id)
		if b != "":
			foot += "  ·  " + b
			blocked = true
	# Step 2: the card's words: what the item does for this ship, at the mark it is at.
	var mk := 1
	if owned and (h.profile.inventory[GearMk2Feature.slot_of(h.profile, id)] as Dictionary).has("mk"):
		mk = 2
	var said := effect_line(id, mk, h.profile.hull_id)
	if c.sub.text != said:
		c.sub.text = said
	# Step 3: show it: green when owned, grey when blocked, the highlight colour otherwise.
	c.foot.text = foot
	c.foot.visible = true
	c.foot.add_theme_color_override("font_color", Palette.REPAIR if owned else (Palette.MIST if blocked else UiKit.accent()))
	c.set_state(blocked and not owned, owned, 0.55)


## The words of gear item `id` at mark `mk` (1 or 2) for a pilot whose ship is `hull` ("" = none chosen). Armour that
## rounds to no whole point on that hull is left out.
static func effect_line(id: String, mk: int, hull: String) -> String:
	var d: Dictionary = Items.ITEMS[id]
	var stats: Dictionary = d["stats"]
	var m := GearMk2Feature.STAT_MULT if mk == 2 else 1.0
	var head := "Mk II: " if mk == 2 else ""
	if stats.has("hull_resist"):
		var first := "+%s%% hull" % _number(float(stats.get("hull_pct", 0.0)) * m * 100.0)
		if id == "chair_command":
			first = "+%s points of shield resistance" % _number(float(stats["shield_resist"]) * m * 100.0)
		if hull == "":
			return head + first + " · armour depends on your ship"
		var points := ArmourSections.gear_a(int(Ships.HULLS[hull]["armour"]), float(stats["hull_resist"]) * m)
		return head + first + (" · +%d armour" % points if points > 0 else "")
	if mk == 1:
		return String(d["blurb"])
	var phrases := PackedStringArray()
	for k: String in stats:
		phrases.append(_stat_words(k, float(stats[k]) * m))
	return head + " · ".join(phrases) + "."


## `n` with at most two decimals and no trailing zeros.
static func _number(n: float) -> String:
	return ("%.2f" % n).rstrip("0").rstrip(".")


## One phrase for gear stat `k` of amount `v` (a share such as 0.16 = 16%, or credits or seconds).
static func _stat_words(k: String, v: float) -> String:
	var p := _number(v * 100.0)
	var less := _number(-v * 100.0)
	match k:
		"hull_pct":
			return "+%s%% hull" % p
		"shield_resist":
			return "+%s points of shield resistance" % p
		"shield_regen_pct":
			return "+%s%% shield recharge" % p
		"income":
			return "+%s credits/s" % _number(v)
		"speed_pct":
			return "+%s%% top speed" % p
		"vision_pct":
			return "+%s%% sight range" % p
		"fire_rate_pct":
			return "+%s%% fire rate" % p
		"damage_pct":
			return "+%s%% damage" % p
		"redirect_cd_pct":
			return "%s%% less wait to switch power or focus shields" % less
		"special_cd_pct":
			return "%s%% shorter ability cooldown" % less
		"bounty_pct":
			return "+%s%% bounty pay" % p
		"turn_pct":
			return "+%s%% turn rate" % p
		"strafe_pct":
			return "+%s%% side thrust" % p
		"boost_pct":
			return "boost thrust +%s%% · boost uses %d%% less energy" % [_number(50.0 * v), roundi(100.0 * (1.0 - 1.0 / (1.0 + v)))]
		"accel_pct":
			return "+%s%% acceleration" % p
		"energy_pct":
			return "+%s%% energy capacity" % p
		"energy_regen_pct":
			return "+%s%% energy recharge" % p
		"shield_pct":
			return "+%s%% shields" % p
		"respawn_pct":
			return "%s%% shorter respawn wait" % less
		"insurance":
			return "%s%% of ship value back when destroyed" % p
		"shield_delay":
			return "shields recharge %ss sooner" % _number(-v)
		"repair_recv_pct":
			return "+%s%% repairs received" % p
	return k


## A gear card was clicked: buy item `id` for hangar `h`'s pilot. Away
## from the mothership a toast (a short message on screen) says where to
## buy it; an item already owned does nothing. A refusal shows as a toast;
## a purchase plays the "buy" sound (Events.cue). Then refresh.
static func buy(h: Hangar, id: String) -> void:
	if not h.can_shop_goods():
		Events.toast.emit("Gear is bought at the mothership.")
		return
	if h.profile.has_item(id):
		# With Mk II gear (GearMk2Feature), clicking an owned item upgrades it.
		if GearMk2Feature.is_on():
			var up := HumanCmd.run(h.world, "upgrade_gear", [GearMk2Feature.slot_of(h.profile, id)])
			if up != "":
				Events.toast.emit(up)
			else:
				Events.cue.emit("buy", Vector2.ZERO)
			h._refresh()
		return
	var err := HumanCmd.run(h.world, "buy_gear", [id])
	if err != "":
		Events.toast.emit(err)
	else:
		Events.cue.emit("buy", Vector2.ZERO)
	h._refresh()


## Show what is in each of hangar `h`'s 6 gear slot cards: "Empty" (dim),
## or the item's name ("Repair Kit xN (R)" for a stack of kits; R is the
## key that uses one) and, where we may shop (`shop`), what selling it
## would pay.
static func refresh_slots(h: Hangar, shop: bool) -> void:
	for i in Items.SLOTS:
		var c := h._slots[i]
		var s: Dictionary = h.profile.inventory[i]
		if s.is_empty():
			c.set_lines("Empty", "", "")
			c.set_state(true, false, 0.6)
			continue
		# Step 1: the name and the sell value: half the price, times the
		# stack size for kits.
		var title := ""
		var value := 0.0
		if s["id"] == Items.KIT["id"]:
			title = "Repair Kit x%d (R)" % int(s["count"])
			value = float(Items.KIT["price"]) * Rules.SELL_BACK * float(s["count"])
		elif s.has("mk"):
			# A Mk II item (GearMk2Feature) sells for half of all it cost.
			title = String(Items.ITEMS[s["id"]]["label"]) + " Mk II"
			value = GearMk2Feature.total_paid(String(s["id"])) * Rules.SELL_BACK
		else:
			title = String(Items.ITEMS[s["id"]]["label"])
			value = float(Items.ITEMS[s["id"]]["price"]) * Rules.SELL_BACK
		# Step 2: the footer only where we may sell; elsewhere the slot is dim.
		c.set_lines(title, "", ("Sell: +%d" % int(value)) if shop else "")
		c.set_state(not shop, false, 0.9)


## Gear slot `i` was clicked on hangar `h`: sell what is in it (only at
## the mothership; elsewhere a toast says so), then refresh.
static func sell_slot(h: Hangar, i: int) -> void:
	if not h.can_shop():
		Events.toast.emit("Gear is sold at the mothership.")
		return
	HumanCmd.run(h.world, "sell_slot", [i])
	h._refresh()
