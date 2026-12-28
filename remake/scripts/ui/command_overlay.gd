class_name CommandOverlay
extends Node2D
## WHAT THIS IS: the human Admiral's map layer: the selection of squadrons and of the mothership (click, box,
## double-click, Shift), the smart right-click, the verbs of the command card (Move, Hold, Stop) and the map
## tools (repair bay, ward, waypoint, move the mothership, rally, turret, torpedo turret). DESIGN.md A15 and the
## RT4 design (5.1 selection, 5.3 right-click orders).
##
## HOW IT WORKS: the Admiral board or the command card "arms" a tool (arm). The next left click on the map (or on
## the minimap) sends it as an order to the order queue (world.orders): a refusal the game knows at once comes
## back at once, and the game checks the rest and carries the order out at the start of the next tick, reporting
## back via Events.admiral_result. A right click or Esc "disarms" it.
## Tools: "bay", "ward", "waypoint", "move" (the mothership), "rally" (the spot where new fleet ships gather: it
## sends no order, the card and the production panel read the spot from here), "turret" and "torpedo" (a click on
## a resource node), "verb_move" (the next click sends the selected squadrons there) and the goal verbs "verb_defend", "verb_escort",
## "verb_push", "verb_merge" and "verb_goal" (the next click sends that order, see RtsSquadOrders.verb_at).
## Selection (RtsSelect holds the rules): with no tool armed a left click ACTS ON RELEASE (the press only notes
## where it began), a drag of more than 6 screen pixels draws a box, Shift (or the sticky `add_mode`) adds and
## toggles, a double-click takes every squadron of that hull on screen and Ctrl+double-click on the whole map.
## The state is `sel_squads` (ids of squad records of our team) and `sel_base` (our mothership); every change
## sends `selection_changed`. Selection by clicking works while the Admiral is docked (or the board is open
## over a flying Admiral), never while their own ship is flying: there a click fires the guns.
## Orders: every order is `world.orders.submit(Order.make(kind, team, ADMIRAL_SEAT, true, ...))`. The smart
## right-click (smart_order_at; with Shift the order is added to the squadron's list, with Ctrl put first) sends Move for a click on open ground, Attack for a click on an enemy unit the
## team sees (the enemy mothership too), Escort for a friendly ship and Defend for a structure of ours; our mothership says
## "Retreat: unavailable" and sends nothing. The answer of the last click is in `result_text`
## (the card prints it) and arrives by `result_changed`.
## This node lives under World (not under the HUD), so it draws in world positions and gets the clicks the
## HUD's buttons didn't take, before the ship's guns do. For everyone it also draws the team's waypoint
## (CommandOverlayDraw does all the drawing).
##
## WHO USES IT: Hud makes it from scenes/ui/command_overlay.tscn (hud.overlay). AdmiralBoard arms tools and uses
## can_command(); Minimap calls apply_at() and order_at(); HudInput and HudBanner use tool, disarm() and hint();
## CommandView, CommandCard, SelectionPanel and TopStrip read and change the selection and send the verbs;
## tests/ui_tour.gd arms "bay"; tests/rts_tour.gd drives the selection.

## The selection changed (a squadron added, removed, narrowed to, cleared).
signal selection_changed
## The selection shrank by itself (a selected squadron docked or died), not by the player's doing: `was` is what it held.
## Sent before selection_changed.
signal selection_shrunk(was: Array[int])
## The answer line (result_text) changed.
signal result_changed

