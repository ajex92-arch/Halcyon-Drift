class_name TeamWheel
extends Control
## WHAT THIS IS: the team wheel, one wheel for the pilots and the Admiral. Tap T (or the mouse's fourth
## button) and a tap answers the order waiting for you ("On my way"), or, with none waiting, sends a "Look
## here" ping where the pointer was. Hold it and the wheel opens under the mouse with eight slices,
## clockwise from the top: Attack here, Defend here, On my way, Can't (refuse), Retreat or regroup, Need
## repair, Need support, Danger. Let go over a slice and it is sent; let go in the middle, or press Esc,
## and nothing is. The two Need slices are unavailable: they are drawn dim and send nothing.
## An Admiral who presses over one of their own pilots sees the Attack and Defend slices reworded
## ("Order pilot N: attack here") and they order that pilot.
##
## HOW IT WORKS: a Control that covers the whole HUD while it is open (so no click goes through it to the
## guns) and is hidden otherwise. key() is the key's whole story, timed in real milliseconds with the
## wing wheel's numbers (HudInput.TAP_MS, TAP_PX and WHEEL_OPEN_MS, so T and X feel alike): a press starts
## the timing and remembers the world point under the pointer (the ping's point is where the key went
## DOWN, never where it is let go), a release within TAP_MS and TAP_PX is a tap, and tick() opens the wheel
## once the key has been down for WHEEL_OPEN_MS. open_at() sets World.wheel_hold, which freezes the pilot's
## aim while the wheel is open, ends a middle drag that is still going, and picks the named pilot
## (pick_pilot). The slices are PingData's; the record each one sends is PingOrders.send_slice(). The
## ring is drawn by RadialMenu, text 14 pixels. The key is T and the mouse's fourth button in the flying
## mode, and the home row of the key map ("home", "team_wheel") for an Admiral who is docked.
##
## WHO USES IT: Hud.setup() makes it; HudInput hands it the key (key()), draws it (tick()) and closes it on
## Esc (cancel()); tests/field_wheel_check.gd.

## The radius (pixels) of the dead zone in the middle.
const DEAD_R := 44.0
## The outer radius (pixels) of the ring.
const RING_R := 160.0
## The radius (pixels) the labels are centred on.
const LABEL_R := 114.0
## The width (pixels) a label's lines are centred in.
const LABEL_W := 112.0
## The wheel stays at least this far (pixels) from every window edge.
const MARGIN := 12.0
## The text size (pixels).
const TEXT_SIZE := 14
## A label line is broken into lines of at most this many letters.
const LINE_CHARS := 14

## The HUD this belongs to.
var hud: Hud
## True while the wheel is open.
var is_open := false
## The middle of the wheel (pixels, in the HUD's own space).
var center := Vector2.ZERO
## The world point under the pointer when the key went down: where the ping points.
var press_aim := Vector2.ZERO
## The pilot of the Admiral's own team the press point picked, or null (the Admiral's offer is reworded for them).
var press_pilot: PilotProfile = null
## When the key went down (real milliseconds), or -1 while it is up.
var _down := -1
## Where the pointer was when the key went down (pixels).
var _down_pos := Vector2.ZERO
## The world point under the pointer when the key went down.
var _down_aim := Vector2.ZERO
## Where open_at() was asked to open (pixels, before the wheel is kept inside the window).
var _opened_at := Vector2.ZERO
## True once the pointer has been HudInput.TAP_PX from that point: until then the wheel gives nothing.
var _left_start := false


## Called by Hud.setup(): remember the HUD; the wheel starts hidden and covers the whole HUD when shown.
func setup(h: Hud) -> void:
	hud = h
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	z_index = 10
	visible = false


## Is `event` the team key now: T or the mouse's fourth button in the flying mode (a pilot, or the Admiral
## flying), the home row of the key map for the Admiral docked?
func is_team_key(event: InputEvent) -> bool:
	if hud == null or hud.world == null or hud.world.human == null:
		return false
	if not (event is InputEventKey or event is InputEventMouseButton):
		return false
	var docked := hud.world.human_role == "admiral" and hud.world.teams[hud.world.human_team].admiral_docked
	if not docked:
		return InputMap.has_action("team_wheel") and event.is_action("team_wheel", true)
	for text: String in KeyMap.effective_keys("home", "team_wheel"):
		var ev := KeyCodes.make_event(text)
		if ev != null and ev.is_match(event, true):
			return true
	return false


