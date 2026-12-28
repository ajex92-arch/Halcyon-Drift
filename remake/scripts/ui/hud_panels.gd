class_name HudPanels
extends RefCounted
## WHAT THIS IS: the part of the HUD that opens and closes the big panels
## that cover the screen: the hangar, the Admiral board, the scoreboard, the
## help pages, the Controls page and the pause menu. Only one of them is open at a time.
##
## HOW IT WORKS: each panel is made from its scene file the first time it
## is needed, and after that it is only shown or hidden. Opening a panel
## hides the others (close_others). Where a panel sits: its side margins
## are fixed (the hangar 70 pixels in from the side edges, the board 24, the
## help and the Controls page 110), except that in a practice range the hangar's left edge moves right
## to stay a gap clear of the practice panel's column (left_for(), which relayout() keeps up to date; the
## board, the help and the Controls page cover the column instead: covers_column()),
## and its top and bottom come from HudLayout, so a panel starts
## under the top bar and the "me" panel and stops above the bottom strip of
## the HUD instead of sitting on it: above the ship readout while the pilot
## is flying, otherwise above the key line and the gear slots (relayout()
## moves them when those change). The other pieces of the HUD that a panel
## would cover are hidden while it is open (HudLayout).
## The hangar, the Admiral board, the
## help and the Controls page lay out their cards, paragraphs and rows for their own width. That width
## is the window's width less the panel's side margins (UiKit.panel_width()), never
## the panel's current size: a panel is at least as wide as its cards, so a
## size measured from the panel itself could never get smaller again after
## the window shrank. When the window is resized and a panel's width changes
## by more than 20 pixels (or, for the hangar, when its left edge moved), the panel rebuilds its current tab.
## The pause menu is the one panel that is not stretched over the window: it
## is a card in the middle of the room the other pieces leave free
## (relayout() hands it that room). The pause it holds outlasts the card: while
## How to play is open over the menu the menu is hidden but the game stays
## paused, and when the help closes panel_closed() shows the menu again, unless
## the player pressed Look around: then the card stays hidden and the look-around goes on.
##
## WHO USES IT: Hud makes one (hud.panels) and forwards _open_hangar(),
## _toggle_board(), _show_scoreboard(), _toggle_help(), _toggle_controls(),
## _toggle_pause_menu(), _close_others() and _any_panel_open() here. The panels themselves are kept on the Hud
## (hud.hangar, hud.board, hud.scoreboard, hud.help, hud.controls, hud.pause_menu), because HudInput,
## HudBanner and tests/ui_tour.gd read them there. HudLayout calls
## relayout().

## The hangar panel's scene (scenes/ui/hangar.tscn).
const HANGAR_SCENE := preload("res://scenes/ui/hangar.tscn")
## The Admiral board's scene.
const BOARD_SCENE := preload("res://scenes/ui/admiral_board.tscn")
## The scoreboard's scene.
const SCORE_SCENE := preload("res://scenes/ui/scoreboard.tscn")
## The help pages' scene.
const HELP_SCENE := preload("res://scenes/ui/help_panel.tscn")
## The command pause (RT4): true while P, or the strip's pause button, holds the match with no pause menu. The command view stays alive
## (selection, card, panel, map clicks, the camera); orders given wait in the queue and run on the first tick after the pause ends.
var command_paused := false
## The Controls page's scene (scenes/ui/controls_page.tscn).
const CONTROLS_SCENE := preload("res://scenes/ui/controls_page.tscn")
## The pause menu's scene.
const PAUSE_SCENE := preload("res://scenes/ui/pause_menu.tscn")

## How far (pixels) each panel keeps in from the left and right edges of
## the window: the hangar's.
const HANGAR_SIDE := 70.0
## The Admiral board's side margin (see HANGAR_SIDE).
const BOARD_SIDE := 24.0
## The help's side margin (see HANGAR_SIDE).
const HELP_SIDE := 110.0
## The Controls page's side margin (see HANGAR_SIDE).
const CONTROLS_SIDE := 110.0

## The HUD this part belongs to (we add the panels to it and store them
## in its hangar / board / scoreboard / help variables).
var hud: Hud
## The hangar's width (pixels) when its cards were last laid out.
var _hangar_w := 0.0
## The Admiral board's width (pixels) when its cards were last laid out.
var _board_w := 0.0
## The help's width (pixels) when its paragraphs were last laid out.
var _help_w := 0.0
## The Controls page's width (pixels) when its rows were last laid out.
var _controls_w := 0.0


## Remember which HUD we belong to, and hear when the window is resized.
func _init(owner: Hud) -> void:
	hud = owner
	hud.resized.connect(on_window_resized)