## The instruction shown while each tool is armed (on the banner and next
## to the mouse).
const TOOL_TEXT := {
	"bay": "Click where the repair bay should anchor",
	"ward": "Click a spot your team can see to place a ward",
	"waypoint": "Click to set the waypoint",
	"move": "Click a spot in a lane to move the mothership",
	"rally": "Click where new ships should gather",
	"turret": "Click a resource node to build a turret there",
	"torpedo": "Pick your inner or inhibitor site to build a torpedo turret",
	"verb_move": "Click where the selected squadrons should move",
	"verb_defend": "Click a point or one of your units or structures for the squadrons to defend",
	"verb_escort": "Click a friendly ship for the squadrons to escort",
	"verb_push": "Click inside a lane for the squadrons to push it",
	"verb_merge": "Click the squadron the selected ones should merge into",
	"verb_goal": "Click a ship to escort, a lane to push or a spot to defend",
}
## The verb a right-click on each kind of target would be when its order comes with a later stage (none now: an enemy sends
## Attack, a friendly ship Escort, a structure of ours Defend and our mothership Retreat).
const LATER_VERBS := {}

## The game world (set by setup()).
var world: World
## The team these tools command: the human Admiral's team (World.human_team).
var team := Rules.HALCYON
## The armed tool's name (see TOOL_TEXT), or "" when none is armed.
var tool := ""
## The ids of the squad records of our team that are selected (RtsSelect says which can be).
var sel_squads: Array[int] = []
## Is our mothership selected?
var sel_base := false
## The id of the ore node whose drone box is open, "" for none. A left click on an ore field sets it (_release()); tidy(),
## the command view and the box (DroneBox) clear it.
var drone_node := ""
## The id of the ship item of the build list that is picked: orders go to it as its first order (pick_build()). "" for none.
## Never set together with a map selection.
var build_pick := ""
## The picked item itself: it names its squad record once it has started, and still does after it has left the list.
var _pick_item: Dictionary = {}
## True after the picked item was cancelled: the card keeps its Orders page until the player's next click or key.
var page_held := false
## The mark of a picked row's first order as last drawn (OrderLines.first_line; the drawing writes it, a test reads it).
var first_shown := {}
## The sticky Add toggle: every click and box adds to the selection (the Shift route for the mouse only).
var add_mode := false
## The mode the next order of the squadron cells carries: "replace" (the plain order), or "append" and "front" after the Then
## and First cells (the left-only routes of Shift and Ctrl on the right-click). One order uses it and puts it back to "replace".
var next_mode := "replace"
## The squadron under the pointer now (-1 for none): it gets a dashed ring.
var hover_squad := -1
## The answer of the last order click, in words, and whether it was a success.
var result_text := ""
var result_ok := true  # false: a refusal (shown with the danger triangle)
## The spot the Admiral picked with the "rally" tool, in whole world units, and
## whether one has been picked.
var rally_spot := Vector2i.ZERO
var rally_set := false  # true once a spot was picked
## The command view's yard settings (set by CommandView.setup()): a spot clicked with the rally tool switches them to it.
var yard: Dictionary = {}
## Where a box-select drag started (world position), or Vector2.INF
## ("infinity", meaning no box is being drawn).
var _drag_from := Vector2.INF
## Where the box-select drag is now (world position).
var _drag_to := Vector2.ZERO
## Where the left button went down on the screen (the window's pixels), or Vector2.INF when it is not down.
var _press_screen := Vector2.INF
## Where the left button went down in the world.
var _press_world := Vector2.ZERO
## True once a double-click took its selection (the release that follows does nothing).
var _dc_done := false
## The font for labels drawn on the map (Godot's built-in default font).
var _font: Font
## RT6 C1: the far-zoom icon layer (made by setup()).
var icons: IconLayer = null
## The small upgrade marks on the viewer's ships at close zoom (made by setup(); see MarksLayer).
var marks: MarksLayer = null


## Remember the world, and draw above most of the game (z_index 20: a
## higher z_index draws on top).
func setup(w: World) -> void:
	world = w
	team = w.human_team
	z_index = 20
	_font = ThemeDB.fallback_font
	# The overlay keeps taking clicks and drawing while the match is held paused (the command pause), so the Admiral can still
	# select and give orders.
	process_mode = Node.PROCESS_MODE_ALWAYS
	# RT6 C1: the far-zoom icon layer, under this node (see IconLayer): it draws nothing until the view is wider than the icon line.
	icons = IconLayer.new()
	icons.name = "IconLayer"
	add_child(icons)
	icons.setup(w, self)
	# The upgrade marks on ships, one layer beside it (it holds nothing while the icons are on).
	marks = MarksLayer.new()
	marks.name = "MarksLayer"
	add_child(marks)
	marks.setup(w, self)


