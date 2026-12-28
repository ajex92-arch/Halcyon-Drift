extends Node
## WHAT THIS IS: the check of two pieces of work that were made cheaper and must give what they
## gave before: the fog picture (FogView), now painted a band of rows a frame, and the match
## series' file (MatchSeries.file_text()), whose lines are now made once and kept.
##   godot --headless --path remake --fixed-fps 60 -- --auto --role=pilot --force-hud --seed=7 --map=standard --test=costfix2_check
## Prints "FAIL ..." lines and "costfix2_check: N failures" last.
##
## HOW IT WORKS: each old way of doing the work is written out again here (_old_bytes(),
## _old_text()) and its result compared with the game's. The fog part runs with no tick between
## its calls, so the match stands still under it.
##
## WHO USES IT: main.gd loads it for --test=costfix2_check.

## The length of a frame handed to FogView._process: twelve of them are just over a beat's 0.2 s.
const FRAME := 0.0167
## A frame of a slow PC: six of them are longer than a beat's 0.2 s.
const SLOW_FRAME := 0.05
## An alpha byte the painter never writes, put in every cell to see which cells a frame paints.
const UNPAINTED := 7

## The running match.
var world: World
## Checks that did not hold.
var _fails := 0


## main.gd calls this once: run the checks two seconds into the match.
func setup(w: World) -> void:
	world = w
	_run()


## The fog picture first, then the series, which lets the match run on; then quit.
func _run() -> void:
	for i in 120:
		await get_tree().physics_frame
	_fog_part()
	await _series_part()
	print("costfix2_check: %d failures" % _fails)
	get_tree().quit()


## Count a check, and say so when it does not hold.
func _check(what: String, ok: bool) -> void:
	if not ok:
		_fails += 1
		print("FAIL costfix2_check: " + what)


## The fog picture's bytes for `team` as the old one-frame loop wrote them.
func _old_bytes(team: int) -> PackedByteArray:
	var v := world.vision
	var lit: PackedInt32Array = v.lit[team]
	var explored: PackedByteArray = v.explored[team]
	var s: int = v.stamp[team]
	var data := PackedByteArray()
	data.resize(v.cols * v.rows * 4)
	var fr := int(Palette.FOG.r * 255.0)
	var fg := int(Palette.FOG.g * 255.0)
	var fb := int(Palette.FOG.b * 255.0)
	var has_cover := v.cover.any
	var cover_id: PackedByteArray = v.cover.id_of
	var cover_open: PackedInt32Array = v.cover.open[team]
	for i in v.cols * v.rows:
		var o := i * 4
		data[o] = fr
		data[o + 1] = fg
		data[o + 2] = fb
		if lit[i] == s:
			if has_cover and cover_id[i] != 0 and cover_open[i] != s:
				data[o + 3] = int(FogView.ALPHA_COVER * 255.0)
			else:
				data[o + 3] = 0
		elif explored[i] == 1:
			data[o + 3] = int(FogView.ALPHA_EXPLORED * 255.0)
		else:
			data[o + 3] = int(FogView.ALPHA_DARK * 255.0)
	return data


## Give both teams every kind of cell: cover around each mothership (with some of its cells open)
## and stripes of explored cells.
func _vary() -> void:
	var v := world.vision
	for team in 2:
		var at := world.mothership(team).global_position
		v.cover.add_ellipse("gas", at, 2500.0, 2500.0, "costfix2_%d" % team)
	for team in 2:
		var lit: PackedInt32Array = v.lit[team]
		var explored: PackedByteArray = v.explored[team]
		for i in v.cols * v.rows:
			if (i / 7) % 3 == 0:
				explored[i] = 1
			if v.cover.id_of[i] != 0 and lit[i] == int(v.stamp[team]) and i % 2 == 0:
				v.cover.open_cell(team, i, int(v.stamp[team]))
		v.explored[team] = explored