## Stretch panel `c` over the window, `side` pixels in from the left and
## right edges. Its top and bottom edges are where HudLayout says.
func panel_rect(c: Control, side: float) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.offset_left = side
	c.offset_right = -side
	c.offset_top = hud.layout.panel_top(side)
	c.offset_bottom = -hud.layout.panel_bottom(true)


## Put the panels' top and bottom edges where HudLayout says (they move when
## the top bar or the "me" panel changes height), centre the scoreboard in
## the room that is left and tell it how tall it may be. Does nothing for a
## panel that is already right.
func relayout() -> void:
	var bottom := hud.layout.panel_bottom(true)
	var hangar_left := left_for(HANGAR_SIDE)
	for pair: Array in [[hud.hangar, HANGAR_SIDE], [hud.board, BOARD_SIDE], [hud.help, HELP_SIDE], [hud.controls, CONTROLS_SIDE]]:
		var c: Control = pair[0]
		var left: float = pair[1]
		if c != null and c == hud.hangar:
			left = hangar_left
		var top := hud.layout.panel_top(left)
		if c != null and (absf(c.offset_top - top) > 0.5 or absf(c.offset_bottom + bottom) > 0.5):
			c.offset_top = top
			c.offset_bottom = -bottom
	if hud.hangar != null and absf(hud.hangar.offset_left - hangar_left) > 0.5:
		hud.hangar.offset_left = hangar_left
	refit(true)
	# The pause menu's card is centred in the room under the top bar (and the "me"
	# panel, if the card reaches over it) and above the bottom strip.
	if hud.pause_menu != null:
		var card_left := (hud.get_viewport_rect().size.x - hud.pause_menu.card_width()) * 0.5
		hud.pause_menu.set_room(hud.layout.panel_top(card_left), bottom)
	if hud.scoreboard != null:
		# It is centred on the window (its left edge is where that puts it),
		# and the free room is lower than the middle of the window by half the
		# difference of the two gaps.
		var vp := hud.get_viewport_rect().size
		var top := hud.layout.panel_top((vp.x - hud.scoreboard.get_combined_minimum_size().x) * 0.5)
		var room_bottom := hud.layout.panel_bottom(false)
		var shift := (top - room_bottom) * 0.5
		if absf(hud.scoreboard.offset_top - shift) > 0.5:
			hud.scoreboard.offset_top = shift
			hud.scoreboard.offset_bottom = shift
		hud.scoreboard.max_height = vp.y - top - room_bottom


## The window was resized: when a panel's width changed by more than 20
## pixels, rebuild its current tab or page, so the cards fit the new width.
## (Connected to the HUD's own `resized`, which fires on every window size
## change; a panel's own `resized` does not fire when it cannot shrink.)
func on_window_resized() -> void:
	refit(false)


## Rebuild each panel whose width (UiKit.panel_width) moved by more than 20 pixels from the width its cards were last laid out for.
## `only_visible` limits it to the panels that show: relayout() asks that, so a hangar whose left edge moved beside the column
## has its cards laid out again at once, while the window resize asks them all.
func refit(only_visible: bool) -> void:
	if hud.hangar != null and (hud.hangar.visible or not only_visible) and absf(UiKit.panel_width(hud.hangar) - _hangar_w) > 20.0:
		_hangar_w = UiKit.panel_width(hud.hangar)
		hud.hangar._set_tab(hud.hangar.tab)
	if hud.board != null and (hud.board.visible or not only_visible) and absf(UiKit.panel_width(hud.board) - _board_w) > 20.0:
		_board_w = UiKit.panel_width(hud.board)
		hud.board._set_tab(hud.board.tab)
	if hud.help != null and (hud.help.visible or not only_visible) and absf(UiKit.panel_width(hud.help) - _help_w) > 20.0:
		_help_w = UiKit.panel_width(hud.help)
		hud.help.rebuild()
	if hud.controls != null and (hud.controls.visible or not only_visible) and absf(UiKit.panel_width(hud.controls) - _controls_w) > 20.0:
		_controls_w = UiKit.panel_width(hud.controls)
		hud.controls.rebuild()


## Is the hangar open (the practice panel's column stays on screen beside it)?
func beside_open() -> bool:
	return hud.hangar != null and hud.hangar.visible


## Does a panel that hides the practice panel's column show: the Admiral board, the help, the scoreboard, the Controls page or the
## pause menu (the hangar and the death card do not: the column stays beside them)?
func covers_column() -> bool:
	for c: Control in [hud.board, hud.help, hud.controls, hud.scoreboard, hud.pause_menu]:
		if c != null and c.visible:
			return true
	return false


## Where the hangar's left edge is, in pixels from the window's left: `side` (its own margin, HANGAR_SIDE) or, while it shows
## beside the practice panel's column, a gap right of the column's right edge when that is further right. A hidden hangar is at
## `side`, and so is every hangar of a normal match (no practice panel).
func left_for(side: float) -> float:
	if hud.hangar == null or not hud.hangar.visible:
		return side
	return maxf(side, PracticePanel.column_right(hud) + HudLayout.GAP)


