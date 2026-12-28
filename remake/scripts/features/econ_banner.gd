class_name EconBanner
extends CanvasLayer
## WHAT THIS IS: a small gold text banner under the score panel that the
## economy features of the fork economy_comebacks use to tell the player
## something about the match: the morale meters. It is only for looking at; it
## changes nothing in the game.
##
## HOW IT WORKS: a feature calls EconBanner.set_line(world, "name", "text").
## The first call makes one banner under the World (a "CanvasLayer" is a
## flat layer of screen items drawn on top of the game). Each named line
## stays until the same name is set again, with "" to remove it. The lines
## are shown one under the other (the catch-up line first) in one wrapping
## label on a dark plate. Every frame lay_out() gives the plate its own row
## under the HUD's score panel, cut to the text lines that fit above the
## centre message; it hides while a big panel or the end screen is open. When
## the game runs with no window (--headless, as in every test match) no
## banner is made at all and set_line() does nothing, so such runs cost
## nothing.
##
## WHO USES IT: MoraleFeature (the morale meter). The catch-up pay puts no line here.

## Pixels between the plate and what is above or beside it.
const GAP := 4.0
## The text size (pixels).
const TEXT_SIZE := 17

## The lines to show: line name -> text. Insertion order is the order on
## screen.
var lines := {}
## The plate with the label that shows all the lines.
var _box: PanelContainer = null
## The HUD whose score panel the plate sits under, once found.
var _hud: Hud = null


## Set (or, with "", remove) the line called `key` on the banner of match
## `world`. Does nothing when there is no window.
static func set_line(world: World, key: String, text: String) -> void:
	# Step 1: no window, no banner.
	if DisplayServer.get_name() == "headless":
		return
	# Step 2: find the match's banner, or make it the first time.
	var b := world.get_node_or_null("EconBanner") as EconBanner
	if b == null:
		if text == "":
			return
		b = EconBanner.new()
		b.name = "EconBanner"
		world.add_child(b)
	b._put(key, text)


## The banner's picture holding `text`: the dark see-through plate of the kill feed's own lines, with one label that wraps.
static func build(text: String) -> PanelContainer:
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_stylebox_override("panel", UiKit.box(Color(Palette.VOID, HudFeed.OWN_PLATE_ALPHA), Palette.MIST, HudFeed.OWN_PAD))
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", TEXT_SIZE)
	# The same gold for both teams, like the bounty rings: it is the colour of the
	# comeback bounty, not the interface's highlight colour.
	label.add_theme_color_override("font_color", Palette.AMBER)
	label.add_theme_color_override("font_outline_color", Palette.VOID)
	label.add_theme_constant_override("outline_size", 5)
	label.text = text
	box.add_child(label)
	return box


## Give the plate `box` (made by build()) its own row under the score panel of `hud`, and under the lines that sit right
## below that panel (the pilot's strip, the practice score, the surrender question): no wider than the panel, wrapping, and clear of the pilot box
## and the kill feed where they reach down beside it.
static func lay_out(box: PanelContainer, hud: Hud) -> void:
	var bar := hud.top_bar.get_global_rect()
	var top := bar.end.y
	# The surrender question (when it is up) is one of the lines the plate sits under.
	var prompt := hud.get_tree().get_first_node_in_group("surrender_prompt") as SurrenderPrompt
	var question: Control = prompt.panel if prompt != null and prompt.visible else null
	for under: Control in [hud.pilot_strip, hud.get_node_or_null("PracticeStatus") as Control, question]:
		if under != null and under.visible:
			top = maxf(top, under.get_global_rect().end.y)
	var left := bar.position.x
	var right := bar.end.x
	if hud.me_panel.visible and hud.me_panel.get_global_rect().end.y > top:
		left = maxf(left, hud.me_panel.get_global_rect().end.x + GAP)
	if hud.feed.visible:
		right = minf(right, hud.feed.get_global_rect().position.x - GAP)
	var words := box.get_child(0) as Label
	var font := words.get_theme_font("font")
	# The text is measured again only when it or the font has changed ("measures" counts that; the check reads it).
	var said := [words.text, font]
	if box.get_meta("said", []) != said:
		var longest := 0.0
		for line: String in words.text.split("\n"):
			longest = maxf(longest, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, TEXT_SIZE).x)
		box.set_meta("said", said)
		box.set_meta("wide", longest)
		box.set_meta("measures", int(box.get_meta("measures", 0)) + 1)
	var margins := box.get_theme_stylebox("panel").get_minimum_size()
	var width := floorf(minf(right - left, float(box.get_meta("wide")) + margins.x + 12.0))
	var y := ceilf(top + GAP)
	# Never down to the centre message or the death card: only as many lines of the text as fit above them, one at least.
	var low := hud.banner.get_global_rect().position.y
	if hud.death_card != null and hud.death_card.visible and hud.death_card.get_global_rect().position.y > top:
		low = minf(low, hud.death_card.get_global_rect().position.y)
	var spacing := words.get_theme_constant("line_spacing")
	words.max_lines_visible = maxi(1, floori((low - GAP - y - margins.y + spacing) / float(words.get_line_height() + spacing)))
	words.custom_minimum_size.x = width - margins.x
	box.size = Vector2(width, 0.0)
	box.position = Vector2(floorf(clampf(bar.get_center().x - width * 0.5, left, maxf(left, right - width))), y)


## The banner's words from its lines by name: the catch-up line first (a plate short of room keeps its first lines), then
## the others in the order they came.
static func words_of(by_name: Dictionary) -> String:
	var names := by_name.keys()
	if names.has("comeback"):
		names.erase("comeback")
		names.push_front("comeback")
	return "\n".join(PackedStringArray(names.map(func(n: String) -> String: return str(by_name[n]))))


## Store one line and rewrite the label. The features write the internal
## team labels (Rules.TEAM_NAMES); Rules.display_label() turns them into the
## names the player sees ("Aurelian").
func _put(key: String, text: String) -> void:
	if text == "":
		lines.erase(key)
	else:
		lines[key] = Rules.display_label(text)
	if _box != null:
		(_box.get_child(0) as Label).text = words_of(lines)


## Godot calls this when the banner joins the match: build the plate, hidden until _process() has placed it. The banner
## runs in the pause too, so that it can step aside for the pause card.
func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	# The plate stands under the surrender question's box, so it reads that box's place only after the box has been placed.
	process_priority = SurrenderPrompt.PLACE_PRIORITY + 1
	_box = build(words_of(lines))
	_box.visible = false
	add_child(_box)


## Every frame: place the plate under the score panel, and show it while there is a line and nothing big is open.
func _process(_dt: float) -> void:
	if _hud == null or not is_instance_valid(_hud):
		_hud = get_tree().root.find_child("Hud", true, false) as Hud
	var show_it := _hud != null and not lines.is_empty() and not _hud._any_panel_open() and _hud.end_screen == null
	_box.visible = show_it
	if show_it:
		lay_out(_box, _hud)
