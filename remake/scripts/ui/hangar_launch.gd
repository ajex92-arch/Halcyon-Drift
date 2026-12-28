class_name HangarLaunch
extends RefCounted
## WHAT THIS IS: the launching side of the hangar: the status line under
## the title (where the pilot is, and which ship they will fly), the big
## Launch button, the row of hyperspace launch buttons, and the launches
## themselves.
##
## HOW IT WORKS: the status line, the Launch button and the (empty)
## hyperspace row are nodes in the hangar's scene, scenes/ui/hangar.tscn
## (Head > Texts > Status, Head > Launch, BayRow); this file only fills
## them in. Hangar._refresh() calls status_text(), refresh_button()
## and refresh_bay_row() 4 times a second with the pilot's mode
## (Hangar.mode(): "dock", "dead", "bay", "flying", "spooling", "offline"
## or "bay_launch").
##   - The Launch button shows while docked, waiting to respawn, or while
##     the mothership is out of action. It only works when docked ("dock")
##     or when a repair bay can stand in for the mothership ("bay_launch").
##   - With the Hyperspace Module, a docked pilot also gets one button per
##     working repair bay of ours: a hyperspace launch. With the redeploy rule
##     (world.features "redeploy", on in the standard rules) our finished
##     turrets follow, the one nearest the enemy mothership first. A hull
##     larger than a strike craft gets only the turrets in the open lanes
##     (RedeployFeature.needs_open_lane). The jump drive "spools up" (charges)
##     for RedeployFeature.SPOOL seconds (World.HYPERSPACE_SPOOL without the
##     rule), then the ship appears at that site.
## A pilot with no ship chosen yet is given a free Scout when they launch.
## This is a "static library": plain functions with no state of their
## own. As a part of Hangar it reads the panel's fields directly.
##
## WHO USES IT: Hangar._refresh() (the three refresh functions),
## Hangar.launch() (forwards to launch()), and the site buttons made here
## (launch_at()). The launches go through World.launch() and
## World.hyperspace_launch() (the real code is in WorldHangar).


## The words before the row's buttons.
const TEXT_ROW := "Hyperspace launch to:"
## Shown after the buttons when turrets are left out for the chosen hull.
const TEXT_LEFT_OUT := "Turrets outside the lanes are left out for this ship."
## The most height (pixels) the row takes: three lines of 30 pixel buttons, 6 between them; then it scrolls.
const ROW_MAX_H := 102.0
## The height of one line of the row.
const ROW_LINE_H := 30.0
## The least height of the card area below the tabs, as the hangar's scene sets it.
const CARDS_MIN_H := 240.0
## The least height of the card area in flight (DRAFT; the help and the board use 120): the panel stops above the hull bar.
const CARDS_MIN_FLYING := 120.0


## The status line under the title for hangar `h` in mode `m`: where the
## pilot is and what that allows, then two spaces and the loadout:
## "Next launch: <hull> with <modules>" (or "No ship chosen yet ..."),
## or "Flying: <hull>" while in flight.
static func status_text(h: Hangar, m: String) -> String:
	var p := h.profile
	# Step 1: the loadout for the next launch: the hull, then its modules.
	var loadout := "No ship chosen yet (Scouts are free)"
	if p.hull_id != "":
		loadout = "Next launch: %s" % Ships.HULLS[p.hull_id]["label"]
		if not p.modules.is_empty():
			var names: Array = []
			for mid: String in p.modules:
				names.append(Parts.ROWS[mid]["label"])
			loadout += " with " + ", ".join(names)
	# Step 2: where the pilot is (respawn and spool times in whole seconds,
	# rounded up).
	var where := ""
	match m:
		"dock":
			where = "Docked at the mothership."
		"dead":
			where = "Respawning in %ds; you can shop while you wait." % int(ceil(p.respawn_t))
		"bay":
			where = "In flight: dock at the mothership (F) to shop."
		"flying":
			where = "In flight: dock at the mothership (F) to shop."
		"offline":
			where = "The mothership is offline: no shopping or launches there right now."
		"bay_launch":
			where = "The mothership is offline: no shopping, but you can launch from one of our repair bays."
		"spooling":
			var place := jump_place(h.world, p)
			if place == "":
				var jump_held := RedeployFeature.jump_wait(h.world, p)
				if jump_held > 0.0:
					where = "Hyperspace drive spooling: the jump site is gone. Launch waits for the mothership's systems: %ds." % int(ceil(jump_held))
				else:
					where = "Hyperspace drive spooling: the jump site is gone, arriving at %s in %ds." % [stand_in_words(h.world, p), int(ceil(p.respawn_t))]
			else:
				where = "Hyperspace drive spooling: jumping to %s in %ds." % [place, int(ceil(p.respawn_t))]
	# Step 3: in flight, show the ship being flown instead.
	if m == "bay" or m == "flying":
		var s := p.ship
		if s != null and is_instance_valid(s):
			loadout = "Flying: %s" % Ships.HULLS[s.hull_id]["label"]
	return where + "  " + loadout