## Show the hangar (making it first if needed) and hide the other panels.
## Does nothing when there is no human pilot profile (a spectator).
func open_hangar() -> void:
	var world := hud.world
	if world.human == null:
		return
	# Step 0: a hangar going from hidden to shown tells the practice panel (a hand open lasts for one opening).
	var was_shown := hud.hangar != null and hud.hangar.visible
	# Step 1: first time only: make the hangar, 70 pixels in from the sides.
	if hud.hangar == null:
		hud.hangar = HANGAR_SCENE.instantiate()
		hud.add_child(hud.hangar)
		panel_rect(hud.hangar, HANGAR_SIDE)
		_hangar_w = UiKit.panel_width(hud.hangar)
		hud.hangar.setup(world, world.human)
		hud.hangar.closed.connect(func() -> void: hud.hangar.visible = false)
	# Step 2: show it alone, to the right of the practice panel's column when there is one.
	if not was_shown:
		var practice := hud.get_node_or_null("PracticePanel") as PracticePanel
		if practice != null:
			practice.beside_opened()
	hud.hangar.visible = true
	# It refreshes four times a second while shown: what it shows the moment it opens must not be from last time.
	if not was_shown:
		hud.hangar._refresh()
	close_others(hud.hangar)
	# The ship readout and the panel's foot follow the HUD's 0.1 s beat: right after a launch they are still the docked ones.
	if not was_shown:
		hud._refresh()


## Show the Admiral board if hidden, or hide it if showing (making it first
## if needed). Opening it cancels any armed map tool and hides the others.
## Arming a map tool on the board hides the board, so you can click the map.
func toggle_board() -> void:
	# Step 1: first time only: make the board (24 pixels in from the sides),
	# hidden. on_window_resized() rebuilds its tab when the window's width
	# changes by > 20.
	if hud.board == null:
		hud.board = BOARD_SCENE.instantiate()
		hud.add_child(hud.board)
		panel_rect(hud.board, BOARD_SIDE)
		_board_w = UiKit.panel_width(hud.board)
		hud.board.setup(hud.world, hud.overlay)
		hud.board.closed.connect(func() -> void: hud.board.visible = false)
		hud.board.tool_armed.connect(func(_t: String) -> void: hud.board.visible = false)
		hud.board.visibility_changed.connect(func() -> void: hud.world.board_open = hud.board.visible)
		hud.board.visible = false
	# Step 2: flip it.
	hud.board.visible = not hud.board.visible
	if hud.board.visible:
		hud.overlay.disarm()
		close_others(hud.board)
	else:
		hud.layout.apply()


## Tab for an Admiral who is flying: open the command view (mode 3) if both it and the board are closed, else close
## whichever is open (the board through toggle_board(), the view by its World flag), so one Tab always leaves mode 3.
func toggle_view() -> void:
	var w := hud.world
	if not w.mode3():
		w.view_open = true
		return
	if hud.board != null and hud.board.visible:
		toggle_board()
	w.view_open = false


## Open the Admiral board on tab `tab` ("Research", "Build", "Mothership", "Fleet" or "Pilots"), making it first if needed
## (the command card sends the player here for the facts it has no cell for). A board that is open already just
## changes tab. With `card` (a key of the board's cards) the tab's list is scrolled to that card.
func open_board_at(tab: String, card: String = "") -> void:
	if hud.board == null or not hud.board.visible:
		toggle_board()
	hud.board._set_tab(tab)
	if card != "":
		hud.board.show_card(card)


## Show (`on` = true) or hide the scoreboard, making it first if needed.
## It sits in the middle of the room the panels have (see relayout()), sized
## to its contents, but never taller than that room (a taller table scrolls
## inside it). Pilots see it only while they hold Tab, so this doesn't close
## other panels.
func show_scoreboard(on: bool) -> void:
	if hud.scoreboard == null:
		hud.scoreboard = SCORE_SCENE.instantiate()
		hud.add_child(hud.scoreboard)
		hud.scoreboard.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		hud.scoreboard.grow_horizontal = Control.GROW_DIRECTION_BOTH
		hud.scoreboard.grow_vertical = Control.GROW_DIRECTION_BOTH
		relayout()
		hud.scoreboard.setup(hud.world)
	hud.scoreboard.visible = on
	hud.layout.apply()


