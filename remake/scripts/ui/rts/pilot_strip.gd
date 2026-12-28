class_name PilotStrip
extends Label
## WHAT THIS IS: the pilot strip, one line of words at the top of a pilot's screen that says what the Admiral is
## building and researching and how full the fleet is, for example "Fighter x3 | Drive 2 | 14/20". It only shows
## things: it takes no mouse and no key.
##
## HOW IT WORKS: a Label the HUD adds to its screen space, shown for a pilot seat while the match is played.
## line_of() builds the words from the team's production (Production.items) and fleet cap (Capacity): the first
## running item that is not a research (a ship, a mothership module or a mining drone) is what is being built, the
## first running research is what is being researched, each named by Production.label(); then the places used
## against the limit, "<used>/<limit>". The parts are joined by " | ". A part with nothing running shows nothing
## and leaves no separator; the fleet part is always shown. There are no labels in front of the parts.
##
## WHO USES IT: Hud.setup() makes it; tests/pilot_strip_check.gd reads line_of().

## The text size (pixels).
const TEXT_SIZE := 14
## The strip's width (pixels), centred under the top bar.
const WIDTH := 360.0
## Where the strip starts, pixels from the top of the screen, until _place() puts it under the top bar.
const TOP := 66.0
## Pixels between the strip and the piece above it.
const GAP := 2.0

## The world the words are read from.
var world: World


## Called by Hud.setup(): remember the world, take no input, sit centred under the top bar.
func setup(w: World) -> void:
	world = w
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	offset_left = -WIDTH * 0.5
	offset_right = WIDTH * 0.5
	offset_top = TOP
	offset_bottom = TOP + float(TEXT_SIZE) + 8.0
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", TEXT_SIZE)
	add_theme_color_override("font_color", Palette.ICE)
	add_theme_color_override("font_outline_color", Palette.with_alpha(Palette.PANEL, 0.9))
	add_theme_constant_override("outline_size", 4)
	visible = false


## The strip's own rule: it shows for a pilot seat while the match is played. HudLayout.panel_top() asks this, not
## `visible`, so the room is kept from the first layout pass, before this node's first frame.
func will_show() -> bool:
	return world != null and world.human != null and world.human_role == "pilot" and world.phase == "play"


## Every frame: show by that rule, and keep the words current.
func _process(_dt: float) -> void:
	var show_it := will_show()
	var was := visible
	visible = show_it
	if show_it:
		var words := line_of(world, world.human_team)
		if words != text:
			text = words
		_place()
	# Showing or hiding changes the room over the big panels: have them laid out again in this same frame.
	if visible != was:
		var layout_hud := get_parent() as Hud
		if layout_hud != null and layout_hud.layout != null:
			layout_hud.layout.apply()


## Sit centred under the top bar, however tall it is (the wave line, the difficulty word), and under the practice score
## line while that shows. HudLayout.panel_top() leaves the same room over the big panels.
func _place() -> void:
	var hud := get_parent() as Hud
	if hud == null or hud.top_bar == null:
		return
	var bar := hud.top_bar.get_global_rect()
	var y := bar.end.y
	var score := hud.get_node_or_null("PracticeStatus") as Control
	if score != null and score.visible:
		y = maxf(y, score.get_global_rect().end.y)
	var want := Vector2(bar.position.x + (bar.size.x - size.x) * 0.5, y + GAP)
	if position.distance_to(want) > 0.5:
		position = want


## The words of the strip for team `team` of world `w`: "<building> | <researching> | <used>/<limit>" with a part left out
## (and its separator) when nothing runs for it.
static func line_of(w: World, team: int) -> String:
	var prod: Production = w.teams[team].production
	var building := ""
	var researching := ""
	for it: Dictionary in prod.items:
		if not bool(it["running"]):
			continue
		if str(it["kind"]) == Production.RESEARCH:
			if researching == "":
				researching = prod.label(it)
		elif building == "":
			building = prod.label(it)
	var parts := PackedStringArray()
	if building != "":
		parts.append(building)
	if researching != "":
		parts.append(researching)
	parts.append("%d/%d" % [prod.capacity.used(), prod.capacity.limit()])
	return " | ".join(parts)
