extends Node
## WHAT THIS IS: a pixel check of the minimap's drawing (the HUD cost cuts: the minimap keeps its still layers' picture, the
## cheaper unit loop). It saves the minimap's own pixels at chosen match times, so two builds can be compared pixel by pixel,
## and (for a build that caches the still layers) checks that the cached picture equals a full redraw at many moments.
##
## HOW IT WORKS: setup() takes the finished World. At each time of --look-times (match seconds, default 20,40) the
## world is stopped (its nodes stop processing, so the picture depends on that match tick alone), an Admiral gives their
## squadrons a Move by a right click on the minimap (so the rally lines show), and the pixels are taken in the first frame in
## which the minimap redraws by itself (no forced redraw, so a late picture would show), after that frame is drawn
## (`frame_post_draw`), and saved to <dir>/m_<seat>_<time>.png. The crop is the minimap on the screen (the window's stretch
## taken in) with a margin of 40 of the minimap's own pixels. Every --look-every match seconds (default 5, 0 = never) the same is done twice, once as the minimap
## redraws by itself and once after its still layer's memory is wiped (`forget_still()`; a build without it just draws twice), and the two
## pictures must be identical. The run ends at --look-end match seconds (default 45) with "minimap_look: done N checks, M
## mismatches". Run it with a fixed frame step so the frames fall the same in every run.
## IT ALWAYS ENDS: after --look-limit seconds of real time (default 60) it prints "FAIL minimap_look: not done after ..."
## with the step it was in, and quits with code 1. A window draws a match about as fast as it is played, so later times need
## --look-times, --look-end and a --look-limit that covers them (--look-end=900 takes about a quarter of an hour).
## Without a window no picture can be taken: the steps run, nothing is saved or compared, and the last line says so.
##
## HOW TO RUN IT (a window opens: park it off-screen):
##   godot --path remake --resolution 1280x720 --position 30000,30000 --disable-vsync --audio-driver Dummy --fixed-fps 60 -- --auto --role=pilot --seed=7 --test=minimap_look --shots=<dir>
## (--all-ai instead of --auto --role=pilot for the spectator's minimap, which has no fog.)
##
## WHO USES IT: main.gd loads it for --test=minimap_look. It only reads the match and stops and restarts its nodes.

## How many frames the stopped world is left to draw the minimap before a picture is taken.
const SETTLE_FRAMES := 3
## The room (the minimap's own pixels) round the minimap that a picture takes in: rings and words reach over its edge.
const MARGIN := 40.0

## The running match (set by setup()).
var world: World
## The HUD.
var _hud: Hud
## The minimap under test.
var _mm: Minimap
## The folder the pictures go into.
var _dir := ""
## How many checks were made.
var _checks := 0
## How many of them failed.
var _bad := 0
## Has the minimap redrawn since it was last asked (its `draw` signal)?
var _drawn := false
## The real time (milliseconds since the start) at which the run is given up (0: not set), and what it was doing.
var _give_up_ms := 0
var _step := "waiting for the HUD"
## True when there is no window: nothing is drawn, so nothing can be saved or compared.
var _blind := false


## main.gd calls this once, right after the World is built.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dir = str(Game.opt("shots", OS.get_user_data_dir()))
	DirAccess.make_dir_recursive_absolute(_dir)
	_blind = DisplayServer.get_name() == "headless"
	_give_up_ms = Time.get_ticks_msec() + int(float(Game.opt("look-limit", 60.0)) * 1000.0)
	_run.call_deferred()


## Every frame, apart from _run(): give the run up when its time is over, whatever it is waiting for.
func _process(_dt: float) -> void:
	if _give_up_ms > 0 and Time.get_ticks_msec() > _give_up_ms:
		_give_up_ms = 0
		print("FAIL minimap_look: not done after %d s of real time (match second %d, %d checks, %s)" % [int(float(Game.opt("look-limit", 60.0))), int(world.time), _checks, _step])
		get_tree().quit(1)


## Wait until the frame under way is drawn (without a window nothing is drawn: wait one frame).
func _after_draw() -> void:
	if _blind:
		await get_tree().process_frame
	else:
		await RenderingServer.frame_post_draw


