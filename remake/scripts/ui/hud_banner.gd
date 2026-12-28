class_name HudBanner
extends VBoxContainer
## WHAT THIS IS: the big message in the middle of the screen, a title with
## a smaller line under it: "Paused", the armed Admiral map tool, the
## respawn countdown, a hyperspace jump countdown, "Docked at the
## mothership", "An enemy turret is targeting you", or our mothership's
## systems failing.
##
## HOW IT WORKS: the layout is the scene scenes/ui/hud_banner.tscn: a
## column centred on the screen, starting 150 pixels above its middle,
## holding Title (24 px text, a 6-pixel outline) and Sub (15 px grey text,
## a 5-pixel outline), both centred. The mouse passes through it. _ready()
## makes both outlines dark (VOID) so the lines read over the game. A line
## too long for the room it has (HudLayout.banner_width: the kill feed is
## at the right, so the room is the window less the feed on both sides)
## wraps onto more lines.
## refresh() runs 10 times a second and picks the FIRST of these that is
## true, in this order (most important first): paused, a map tool armed,
## we are dead, we are jumping (spooling) to a repair bay or turret, we are docked as
## a pilot with the hangar closed, an enemy turret is aiming at our ship,
## our mothership's systems are failing, then a message from a feature
## module (FeatureRegistry.banner_for(): a lane breach, a last stand, a
## surrender vote ...). While we are dead the small line also names the key that watches a teammate, when one is in flight. If none is true, the banner is empty. The title's colour shows the mood: ice (white) for information,
## amber for a map tool, the danger colour WITH the danger triangle (a DangerMark) directly before the first letter of the
## title, or of the small line when there is no title, for danger, veil (teal) for a jump.
##
## WHO USES IT: the HUD's scene (scenes/ui/hud.tscn) holds it. Hud.setup()
## gives it the HUD and Hud._refresh() calls refresh(). It reads the Hud
## (overlay, hangar), HudFeed.last_cause (how we died) and World (the
## human, turrets, motherships).

## The HUD this widget belongs to (Hud.setup() sets it).
var hud: Hud
## The big top line (24 px text).
@onready var _title: Label = $Title
## The smaller line under it (15 px text).
@onready var _sub: Label = $Sub
## The danger triangle beside the message, shown while it is in the danger colour (see _place_mark()).
var _mark: DangerMark
## The small line's own colour, read at the first refresh() (the HUD's theme is set by then, not yet in _ready()).
var _sub_own := Color.TRANSPARENT


## Godot calls this when the banner joins the HUD: give both lines a dark
## outline, so they read over the game, and let long lines wrap.
func _ready() -> void:
	for l: Label in [_title, _sub]:
		l.add_theme_color_override("font_outline_color", Palette.VOID)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mark = DangerMark.new(18.0)
	_mark.visible = false
	_mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	add_child(_mark)
	move_child(_mark, 0)
	sort_children.connect(_place_mark)


## Put the triangle directly before the first letter of its own line (the title, else the small line). It keeps its room
## at the top of the column, so the words stand where they stood; run each time the column is laid out.
func _place_mark() -> void:
	var l := _title if _title.text != "" else _sub
	if not _mark.visible or l.text == "":
		return
	var para := TextParagraph.new()
	para.width = l.size.x
	para.add_string(l.text, l.get_theme_font("font"), l.get_theme_font_size("font_size"))
	var first := Vector2(l.position.x + (l.size.x - para.get_line_width(0)) * 0.5, l.position.y + para.get_line_size(0).y * 0.5)
	_mark.position = first - Vector2(_mark.side * 0.5 + 6.0, 0.0) - _mark.size * 0.5