## Show, enable and label hangar `h`'s Launch button for mode `m` (see HOW
## IT WORKS). While waiting to respawn it counts down instead.
static func refresh_button(h: Hangar, m: String) -> void:
	# Step 1: shown at the mothership or during an outage; usable only
	# when docked or when a bay launch is possible.
	h._launch.visible = m == "dock" or m == "dead" or m == "offline" or m == "bay_launch"
	h._launch.disabled = m != "dock" and m != "bay_launch"
	# Buyback (BuybackFeature): a dead pilot's button buys the respawn.
	if m == "dead" and BuybackFeature.current() != null:
		h._launch.disabled = not BuybackFeature.can_buy(h.profile)
		h._launch.text = BuybackFeature.button_text(h.profile)
		return
	# Step 2: the button's text.
	if m == "bay_launch":
		h._launch.text = "Launch from a repair bay (F)"
	elif m == "dock":
		h._launch.text = "Launch (F)" if h.profile.hull_id != "" else "Launch a free Scout (F)"
	elif m == "dead":
		h._launch.text = "Respawn in %ds" % int(ceil(h.profile.respawn_t))
	else:
		h._launch.text = "Can't launch"


## Fill hangar `h`'s hyperspace row: when `enabled` (docked, with the
## Hyperspace Module), the label and one button per site: our repair bays
## that are alive and anchored (arrived and set up), then, with the redeploy
## rule, our finished turrets, the one nearest the enemy mothership's start
## first. A hull that needs the open lanes gets only the turrets in them, and
## a short line says some are left out. The row is only rebuilt when that
## list changed, so the buttons don't flicker 4 times a second.
static func refresh_bay_row(h: Hangar, enabled: bool) -> void:
	# Step 1: the bays to offer (none when not enabled).
	var bays: Array = []
	if enabled:
		for b: RepairBay in h.world.bays:
			if b.team == h.profile.team and b.alive and b.is_anchored():
				bays.append(b)
	# Step 2: the turrets to offer. Without the redeploy rule a jump goes to a
	# repair bay only (World.launch takes a RepairBay).
	var turrets: Array = []
	var left_out := 0
	if enabled and h.world.features.has("redeploy"):
		var redeploy := h.world.features["redeploy"] as RedeployFeature
		var lanes_only := RedeployFeature.needs_open_lane(h.profile.hull_id)
		for t: Turret in h.world.turrets:
			if not redeploy.site_ok(t, h.profile.team):
				continue
			if RedeployFeature.site_reachable(h.world, t, lanes_only):
				turrets.append(t)
			else:
				left_out += 1
		var aim: Vector2 = h.world.map.mothership_pos[1 - h.profile.team]
		var nearer := func(x: Turret, y: Turret) -> bool:
			var dx := x.global_position.distance_squared_to(aim)
			var dy := y.global_position.distance_squared_to(aim)
			return x.uid < y.uid if dx == dy else dx < dy
		turrets.sort_custom(nearer)
	# Step 3: the same list as last time? Then keep the row as it is.
	var ids: Array = []
	for site: Unit in bays + turrets:
		ids.append(site.uid)
	if left_out > 0:
		ids.append(-left_out)
	if ids == h._bay_launch_ids:
		fit_bay_row(h)
		return
	h._bay_launch_ids = ids
	# Step 4: rebuild the row (queue_free deletes a node at the end of this
	# frame); it stays empty when there is nothing to say.
	for c in h._bay_row.get_children():
		h._bay_row.remove_child(c)
		c.queue_free()
	if ids.is_empty():
		fit_bay_row(h)
		return
	h._bay_row.add_child(UiKit.label(TEXT_ROW, 13, Palette.MIST))
	for b: RepairBay in bays:
		_add_site_button(h, b.uid, "Repair bay at %s" % place_of(h.world, b))
	var places: Array = []
	for t: Turret in turrets:
		places.append(place_of(h.world, t))
	var texts := turret_texts(places)
	for i in turrets.size():
		_add_site_button(h, turrets[i].uid, texts[i])
	if left_out > 0:
		h._bay_row.add_child(UiKit.label(TEXT_LEFT_OUT, 13, Palette.MIST))
	# The fit comes AFTER the rebuild, so it measures the new row, never the old one.
	fit_bay_row(h)


