extends Node
## WHAT THIS IS: the check of three small repairs. (1) A home row of the Controls page that says "Not used in the command
## view" is really dead there; Help and the Camera row work there and say where to change them. (2) The two new alert
## headlines fit their row. (3) The Vhorr round's shape, the torpedo darts and Vhorr's beam end are drawn at any place,
## direction and zoom without "triangulation failed": Godot's triangulation sums the corners' map coordinates in 32-bit
## floats and can lose the sign of a small area.
## HOW IT WORKS: it waits for the HUD, opens the command view and presses the rows' keys through the real input; then it
## finds inputs Geometry2D cannot triangulate and draws there, counting the engine's errors with a Logger; then it times
## 10,000 of each shape near the map's corner, where the engine's triangulation still works.
## HOW TO RUN IT: godot --headless --path remake --fixed-fps 60 -- --auto --role=admiral --bot=input --no-admiral-ai
##   --force-hud --seed=7 --test=readfix4_check
## OUTPUT: "FAIL", "KEY", "BARB" and "TIME" lines, then "readfix4_check: N checks, K failures" (and "0 failures" alone).
## main.gd loads it.

## The note a row may carry only when its keys do nothing with the command view open.
const UNUSED := "Not used in the command view"
## How many of the inputs found failing are drawn.
const DRAWN := 60


## Counts the engine's "triangulation failed" errors while it is added.
class TriangulationCount extends Logger:
	## How many were seen.
	var n := 0

	## The engine reports an error.
	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if code.contains("triangulation") or rationale.contains("triangulation"):
			n += 1


## The running match (set by setup()).
var world: World
## The HUD, once found.
var hud: Hud
## How many cases were made.
var checks := 0
## How many cases failed.
var fails := 0
## Frames seen so far.
var _seen := 0
## True once the cases have started.
var _started := false


## main.gd calls this once, right after the World is built. Stop the minion waves.
func setup(w: World) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS
	world.minion_director.next_wave = INF


## Wait for the HUD, then run every case once.
func _process(_dt: float) -> void:
	_seen += 1
	if _seen > 4000:
		print("readfix4_check: FAIL timeout: the cases did not finish")
		get_tree().quit()
	if hud == null:
		hud = get_tree().root.find_child("Hud", true, false) as Hud
	if _started or world == null or hud == null or _seen < 20 or world.phase != "play":
		return
	_started = true
	_run()