## Pick the most important message right now and show it (see HOW IT
## WORKS for the order).
func refresh() -> void:
	var world := hud.world
	var title := ""
	var sub := ""
	var col := Palette.ICE
	var h := world.human
	var ts: TeamState = world.teams[h.team] if h != null else null
	# A message from a feature module (breach, last stand, surrender vote ...),
	# shown only when nothing above it applies. Empty unless a feature is on.
	var fb: Array = []
	if h != null and not world.features.is_empty():
		fb = FeatureRegistry.banner_for(world, h.team)
	# Paused, or an Admiral map tool waiting for a click on the map.
	if get_tree().paused:
		title = "Paused"
		# While the note box is open P types a letter, so no hint about it. While the pause menu's
		# Look around has hidden the card, the line names the two keys that go on from here.
		if hud._note_is_open():
			sub = ""
		elif hud.pause_menu != null and hud.pause_menu.looking:
			sub = "%s or the Menu button: menu   %s: resume" % [KeyMapText.key_of("cancel"), KeyMapText.key_of("pause")]
		else:
			# A plain pause (P) needs no hint line: P pauses and unpauses, nothing more.
			sub = ""
	elif hud.overlay.tool != "":
		title = hud.overlay.hint()
		# Amber is this banner's tone for a notice; red stays for danger.
		col = Palette.AMBER
	# Dead: the countdown, and how we died (HudFeed.last_cause).
	elif h != null and h.state == "dead":
		var held := launch_wait(world, h)
		var ms: Mothership = world.mothership(h.team)
		var hangar_open: bool = ms != null and ms.available()
		var why: String = hud.feed.last_cause + ".  " if hud.feed.last_cause != "" else ""
		title = "Respawning in %ds" % int(ceil(h.respawn_t))
		sub = why + "Gear is kept; press B to shop while you wait."
		# A systems failure shuts the hangar, repair bay or not: no shopping and no buyback until it ends.
		if not hangar_open:
			sub = why + "Gear is kept. The hangar is shut until our mothership's systems are back."
		# No bay is ready to stand in (one may still be flying to its place): the countdown only loops at 1 s.
		if held > 0.0:
			title = "Launch waits for the mothership's systems: %ds" % int(ceil(held))
			sub = why + "Our mothership's systems are failing and no repair bay is ready. Gear is kept."
		# A living teammate can be watched with C (the death card has the buttons).
		if world.human_role == "pilot" and not world.camera.watch_candidates().is_empty():
			sub += " · %s: watch a teammate" % KeyMapText.key_of("center_camera")
		# Buyback (BuybackFeature): the hangar's button can buy the respawn.
		if BuybackFeature.current() != null and hangar_open:
			sub += "  Buyback: " + BuybackFeature.button_text(h)
		col = Palette.DANGER
	# Spooling: a hyperspace launch out to one of our repair bays or turrets.
	elif h != null and h.state == "spooling":
		title = "Hyperspace jump in %ds" % int(ceil(h.respawn_t))
		var place := HangarLaunch.jump_place(world, h)
		sub = "You'll arrive beside %s." % place if place != "" else "The jump site is gone: you'll arrive at %s." % HangarLaunch.stand_in_words(world, h)
		# A jump whose site is gone, with the systems failing and no repair bay ready, waits: the title says so, in the dead pilot's words.
		var jump_held := RedeployFeature.jump_wait(world, h)
		if jump_held > 0.0:
			title = "Launch waits for the mothership's systems: %ds" % int(ceil(jump_held))
		col = Palette.VEIL
	# A docked pilot who closed the hangar: remind them of the keys.
	elif h != null and h.state == "docked" and world.human_role == "pilot" and (hud.hangar == null or not hud.hangar.visible):
		title = "Docked at the mothership"
		sub = "B opens the hangar · F launches."
	# Flying into an enemy turret's aim.
	elif h != null and h.ship != null and is_instance_valid(h.ship) and _turret_on(h.ship):
		title = "An enemy turret is targeting you"
		sub = "Back off, or fight it with your minions beside you."
		col = Palette.DANGER
	# Our mothership's emergency "systems failure" (only the small line).
	elif ts != null and world.mothership(h.team).failure_t > 0.0:
		sub = "Our mothership's systems are failing: no launches or respawns there for %ds." % int(ceil(world.mothership(h.team).failure_t))
		col = Palette.DANGER
	# A feature module's message (title, sub line, tone), last in line. Its
	# text may name a team by its internal label (Rules.TEAM_NAMES), so it
	# goes through Rules.display_label() to show the player-facing name.
	elif not fb.is_empty():
		title = Rules.display_label(str(fb[0]))
		sub = Rules.display_label(str(fb[1]))
		col = {"amber": Palette.AMBER, "cinder": Palette.DANGER, "veil": Palette.VEIL}.get(str(fb[2]), Palette.ICE)
	UiKit.set_text(_title, title)
	UiKit.set_text(_sub, sub)
	_title.add_theme_color_override("font_color", col)
	# A danger message with no title (the systems failure) is red in the small line itself; else that line has its own colour.
	if _sub_own == Color.TRANSPARENT:
		_sub_own = _sub.get_theme_color("font_color")
	var sub_col := col if title == "" and col == Palette.DANGER else _sub_own
	if _sub.get_theme_color("font_color") != sub_col:
		_sub.add_theme_color_override("font_color", sub_col)
	var danger := col == Palette.DANGER and (title != "" or sub != "")
	if _mark.visible != danger:
		_mark.visible = danger
	var room := hud.layout.banner_width()
	_fit(_title, room)
	_fit(_sub, room)


## Make label `l` as wide as its text, but no wider than `room` pixels (a
## longer text wraps). A wrapping label needs a width of its own to know how
## tall it is (UiKit.pin_width); an empty one needs none.
func _fit(l: Label, room: float) -> void:
	if l.text == "":
		l.custom_minimum_size.x = 0.0
		return
	var text_w := l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, l.get_theme_font_size("font_size")).x
	UiKit.pin_width(l, minf(ceilf(text_w) + 2.0, room))


## The seconds of systems failure that still hold pilot `p`'s launch back, or 0.0 when nothing does: `p` is dead, their
## mothership is alive and failing past the end of the respawn countdown, and the team has no anchored repair bay (the test of
## MatchRules.tick). For the words on screen only: the respawn rule is MatchRules'. The death card asks it too.
static func launch_wait(world: World, p: PilotProfile) -> float:
	if world == null or p == null or p.state != "dead":
		return 0.0
	var ms: Mothership = world.mothership(p.team)
	if ms == null or not ms.alive or ms.failure_t <= p.respawn_t:
		return 0.0
	if world.best_bay(p.team, ms.global_position) != null:
		return 0.0
	return ms.failure_t


## Is any live enemy turret aiming at ship `s` right now?
func _turret_on(s: Ship) -> bool:
	for t: Turret in hud.world.turrets:
		if t.alive and t.team != s.team and t.target == s:
			return true
	return false