## Start a beat now and run frames until it is on the picture. Returns the frames it took. A beat
## the match left under way is finished first: its bands done are older than what the case set up.
func _beat(fog: FogView) -> int:
	while fog._row >= 0:
		fog._process(FRAME)
	fog._t = 0.0
	fog._process(FRAME)
	var frames := 1
	while fog._row >= 0 and frames < 100:
		fog._process(FRAME)
		frames += 1
	return frames


## How many cells' alpha bytes the painter has written since they were all set to UNPAINTED.
func _painted(fog: FogView) -> int:
	var n := 0
	for i in world.vision.cols * world.vision.rows:
		if fog._bytes[i * 4 + 3] != UNPAINTED:
			n += 1
	return n


## The picture equals the old loop's bytes for both teams, with and without cover; a frame does no
## more than its band and nothing half painted reaches the picture; the whole-picture cases.
func _fog_part() -> void:
	var fog := world.get_node("FogView") as FogView
	_check("the fog picture is drawn in this run", fog != null and fog.visible and world.viewer_team >= 0)
	var seat := world.viewer_team
	var cover := world.vision.cover
	fog.set_process(false)
	_vary()
	var texture_before := fog.tex
	for with_cover in [false, true]:
		var had := cover.any
		cover.any = with_cover
		for team in 2:
			world.viewer_team = team
			_beat(fog)
			var want := _old_bytes(team)
			var kinds := {}
			for i in world.vision.cols * world.vision.rows:
				kinds[want[i * 4 + 3]] = true
			_check("team %d, cover %s: the case has every kind of cell (%d)" % [team, with_cover, kinds.size()], kinds.size() == (4 if with_cover else 3))
			_check("team %d, cover %s: the picture equals the old loop's bytes" % [team, with_cover], fog.image.get_data() == want)
		cover.any = had
	_check("the texture is the same object", fog.tex == texture_before and fog.texture == texture_before)
	# A beat of the same team: a band a frame, the picture set only at the last one.
	world.viewer_team = 0
	_beat(fog)
	var cells := world.vision.cols * world.vision.rows
	var band := ceili(float(world.vision.rows) / FogView.FRAMES_A_BEAT) * world.vision.cols
	for i in cells:
		fog._bytes[i * 4 + 3] = UNPAINTED
	var before := fog.image.get_data()
	fog._t = 0.0
	var done := 0
	var frames := 0
	var most := 0
	var untouched := true
	while frames < 100:
		fog._process(FRAME)
		frames += 1
		var now := _painted(fog)
		most = maxi(most, now - done)
		_check("frame %d of a beat paints something" % frames, now > done)
		done = now
		if fog._row < 0:
			break
		untouched = untouched and fog.image.get_data() == before
	_check("a beat takes %d frames (%d)" % [FogView.FRAMES_A_BEAT, frames], frames == FogView.FRAMES_A_BEAT)
	_check("no frame of a beat paints more than its band (%d of %d cells)" % [most, band], most <= band)
	_check("every cell is painted at the end (%d of %d)" % [done, cells], done == cells)
	_check("the picture does not change before the last band", untouched)
	_check("after the last band the picture equals the old loop's bytes", fog.image.get_data() == _old_bytes(0))
	# The next beat starts 0.2 s after the last one began.
	var idle := 0
	while fog._row < 0 and idle < 100:
		fog._process(FRAME)
		if fog._row < 0:
			idle += 1
	_check("the next beat starts 0.2 s after the last began (%d idle frames)" % idle, idle == 12 - FogView.FRAMES_A_BEAT)
	while fog._row >= 0:
		fog._process(FRAME)
	# A slow PC: the next beat starts at once.
	fog._t = 0.0
	for f in FogView.FRAMES_A_BEAT:
		fog._process(SLOW_FRAME)
	_check("a slow beat is on the picture after %d frames" % FogView.FRAMES_A_BEAT, fog._row < 0)
	fog._process(SLOW_FRAME)
	_check("after a slow beat the next one starts at once", fog._row >= 0)
	while fog._row >= 0:
		fog._process(SLOW_FRAME)
	# A change of team in the middle of a beat: the new team's picture, whole, in that frame.
	fog._t = 0.0
	fog._process(FRAME)
	_check("a beat is under way", fog._row > 0)
	world.viewer_team = 1
	fog._process(FRAME)
	_check("a change of team paints whole at once", fog._row < 0 and fog.image.get_data() == _old_bytes(1))
	# A change of team between beats: whole, in the beat's one frame.
	world.viewer_team = 0
	_check("a beat after a change of team takes one frame", _beat(fog) == 1 and fog.image.get_data() == _old_bytes(0))
	# No fog on and off again.
	var asked := Game.fog_off
	Game.fog_off = true
	fog._t = 0.0
	fog._process(FRAME)
	_check("with No fog nothing is painted", fog._row < 0)
	Game.fog_off = asked
	_check("the first beat after No fog paints whole", _beat(fog) == 1 and fog.image.get_data() == _old_bytes(0))
	world.viewer_team = seat
	fog.set_process(true)