## Count one case; print it when it fails.
func _check(label: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
		print("readfix4_check: FAIL %s %s" % [label, detail])


## Wait `n` drawn frames and as many ticks.
func _wait(n: int) -> void:
	for i in n:
		await get_tree().process_frame
		if not get_tree().paused:
			await get_tree().physics_frame


## Every case, then the count.
func _run() -> void:
	await _command_view_case()
	_headline_case()
	await _barb_case()
	await _time_case()
	print("readfix4_check: %d checks, %d failures" % [checks, fails])
	if fails == 0:
		print("readfix4_check: 0 failures")
	get_tree().quit()


## Open the command view (with no panel over it).
func _open_view() -> void:
	hud.panels.close_others(null)
	await _wait(3)
	if not hud.command_view.is_showing():
		hud.panels.toggle_view()
	await _wait(6)


## The home rows' notes, each against what the row's shown keys do with the command view open.
func _command_view_case() -> void:
	await _open_view()
	_check("the command view is open", hud.command_view.is_showing())
	var notes := ControlsRows.new(null)
	for r: Dictionary in KeyMap.visible_rows("home"):
		var id := String(r["id"])
		var note := notes._note("home", r, [])
		var flying_tab := id == "help" or id == "center_camera"
		if not note.contains(UNUSED) and not flying_tab:
			continue
		var works := PackedStringArray()
		for k: String in KeyMap.effective_keys("home", id):
			await _open_view()
			var did: bool = await _press_does(k)
			print("KEY %s %s: %s in the command view" % [id, k, "works" if did else "does nothing"])
			if did:
				works.append(k)
		if note.contains(UNUSED):
			_check("%s: a row noted as not used in the command view is dead there" % id, works.is_empty(), "works: %s" % ", ".join(works))
		if flying_tab:
			_check("%s: a key of the row works in the command view" % id, not works.is_empty())
			_check("%s: the row says where to change it" % id, note.contains("Change it on the Flying tab"), note)
	await _open_view()


## Press and let go key text `k` through the real input. True when the help pages or the camera's free/follow changed;
## what changed is put back.
func _press_does(k: String) -> bool:
	var before := _state()
	await _tap(k)
	var after := _state()
	if after == before:
		return false
	if after[0] != before[0]:
		hud.panels.close_others(null)
		await _wait(3)
	if after[1] != before[1] or after[2] != before[2]:
		await _tap(k)
	return true


## The help pages shown, and the camera's two free/follow notes.
func _state() -> Array:
	return [hud.help != null and hud.help.visible, world.camera.free, world.camera._m3_free_before]


## One press and release of key text `k`.
func _tap(k: String) -> void:
	var ev := KeyCodes.make_event(k) as InputEventKey
	if ev == null:
		return
	for down: bool in [true, false]:
		var e := ev.duplicate() as InputEventKey
		e.pressed = down
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _wait(2)


## The headlines of the two new alerts fit the feed's row.
func _headline_case() -> void:
	var label: Label = hud.command_view.alert_feed._rows[0]._text
	var font := label.get_theme_font("font")
	var px := label.get_theme_font_size("font_size")
	for kind: String in ["attack_ended", "siege_empty"]:
		var text := str((AlertList.KINDS.get(kind, {}) as Dictionary).get("text", ""))
		var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		_check("%s: the headline fits its row" % kind, text != "" and wide <= label.size.x, "'%s' %.0f of %.0f" % [text, wide, label.size.x])


## The inputs of one Vhorr round as ProjectilesDraw._draw_round() works them out, and its corners.
func _barb(k: int, p: Vector2, dir: Vector2, radius: float, px: float, minion: int) -> PackedVector2Array:
	var size := ProjectilesDraw.minion_size(minion)
	var big_r := ProjectilesDraw.head_radius(k, radius, px, size)
	var t := ProjectilesDraw.tail(k, big_r, size)
	var h := ProjectilesDraw.barb_half(big_r, t.y)
	return ProjectilesDraw.barb_polygon(p, dir, h * px, t.x * px, t.y * px)


## Call `draw` once inside the Projectiles node's own drawing; returns the triangulation errors it raised.
func _drawn(draw: Callable) -> int:
	var proj := world.projectiles
	var count := TriangulationCount.new()
	OS.add_logger(count)
	proj.draw.connect(draw, CONNECT_ONE_SHOT)
	proj.queue_redraw()
	await _wait(3)
	if proj.draw.is_connected(draw):
		proj.draw.disconnect(draw)
	OS.remove_logger(count)
	return count.n


## Find inputs out to the map's edge that Godot cannot triangulate, draw there and count the errors; then the constant
## triangles the shapes are drawn with must cover the same shapes.
func _barb_case() -> void:
	var found: Array = []
	var tried := 0
	var darts: Array = []
	var places: Array = []
	for zoom: float in [0.05, 0.15, 0.4, 0.8, 1.16, 1.75, 3.5]:
		var px := 1.0 / zoom
		for fx: float in [0.02, 0.5, 0.98]:
			for fy: float in [0.02, 0.5, 0.98]:
				var p := Vector2(MapLayout.W * fx + 13.7, MapLayout.H * fy - 7.3)
				for deg in range(0, 360, 3):
					var dir := Vector2.from_angle(deg_to_rad(float(deg)))
					places.append([p, dir, px])
					if Geometry2D.triangulate_polygon(ProjectilesDraw.dart(p, dir, 3.0 * px)).is_empty():
						darts.append([p, dir, px])
					for k: int in [Rules.W_BOLT, Rules.W_PD, Rules.W_FLAK, Rules.W_SHELL]:
						tried += 1
						if Geometry2D.triangulate_polygon(_barb(k, p, dir, 3.0, px, 0)).is_empty():
							found.append([k, p, dir, px, zoom, deg])
	print("BARB %d of %d inputs cannot be triangulated; DART %d of %d" % [found.size(), tried, darts.size(), places.size()])
	for i in mini(10, found.size()):
		var f: Array = found[i]
		print("BARB fails: kind %d at %s, %d degrees, zoom %.2f" % [f[0], str(f[1]), f[5], f[4]])
	# Draw rounds at a spread of them, through the match's own drawing.
	var proj := world.projectiles
	var drawn := [0, 0, 0]
	var step := maxi(1, int(found.size() / float(DRAWN)))
	var errors: int = await _drawn(func() -> void:
		for i in range(0, found.size(), step):
			var f: Array = found[i]
			ProjectilesDraw._draw_round(proj, int(f[0]), f[1], f[2], 3.0, Color.WHITE, float(f[3]), Rules.CINDER, 1.0, 0)
			drawn[0] += 1)
	_check("rounds were drawn where the triangulation fails (none needed if none fails)", found.is_empty() or int(drawn[0]) > 0, str(drawn[0]))
	_check("drawing them raises no triangulation error", errors == 0, "%d errors in %d rounds" % [errors, drawn[0]])
	errors = await _drawn(func() -> void:
		for f: Array in darts:
			ProjectilesDraw._draw_torpedo(proj, f[0], f[1], 3.0 * float(f[2]), Color.WHITE, float(f[2]), 1.0, true, Rules.CINDER)
			drawn[1] += 1)
	_check("torpedoes drawn where the dart fails raise no triangulation error", errors == 0, "%d errors in %d torpedoes" % [errors, drawn[1]])
	errors = await _drawn(func() -> void:
		for f: Array in places:
			var b: Vector2 = f[0]
			ProjectilesDraw._draw_beam_end(proj, b - (f[1] as Vector2) * 200.0, b, Rules.CINDER, 2.0 * float(f[2]), Color.WHITE, float(f[2]))
			drawn[2] += 1)
	_check("Vhorr's beam ends raise no triangulation error", errors == 0 and int(drawn[2]) == places.size(), "%d errors in %d ends" % [errors, drawn[2]])
	_cover_case()


## The time to hand over 10,000 of each shape (the least of fifteen goes), near the map's corner, where the engine's own
## triangulation still works, so a build that triangulates is timed without its error messages.
func _time_case() -> void:
	var proj := world.projectiles
	for shape: String in ["round", "torpedo", "beam end"]:
		var least := [INF]
		var errors := 0
		for go in 15:
			errors += await _drawn(func() -> void:
				var from := Time.get_ticks_usec()
				for i in 10000:
					var p := Vector2(300.0 + float(i % 97) * 3.1, 300.0 + float(i % 89) * 2.7)
					var dir := Vector2.from_angle(float(i) * 0.37)
					match shape:
						"round":
							ProjectilesDraw._draw_round(proj, Rules.W_BOLT, p, dir, 3.0, Color.WHITE, 1.0, Rules.CINDER, 1.0, 0)
						"torpedo":
							ProjectilesDraw._draw_torpedo(proj, p, dir, 3.0, Color.WHITE, 1.0, 1.0, true, Rules.CINDER)
						_:
							ProjectilesDraw._draw_beam_end(proj, p - dir * 200.0, p, Rules.CINDER, 2.0, Color.WHITE, 1.0)
				least[0] = minf(float(least[0]), float(Time.get_ticks_usec() - from)))
		print("TIME 10000 Vhorr %s: %.1f ms" % [shape, float(least[0]) / 1000.0])
		_check("10,000 of the %s were timed without an error" % shape, errors == 0 and float(least[0]) < INF, "%d errors" % errors)


## Do the triangles `tris` cover exactly the shape of the corners `pts`, all turning the shape's way?
func _covers(pts: PackedVector2Array, tris: PackedInt32Array) -> bool:
	var whole := 0.0
	for j in pts.size():
		whole += pts[j].cross(pts[(j + 1) % pts.size()]) * 0.5
	var parts := 0.0
	for t in range(0, tris.size(), 3):
		var a := (pts[tris[t + 1]] - pts[tris[t]]).cross(pts[tris[t + 2]] - pts[tris[t]]) * 0.5
		if a * whole <= 0.0:
			return false
		parts += a
	return absf(parts - whole) <= absf(whole) * 0.001


## ProjectilesDraw's BARB_TRIS and DART_TRIS cover exactly their corners' shapes: 1,000 shapes each, round the origin.
func _cover_case() -> void:
	var consts: Dictionary = (load("res://scripts/world/projectiles_draw.gd") as Script).get_script_constant_map()
	var barb_tris: PackedInt32Array = consts.get("BARB_TRIS", PackedInt32Array())
	var dart_tris: PackedInt32Array = consts.get("DART_TRIS", PackedInt32Array())
	var barb_bad := 0
	var dart_bad := 0
	for i in 1000:
		var k: int = [Rules.W_BOLT, Rules.W_PD, Rules.W_FLAK, Rules.W_SHELL][i % 4]
		var dir := Vector2.from_angle(float(i) * 0.37)
		var px := 1.0 / (0.05 + 0.0035 * float(i))
		if not _covers(_barb(k, Vector2.ZERO, dir, 1.0 + float(i % 11), px, i % 2), barb_tris):
			barb_bad += 1
		if not _covers(ProjectilesDraw.dart(Vector2.ZERO, dir, (3.0 + float(i % 7)) * px), dart_tris):
			dart_bad += 1
	_check("the round's triangles cover its shape, 1,000 cases", barb_tris.size() == 15 and barb_bad == 0, "%d indices, %d bad" % [barb_tris.size(), barb_bad])
	_check("the dart's triangles cover its shape, 1,000 cases", dart_tris.size() == 9 and dart_bad == 0, "%d indices, %d bad" % [dart_tris.size(), dart_bad])