## Is the human playing as the Admiral?
func is_admiral() -> bool:
	return world != null and world.human_role == "admiral"


## The Admiral commands from anywhere, even while flying their own ship
## (only moving the mothership needs them docked: AdmiralCommand checks).
func can_command() -> bool:
	return is_admiral() and world.phase == "play"


## May a map click select now: the Admiral docked, or in mode 3 (the command view or the board open while flying; a
## flying Admiral's left click otherwise fires the guns).
func select_allowed() -> bool:
	return can_command() and (world.teams[team].admiral_docked or world.mode3())


## Arm tool `t`, so the next map click uses it. The verb "verb_move" needs a selection (or a picked build row) first.
func arm(t: String) -> void:
	if not can_command():
		return
	if t.begins_with("verb_") and sel_squads.is_empty() and build_pick == "":
		say("Select squadrons first", false)
		return
	tool = t


## Cancel the armed tool and any box-select drag.
func disarm() -> void:
	tool = ""
	_drag_from = Vector2.INF
	_press_screen = Vector2.INF


## The banner text while a tool is armed ("" when none is).
func hint() -> String:
	if tool == "":
		return ""
	return "%s.  Right-click or Esc to cancel." % tool_text()


## The instruction for the armed tool: its line in TOOL_TEXT, or (for the
## orders that feature modules add, see CommandOrders) the order's hint,
## else "Click the map".
func tool_text() -> String:
	if build_pick != "" and tool == "verb_defend":
		return "Click what the ships you picked should defend"  # the long line is cut off under the card
	if build_pick != "" and TOOL_TEXT.has(tool):
		# A picked build row has no selected squadrons: the orders are for the ships that were picked.
		return str(TOOL_TEXT[tool]).replace("selected squadrons", "ships you picked").replace("the squadrons", "the ships you picked")
	if TOOL_TEXT.has(tool):
		return TOOL_TEXT[tool]
	var h := CommandOrders.hint(world, tool)
	return h if h != "" else "Click the map"


## The verb word the cursor carries for the armed tool ("Move" for the Move verb), or "" for the map tools.
func verb_label() -> String:
	return str(RtsSquadOrders.VERB_LABELS.get(tool, ""))


## Why the armed tool can't go at world point `p` (AdmiralCommand's
## reason), or "" when it can. The mothership also refuses the jungle.
func blocker_at(p: Vector2) -> String:
	var cmd := world.command
	match tool:
		"bay":
			return cmd.bay_blocker(team, p)
		"ward":
			return cmd.ward_blocker(team, p)
		"move":
			var b := cmd.move_blocker(team)
			if b == "" and not world.map.in_open_lane(p):
				b = "Too big for the jungle: pick a lane or the base"
			return b
		"verb_move", "verb_defend", "verb_escort", "verb_push", "verb_merge", "verb_goal":
			if sel_squads.is_empty() and build_pick == "":
				return "Select squadrons first"
			if not Rect2(0.0, 0.0, MapLayout.W, MapLayout.H).has_point(p):
				return "Outside the map"
		"turret", "torpedo":
			var n := node_at(p, tool == "torpedo")
			if n == null:
				return "Click a resource node" if tool == "turret" else "Pick your inner or inhibitor site"
			return cmd.turret_blocker(team, n.node_id, "torp" if tool == "torpedo" else "pd")
		_:
			# An order that a feature module added (CommandOrders).
			if world.command.orders.has(tool):
				return CommandOrders.blocker(world, tool, team, p)
	return ""


