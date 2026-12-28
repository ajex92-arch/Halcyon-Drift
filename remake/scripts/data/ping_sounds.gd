class_name PingSounds
extends RefCounted
## WHAT THIS IS: the sound table of the team pings: one short made-up cue for each of the five kinds of ping (Look here,
## Attack, Defend, Retreat, Danger) and one each for "On my way" (accept) and "Can't" (refuse), and the function that
## bakes any of them into a sound. Every cue is done within 0.25 seconds, so a spoken call can follow it. A kind also has
## a quiet twin at half loudness, played for a merged repeat of the same ping. Every number is in CUES, so a retune is a
## one-line edit.
##
## HOW IT WORKS: only constants and static functions. A cue is a list of layers. A layer is either a note, a Dictionary
## {"hz" (pitch), "dur" (seconds), "wave" (sine, square, saw or triangle), "peak" (loudness 0..1), "slide" (Hz the pitch
## bends by over the note), "at" (the second it starts)} made with SfxSynth.tone(), or a burst of hiss {"noise": true,
## "dur", "peak", "at"} made with SfxSynth.noise(). bake() makes each layer, puts the silence of "at" in front of it
## (SfxSynth.delayed) and mixes the layers (SfxSynth.bake). A two-note cue's second note starts at the first note's length
## plus the gap, so the audible gap between the notes is exactly the gap. The quiet twin has every peak multiplied by
## SOFT_GAIN. The pings' cues are never limited in how often they play (Sfx.MIN_GAP has no ping entry), so a flood of
## Danger pings is heard in full.
##
## WHO USES IT: Sfx._ready() bakes the twelve sounds from it (cue_name() gives the names it plays them under); PingCues
## names the cue of a ping with the same names; tests/ping_marks_b_check.gd reads the table and bakes the same sounds.

## The seven cues, in the order Sfx bakes them.
const IDS := ["look", "attack", "defend", "retreat", "danger", "accept", "refuse"]
## The cues that have a quiet twin (the five kinds of ping; accept and refuse have none).
const SOFT_IDS := ["look", "attack", "defend", "retreat", "danger"]
## How loud the quiet twin is, as a share of the cue: every peak is multiplied by this.
const SOFT_GAIN := 0.5
## The layers of each cue. Peaks are the first proposal (no loudness was ever tried by ear): Danger is the loudest.
const CUES := {
	"look": [
		{"hz": 1000.0, "dur": 0.06, "wave": "sine", "peak": 0.05, "slide": 0.0, "at": 0.0},
	],
	"attack": [
		{"hz": 880.0, "dur": 0.05, "wave": "square", "peak": 0.06, "slide": 0.0, "at": 0.0},
		{"hz": 660.0, "dur": 0.05, "wave": "square", "peak": 0.06, "slide": 0.0, "at": 0.08},
	],
	"defend": [
		{"hz": 360.0, "dur": 0.12, "wave": "triangle", "peak": 0.07, "slide": 0.0, "at": 0.0},
		{"hz": 360.0, "dur": 0.08, "wave": "triangle", "peak": 0.07, "slide": 0.0, "at": 0.16},
	],
	"retreat": [
		{"hz": 700.0, "dur": 0.22, "wave": "sine", "peak": 0.06, "slide": -350.0, "at": 0.0},
	],
	"danger": [
		{"hz": 600.0, "dur": 0.08, "wave": "saw", "peak": 0.10, "slide": 0.0, "at": 0.0},
		{"hz": 600.0, "dur": 0.08, "wave": "saw", "peak": 0.10, "slide": 0.0, "at": 0.13},
		{"noise": true, "dur": 0.03, "peak": 0.06, "at": 0.0},
	],
	"accept": [
		{"hz": 600.0, "dur": 0.12, "wave": "sine", "peak": 0.06, "slide": 300.0, "at": 0.0},
	],
	"refuse": [
		{"hz": 180.0, "dur": 0.06, "wave": "square", "peak": 0.07, "slide": 0.0, "at": 0.0},
		{"hz": 180.0, "dur": 0.06, "wave": "square", "peak": 0.07, "slide": 0.0, "at": 0.10},
	],
}


## The name the cue `id` is played under (Events.cue and Sfx's sounds): "ping_look", or with `soft` the quiet twin's
## "ping_look_soft".
static func cue_name(id: String, soft: bool) -> String:
	return "ping_" + id + ("_soft" if soft else "")


## When cue `id` ends, in seconds: the end of its last layer (start plus length). 0 for a name that is not a cue.
static func end_of(id: String) -> float:
	var table: Array = CUES.get(id, [])
	var end := 0.0
	for l: Dictionary in table:
		end = maxf(end, float(l["at"]) + float(l["dur"]))
	return end


## Bake cue `id` into a sound (the quiet twin when `soft`), drawing the hiss's random numbers from `rng` (Sfx passes its
## own generator, seeded for these sounds only, and the check passes one seeded 1). Every layer is made with SfxSynth,
## shifted to its start with SfxSynth.delayed and mixed with SfxSynth.bake. A name that is not a cue gives an empty sound.
static func bake(id: String, soft: bool, rng: RandomNumberGenerator) -> AudioStreamWAV:
	# Step 1: the loudness share of this sound.
	var gain := SOFT_GAIN if soft else 1.0
	var table: Array = CUES.get(id, [])
	# Step 2: make each layer and shift it to its start.
	var layers: Array = []
	for l: Dictionary in table:
		var samples := PackedFloat32Array()
		if l.has("noise"):
			samples = SfxSynth.noise(float(l["dur"]), float(l["peak"]) * gain, rng)
		else:
			samples = SfxSynth.tone(float(l["hz"]), float(l["dur"]), str(l["wave"]), float(l["peak"]) * gain, float(l["slide"]))
		layers.append(SfxSynth.delayed(samples, float(l["at"])))
	# Step 3: mix them into one sound.
	return SfxSynth.bake(end_of(id), layers)
