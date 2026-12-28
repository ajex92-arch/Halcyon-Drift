class_name SurrenderPrompt
extends Control
## WHAT THIS IS: the two buttons, Yes and No, that a human player clicks to
## answer their own team's surrender vote (the Surrender feature). They are
## the mouse route for the keys F10 (yes) and Delete (no), and they sit in
## a one-row box under the top bar (and the pilot's strip), above the big
## message in the middle of the screen, which names the vote and the keys.
## The box is drawn above the HUD's big panels (LAYER), so a panel cannot hide
## a vote: with any big panel open (the hangar, the board, the help, the Controls
## page or the held scoreboard) it goes to the top right corner of the screen,
## right of the top bar, as a narrow column (the question, Yes and No side by
## side, the note), and so lies on no panel, no top bar and no pilot strip.
## Under the pause menu and the note box, which stop the match and the vote's
## clock, it is away.
##
## HOW IT WORKS: setup() builds the box (the question, the two buttons and
## a note of what you voted) and keeps the feature. The pieces sit in a
## BoxContainer that turns upright in the corner. The control processes after the
## others (PLACE_PRIORITY), so it places itself after the command view and the
## pilot strip have moved the top bar in the same frame. refresh() shows the
## whole prompt only while the human's own team has a vote open
## (SurrenderFeature.human_vote_open()) and hides it otherwise, including while
## only the enemy team is voting and once the match is over. Every frame (_process) calls refresh(). A
## button press calls SurrenderFeature.cast_vote() and the note at the end of
## the row then reads "You voted yes" or "You voted no" (before an answer a lone
## human reads that their No fails the vote); the vote can be
## changed until it closes. The box takes the mouse, the rest of this control
## lets it through, and the mouse wheel over the box is not passed on.
## The control itself keeps running while the match is paused, so its frame can
## hold the vote keys then (SurrenderFeature.hold_if_blocked(): no tick runs while
## paused); the box and its buttons stay inert while paused (no hover, no press),
## as they always were, unless CLICK_WHILE_PAUSED is set.
##
## WHO USES IT: SurrenderFeature.install() makes one (only when there is a
## window) and puts it on a layer of its own. tests/surrender_check.gd builds
## one by hand, which needs no window.

## Where the box's top edge is (pixels) with no HUD to stand under, or outside the tree.
const TOP_FALLBACK := 150.0
## The gap (pixels) under the top bar, the pilot's strip or the practice line.
const TOP_GAP := 4.0
## With a big panel open: the gap (pixels) from the box to the top and right edges of the screen (DRAFT).
const CORNER_GAP := 8.0
## The gap (pixels) between the pieces of the box in the one-row form (DRAFT).
const ROW_GAP := 8
## The gap (pixels) between the pieces of the box in the corner's column (DRAFT).
const COLUMN_GAP := 4
## The control's process priority: it places the box after the nodes that move the top bar (DRAFT).
const PLACE_PRIORITY := 100
## The screen layer the box goes on: above the HUD's layer (main.gd, 10), so it draws and takes clicks over every panel.
const LAYER := 11
## May a click on Yes or No answer the vote while the match is paused? False: the
## box and its buttons stay inert while paused, as a paused match takes no click.
const CLICK_WHILE_PAUSED := false

## The feature whose vote this answers.
var feature: SurrenderFeature
## The Yes button.
var yes_button: Button
## The No button.
var no_button: Button
## The box that holds the question, the buttons and the vote line.
var panel: PanelContainer
## The question line.
var _question: Label
## The line that says what the human voted.
var _voted: Label
## The box's pieces, side by side or (in the corner) one under the other.
var _row: BoxContainer
## The HUD the box stands under, once found.
var _hud: Hud = null


