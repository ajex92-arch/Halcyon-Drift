class_name CardButton
extends PanelContainer
## WHAT THIS IS: a clickable card: a title, an optional wrapped
## description, and a footer line (price / status / reason). Unlike a plain
## Button, it grows to fit its text.
##
## HOW IT WORKS: _init() builds the three labels (plus an empty `extra`
## column that callers may fill). A left click (the button goes down on the
## card and comes up inside it) sends `pressed`, unless the card is disabled,
## hidden or about to be freed. _restyle() draws the border: in the interface's highlight
## colour (`accent`) when selected or when the mouse is over an enabled card,
## otherwise the plain line colour; a selected card also gets a dark fill. A disabled card's title,
## description and border are drawn see-through (its `dim` amount); its footer stays solid, in grey.
##
## WHO USES IT: Hangar (ship, module, gear and slot cards) and AdmiralBoard
## (facility and research cards) make them with CardButton.new(...) and
## call set_state() and set_lines() as things change. (The start screen
## used to be listed here too, but it uses plain buttons.)

## Sent when the card is clicked with the left mouse button (and is not
## disabled).
signal pressed

## The title line (15 px text).
var title: Label
## The wrapped description under the title (hidden when empty).
var sub: Label
## The footer line, in the interface's highlight colour unless the caller
## colours it (hidden when empty).
var foot: Label
## An empty column under the footer where callers can add more lines.
var extra: VBoxContainer
## A disabled card ignores clicks and is drawn see-through.
var disabled := false
## A selected card has an accent border and a dark fill.
var selected := false
## The border colour for selected / hovered cards: the interface's highlight
## colour (UiKit.accent()) when the card is made.
var accent := UiKit.accent()
## True while the mouse is over the card.
var _hover := false
## How solid a disabled card's title, description and border are (0..1; 1 = fully solid).
var _dim := 0.45
## True while the footer is grey because the card is disabled (it had the highlight colour before).
var _greyed := false
## True from the left button going down on the enabled card until it comes up
## again, or until the card is disabled or hidden.
var _down := false


## Build the card with its texts (an empty `sub_text` or `foot_text` hides
## that line) and at least `min_w` pixels wide, 40 tall. Cards never take
## keyboard focus, so the game's keys keep working after a click.
func _init(title_text: String = "", sub_text: String = "", foot_text: String = "", min_w: float = 0.0) -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_NONE
	custom_minimum_size = Vector2(min_w, 40.0)
	# Step 1: the labels, top to bottom.
	var v := UiKit.vbox(2)
	add_child(v)
	title = UiKit.label(title_text, 15, Palette.ICE)
	sub = UiKit.label(sub_text, 12, Palette.MIST, true)
	foot = UiKit.label(foot_text, 12, accent)
	v.add_child(title)
	v.add_child(sub)
	v.add_child(foot)
	extra = UiKit.vbox(2)
	v.add_child(extra)
	sub.visible = sub_text != ""
	foot.visible = foot_text != ""
	# Step 2: hovering changes the border.
	mouse_entered.connect(func() -> void:
		_hover = true
		_restyle())
	mouse_exited.connect(func() -> void:
		_hover = false
		_restyle())
	# A card hidden between the press and the release gets no click.
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_down = false)
	_restyle()


## Set whether the card is disabled and selected, and how solid (`dim`,
## 0..1) its greyed parts are while disabled. Restyles only when something changed.
func set_state(is_disabled: bool, is_selected: bool, dim: float = 0.45) -> void:
	if is_disabled:
		_down = false
	if is_disabled == disabled and is_selected == selected and dim == _dim:
		return
	disabled = is_disabled
	selected = is_selected
	_dim = dim
	_restyle()


## Change the three texts (an empty sub or footer is hidden).
func set_lines(title_text: String, sub_text: String, foot_text: String) -> void:
	UiKit.set_text(title, title_text)
	UiKit.set_text(sub, sub_text)
	UiKit.set_text(foot, foot_text)
	sub.visible = sub_text != ""
	foot.visible = foot_text != ""


## Mouse input on the card: a click is a left-button press with its release
## inside the card. We always take both (so the game doesn't also get them),
## but only send `pressed` when the card is enabled and stays.
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		accept_event()
		if mb.pressed:
			_down = not disabled
		elif _down:
			_down = false
			if not disabled and Rect2(Vector2.ZERO, size).has_point(mb.position) and not _leaving():
				pressed.emit()


## Is this card, or anything above it, about to be freed (its list rebuilt
## between the press and the release)?
func _leaving() -> bool:
	var node: Node = self
	while node != null:
		if node.is_queued_for_deletion():
			return true
		node = node.get_parent()
	return false


## Redraw the card's look from its state (see HOW IT WORKS).
func _restyle() -> void:
	var border := Palette.LINE
	if selected or (_hover and not disabled):
		border = accent
	var bg := Palette.INK if selected else Palette.with_alpha(Palette.PANEL, 0.0)
	# A disabled card is greyed, but its footer (the price, the time, what is missing) stays as solid as a note.
	var solid := _dim if disabled else 1.0
	for part: Control in [title, sub, extra]:
		part.modulate.a = solid
	add_theme_stylebox_override("panel", UiKit.box(bg, Palette.with_alpha(border, border.a * solid), 7))
	# A greyed footer is never in the highlight colour; it gets that colour back with the card.
	var colour := foot.get_theme_color("font_color")
	if disabled and colour == accent:
		foot.add_theme_color_override("font_color", Palette.MIST)
		_greyed = true
	elif not disabled and _greyed:
		if colour == Palette.MIST:
			foot.add_theme_color_override("font_color", accent)
		_greyed = false
