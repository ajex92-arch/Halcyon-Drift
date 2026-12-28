class_name DroneBox
extends PanelContainer
## WHAT THIS IS: the small box beside an ore field the Admiral has clicked in the command view: the field's name and X/Y,
## how many of our mining drones are sent there, staying there, free or sent elsewhere, buttons that send 1, 2, 3, 4 or all of them
## there, a button that releases the ones sent there or staying there, short warnings about the field, and that drones
## without an order stay.
##
## HOW IT WORKS: CommandOverlay.drone_node names the field, "" for none; the box shows while it names one, fills itself
## every frame and stands beside the field's edge, at its right, else at its left, else where it fits: inside the window
## and clear of the minimap, the seat bar, the command card and the production panel. Its top edge and width stay put, so
## no button moves when a warning comes or goes. It closes when the field leaves the map on screen and on any left or
## right press outside it, and does not take that press, so it still does its own job; the second press of a double-click
## inside it does nothing. Each drone sent is one
## DRONE_SEND order through world.orders.submit (a release is the same order with no node). A drone's field is counted as
## it will be once the orders still waiting are carried out (target_ahead), so a second press in the command pause does
## not send the same drone again. It shows only what the screen may show of the field (ResourceNode.screen_numbers).
##
## WHO USES IT: CommandView (makes it in setup()).

## The pixels between a field's edge and the box.
const GAP_X := 12.0
## The pixels between the box and the window's edge or a piece of the screen it keeps clear of.
const EDGE := 8.0
## The box's width (pixels): room for every line, so that no button moves when a line changes.
const WIDTH := 300.0
## The height (pixels) a place for the box is measured with, its tallest: its top then does not move with its warnings.
const TALL := 280.0
## How far (pixels) above a field's middle the box's top edge stands.
const RISE := 80.0

## The command view the box belongs to (its card and production panel, and the HUD's minimap and seat bar).
var _view: CommandView
## The running match.
var world: World
## The Admiral's map tools: its drone_node is the field the box is for.
var overlay: CommandOverlay
## The field's name and figure.
var _title: Label
## The counts of our drones: sent here, free, sent to other fields.
var _counts: Label
## Why nothing can be sent, the warnings about the field and the line that free drones stay, one a line.
var _lines: Label
## The buttons that send 1, 2, 3, 4 and all drones, in that order.
var _sends: Array[Button] = []
## The button that releases the drones sent here.
var _release: Button


## Make the box's parts. CommandView.setup() calls this once, after adding the box.
func setup(view: CommandView) -> void:
	_view = view
	world = view.world
	overlay = view.overlay
	name = "DroneBox"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.x = WIDTH
	add_theme_stylebox_override("panel", UiKit.box(Palette.with_alpha(Palette.PANEL, 0.95), Palette.LINE, 6))
	var col := UiKit.vbox(4)
	add_child(col)
	_title = UiKit.label("", 13, Palette.ICE)
	_counts = UiKit.label("", 11, Palette.MIST)
	_lines = UiKit.label("", 11, Palette.ICE)
	_lines.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lines.custom_minimum_size.x = WIDTH - 16.0  # the box's width less its margins, so that a long line wraps at once
	var row := UiKit.hbox(4)
	for part: Control in [_title, _counts, row]:
		col.add_child(part)
	row.add_child(UiKit.label("Send here:", 11, Palette.ICE))
	for i in 4:
		_sends.append(_add_button(row, "Send%d" % (i + 1), str(i + 1), _press.bind(i + 1)))
	_sends.append(_add_button(row, "SendAll", "All (0)", _press.bind(-1)))
	_release = _add_button(col, "Release", "Release 0", _press.bind(0))
	col.add_child(_lines)


## A small button named `button_name` with `text`, added to `to`, that calls `on_press`.
func _add_button(to: Control, button_name: String, text: String, on_press: Callable) -> Button:
	var b := UiKit.button(text, on_press, 24.0)
	b.name = button_name
	b.custom_minimum_size.x = 28.0
	b.add_theme_font_size_override("font_size", 11)
	to.add_child(b)
	return b


## Any left or right press outside the box closes it. The press is not marked as used. In the box, the second press of a
## double-click is used up and works no button (the first may have been the click that opened the box).
func _input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if overlay == null or mb == null or not mb.pressed or (mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT):
		return
	if not is_visible_in_tree() or not (get_global_transform_with_canvas() * Rect2(Vector2.ZERO, size)).has_point(mb.position):
		overlay.drone_node = ""
	elif mb.double_click:
		get_viewport().set_input_as_handled()