## The whole run (see HOW IT WORKS).
func _run() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	while hud == null:
		await get_tree().process_frame
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	_hud = hud
	_mm = hud.minimap
	_mm.draw.connect(func() -> void: _drawn = true)
	var looks: Array = []
	for s in str(Game.opt("look-times", "20,40")).split(",", false):
		looks.append(float(s))
	var every := float(Game.opt("look-every", 5.0))
	var end := float(Game.opt("look-end", 45.0))
	var next_check := every
	while world.time < end:
		_step = "playing the match"
		await get_tree().process_frame
		if not looks.is_empty() and world.time >= float(looks[0]):
			var t: float = looks.pop_front()
			var img := await _picture()
			if img != null:
				img.save_png("%s/m_%s_%d.png" % [_dir, world.human_role, int(t)])
				print("minimap_look: saved %d s (%s)" % [int(t), world.human_role])
		elif every > 0.0 and world.time >= next_check:
			next_check += every
			await _check(world.time)
	if _blind:
		print("minimap_look: done without a window: the steps ran, no picture was taken or compared")
	else:
		print("minimap_look: done %d checks, %d mismatches" % [_checks, _bad])
	get_tree().quit()


## Close any big panel (a pilot's hangar covers the minimap) and lay the HUD out again.
func _clear_panels() -> void:
	_hud.call("_close_others", null)
	_hud.call("_refresh")


## The minimap on the screen with its margin, in the window's own pixels, cut to the window.
func _crop(shot: Image) -> Rect2i:
	var xf := get_viewport().get_final_transform() * _mm.get_global_transform_with_canvas()
	var r := xf * Rect2(Vector2(-MARGIN, -MARGIN), _mm.size + Vector2(MARGIN, MARGIN) * 2.0)
	var from := Vector2i(r.position.floor())
	return Rect2i(from, Vector2i(r.end.ceil()) - from).intersection(Rect2i(Vector2i.ZERO, shot.get_size()))


## An Admiral's order, the player's own way: every squadron of the team selected, then a right click on the middle of the
## minimap (a Move there), so the picture holds rally lines. Nothing for another seat.
func _order() -> void:
	if world.human_role != "admiral" or _mm.overlay == null:
		return
	var ids: Array[int] = []
	for id: int in world.squads:
		if (world.squads[id] as Squad).team == _mm.overlay.team:
			ids.append(id)
	_mm.overlay.sel_squads.assign(ids)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	click.position = _mm.size * 0.5
	_mm._gui_input(click)


## Stop the world, give the order and return the pixels of the first frame in which the minimap redraws by itself (null when
## it is not on screen).
func _picture() -> Image:
	_clear_panels()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	_order()
	_drawn = false
	for _i in 60:
		if _drawn or not _mm.is_visible_in_tree():
			break
		await get_tree().process_frame
	_step = "waiting for the picture to be drawn"
	await _after_draw()
	var img: Image = null
	if _mm.is_visible_in_tree() and not _blind:
		var shot := get_viewport().get_texture().get_image()
		img = shot.get_region(_crop(shot))
	world.process_mode = Node.PROCESS_MODE_INHERIT
	return img


## The same moment twice, as the minimap draws by itself and after its still layer's memory is wiped (a build without that memory just draws twice), and the two must match. Every build goes through the same stops of the world, so two builds' matches stay the same match.
func _check(at: float) -> void:
	_clear_panels()
	world.process_mode = Node.PROCESS_MODE_DISABLED
	_step = "comparing two pictures"
	_mm._t = 0.0
	for _i in SETTLE_FRAMES:
		await get_tree().process_frame
	await _after_draw()
	if not _mm.is_visible_in_tree() or _blind:
		world.process_mode = Node.PROCESS_MODE_INHERIT
		return
	var first := get_viewport().get_texture().get_image()
	var rect := _crop(first)
	var a := first.get_region(rect)
	if _mm.has_method("forget_still"):
		_mm.call("forget_still")
	_mm._t = 0.0
	for _i in SETTLE_FRAMES:
		await get_tree().process_frame
	await _after_draw()
	var b := get_viewport().get_texture().get_image().get_region(rect)
	world.process_mode = Node.PROCESS_MODE_INHERIT
	_checks += 1
	if a.get_data() != b.get_data():
		_bad += 1
		print("FAIL minimap_look: at %d s the cached still layer differs from a full redraw" % int(at))