## A row button with `text` that jumps to the site with unit id `uid`.
static func _add_site_button(h: Hangar, uid: int, text: String) -> void:
	h._bay_row.add_child(UiKit.button(text, func() -> void: launch_at(h, uid), 30))


## The readable place of `site`, named as the news lines name places.
static func place_of(world: World, site: Unit) -> String:
	return Rules.display_label(world.place_name(site.global_position))


## The turret buttons' texts for the places `places`, in the row's order:
## "Turret at X", and "Turret at X (1)", "Turret at X (2)" where places repeat.
static func turret_texts(places: Array) -> Array:
	var count := {}
	for place: String in places:
		count[place] = int(count.get(place, 0)) + 1
	var seen := {}
	var out: Array = []
	for place: String in places:
		if int(count[place]) == 1:
			out.append("Turret at %s" % place)
		else:
			seen[place] = int(seen.get(place, 0)) + 1
			out.append("Turret at %s (%d)" % [place, seen[place]])
	return out


## Where the jump of spooling pilot `p` goes: "the repair bay at X" or "the
## turret at X", or "" when that site is gone. A destroyed site is freed while
## the pilot still holds it, so it is tested before it is taken.
static func jump_place(world: World, p: PilotProfile) -> String:
	var site: Unit = null
	if is_instance_valid(p.spool_site):
		site = p.spool_site
	elif is_instance_valid(p.spool_bay):
		site = p.spool_bay
	if site == null or not site.alive:
		return ""
	return ("the turret at %s" if site is Turret else "the repair bay at %s") % place_of(world, site)


## Where a ship whose jump site is gone will appear: "the mothership", or "the repair bay at X" while a bay will stand in for it.
static func stand_in_words(world: World, p: PilotProfile) -> String:
	var bay := RedeployFeature.stand_in_bay(world, p)
	return "the mothership" if bay == null else "the repair bay at %s" % place_of(world, bay)


## Give the row the height of its wrapped lines, ROW_MAX_H at most (then it
## scrolls), and take what it uses beyond one line off the card area's least
## height, so that the hangar needs no more height than with one line.
static func fit_bay_row(h: Hangar) -> void:
	var shown := minf(h._bay_row.get_combined_minimum_size().y, ROW_MAX_H)
	h._bay_scroll.custom_minimum_size.y = shown
	var least := CARDS_MIN_FLYING if h.mode() == "flying" else CARDS_MIN_H
	h._card_scroll.custom_minimum_size.y = least - maxf(0.0, shown - ROW_LINE_H)


## Launch hangar `h`'s pilot (F or the Launch button). Only works when
## docked ("dock") or when a repair bay can stand in for the mothership
## ("bay_launch"). Without a ship chosen, the pilot first gets a Scout
## (free). On success the hangar closes; if World.launch() can't make
## the ship, a toast (a short message on screen) says so. Returns true on
## success.
static func launch(h: Hangar) -> bool:
	var m := h.mode()
	# Buyback (BuybackFeature): the button of a dead pilot buys the respawn.
	if m == "dead" and BuybackFeature.current() != null:
		var err := HumanCmd.run(h.world, "buyback")
		if err != "":
			Events.toast.emit(err)
		else:
			Events.cue.emit("buy", Vector2.ZERO)
		return false
	if m != "dock" and m != "bay_launch":
		return false
	# Step 1: no ship chosen yet: take the free Scout.
	if h.profile.hull_id == "":
		HumanCmd.run(h.world, "buy_hull", [Ships.FREE_HULL])
	# Step 2: launch, and close the hangar if it worked.
	var launch_err := HumanCmd.run(h.world, "launch")
	if launch_err != "":
		Events.toast.emit(launch_err)
		return false
	h.closed.emit()
	return true


## A hyperspace launch of hangar `h`'s pilot to the repair bay or turret with
## unit id `uid` (one of the row's buttons). Only while docked ("dock").
## Without a ship chosen, the pilot first gets a Scout (free).
## World.hyperspace_launch() starts the spool, or gives the reason it can't
## (shown as a toast); on success the hangar closes.
static func launch_at(h: Hangar, uid: int) -> void:
	if h.mode() != "dock":
		return
	if h.profile.hull_id == "":
		HumanCmd.run(h.world, "buy_hull", [Ships.FREE_HULL])
	var err := HumanCmd.run(h.world, "hyperspace", [uid])
	if err != "":
		Events.toast.emit(err)
	else:
		h.closed.emit()