## The resource node nearest to world point `p` within the pick radius (14 screen pixels and the node's own size),
## or null. With `torpedo_only` only a node of a kind that takes a torpedo turret (TurretData.TORP_SITE_KINDS) counts.
func node_at(p: Vector2, torpedo_only: bool) -> ResourceNode:
	var px := 1.0 / maxf(0.0001, world.camera.zoom.x)
	var best: ResourceNode = null
	var best_d := INF
	for n: ResourceNode in world.nodes:
		if torpedo_only and n.node_kind not in TurretData.TORP_SITE_KINDS:
			continue
		var d := n.global_position.distance_to(p)
		if d <= RtsSelect.PICK_PX * px + 60.0 and d < best_d:
			best_d = d
			best = n
	return best


## With a turret tool and the pointer on the minimap the world preview is not drawn: the minimap lights the site itself.
func preview_hidden() -> bool:
	return (tool == "turret" or tool == "torpedo") and get_viewport().gui_get_hovered_control() is Minimap


## Carry out the armed tool at world point `p` (a map click or a minimap
## click). AdmiralCommand returns "" when the order worked: then the tool
## is used up. On a refusal the tool stays armed so the Admiral can try
## another spot. `site` is the resource node a minimap click already chose for a turret tool (Minimap.site_at()).
func apply_at(p: Vector2, site: ResourceNode = null) -> void:
	if not can_command():
		disarm()
		return
	var cmd := world.command
	var msg := ""
	# Each tool becomes an order record for the order queue (OrderQueue.submit): a
	# refusal that the game can know at once comes back as `msg` now, the rest when the
	# order is carried out on the next tick. The click's point is rounded to whole units.
	var at := Order.point(p)
	match tool:
		"bay":
			msg = world.orders.submit(Order.make(OrderKinds.BAY, team, Rules.ADMIRAL_SEAT, true, {}, [], "point", at))
		"ward":
			msg = world.orders.submit(Order.make(OrderKinds.WARD, team, Rules.ADMIRAL_SEAT, true, {}, [], "point", at))
		"waypoint":
			# A human admiral's click: it declares a siege near the enemy
			# mothership, and it counts as a human's waypoint (by_human).
			msg = world.orders.submit(Order.make(OrderKinds.WAYPOINT, team, Rules.ADMIRAL_SEAT, true, {"siege": 1}, [], "point", at))
		"move":
			msg = world.orders.submit(Order.make(OrderKinds.MOTHERSHIP_MOVE, team, Rules.ADMIRAL_SEAT, true, {}, [], "point", at))
		"rally":
			# Not an order: the production panel and the card use the spot when they buy ships.
			rally_spot = at
			rally_set = true
			yard["rally"] = "point"
		"turret", "torpedo":
			var n := site if site != null else node_at(p, tool == "torpedo")
			if n == null:
				msg = blocker_at(p)
			else:
				msg = world.orders.submit(Order.make(OrderKinds.TURRET, team, Rules.ADMIRAL_SEAT, true, {"ttype": "torp" if tool == "torpedo" else "pd"}, [], "node", n.node_id))
				say("%s: %s" % ["Torpedo turret" if tool == "torpedo" else "Turret", msg if msg != "" else "ordered at " + Rules.display_label(n.node_name)], msg == "")
		"verb_move":
			msg = RtsSquadOrders.send(self, OrderKinds.MOVE, "point", at, sel_squads, "Move")
		"verb_defend", "verb_escort", "verb_push", "verb_merge", "verb_goal":
			msg = RtsSquadOrders.verb_at(self, tool, p)
		_:
			# An order that a feature module added (CommandOrders).
			if cmd.orders.has(tool):
				msg = CommandOrders.run(world, tool, team, p)
	if msg == "":
		tool = ""