## Every frame: close once the field is off the map on screen, else fill the box and put it beside the field.
func _process(_dt: float) -> void:
	if overlay == null:
		return
	var field := world.node_by_id(overlay.drone_node)
	if field != null and not RtsSelect.view_rect(world).grow(MapLayout.NODE_RADIUS).has_point(field.global_position):
		overlay.drone_node = ""
		field = null
	visible = field != null
	if field != null:
		_fill(field)
		_place(field)


## Write what the box says about `field` now.
func _fill(field: ResourceNode) -> void:
	var nums := field.screen_numbers()
	var title := Rules.display_label(field.node_name)
	if nums.is_empty():
		title += "  not in sight"
	elif field.shows_figure(world.viewer_team):
		title += "  %d/%d" % [int(nums["drones"]), ResourceNode.drones_supported(float(nums["refill"]), float(nums["draw"]))]
	_title.text = title
	var share := _share_out(field)
	var here: int = share["here"].size()
	var pool: int = share["pool"].size()
	var stay: int = share["stay"].size()
	var back := here + stay
	_counts.text = "Sent here %d · Staying %d · Free %d · Other fields %d" % [here, stay, share["free"] - stay, share["other"]]
	for i in 4:
		_sends[i].disabled = pool < i + 1
	_sends[4].text = "All (%d)" % pool
	_sends[4].disabled = pool == 0
	_release.text = "Release %d" % back
	_release.disabled = back == 0
	var lines := _warnings(field, not nums.is_empty())
	if pool == 0:
		lines.insert(0, "No mining drones" if here == 0 else ("Your drone is already sent here" if here == 1 else "Every drone is already sent here"))
	lines.append(MiningDrone.STAY_WORDS)
	_lines.text = "\n".join(lines)


## The warnings about `field`. `seen` says whether the screen may show the field's numbers: without it nothing is said of
## its ore. "A drone waits here" (or "Drones wait here") is said of drones waiting there (MiningDrone.waits()).
func _warnings(field: ResourceNode, seen: bool) -> PackedStringArray:
	var team := overlay.team
	var out := PackedStringArray()
	if field.owner_team() == Rules.enemy_of(team) and (FogOff.is_on() or world.vision.is_explored(team, field.global_position)):
		out.append("Enemy turrets here")
	if MapLayout.is_team_kind(field.node_kind) and field.side != team:
		out.append("The enemy's own field")
	var no_rock := field.best_rock(field.global_position) < 0
	if seen and (no_rock or field.total_ore() < 80.0):
		out.append("Running dry")
	var waiting := world.mining_drones.filter(func(d: MiningDrone) -> bool: return d.team == team and d.node_id == field.node_id and d.waits()).size()
	if seen and no_rock and waiting > 0:
		out.append("A drone waits here" if waiting == 1 else "Drones wait here")
	var lost := (world.teams[team] as TeamState).drone_danger(field.node_id, world.time)
	if lost > 0:
		out.append("Drones lost here: %d" % lost)
	return out


## Put the box beside `field` on the screen (see _spot).
func _place(field: ResourceNode) -> void:
	reset_size()
	position = _spot(get_viewport().get_canvas_transform() * field.global_position, MapLayout.NODE_RADIUS * world.camera.zoom.x)


## The box's top left corner for a field whose middle is at `at` on the screen and whose edge is `edge` pixels out from it:
## right of the edge, else left of it, else the free place nearest the right-hand one, one off the field before one on it.
## A free place is under the strip, in the window and clear of the minimap, the seat bar, the card and the production panel.
func _spot(at: Vector2, edge: float) -> Vector2:
	var box := Vector2(size.x, TALL)
	var low := Vector2(EDGE, CommandView.STRIP_H + EDGE)
	var high := (get_viewport_rect().size - box - Vector2(EDGE, EDGE)).max(low)
	var taken: Array[Rect2] = []
	for c: Control in [_view.hud.minimap, _view.hud.seat_bar, _view.card, _view.prod]:
		if c.is_visible_in_tree():
			taken.append(c.get_global_rect().grow(EDGE))
	var free := func(p: Vector2) -> bool: return p == p.clamp(low, high) and not taken.any(func(t: Rect2) -> bool: return t.intersects(Rect2(p, box)))
	var right := Vector2(at.x + edge + GAP_X, clampf(at.y - RISE, low.y, high.y))
	for p: Vector2 in [right, Vector2(at.x - edge - GAP_X - size.x, right.y)]:
		if free.call(p):
			return p
	var xs: Array = [right.x, low.x, high.x]
	var ys: Array = [right.y, low.y, high.y]
	for t: Rect2 in taken:
		xs.append_array([t.position.x - box.x, t.end.x])
		ys.append_array([t.position.y - box.y, t.end.y])
	var best := right.clamp(low, high)
	var best_score := INF
	for x: float in xs:
		for y: float in ys:
			var p := Vector2(x, y).clamp(low, high)
			var on_field := at.clamp(p, p + box).distance_to(at) < edge
			var score := p.distance_to(right) + (10000.0 if on_field else 0.0)
			if score < best_score and free.call(p):
				best = p
				best_score = score
	return best