## The series file's text as it was written before the lines were kept.
func _old_text(series: MatchSeries, final: bool) -> String:
	var head := series.snapshot(final).duplicate()
	head.erase("samples")
	head.erase("events")
	var lines := PackedStringArray()
	for s: Dictionary in series.samples:
		lines.append(JSON.stringify(s, "", false))
	var evs := PackedStringArray()
	for e: Dictionary in series.events:
		evs.append(JSON.stringify(e, "", false))
	var head_text := JSON.stringify(head, "", false)
	return "%s,\n\"samples\":[\n%s\n],\n\"events\":[\n%s\n]}\n" % [head_text.substr(0, head_text.length() - 1), ",\n".join(lines), ",\n".join(evs)]


## Let the match run to `secs` of match time.
func _until(secs: float) -> void:
	while world.time < secs:
		await get_tree().physics_frame


## Kill one computer pilot's ship, so that the series has an event.
func _kill_one() -> void:
	for s: Ship in world.ships:
		if s.alive and s.profile != null and not Squads.is_crew(s.profile) and s.profile != world.human:
			world.combat.kill(s, DamageInfo.new())
			return


## The same match's file at three moments and at its end, old way and new.
func _series_part() -> void:
	var series := get_parent().get("series") as MatchSeries
	_check("the match series is there", series != null)
	if series == null:
		return
	_check("moment 1: the file's text is the old one", series.file_text(false) == _old_text(series, false))
	await _until(25.0)
	_kill_one()
	_check("a sample's line is made when the sample is added (%d of %d)" % [series._sample_lines.of.size(), series.samples.size()], series.samples.size() >= 3 and series._sample_lines.of.size() == series.samples.size())
	_check("an event's line is made when the event is added (%d of %d)" % [series._event_lines.of.size(), series.events.size()], not series.events.is_empty() and series._event_lines.of.size() == series.events.size())
	_check("moment 2: the file's text is the old one", series.file_text(false) == _old_text(series, false))
	await _until(45.0)
	_kill_one()
	_check("moment 3: the file's text is the old one", series.file_text(false) == _old_text(series, false))
	series._on_match_over(0, "costfix2_check")
	_check("the end: the file's text is the old one", series.file_text(true) == _old_text(series, true))
	var path := str(Game.opt("framecost-dir", "user://")).path_join("costfix2.series.json")
	series.save_path = path
	_check("the file is written", series.save(true))
	series.save_path = ""
	_check("the written file holds the old text", FileAccess.get_file_as_string(path) == _old_text(series, true))
	# A list cut and filled by hand is written as it stands.
	var last: Dictionary = series.samples.pop_back()
	_check("after a sample is taken away the text is the old one", series.file_text(true) == _old_text(series, true))
	var changed := last.duplicate(true)
	changed["t"] = float(changed["t"]) + 0.5
	series.samples.pop_back()
	series.samples.append(changed)
	_check("after a sample is put in another's place the text is the old one", series.file_text(true) == _old_text(series, true))