## A right click at world point `p` on the minimap (RT6 B1): it cancels an armed map tool (or the armed Move verb), as it always
## did; with none armed it gives the selected squadrons a Move to `p`, through the same call and order queue as the armed verb's
## left click (apply_at) and the main view's right click, so the match log carries it. Move only, never Attack, even when
## an attack verb is armed (that verb is put away and the click is a Move). With nothing selected it sends nothing and says
## "Select squadrons first". With the setting "Minimap orders" off (Minimap.orders_on) it sends nothing and says so. The
## camera stays put (the minimap moves it only for a left click). `mode` is click_mode() of the click: the map's Shift and Ctrl.
func order_at(p: Vector2, mode: String = "replace") -> void:
	if tool != "":
		var attack := tool.begins_with("verb_attack") or tool.begins_with("attack")
		disarm()
		if not attack:
			return
	if not can_command():
		return
	if not Minimap.orders_on:
		say("Minimap orders are off (pause menu)", false)
		return
	# With nobody to take the order nothing is sent, so no mode may stay behind for the next one.
	if mode != "replace" and (not sel_squads.is_empty() or build_pick != ""):
		next_mode = mode
	RtsSquadOrders.send(self, OrderKinds.MOVE, "point", Order.point(p), sel_squads, "Move")


# --- the selection -----------------------------------------------------------------------------

## Replace the selection with squadrons `ids` and the mothership `base`, or (with `add`) add them to it.
func set_selection(ids: Array[int], base: bool, add: bool = false) -> void:
	drop_pick()
	var before := _signature()
	if add:
		for id in ids:
			if not sel_squads.has(id):
				sel_squads.append(id)
		sel_base = sel_base or base
	else:
		sel_squads = ids.duplicate()
		sel_base = base
	_changed(before)


## Toggle one squadron in or out of the selection (Shift+click).
func toggle_squad(id: int) -> void:
	drop_pick()
	var before := _signature()
	if sel_squads.has(id):
		sel_squads.erase(id)
	else:
		sel_squads.append(id)
	_changed(before)


## Toggle the mothership in or out of the selection (Shift+click on it).
func toggle_base() -> void:
	drop_pick()
	var before := _signature()
	sel_base = not sel_base
	_changed(before)


## Take squadron `id` out of the selection (a tag's x, Shift+click on a tag).
func remove_squad(id: int) -> void:
	var before := _signature()
	sel_squads.erase(id)
	_changed(before)


## Pick the ship item `id` of the build list: orders now go to it (RtsSquadOrders.send()), and the map selection is dropped.
func pick_build(id: String) -> void:
	var before := _signature()
	sel_squads.clear()
	sel_base = false
	add_mode = false
	build_pick = id
	page_held = false
	_pick_item = (world.teams[team] as TeamState).production.find(id)
	# Merge needs ships that exist.
	if tool == "verb_merge":
		disarm()
	_changed(before)


## End the pick of a build row. The map selection is not touched (with no pick this does nothing at all).
func drop_pick() -> void:
	if build_pick == "":
		return
	var before := _signature()
	build_pick = ""
	if tool.begins_with("verb_") and sel_squads.is_empty():
		disarm()
	_changed(before)


## Empty the selection (a click on empty map, Esc's last step). The sticky Add switches off with it.
func clear_selection() -> void:
	drop_pick()
	var before := _signature()
	sel_squads.clear()
	sel_base = false
	_changed(before)


## Select every squadron we have (the M key and the strip's fleet count).
func select_all_squadrons() -> void:
	var ids: Array[int] = []
	for rec: Squad in RtsSelect.our_squads(world, team):
		ids.append(rec.id)
	set_selection(ids, false)


## The selected squad records that can still be selected (a squadron with no ship left drops out of the selection).
func selected_records() -> Array[Squad]:
	tidy()
	var out: Array[Squad] = []
	for id in sel_squads:
		var rec: Squad = world.squads.get(id)
		if rec != null:
			out.append(rec)
	return out