## The team key went down or up (HudInput.handle() asks this first). Pressed, with the team wheel allowed
## (Hud.team_ready) and no other wheel in use, it starts the timing; released within TAP_MS with the pointer
## moved under TAP_PX it is a tap, otherwise the wheel (drawn from WHEEL_OPEN_MS after the press) gives the slice
## under the pointer. Returns true when the event was used.
func key(event: InputEvent) -> bool:
	if not is_team_key(event):
		return false
	if event is InputEventKey and (event as InputEventKey).echo:
		return _down >= 0
	if event.is_pressed():
		if _down >= 0:
			return true
		if hud.world.phase != "play" or hud._note_is_open() or not hud.team_ready() or _other_wheel_in_use():
			return false
		_down = Time.get_ticks_msec()
		_down_pos = hud.get_viewport().get_mouse_position()
		_down_aim = hud.wing_aim()
		hud.get_viewport().set_input_as_handled()
		return true
	if _down < 0:
		return false
	var held := Time.get_ticks_msec() - _down
	var moved := hud.get_viewport().get_mouse_position().distance_to(_down_pos)
	_down = -1
	if held < HudInput.TAP_MS and moved < HudInput.TAP_PX:
		close()
		tap(_down_aim)
	elif is_open:
		close_and_apply()
	hud.get_viewport().set_input_as_handled()
	return true


## Is the fleet wheel, the wing wheel or the order key's own hold in use (so the team wheel stays shut)?
func _other_wheel_in_use() -> bool:
	return hud.wing_wheel.is_open or hud.order_wheel.is_open or hud.router.wheel_held()


## Once a frame (HudInput.wing_tick): open the wheel when the key has been down for WHEEL_OPEN_MS.
func tick() -> void:
	if _down < 0 or is_open or Time.get_ticks_msec() - _down < HudInput.WHEEL_OPEN_MS:
		return
	if hud.team_ready() and not _other_wheel_in_use():
		open_at(_down_pos, _down_aim)
	else:
		_down = -1


## Is the key down (its press seen, its release not yet)?
func holding() -> bool:
	return _down >= 0


## Open the wheel under `at` (pixels) with `aim` as the pointer's world point at the press. The ring is kept
## MARGIN pixels inside the window. The aim is frozen while it is open (World.wheel_hold), and an
## Admiral's press over one of their own pilots picks that pilot.
func open_at(at: Vector2, aim: Vector2) -> void:
	var vp := hud.get_viewport_rect().size
	var lo := RING_R + MARGIN
	center = Vector2(clampf(at.x, lo, maxf(lo, vp.x - lo)), clampf(at.y, lo, maxf(lo, vp.y - lo)))
	_opened_at = at
	_left_start = false
	press_aim = aim
	press_pilot = pick_pilot(aim)
	is_open = true
	visible = true
	hud.world.wheel_hold = true
	# A middle drag that is still going would never see its release (the wheel takes it): it ends now.
	if hud.world.camera != null:
		hud.world.camera.end_drag()
	queue_redraw()


## Close the wheel without sending anything.
func close() -> void:
	if not is_open:
		return
	is_open = false
	visible = false
	press_pilot = null
	hud.world.wheel_hold = false


## Close the wheel and forget that the key is down (Esc, or the wheel can no longer be used).
func cancel() -> void:
	_down = -1
	close()


## The slice under the pointer and send it (nothing in the dead zone, outside the ring or on a dim slice), then close.
func close_and_apply() -> void:
	if not is_open:
		return
	var i := hovered()
	var pilot := press_pilot
	var aim := press_aim
	close()
	_send(i, aim, pilot)


## The slice under the mouse, or -1 for the dead zone and the outside, and while the pointer has not left the point
## the wheel was opened at.
func hovered() -> int:
	var p := get_local_mouse_position()
	if not _left_start and p.distance_to(_opened_at) < HudInput.TAP_PX:
		return -1
	return slice_at(p)


## The slice at point `p` (pixels, the HUD's space), or -1.
func slice_at(p: Vector2) -> int:
	return RadialMenu.slice_at(p - center, PingData.SLICES.size(), DEAD_R, RING_R)


