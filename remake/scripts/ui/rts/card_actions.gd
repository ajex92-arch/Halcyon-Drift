class_name CardActions
extends RefCounted
## WHAT THIS IS: what a click or a key on a cell of the command card does: send a squadron order, queue a ship, arm
## a map tool, open a board page or change one of the player's choices. The answer of each is said on the card's result
## line (the overlay's `result_text`).
##
## HOW IT WORKS: static functions that take the card. Every order goes through the order queue as
## `world.orders.submit(Order.make(kind, team, Rules.ADMIRAL_SEAT, true, ...))`: no screen changes the match itself.
## Orders cells: Move, Defend, Escort, Push lane, Merge and Goal arm a click tool (the next left click sends the order; Goal picks
## its order by what is clicked), Hold, Stop, Retreat (one press sends: the squadrons fly home and dock), Cancel retreat, Stance (the fire stance only) and Formation act at once on the selection
## (RtsSquadOrders); Position opens a pick of three (Hold, Manoeuvre, Roam) and the pick sets the chase setting (the move
## stance) of the selection; every other unbuilt verb says "Unavailable". Build cells send PRODUCE like the old Yard tab
## did: the hull, the squadron size from the view's yard choices (never more than the hull allows), repeat and the
## rally. Shift on a build key queues up to the list's depth ("to the cap"; the queue refuses what does not fit), Alt
## turns repeat on for that order. A locked hull is refused by the queue and the click then opens the research board. Base cells arm the map tools
## ("turret", "torpedo", "bay", "ward", "waypoint", "move", "rally"; the Torpedo and Repair bay cells refuse a press with
## "Needs ... research" while the research is missing, and the Doctrine cell opens the Mothership tab scrolled to the Fleet Doctrine
## card, only in a match with Fleet Doctrine on), open the board at the page that holds the facts
## the card has no cell for (option P), cancel the newest list item, fold the production panel or open the hangar. Then and
## First set the overlay's next order mode (the left-only routes of Shift and Ctrl on the right-click); Full assault, Full retreat
## and Rally need no selection: a press arms the mass order and a second press sends it (RtsSquadOrders.mass_press).
##
## WHO USES IT: CommandCard (a click on a cell, a card key, the digit keys).


## Run cell `id` of page `page_id`. `shift` and `alt` are the modifier keys held (Build cells).
static func run(card: CommandCard, page_id: String, id: String, shift: bool = false, alt: bool = false) -> void:
	match page_id:
		"orders":
			_orders(card, id)
		"build":
			_build(card, id, shift, alt)
		"base":
			_base(card, id)
	# The Capitals opener has just opened its pop-out: after_action() would close it again.
	if page_id == "build" and id == "capitals":
		return
	# The same for Position: its click opened the pick, an entry's click closes it (a refused click left the pick as it was).
	if page_id == "orders" and id == "position" and card._open == "pop":
		return
	card.after_action()


## An Orders cell.
static func _orders(card: CommandCard, id: String) -> void:
	var ov := card.view.overlay
	var kind := str(CardPages.cell("orders", id).get("kind", ""))
	if kind == "" or not OrderKinds.BOUGHT_KINDS.has(kind):
		ov.say(OrderKinds.TEXT_UNBUILT, false)
		return
	# The three mass orders use no selection: the first press arms, the second sends.
	if RtsSquadOrders.MASS_OF.has(id):
		RtsSquadOrders.mass_press(ov, str(RtsSquadOrders.MASS_OF[id]), Time.get_ticks_msec())
		return
	# With a build row picked, the cells that say where to go or what to do work; the others need ships that exist.
	if ov.build_pick != "":
		if not CardState.FIRST_CELLS.has(id):
			ov.next_mode = "replace"  # a pending Then does not wait through Hold or Retreat
			ov.say(RtsSquadOrders.TEXT_NOT_BUILT, false)
			return
	elif ov.sel_squads.is_empty():
		ov.say("Select squadrons first", false)
		return
	match id:
		"move":
			ov.arm("verb_move")
			if ov.tool == "verb_move":
				ov.say(ov.tool_text(), true)
		"hold":
			RtsSquadOrders.hold(ov)
		"stop":
			RtsSquadOrders.stop(ov)
		"retreat":
			RtsSquadOrders.retreat(ov)
		"cancel_retreat":
			RtsSquadOrders.cancel_retreat(ov)
		"then", "first":
			_next_mode(ov, "append" if id == "then" else "front")
		"defend":
			_arm_verb(ov, "verb_defend")
		"escort":
			_arm_verb(ov, "verb_escort")
		"push_lane":
			_arm_verb(ov, "verb_push")
		"merge":
			_arm_verb(ov, "verb_merge")
		"goal":
			_arm_verb(ov, "verb_goal")
		"stance":
			RtsSquadOrders.cycle_stance(ov)
		"position":
			card.toggle_list("pop")
		"pos_hold", "pos_manoeuvre", "pos_roam":
			RtsSquadOrders.set_position(ov, CardPages.POSITIONS.find(id))
		"formation":
			RtsSquadOrders.cycle_formation(ov)


## The Then and First cells: the next order of the squadron cells goes to the end of the list ("append") or first ("front"); a
## second press of the same cell puts the plain order back.
static func _next_mode(ov: CommandOverlay, mode: String) -> void:
	if ov.next_mode == mode:
		ov.next_mode = "replace"
		ov.say("The next order is a plain order", true)
		return
	ov.next_mode = mode
	ov.say("The next order is added to the end of the list" if mode == "append" else "The next order is put first", true)


