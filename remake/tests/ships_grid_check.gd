extends Node
## WHAT THIS IS: the check of the hangar's Ships tab grid (the Ships grid lane). The tab sorts the hulls of Ships.ORDER into
## their classes (Strike craft, Corvettes, Frigates, Capital ships), puts a heading over each class and lays each class out
## in as many columns as fit (up to three), so the tab holds any number of hulls: the ten of today, and the twelve there are
## when the Light Bomber and the Heavy Bomber are listed too.
##
## HOW IT WORKS: it reads HangarShips through its script (load) and asks the script's method list for the four functions of
## the grid (groups, columns_for, row_count, build_list), so the check parses on a game without them and is then red on its
## own FAIL lines. It makes two lists of hull ids from Ships.ORDER and the two bomber rows of Ships.HULLS: BASE (Ships.ORDER
## without the two) and FULL (BASE and the two), whatever Ships.ORDER holds, so it does not wait for the listing. Groups (a)
## to (d) call the pure functions with no hangar (the two lists, five widths of the card row). Group (e) needs the real hangar
## of the human's HUD (the row passes --force-hud): it builds the real Ships tab (two controls), then builds each list with
## build_list() and reads the hangar's content column: a heading label and a grid of cards for each class, the columns, the
## card widths and the keys ship:<id> of the cards; it ends by putting the real tab back. It reads the nodes' own columns and
## widths, never a picture, and uses no timing. EXPECTED_CHECKS is the number of checks the run must make: 1 api + 3 groups
## + 2 columns + 3 rows + 6 built = 15. A different count is itself a failure, so a check that quietly stops running cannot
## pass.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --role=pilot --bot=input --force-hud --test=ships_grid_check
##
## HOW TO READ THE OUTPUT: a "ships_grid_check: FAIL <what>" line for each difference, then
## "ships_grid_check: N checks, K failures" (and, only when K is 0, "ships_grid_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=ships_grid_check; a check list may run it. It opens the human pilot's hangar and
## builds the Ships tab with lists of its own, so it is only for this check.

## How many checks one run must make (1 api + 3 groups + 2 columns + 3 rows + 6 built).
const EXPECTED_CHECKS := 15
## The two bomber hulls: rows of Ships.HULLS, listed in Ships.ORDER or not.
const EXTRA_IDS := ["bomber_light", "bomber_heavy"]
## The functions of HangarShips this check needs.
const API := ["groups", "columns_for", "row_count", "build_list"]
## The most columns a group may take (the layout the proposal makes; typed here, not read from the game).
const MAX_COLS := 3
## The narrowest a card may be (pixels) in a group of three columns (typed here the same way).
const MIN_CARD_W := 280.0
## The widths (pixels) of the card row the pure functions are asked about: the narrowest the hangar allows, one pixel under
## and exactly at the width three columns of 280 need, a common window's and a wide one's.
const ROOMS := [600.0, 855.0, 856.0, 1080.0, 1700.0]
## The answers of columns_for: [cards in the group, width of the card row, columns].
const ANSWERS := [[1, 1080.0, 2], [2, 1080.0, 2], [3, 1080.0, 3], [4, 1080.0, 2], [5, 1080.0, 3], [6, 1080.0, 3], [7, 1080.0, 3], [10, 1080.0, 3], [6, 855.0, 2], [6, 856.0, 3], [6, 600.0, 2], [4, 600.0, 2], [3, 600.0, 2], [1, 600.0, 2]]

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0
## The script of HangarShips (set by setup()).
var _lib: Script
## The hull ids of Ships.ORDER without the two bomber hulls.
var _base: Array = []
## The same and the two bomber hulls.
var _full: Array = []
## What went wrong when the FULL list was built on the hangar ("" = nothing; "not built" until it was tried).
var _twelve := "not built"