## The node `drone` will be ordered to ("" for none) once the orders still waiting are carried out: its own now, then each
## DRONE_SEND of our team for it that has not run yet, in order.
func target_ahead(drone: MiningDrone) -> String:
	var at := drone.assign
	for o: Dictionary in world.orders.queue:
		if str(o["kind"]) == OrderKinds.DRONE_SEND and int(o["team"]) == overlay.team and int(o["target"]) == drone.uid and int(o["apply_tick"]) > world.tick_count:
			at = str(o["settings"]["node"])
	return at


## Is a release of `drone` waiting to be carried out?
func _release_ahead(drone: MiningDrone) -> bool:
	return world.orders.queue.any(func(o: Dictionary) -> bool: return str(o["kind"]) == OrderKinds.DRONE_SEND and int(o["team"]) == overlay.team and int(o["target"]) == drone.uid and int(o["apply_tick"]) > world.tick_count and str(o["settings"]["node"]) == "")


## Our drones as `field` sees them: "here" those sent to it; "stay" those without an order that stay at it (Release frees
## both); "free" how many have no order and "other" how many are sent to other fields; "pool" those two kinds in the order
## they would be sent here: free ones not at the field, free ones already there, then the ones sent elsewhere, and in each
## a hold at most half full first, then the nearer, then the lower id.
func _share_out(field: ResourceNode) -> Dictionary:
	var here: Array = []
	var stay: Array = []
	var groups := [[], [], []]
	for d: MiningDrone in world.mining_drones:
		if d.team != overlay.team or not d.alive:
			continue
		var at := target_ahead(d)
		if at == field.node_id:
			here.append(d)
		elif at != "":
			groups[2].append(d)
		else:
			groups[1 if d.node_id == field.node_id else 0].append(d)
			if d.keeps(field.node_id) and not _release_ahead(d):
				stay.append(d)
	var rank := func(d: MiningDrone) -> Array: return [int(d.cargo > d.capacity * 0.5), d.global_position.distance_squared_to(field.global_position), d.uid]
	var pool: Array = []
	for g: Array in groups:
		g.sort_custom(func(a: MiningDrone, b: MiningDrone) -> bool: return rank.call(a) < rank.call(b))
		pool.append_array(g)
	return {"here": here, "stay": stay, "free": groups[0].size() + groups[1].size(), "other": groups[2].size(), "pool": pool}


## A button was pressed: send `count` drones here (all that can be sent when below 0), or, when 0, release those sent here
## and those without an order that stay here (each picks a field anew);
## say how many orders were accepted (a refusal shows on its own line) and close the box. Nothing is done in a playback.
func _press(count: int) -> void:
	var field := world.node_by_id(overlay.drone_node)
	if field == null or world.orders.replaying or world.orders.replaying_ai:
		return
	var share := _share_out(field)
	var who: Array = share["here"] + share["stay"] if count == 0 else share["pool"]
	var accepted := 0
	for d: MiningDrone in who.slice(0, count if count > 0 else who.size()):
		var order := Order.make(OrderKinds.DRONE_SEND, overlay.team, Rules.ADMIRAL_SEAT, true, {"node": "" if count == 0 else field.node_id}, [], "unit", d.uid)
		accepted += 1 if world.orders.submit(order) == "" else 0
	var said := "1 drone sent here" if accepted == 1 else "%d drones sent here" % accepted
	if count == 0:
		said = "1 released: it finishes this trip, then chooses its own field" if accepted == 1 else "%d released: they finish this trip, then choose their own field" % accepted
	overlay.say(said, accepted > 0)
	overlay.drone_node = ""