## Show the help pages if hidden, or hide them if showing (making them
## first if needed, 110 pixels in from the sides). Opening them hides the
## other panels.
func toggle_help() -> void:
	if hud.help == null:
		# The panel gets its margins BEFORE it joins the HUD: its first page
		# is laid out in _ready(), for the width the margins leave.
		hud.help = HELP_SCENE.instantiate()
		panel_rect(hud.help, HELP_SIDE)
		hud.add_child(hud.help)
		_help_w = UiKit.panel_width(hud.help)
		hud.help.closed.connect(func() -> void:
			hud.help.visible = false
			panel_closed())
		hud.help.change_keys.connect(toggle_controls)
		hud.help.visible = false
	hud.help.visible = not hud.help.visible
	if hud.help.visible:
		close_others(hud.help)
	else:
		hud.layout.apply()
		panel_closed()


## The plain pause: P (and the strip's pause button) holds the match WITHOUT the pause menu, in every screen state (flying,
## the command view, a panel such as the research board open); the second press resumes. When the clock strip is
## showing it reads PAUSED with Resume. Orders given meanwhile are queued by the order queue and run on the first tick
## after resume (the map draws them as dotted lines "on resume"). The one exception: while the pause menu (opened by Esc or
## its Menu button) holds the game, P ends that pause (toggle_pause_menu), so P never opens the menu. The mouse buttons are
## read again on resume, as the pause menu does, because a button let go while paused never reached the World.
func toggle_command_pause() -> void:
	var view := hud.command_view
	if hud._pause_menu_active():
		toggle_pause_menu()
		return
	if command_paused:
		end_command_pause()
		return
	command_paused = true
	hud.get_tree().paused = true
	if view != null:
		view.strip.paused = true
		view.refresh()


## End the command pause (a no-op when it is not on): the match runs again, the strip reads its clock.
func end_command_pause() -> void:
	if not command_paused:
		return
	command_paused = false
	hud.get_tree().paused = false
	var w := hud.world
	if w != null:
		# Not in mode 3: a button still held when the pause or note closes fires nothing there (the view works the mouse).
		w.mouse_fire = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not CoastController.holding(w)
		w.mouse_special = Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) and not CoastController.holding(w)
	if hud.command_view != null:
		hud.command_view.strip.paused = false
		hud.command_view.refresh()


## Open the pause menu (making it first if needed): the game pauses and the
## other panels close. If the menu is holding the game paused already (its card
## showing, or hidden behind the help pages), end the pause instead.
func toggle_pause_menu() -> void:
	# Step 0: the pause menu takes the pause over from the command pause (its own resume gives the match back).
	if command_paused:
		command_paused = false
		if hud.command_view != null:
			hud.command_view.strip.paused = false
	# Step 1: first time only: make the menu, hidden, on top of the HUD.
	if hud.pause_menu == null:
		hud.pause_menu = PAUSE_SCENE.instantiate()
		hud.add_child(hud.pause_menu)
		hud.pause_menu.setup(hud)
	# Step 2: flip it.
	if hud.pause_menu.active:
		hud.pause_menu.resume()
	else:
		hud.pause_menu.open()


## A panel was just closed. When the pause menu is still holding the game paused
## and nothing else is open, the menu comes back: it is the screen the pause
## belongs to (How to play, opened from the menu, returns to it). Not while the player
## is looking around with the card hidden (Look around): then the screen comes back as it was.
func panel_closed() -> void:
	if hud.pause_menu != null and hud.pause_menu.active and not hud.pause_menu.looking and not any_open():
		hud.pause_menu.show_card()


## Show the Controls page if hidden, or hide it if showing (making it first
## if needed, 110 pixels in from the sides). Opening it hides the other
## panels, the help pages too: the help's Keys page opens it.
func toggle_controls() -> void:
	if hud.controls == null:
		# Like the help, the page gets its margins before it joins the HUD.
		hud.controls = CONTROLS_SCENE.instantiate()
		panel_rect(hud.controls, CONTROLS_SIDE)
		hud.add_child(hud.controls)
		_controls_w = UiKit.panel_width(hud.controls)
		hud.controls.closed.connect(func() -> void:
			hud.controls.visible = false
			panel_closed())
		hud.controls.visible = false
	hud.controls.visible = not hud.controls.visible
	if hud.controls.visible:
		close_others(hud.controls)
	else:
		hud.layout.apply()
		panel_closed()


## Hide every big panel except `keep` (pass null to hide them all). Panels
## that were never made are skipped. Then the rest of the HUD makes room
## for whatever is left open (HudLayout), and the pause menu comes back if
## it was waiting behind a panel that closed (panel_closed()).
func close_others(keep: Control) -> void:
	for c: Control in [hud.hangar, hud.board, hud.help, hud.controls, hud.scoreboard, hud.pause_menu]:
		if c != null and c != keep:
			c.visible = false
	hud.layout.apply()
	panel_closed()


## Is any big panel showing right now? (HudToast moves its pop-up out of
## the way when one is.)
func any_open() -> bool:
	for c: Control in [hud.hangar, hud.board, hud.help, hud.controls, hud.scoreboard, hud.pause_menu]:
		if c != null and c.visible:
			return true
	return false