## main.gd calls this once, right after the World is built. Run every group, print the verdict and quit.
func setup(w: World) -> void:
	world = w
	_lib = load("res://scripts/ui/hangar_ships.gd") as Script
	_lists()
	_group_api()
	_group_groups()
	_group_columns()
	_group_rows()
	_group_built()
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("ships_grid_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("ships_grid_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("ships_grid_check: 0 failures")
	get_tree().quit()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("ships_grid_check: FAIL %s" % what)


## Make the BASE and FULL lists of hull ids (see the top of the file).
func _lists() -> void:
	_base = []
	for id: String in Ships.ORDER:
		if not EXTRA_IDS.has(id):
			_base.append(id)
	_full = _base.duplicate()
	for id: String in EXTRA_IDS:
		_full.append(id)


## True when HangarShips has a function called `fn`.
func _has(fn: String) -> bool:
	for m: Dictionary in _lib.get_script_method_list():
		if String(m["name"]) == fn:
			return true
	return false


## Group (a), 1 check: the four functions of the grid exist.
func _group_api() -> void:
	var missing: Array = []
	for fn: String in API:
		if not _has(fn):
			missing.append(fn)
	_expect(missing.is_empty(), "api: HangarShips lacks %s" % str(missing))


## Group (b), 3 checks: groups() puts every hull of a list in its class once, the classes in rising size order and the hulls
## in list order (the ten, then the twelve); and the twelve make the classes the hull table says, each with a heading of its
## own.
func _group_groups() -> void:
	var m10 := _partition(_base)
	_expect(m10 == "", "groups ten: %s" % m10)
	var m12 := _partition(_full)
	_expect(m12 == "", "groups twelve: %s" % m12)
	var want := [0, 0, 0, 0]
	for id: String in _full:
		if Ships.HULLS.has(id):
			want[clampi(int(Ships.HULLS[id]["size"]), 0, 3)] += 1
	var got := [0, 0, 0, 0]
	var heads: Array = []
	if _has("groups"):
		var gs: Array = _lib.call("groups", _full)
		for g: Dictionary in gs:
			got[clampi(int(g["size"]), 0, 3)] = (g["ids"] as Array).size()
			heads.append(String(g["heading"]))
	var distinct := not heads.is_empty()
	for i in heads.size():
		if String(heads[i]) == "" or heads.find(heads[i]) != i:
			distinct = false
	var classes := 0
	for n: int in want:
		if n > 0:
			classes += 1
	_expect(got == want and heads.size() == classes and distinct, "groups classes: hulls per class %s, want %s; headings %s" % [str(got), str(want), str(heads)])


## Group (c), 2 checks: columns_for() gives the typed answers (4 cards sit 2 and 2, 6 sit 3 and 3, three columns only from
## 856 pixels, a lone card as wide as its neighbours), and for every count 0 to 14 and every width in ROOMS it gives 1 to 3
## columns, a card wide enough when there are three, and no more rows than the flat two-column grid.
func _group_columns() -> void:
	var wrong: Array = []
	var broken: Array = []
	if _has("columns_for"):
		for a: Array in ANSWERS:
			var got := int(_lib.call("columns_for", int(a[0]), float(a[1])))
			if got != int(a[2]):
				wrong.append("%d cards in %d px: %d, want %d" % [int(a[0]), int(a[1]), got, int(a[2])])
		for room: float in ROOMS:
			for count in 15:
				var cols := int(_lib.call("columns_for", count, room))
				var narrow := floorf((room - float(cols - 1) * 8.0) / float(maxi(cols, 1))) < MIN_CARD_W
				var rows := ceili(float(count) / float(maxi(cols, 1)))
				if cols < 1 or cols > MAX_COLS or (cols > 2 and narrow) or rows > ceili(float(count) / 2.0):
					broken.append("%d cards in %d px: %d columns" % [count, int(room), cols])
	else:
		wrong.append("columns_for() is missing")
		broken.append("columns_for() is missing")
	_expect(wrong.is_empty(), "columns answers: %d wrong, at most three shown: %s" % [wrong.size(), str(wrong.slice(0, 3))])
	_expect(broken.is_empty(), "columns invariants: %d wrong, at most three shown: %s" % [broken.size(), str(broken.slice(0, 3))])


## Group (d), 3 checks: row_count() of the twelve is the ten's at a wide card row (the two bombers cost no row), at most one
## more at the narrowest, and never above the six rows of the flat two-column grid; and never under the floor of the hull
## table (each class's hulls over MAX_COLS, rounded up: 5 rows for the ten and for the twelve), so a constant answer fails.
func _group_rows() -> void:
	var r := {}
	if _has("row_count"):
		for room: float in ROOMS:
			r["b%d" % int(room)] = int(_lib.call("row_count", _base, room))
			r["f%d" % int(room)] = int(_lib.call("row_count", _full, room))
	var least := [0, 0]
	for li in 2:
		var per := [0, 0, 0, 0]
		for id: String in (_base if li == 0 else _full):
			if Ships.HULLS.has(id):
				per[clampi(int(Ships.HULLS[id]["size"]), 0, 3)] += 1
		for k: int in per:
			least[li] += ceili(float(k) / float(MAX_COLS))
	var wide_b := int(r.get("b1080", -1))
	var wide_f := int(r.get("f1080", -1))
	_expect(wide_b >= int(least[0]) and wide_f == wide_b, "rows wide: %d rows for the ten hulls and %d for the twelve at 1080 px, want the same and at least %d" % [wide_b, wide_f, int(least[0])])
	var narrow_b := int(r.get("b600", -1))
	var narrow_f := int(r.get("f600", -1))
	_expect(narrow_b >= int(least[0]) and narrow_f >= int(least[1]) and narrow_f <= narrow_b + 1, "rows narrow: %d rows for the ten hulls and %d for the twelve at 600 px, want at most one more and at least %d and %d" % [narrow_b, narrow_f, int(least[0]), int(least[1])])
	var worst := 0
	for room: float in ROOMS:
		worst = maxi(worst, int(r.get("f%d" % int(room), 99)))
	_expect(worst >= int(least[1]) and worst <= 6, "rows flat: the twelve hulls need up to %d rows, want %d to 6 (the flat two-column grid)" % [worst, int(least[1])])


## Group (e), 6 checks on the real hangar (needs --force-hud): two controls (the real Ships tab has a card for every hull of
## Ships.ORDER, and every card has a footer after the refresh), then the tab built for the ten and for the twelve (a heading
## and a grid for each class, every hull's card once, in its class's grid), the twelve's grids (columns, card width, fit in
## the row) and the twelve's headings. It puts the real tab back at the end.
func _group_built() -> void:
	var hud := get_tree().root.find_child("Hud", true, false) as Hud
	if hud == null or world.human == null:
		print("ships_grid_check: FAIL no HUD or no human seat (the row needs --role=pilot --force-hud)")
		failures += 1
		return
	hud._open_hangar()
	var hg: Hangar = hud.hangar
	hg._set_tab("Ships")
	var missing: Array = []
	for id: String in Ships.ORDER:
		if not hg._cards.has("ship:" + id):
			missing.append(id)
	_expect(missing.is_empty(), "control tab cards: the real Ships tab has no card for %s" % str(missing))
	var bare := 0
	for key: String in hg._cards:
		var card := hg._cards[key] as CardButton
		if card != null and key.begins_with("ship:") and not card.foot.visible:
			bare += 1
	_expect(bare == 0, "control footers: %d ship cards show no footer after the refresh" % bare)
	var ten := _built(hg, _base)
	_expect(ten == "", "built ten: %s" % ten)
	_twelve = _built(hg, _full)
	_expect(_twelve == "", "built twelve: %s" % _twelve)
	var geo := _geometry(hg)
	_expect(geo == "", "built geometry: %s" % geo)
	var heads := _headings(hg)
	_expect(heads == "", "built headings: %s" % heads)
	hg._set_tab("Ships")
	hud._close_others(null)


# --- helpers ----------------------------------------------------------------------------

## "" when groups() of the hull ids `ids` puts each of them in exactly one class, the classes in rising size order and each
## class's hulls in the order of `ids`, each hull in the class its table row says; else the first thing that is wrong.
func _partition(ids: Array) -> String:
	if not _has("groups"):
		return "groups() is missing"
	var gs: Array = _lib.call("groups", ids)
	var seen: Array = []
	var last_cls := -1
	for g: Dictionary in gs:
		var cls := int(g["size"])
		if cls <= last_cls:
			return "class %d comes after class %d" % [cls, last_cls]
		last_cls = cls
		var last_at := -1
		for id: String in (g["ids"] as Array):
			if int(Ships.HULLS[id]["size"]) != cls:
				return "%s is in class %d" % [id, cls]
			var at := ids.find(id)
			if at <= last_at:
				return "%s is out of order in class %d" % [id, cls]
			last_at = at
			seen.append(id)
	if seen.size() != ids.size():
		return "%d of the %d hulls are placed" % [seen.size(), ids.size()]
	for id: String in ids:
		if seen.count(id) != 1:
			return "%s is placed %d times" % [id, seen.count(id)]
	return ""


## Take every child out of hangar `hg`'s content column and forget its cards, at once (a queue_free alone leaves the old
## children there until the end of the frame).
func _clear(hg: Hangar) -> void:
	for c in hg._content.get_children():
		hg._content.remove_child(c)
		c.queue_free()
	hg._cards.clear()


## "" when build_list() of `ids` on hangar `hg` makes, in the content column, a heading label and then a grid for each class
## of groups(), every hull's card once, in its class's grid and in order, and no other card; else the first thing wrong.
func _built(hg: Hangar, ids: Array) -> String:
	if not (_has("build_list") and _has("groups")):
		return "build_list() or groups() is missing"
	_clear(hg)
	_lib.call("build_list", hg, ids)
	var gs: Array = _lib.call("groups", ids)
	var kids := hg._content.get_children()
	if kids.size() != gs.size() * 2:
		return "%d children in the content column, want %d (a heading and a grid for each of %d classes)" % [kids.size(), gs.size() * 2, gs.size()]
	for i in gs.size():
		var head := kids[i * 2] as Label
		var grid := kids[i * 2 + 1] as GridContainer
		if head == null or grid == null:
			return "children %d and %d are not a heading and a grid" % [i * 2, i * 2 + 1]
		var group_ids: Array = (gs[i] as Dictionary)["ids"]
		if grid.get_child_count() != group_ids.size():
			return "grid %d holds %d cards, want %d" % [i, grid.get_child_count(), group_ids.size()]
		for j in group_ids.size():
			var key := "ship:" + String(group_ids[j])
			if not hg._cards.has(key) or grid.get_child(j) != hg._cards[key]:
				return "%s is not card %d of grid %d" % [key, j, i]
	if hg._cards.size() != ids.size():
		return "%d cards, want %d" % [hg._cards.size(), ids.size()]
	return ""


## "" when every grid of the twelve-hull tab, as it stands, has the columns columns_for() gives for its cards in the card
## row (1 to 3 of them), cards of the width the hangar gives that many columns, wide enough when there are three, and fits the
## row; else the first thing wrong.
func _geometry(hg: Hangar) -> String:
	if _twelve != "":
		return "the twelve hulls were not built: %s" % _twelve
	var room := hg._card_width(1)
	var kids := hg._content.get_children()
	var gi := 0
	for i in range(1, kids.size(), 2):
		var grid := kids[i] as GridContainer
		var n := grid.get_child_count()
		var cols := grid.columns
		var want := int(_lib.call("columns_for", n, room))
		if cols != want or cols < 1 or cols > MAX_COLS:
			return "grid %d has %d columns for %d cards in %d px, want %d" % [gi, cols, n, int(room), want]
		var w := hg._card_width(cols)
		if cols > 2 and w < MIN_CARD_W:
			return "grid %d: %d columns make cards %d px wide, under %d" % [gi, cols, int(w), int(MIN_CARD_W)]
		if float(cols) * w + float(cols - 1) * 8.0 > room + 0.5:
			return "grid %d: %d cards of %d px do not fit %d px" % [gi, cols, int(w), int(room)]
		for c: Node in grid.get_children():
			if absf((c as Control).custom_minimum_size.x - w) > 0.5:
				return "grid %d: a card is %d px wide, want %d" % [gi, int((c as Control).custom_minimum_size.x), int(w)]
		gi += 1
	return ""


## "" when the heading labels of the twelve-hull tab read the class headings of groups() in capitals; else what is wrong.
func _headings(hg: Hangar) -> String:
	if _twelve != "":
		return "the twelve hulls were not built: %s" % _twelve
	var gs: Array = _lib.call("groups", _full)
	var kids := hg._content.get_children()
	for i in gs.size():
		var head := kids[i * 2] as Label
		var want := String((gs[i] as Dictionary)["heading"]).to_upper()
		if head == null or want == "" or head.text != want:
			return "heading %d reads [%s], want [%s]" % [i, "" if head == null else head.text, want]
	return ""