## Arm the click tool `tool` (a squadron verb) and say what to click.
static func _arm_verb(ov: CommandOverlay, tool: String) -> void:
	ov.arm(tool)
	if ov.tool == tool:
		ov.say(ov.tool_text(), true)


## A Build cell (or a build key).
static func _build(card: CommandCard, id: String, shift: bool, alt: bool) -> void:
	var view := card.view
	var ov := view.overlay
	if Ships.HULLS.has(id):
		buy(card, id, shift, alt)
		return
	match id:
		"capitals":
			card.toggle_list("pop")
		"drone":
			_drone(card)
		"size":
			view.yard["count"] = int(view.yard["count"]) % 3 + 1
			ov.say("Ships in a squadron: %d" % int(view.yard["count"]), true)
		"repeat":
			view.yard["repeat"] = not bool(view.yard["repeat"])
			ov.say("Repeat is %s" % ("on" if bool(view.yard["repeat"]) else "off"), true)


## Queue hull `hull` (see the top). A locked hull opens the research board.
static func buy(card: CommandCard, hull: String, shift: bool, alt: bool) -> void:
	var view := card.view
	var ov := view.overlay
	var ts: TeamState = view.world.teams[view.team]
	var settings := rally_settings(view)
	settings["hull"] = hull
	settings["count"] = mini(int(view.yard["count"]), RtsHulls.max_count(hull))
	settings["repeat"] = 1 if (bool(view.yard["repeat"]) or alt) else 0
	var tries := maxi(1, RtsHulls.DEPTH_SHIPS - ts.production.ship_items()) if shift else 1
	var made := 0
	var why := ""
	for i in tries:
		why = view.world.orders.submit(Order.make(OrderKinds.PRODUCE, view.team, Rules.ADMIRAL_SEAT, true, settings.duplicate()))
		if why != "":
			break
		made += 1
	if made == 0:
		ov.say(why, false)
		# A locked hull is refused by the queue ("Needs ..."); the click then goes to where it is fixed, the research board.
		if OrderKinds.reason_code(why) == "unlock":
			view.hud.panels.open_board_at("Research")
	else:
		var name := str(Ships.HULLS[hull]["label"])
		ov.say("Queued: %s%s" % [name if made == 1 else "%d %s orders" % [made, name], "" if why == "" else " (then: %s)" % why], true)


## The rally settings of a PRODUCE order from the view's choice: the mothership, the push lane, or the picked spot (the
## mothership while no spot has been picked).
static func rally_settings(view: CommandView) -> Dictionary:
	var kind := str(view.yard["rally"])
	if kind == "point" and view.overlay.rally_set:
		return {"rally": "point", "rx": view.overlay.rally_spot.x, "ry": view.overlay.rally_spot.y}
	if kind == "lane":
		return {"rally": "lane"}
	return {"rally": "mothership"}


## Order one mining drone.
static func _drone(card: CommandCard) -> void:
	var view := card.view
	var why: String = view.world.orders.submit(Order.make(OrderKinds.DRONE, view.team, Rules.ADMIRAL_SEAT, true, {"node": ""}))
	view.overlay.say("Mining drone queued" if why == "" else why, why == "")


## A Base cell.
static func _base(card: CommandCard, id: String) -> void:
	var view := card.view
	var ov := view.overlay
	var panels := view.hud.panels
	match id:
		"research":
			panels.open_board_at("Research")
		"drone":
			_drone(card)
		"deputy":
			DeputyToggle.toggle(view)
		"deputy_preset":
			DeputyToggle.step(view)
		"turret", "torpedo", "waypoint", "ward", "move", "rally":
			# A tool whose research is missing starts no place mode: the notice comes first (the cell is drawn locked).
			var need := view.world.command.torpedo_research_blocker(view.team) if id == "torpedo" else ""
			if need != "":
				ov.say(need, false)
				return
			ov.arm(id)
			if ov.tool != "":
				ov.say(ov.tool_text(), true)
		"repair":
			var need := view.world.command.bay_research_blocker(view.team)
			if need != "":
				ov.say(need, false)
				return
			ov.arm("bay")
			if ov.tool != "":
				ov.say(ov.tool_text(), true)
		"cancel":
			_cancel_newest(card)
		"production":
			view.prod.set_folded(not view.prod.folded)
		"hangar":
			view.hud.router.click("hangar")
		"defenses", "turret_list":
			panels.open_board_at("Build")
		"ms_status":
			panels.open_board_at("Mothership")
		"doctrine":
			# The card exists only with the doctrine variant: without it the button is not shown, and a key or a call says so.
			if DoctrineFeature.current() == null:
				ov.say("Fleet Doctrine is not in this match", false)
			else:
				panels.open_board_at("Mothership", "doctrine_btn")


## Cancel the newest order in the queue (the last one in it); a started one is asked about first, as its row does.
static func _cancel_newest(card: CommandCard) -> void:
	var view := card.view
	var items: Array = (view.world.teams[view.team] as TeamState).production.items
	if items.is_empty():
		view.overlay.say("The queue is empty", false)
		return
	var it: Dictionary = items.back()
	var id := str(it["id"])
	if bool(it["started"]) and view.prod.ask_started(id):
		var prod := (view.world.teams[view.team] as TeamState).production
		view.overlay.say(ProductionPanel.sure_text(prod.percent(it)).replace("|", " "), true)
		return
	var why: String = view.world.orders.submit(Order.make(OrderKinds.CANCEL, view.team, Rules.ADMIRAL_SEAT, true, {}, [], "item", id))
	view.overlay.say("Cancelled the newest order" if why == "" else why, why == "")
