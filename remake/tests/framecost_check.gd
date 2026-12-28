extends Node
## WHAT THIS IS: a timer for the work one frame can carry while a person plays: the fog picture's
## repaint, the match series' once-a-minute save, the stats recorder's save and the ship ring's
## torpedo warning. It needs a run with a fog picture and a HUD (not --sim-only):
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --map=standard --test=framecost_check
## Each result is one line `framecost: <name> mean <us> worst <us>` in microseconds, then
## "framecost_check: N failures" (a failure is a setup that did not hold, never a slow time).
## With --framecost-dir=<folder> the stats file it times is written there (else in user://).
##
## HOW IT WORKS: setup() lets the match run two seconds, then calls each piece of work by hand,
## with the clock of the machine (Time.get_ticks_usec) around each call.
##
## WHO USES IT: main.gd loads it for --test=framecost_check.

## The length of a frame handed to FogView._process: a little over a sixtieth, so that twelve
## frames are always just over the 0.2 s of a beat and every twelve frames hold exactly one.
const FRAME := 0.0167
## Frames from one fog beat to the next at FRAME.
const FRAMES := 12

## The running match.
var world: World
## Setups that did not hold.
var _fails := 0


## main.gd calls this once: run the timings after two seconds of the match.
func setup(w: World) -> void:
	world = w
	_run()


## Let the match run, time each piece and quit.
func _run() -> void:
	for i in 120:
		await get_tree().physics_frame
	_fog()
	_series()
	_stats()
	_marks()
	print("framecost_check: %d failures" % _fails)
	get_tree().quit()


## Count a setup that did not hold.
func _need(what: String, ok: bool) -> void:
	if not ok:
		_fails += 1
		print("FAIL framecost_check: " + what)


## Print the mean and the worst of the microseconds in `times`.
func _line(label: String, times: Array) -> void:
	var sum := 0
	var worst := 0
	for us: int in times:
		sum += us
		worst = maxi(worst, us)
	print("framecost: %s mean %d worst %d" % [label, sum / maxi(1, times.size()), worst])


## Fifty beats of the fog picture, a frame at a time: the heaviest frame of each beat, and what
## all the frames of a beat cost together.
func _fog() -> void:
	var fog := world.get_node("FogView") as FogView
	_need("the fog picture is drawn in this run", fog != null and fog.visible and world.viewer_team >= 0)
	print("framecost_check: the fog picture is %d by %d cells" % [world.vision.cols, world.vision.rows])
	fog.set_process(false)
	for f in FRAMES:
		fog._process(FRAME)
	var tops: Array = []
	var totals: Array = []
	for b in 50:
		var top := 0
		var total := 0
		for f in FRAMES:
			var t0 := Time.get_ticks_usec()
			fog._process(FRAME)
			var us := Time.get_ticks_usec() - t0
			top = maxi(top, us)
			total += us
		tops.append(top)
		totals.append(total)
	fog.set_process(true)
	_line("fog_frame", tops)
	_line("fog_beat_total", totals)


## MatchSeries.file_text() as it stands at minute 1, 10 and 30: six samples and four events a
## minute, added by hand. One untimed call first, as in a match, where each sample was already
## there at the save before (bar the last few).
func _series() -> void:
	var series := get_parent().get("series") as MatchSeries
	_need("the match series has its first sample", series != null and not series.samples.is_empty())
	if series == null or series.samples.is_empty():
		return
	var kept_samples: Array = series.samples.duplicate()
	var kept_events: Array = series.events.duplicate()
	var first: Dictionary = kept_samples[0]
	for minute: int in [1, 10, 30]:
		series.samples.clear()
		series.events.clear()
		for i in 6 * minute + 1:
			var s := first.duplicate(true)
			s["t"] = i * 10.0
			series.samples.append(s)
		for i in 4 * minute:
			series.events.append({"t": i * 15.0, "k": "ship", "team": i % 2, "by": 1 - i % 2, "pilot": true, "victim": "Callsign One",
				"killer": "Callsign Two", "hull": "fighter", "size": 1, "lost": 1200, "cause": "pilot", "where": "the middle of the map"})
		var chars := series.file_text(false).length()
		var times: Array = []
		for n in 20:
			var t0 := Time.get_ticks_usec()
			series.file_text(false)
			times.append(Time.get_ticks_usec() - t0)
		print("framecost_check: the series file at minute %d is %d characters" % [minute, chars])
		_line("file_text_min%d" % minute, times)
	series.samples.assign(kept_samples)
	series.events.assign(kept_events)


## The stats recorder's save, with thirty minutes of its history lines.
func _stats() -> void:
	var folder := str(Game.opt("framecost-dir", "user://"))
	var rec := StatsRecorder.new()
	add_child(rec)
	rec.setup(world, folder.path_join("framecost.stats.json"), true)
	rec.set_physics_process(false)
	for i in 30:
		rec._note_history()
	var times: Array = []
	for n in 10:
		var t0 := Time.get_ticks_usec()
		var ok := rec.write(false, "timing")
		times.append(Time.get_ticks_usec() - t0)
		_need("the stats file is written", ok)
	rec._finished = true
	_line("stats_save", times)


## The first ShipRing under `n`, or null.
func _ring_under(n: Node) -> ShipRing:
	if n is ShipRing:
		return n as ShipRing
	for c: Node in n.get_children():
		var found := _ring_under(c)
		if found != null:
			return found
	return null


## ShipRing.marks_of() with 24 torpedoes of the other team in the air around the pilot's ship:
## first a third coming in, a third passing by and a third leaving, then all 24 coming in.
func _marks() -> void:
	var ring := _ring_under(get_parent())
	var me: Ship = world.human.ship if world.human != null else null
	var enemy: Unit = world.mothership(1 - world.human_team)
	_need("the HUD's ship ring, the pilot's ship and an enemy are there", ring != null and me != null and me.alive and enemy != null)
	if ring == null or me == null or enemy == null:
		return
	var proj := world.projectiles
	var at := CameraRig.pos(me)
	var slots: Array[int] = []
	var dirs: Array[Vector2] = []
	for k in 24:
		var d := Vector2.from_angle(TAU * k / 24.0)
		var v := -d * 400.0
		if k % 3 == 1:
			v = d.orthogonal() * 400.0
		elif k % 3 == 2:
			v = d * 400.0
		slots.append(proj.spawn(at + d * 700.0, v, 5.0, 10.0, Rules.W_TORP, {"radius": 5.0, "arm": 0.0}, enemy, null))
		dirs.append(d)
	for all_in in [false, true]:
		if all_in:
			for k in 24:
				proj.vel[slots[k]] = -dirs[k] * 400.0
		var count := ring.marks_of(me).size()
		_need("the torpedoes give marks (%d)" % count, count > 0)
		var times: Array = []
		for n in 200:
			var t0 := Time.get_ticks_usec()
			ring.marks_of(me)
			times.append(Time.get_ticks_usec() - t0)
		print("framecost_check: %d marks of 24 torpedoes" % count)
		_line("marks_24_all_in" if all_in else "marks_24", times)
	for slot in slots:
		if proj.live[slot] == 1:
			proj._kill(slot)
		var i := proj.active.find(slot)
		while i >= 0:
			proj.active.remove_at(i)
			i = proj.active.find(slot)
