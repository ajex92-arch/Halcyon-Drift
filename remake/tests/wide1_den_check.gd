extends Node
## WHAT THIS IS: the check of the scrap round a Scum den drawn with one command (WIDE1): ScumDen.drawing() gives the whole
## heap as one LineList. That a player sees no difference is shown by pictures (tests/speed1a_shots.gd), not here.
##
## HOW IT WORKS: setup() makes a den of its own, outside the match, reads its list and quits. The method is reached by name,
## so on a build without it the first case fails. It prints "PASS" or "FAIL" for every case, then
## "wide1_den_check: N failures (M checks)".
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake --fixed-fps 60 -- --auto --all-ai --seed=7 --test=wide1_den_check
##
## WHO USES IT: main.gd loads it for --test=wide1_den_check (it calls setup()).

## How many cases ran.
var checks := 0
## How many cases failed.
var fails := 0


## main.gd calls this once, right after the World is built.
func setup(_w: World) -> void:
	_den()
	print("wide1_den_check: %d failures (%d checks)" % [fails, checks])
	get_tree().quit()


## Count one case and print its line.
func _check(what: String, ok: bool, detail: String = "") -> void:
	checks += 1
	if not ok:
		fails += 1
	print("wide1_den_check: ", "PASS " if ok else "FAIL ", what, ("  (" + detail + ")") if detail != "" else "")


## The cases, on a den of its own: the list is there, the same seed gives the same list, the ring is 24 dashes, the girders
## have hard edges and the beacons are there.
func _den() -> void:
	var den := ScumDen.new()
	den.setup(Vector2.ZERO, 50.0, 4711)
	var has := den.has_method("drawing")
	_check("the den's drawing is one list", has)
	if not has:
		den.free()
		return
	var where := {}
	var a: RefCounted = den.call("drawing", where)
	var b: RefCounted = den.call("drawing")
	var at: PackedVector2Array = a.get("at")
	var idx: PackedInt32Array = a.get("idx")
	var cols: PackedColorArray = a.get("cols")
	_check("the same seed gives the same list twice", at.size() > 0 and at == (b.get("at") as PackedVector2Array) and idx == (b.get("idx") as PackedInt32Array) and cols == (b.get("cols") as PackedColorArray), "%d points, %d numbers" % [at.size(), idx.size()])
	var angles: Array = []
	for i in range(int(where["ring"][0]), int(where["ring"][1])):
		angles.append(fposmod(at[i].angle(), TAU))
	angles.sort()
	var gaps := 0
	for i in angles.size():
		if fposmod(float(angles[(i + 1) % angles.size()]) - float(angles[i]), TAU) > deg_to_rad(3.0):
			gaps += 1
	_check("the ring has 24 dashes", gaps == 24, "%d gaps" % gaps)
	var from := int(where["girders"][0])
	var to := int(where["girders"][1])
	var clear := 0
	for i in range(from, to):
		if cols[idx[i]].a == 0.0:
			clear += 1
	_check("four girders without a border", to - from == 4 * 6 and clear == 0, "%d numbers, %d clear" % [to - from, clear])
	var lamps := 0
	for c: Color in cols:
		if c == Palette.SCUM_HAZARD:
			lamps += 1
	_check("three beacon lamps lie on top", lamps == 3 * 65, "%d points" % lamps)
	den.free()