## Send slice `i` for the press at `aim` (and the picked `pilot`, or null). A dim slice, or -1, sends nothing.
## A refusal is shown at once as a danger pop-up. Returns the refusal text or "".
func _send(i: int, aim: Vector2, pilot: PilotProfile) -> String:
	if i < 0 or PingData.slice_dim(i):
		return ""
	var why := PingOrders.send_slice(hud.world, i, aim, pilot.slot if pilot != null else -1)
	if why != "":
		hud.toast(why, true)
	return why


## The tap of the key: answer the order waiting for the human's seat, or send a "Look here" ping at `aim`. A
## refusal is shown at once as a danger pop-up. Returns the refusal text or "".
func tap(aim: Vector2) -> String:
	var why := PingOrders.send_tap(hud.world, aim)
	if why != "":
		hud.toast(why, true)
	return why


## The nearest live pilot ship of the Admiral's own team within AdmiralOrdersFeature.PICK_RADIUS (world units) of
## world point `point`, as its profile, or null. Only for the Admiral. A bought ship's crew (not a pilot) and the
## Admiral's own profile are left out; the other team's pilots are never picked.
func pick_pilot(point: Vector2) -> PilotProfile:
	var w := hud.world
	if w.human == null or w.human_role != "admiral":
		return null
	var best: PilotProfile = null
	var best_d := 0.0
	for p: PilotProfile in w.profiles:
		if p.team != w.human.team or p.is_crew or p == w.human or p.slot >= Rules.PILOTS_PER_TEAM:
			continue
		var s := p.ship
		if s == null or not is_instance_valid(s) or not s.alive:
			continue
		var d := s.global_position.distance_to(point)
		if d <= AdmiralOrdersFeature.PICK_RADIUS and (best == null or d < best_d):
			best = p
			best_d = d
	return best


## The eight labels as the wheel shows them now (the Attack and Defend words are reworded over a picked pilot).
func slice_labels() -> Array:
	var n := PingData.pilot_number(press_pilot) if press_pilot != null else 0
	var out: Array = []
	for i in PingData.SLICES.size():
		out.append(PingData.slice_label(i, n))
	return out


## A click on the wheel (the wheel is open and covers the HUD): the team key's own events (the mouse's
## fourth button) go to HudInput, because the release is what closes the wheel; a middle click marks the
## enemy under the pointer and the wheel stays open; a left click on a slice sends it.
func _gui_input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventMouseButton):
		return
	if is_team_key(event):
		hud.router.handle(event)
		accept_event()
		return
	var mb := event as InputEventMouseButton
	if hud.router.wheel_target(mb):
		accept_event()
		return
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	accept_event()
	click_at(mb.position)


## A left click at point `p` (the HUD's space) while the wheel is open: a live slice is sent and the wheel closes
## (the key may still be down: that hold is over); a click on a dim slice or elsewhere is swallowed.
func click_at(p: Vector2) -> void:
	var i := slice_at(p)
	if i < 0 or PingData.slice_dim(i):
		return
	var pilot := press_pilot
	var aim := press_aim
	_down = -1
	close()
	_send(i, aim, pilot)


## Every frame while open: close it when the team wheel can no longer be used, else redraw (the slice under the
## mouse follows the mouse).
func _process(_dt: float) -> void:
	if not is_open:
		return
	if not hud.team_ready():
		cancel()
		return
	if get_local_mouse_position().distance_to(_opened_at) >= HudInput.TAP_PX:
		_left_start = true
	queue_redraw()


## The text lines of slice `i`: its label broken into lines, and "unavailable" under a dim one.
func _lines(i: int, label: String) -> Array:
	var lines: Array = []
	var line := ""
	for word: String in label.split(" "):
		if line != "" and line.length() + 1 + word.length() > LINE_CHARS:
			lines.append(line)
			line = word
		else:
			line = word if line == "" else line + " " + word
	lines.append(line)
	if PingData.slice_dim(i):
		lines.append("unavailable")
	return lines


## Draw the ring and its labels.
func _draw() -> void:
	if not is_open:
		return
	var labels: Array = []
	var dim: Array = []
	var words := slice_labels()
	for i in PingData.SLICES.size():
		labels.append(_lines(i, str(words[i])))
		dim.append(PingData.slice_dim(i))
	RadialMenu.draw_ring(self, center, labels, DEAD_R, RING_R, hovered(), dim, UiKit.accent(), ThemeDB.fallback_font, TEXT_SIZE, LABEL_R, LABEL_W)