## Drop the squadrons that no longer exist or have no ship alive from the selection, and close the drone box once
## something is selected, a tool is armed or a map click may not select.
func tidy() -> void:
	if drone_node != "" and (not sel_squads.is_empty() or sel_base or build_pick != "" or tool != "" or not select_allowed()):
		drone_node = ""
	# A picked build row ends when its item leaves the list (launched or cancelled).
	if world != null and build_pick != "" and (world.teams[team] as TeamState).production.find(build_pick).is_empty():
		_end_pick()
	if world == null or sel_squads.is_empty():
		return
	var live := RtsSelect.live_ids(world, team, sel_squads)
	if live.size() != sel_squads.size():
		var before := _signature()
		var was := sel_squads
		sel_squads = live
		selection_shrunk.emit(was)
		_changed(before)


## The picked item has left the list. Launched: its squadron becomes the map selection, so the next click or key goes to
## it. Cancelled: nothing is selected, and the card keeps its Orders page (page_held), so the next key buys nothing.
func _end_pick() -> void:
	var born: Array[int] = [int(_pick_item.get("squad", 0))]
	var live := RtsSelect.live_ids(world, team, born)
	var before := _signature()
	build_pick = ""
	sel_squads = live
	page_held = live.is_empty()
	if live.is_empty() and tool.begins_with("verb_"):
		disarm()
	_changed(before)


## The selection as one text, to tell whether it changed.
func _signature() -> String:
	return "%s/%s/%s" % [str(sel_squads), str(sel_base), build_pick]


## Send selection_changed when the selection differs from `before`; the Add toggle goes off when it empties.
func _changed(before: String) -> void:
	if sel_squads.is_empty() and not sel_base:
		add_mode = false
	if _signature() != before:
		selection_changed.emit()


# --- orders to the selection -----------------------------------------------------------------------

## Say `text` on the card's result line (`ok` false for a refusal).
func say(text: String, ok: bool = true) -> void:
	result_text = Rules.display_label(text)
	result_ok = ok
	result_changed.emit()


# --- the mouse ---------------------------------------------------------------------------------------

## Mouse clicks on the map that no button took (only for the Admiral): left click uses the armed tool, else selects
## (on release; a drag is a box); right click cancels the tool, else gives the smart order to the selection.
## Each click we use is marked "handled" so the ship's guns don't fire.
func _unhandled_input(event: InputEvent) -> void:
	if world == null or not is_admiral():
		return
	if event is InputEventMouseButton:
		# A launch in this very frame counts first: the click then goes to the new squadron.
		tidy()
		var mb := event as InputEventMouseButton
		var p := get_global_mouse_position()
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed and tool != "":
				apply_at(p)
				get_viewport().set_input_as_handled()
			elif mb.pressed and select_allowed():
				_press(mb, p)
				get_viewport().set_input_as_handled()
			elif not mb.pressed and _press_screen != Vector2.INF:
				_release(mb, p)
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			if tool != "":
				disarm()
				get_viewport().set_input_as_handled()
			elif select_allowed() and (not sel_squads.is_empty() or build_pick != "" or world.mode3()):
				# In mode 3 the click is swallowed even with nothing selected, so it never fires the special.
				if not sel_squads.is_empty() or build_pick != "":
					_right_click_order(mb, p)
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _press_screen != Vector2.INF and not _dc_done:
		var mm := event as InputEventMouseMotion
		if _drag_from == Vector2.INF and mm.position.distance_to(_press_screen) > RtsSelect.BOX_PX:
			_drag_from = _press_world
		if _drag_from != Vector2.INF:
			_drag_to = get_global_mouse_position()


## The right click with squadrons selected: Shift+right-click on the numbered dot of a waiting order takes that order off the list
## of every selected squadron that has it; otherwise the smart order, plain (replace), with Shift added to the end of the list (append) and with Ctrl put first (front).
func _right_click_order(mb: InputEventMouseButton, p: Vector2) -> void:
	if mb.shift_pressed:
		var dot := OrderLines.dot_at(self, p, RtsSquadOrders.view_px(world))
		if not dot.is_empty():
			RtsSquadOrders.remove_at_dot(self, int(dot[0]), int(dot[1]))
			return
	RtsSquadOrders.smart_order_at(self, p, click_mode(mb))


