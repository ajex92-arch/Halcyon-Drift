extends Node
## WHAT THIS IS: the check that the Crash Couch is gone. The pilot gear item chair_crash ("Crash Couch",
## collision damage halved) is no longer sold: Items.ITEMS no longer holds it, and the gear shop refuses an id
## it no longer sells with a plain answer instead of failing on it (an old recording can still ask for it, and
## its replay then counts a command difference). Two controls pass on any game: the other three chairs are
## still in Items.ITEMS, and a Racing Seat still buys.
##
## HOW IT WORKS: it builds the normal match with no pilots and freezes it (no physics), makes two pilot records of
## its own (team 0, seats 3 and 4, 2,000 credits each) and calls PilotProfile.buy_gear() on them, the hangar's own
## call. It reads the answers as text, so it parses on a game that still has the couch and is then red on its own
## FAIL lines. It uses no randomness and no timing. EXPECTED_CHECKS is the number of checks the run must make (4);
## a different count is itself a failure.
##
## HOW TO RUN IT ("godot" is the Godot console program, started from the folder that holds remake/):
##   godot --headless --path remake -- --auto --all-ai --no-pilots --no-jungle --no-admiral-ai --test=crash_couch_check
##
## HOW TO READ THE OUTPUT: a "crash_couch_check: FAIL <what>" line for each difference, then
## "crash_couch_check: N checks, K failures" (and, only when K is 0, "crash_couch_check: 0 failures").
##
## WHO USES IT: main.gd loads it for --test=crash_couch_check; a check list may run it. It adds pilot records to the
## match it builds, so it is only for this check.

## How many checks one run must make (2 removal checks + 2 controls).
const EXPECTED_CHECKS := 4

## The running match (set by setup()).
var world: World
## How many checks were made.
var checks := 0
## How many went wrong.
var failures := 0


## main.gd calls this once, right after the World is built. Freeze the match and start the run on the next frame.
func setup(w: World) -> void:
	world = w
	world.set_physics_process(false)
	_run.call_deferred()


## Count one check and say what went wrong when `ok` is false.
func _expect(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("crash_couch_check: FAIL %s" % what)


## Run the checks, print the verdict and quit.
func _run() -> void:
	for _i in 5:
		await get_tree().process_frame
	# The couch is gone, and asking for it is refused with a plain answer.
	_expect(not Items.ITEMS.has("chair_crash"), "couch gone: Items.ITEMS still holds chair_crash")
	var p := _pilot(3)
	var r := p.buy_gear("chair_crash")
	_expect(r == "That item is not sold", "couch refused: answered [%s], want [That item is not sold]" % r)
	# The controls: the other chairs stay, and one of them still buys (a second pilot record, so the first one's
	# answer cannot block it).
	var others := Items.ITEMS.has("chair_racing") and Items.ITEMS.has("chair_eject") and Items.ITEMS.has("chair_command")
	_expect(others, "control other chairs: racing %s, eject %s, command %s" % [str(Items.ITEMS.has("chair_racing")), str(Items.ITEMS.has("chair_eject")), str(Items.ITEMS.has("chair_command"))])
	var q := _pilot(4)
	var r2 := q.buy_gear("chair_racing")
	_expect(r2 == "", "control racing seat buys: answered [%s], want []" % r2)
	if checks != EXPECTED_CHECKS:
		failures += 1
		print("crash_couch_check: FAIL check count %d, expected %d" % [checks, EXPECTED_CHECKS])
	print("crash_couch_check: %d checks, %d failures" % [checks, failures])
	if failures == 0:
		print("crash_couch_check: 0 failures")
	get_tree().quit()


## A docked pilot record of team 0 in seat `seat` with 2,000 credits and no gear, added to the match.
func _pilot(seat: int) -> PilotProfile:
	var p := PilotProfile.new("Crash couch check %d" % seat, 0, seat, false)
	p.credits = 2000.0
	world.profiles.append(p)
	return p