## Build the box for `f`'s vote. It starts hidden; refresh() shows it.
func setup(f: SurrenderFeature) -> void:
	feature = f
	# Keep running while the match is paused (the frame holds the vote keys then);
	# the box below is set apart from this, so it does not inherit it.
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = PLACE_PRIORITY
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_force_pass_scroll_events = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_to_group("surrender_prompt")
	panel = UiKit.panel(4)
	panel.process_mode = Node.PROCESS_MODE_ALWAYS if CLICK_WHILE_PAUSED else Node.PROCESS_MODE_PAUSABLE
	panel.mouse_force_pass_scroll_events = false
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_END
	panel.offset_left = 0.0
	panel.offset_right = 0.0
	panel.offset_top = TOP_FALLBACK
	panel.offset_bottom = TOP_FALLBACK
	add_child(panel)
	_row = BoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", ROW_GAP)
	panel.add_child(_row)
	_question = UiKit.label("", 15, Palette.ICE)
	_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_row.add_child(_question)
	var answers := UiKit.hbox(ROW_GAP)
	answers.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_child(answers)
	yes_button = UiKit.button("Yes", _on_yes, 26.0)
	no_button = UiKit.button("No", _on_no, 26.0)
	for b: Button in [yes_button, no_button]:
		b.custom_minimum_size.x = 90.0
		b.mouse_force_pass_scroll_events = false
		answers.add_child(b)
	_voted = UiKit.label("", 13, Palette.MIST)
	_voted.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_row.add_child(_voted)
	visible = false


## Every frame, also while the match is paused: show or hide the prompt, keep its
## lines current, and hold the vote keys while a text box or a pause has them.
func _process(_dt: float) -> void:
	refresh()
	feature.hold_if_blocked()


## Show the prompt while the human's own team has a vote open, with the
## question and the human's vote so far; hide it otherwise, and always once the
## match is over (a vote left open when a mothership fell must not stay up under
## the end screen) and while the pause menu holds the match (its card may be
## hidden: How to play over it, Look around) or the note box is up. A replay of
## the human shows no box while it plays: the recording answers.
func refresh() -> void:
	var open := feature != null and feature.human_vote_open() and String(feature.world.phase) != "end" and not feature.world.orders.playing_back()
	if open and is_inside_tree():
		if _hud == null or not is_instance_valid(_hud):
			_hud = get_tree().root.find_child("Hud", true, false) as Hud
		if _hud != null and (_hud._pause_menu_active() or _hud._note_is_open()):
			open = false
	visible = open
	if not open:
		return
	var team := feature.world.human.team
	UiKit.set_text(_question, "Surrender the %s fleet?" % Rules.TEAM_DISPLAY[team])
	var vote := int(feature.human_vote[team])
	var note := "You voted yes" if vote > 0 else ("You voted no" if vote < 0 else "")
	if note == "" and feature.human_seats(team) == 1:
		note = "Your No fails the vote."
	UiKit.set_text(_voted, note)
	# The place: under the top bar and the lines that sit right below it, centred; with a big panel open, a column in the
	# top right corner.
	var top := TOP_FALLBACK
	var corner := false
	if is_inside_tree() and _hud != null and is_instance_valid(_hud):
		top = _hud.top_bar.get_global_rect().end.y
		for under: Control in [_hud.pilot_strip, _hud.get_node_or_null("PracticeStatus") as Control]:
			if under != null and under.visible:
				top = maxf(top, under.get_global_rect().end.y)
		top += TOP_GAP
		corner = _hud._any_panel_open()
	if _row.vertical != corner:
		_row.vertical = corner
		_row.add_theme_constant_override("separation", COLUMN_GAP if corner else ROW_GAP)
	var anchor := 1.0 if corner else 0.5
	if panel.anchor_left != anchor:
		panel.anchor_left = anchor
		panel.anchor_right = anchor
		panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if corner else Control.GROW_DIRECTION_BOTH
	var side := -CORNER_GAP if corner else 0.0
	if corner:
		top = CORNER_GAP
	panel.offset_left = side
	panel.offset_right = side
	panel.offset_top = top
	panel.offset_bottom = top


## The Yes button was pressed.
func _on_yes() -> void:
	_answer(true)


## The No button was pressed.
func _on_no() -> void:
	_answer(false)


## Hand the answer to the feature (for the human's own team) and update the
## lines at once. Does nothing while the match is paused, unless CLICK_WHILE_PAUSED.
func _answer(yes: bool) -> void:
	if feature == null or feature.world == null or feature.world.human == null:
		return
	if is_inside_tree() and get_tree().paused and not CLICK_WHILE_PAUSED:
		return
	feature.cast_vote(feature.world.human.team, yes)
	refresh()