## The list mode a right click's keys ask for, on the map and on the minimap: Shift adds to the end ("append"), Ctrl puts
## first ("front"), neither replaces.
static func click_mode(mb: InputEventMouseButton) -> String:
	return "append" if mb.shift_pressed else ("front" if mb.ctrl_pressed else "replace")


## The left button went down on the map: note where (the click acts on release); a double-click acts now.
func _press(mb: InputEventMouseButton, p: Vector2) -> void:
	_press_screen = mb.position
	_press_world = p
	_drag_from = Vector2.INF
	_dc_done = false
	if not mb.double_click:
		return
	var px := 1.0 / maxf(0.0001, world.camera.zoom.x)
	var id := RtsSelect.squad_at(world, team, p, px)
	if id < 0:
		return
	var rec: Squad = world.squads[id]
	var area := Rect2() if mb.ctrl_pressed else RtsSelect.view_rect(world)
	set_selection(RtsSelect.same_hull(world, team, rec.hull_id, area), false, mb.shift_pressed or add_mode)
	_dc_done = true


## The ore node a click at world point `p` opens the drone box for, "" for none: the nearest node with rocks within its
## own size, or within the pick reach and 60 units more when that is wider. A turret site has no rocks.
func drone_field_at(p: Vector2) -> String:
	var px := 1.0 / maxf(0.0001, world.camera.zoom.x)
	var best := ""
	var best_d := maxf(MapLayout.NODE_RADIUS, RtsSelect.PICK_PX * px + 60.0)
	for n: ResourceNode in world.nodes:
		if n.ore.size() == 0:
			continue
		var d := n.global_position.distance_to(p)
		if d <= best_d:
			best_d = d
			best = n.node_id
	return best


## The left button came up: a box takes what is inside it, a click takes what is under it (or clears). A plain click that
## takes nothing on an ore field opens the drone box, except over the board and in a playback.
func _release(mb: InputEventMouseButton, p: Vector2) -> void:
	var was_box := _drag_from != Vector2.INF
	var done := _dc_done
	_press_screen = Vector2.INF
	_drag_from = Vector2.INF
	_dc_done = false
	drone_node = ""
	if done:
		return
	var adding := mb.shift_pressed or add_mode
	if was_box:
		var r := Rect2(_press_world, Vector2.ZERO).expand(p)
		var got := RtsSelect.in_box(world, team, r)
		set_selection(got["squads"], bool(got["base"]), adding)
		return
	var px := 1.0 / maxf(0.0001, world.camera.zoom.x)
	var hit := RtsSelect.pick(world, team, p, px)
	match str(hit["kind"]):
		"squad":
			var id := int(hit["id"])
			if mb.shift_pressed:
				toggle_squad(id)
			elif add_mode:
				set_selection([id], false, true)
			elif not sel_squads.has(id):
				set_selection([id], false)
		"base":
			if mb.shift_pressed:
				toggle_base()
			elif add_mode:
				set_selection([], true, true)
			else:
				set_selection([], true)
		_:
			if not adding:
				clear_selection()
				if not world.board_open and not world.orders.replaying and not world.orders.replaying_ai:
					drone_node = drone_field_at(p)


## Every frame: ask Godot to redraw us (queue_redraw makes it call _draw), and find the squadron under the pointer
## (it gets a dashed ring) and drop dead squadrons from the selection.
func _process(_dt: float) -> void:
	if world == null:
		return
	hover_squad = -1
	if is_admiral() and tool == "" and select_allowed():
		hover_squad = RtsSelect.squad_at(world, team, get_global_mouse_position(), 1.0 / maxf(0.0001, world.camera.zoom.x))
	tidy()
	queue_redraw()


## Draw the waypoint, the Admiral's marks and the armed tool's preview.
## The real code is in CommandOverlayDraw.draw().
func _draw() -> void:
	CommandOverlayDraw.draw(self)
