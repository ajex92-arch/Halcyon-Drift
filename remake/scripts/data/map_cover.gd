class_name MapCover
extends RefCounted
## WHAT THIS IS: the plan of the map's cover: where the gas clouds and the
## hidden pockets are. A cover patch is a place on the map where ships can hide:
## a ship standing in it is not seen by the other team from outside (the fog of
## war's cover rule, see VisionCover), while shots and ships pass through it
## freely. A gas cloud is open space; a hidden pocket is a small room ringed by
## rocks, and a ship that fires from either is seen by everyone for 2 seconds.
## DESIGN.md A4.
##
## HOW IT WORKS: Halcyon's half is authored in the map file's cover list
## (MapLayout.PLAN_COVER) and the other half is the partner of the first (the
## copy by the plan's symmetry, MapLayout.partner(): the mirror image across
## x = MapLayout.CX on the standard map), like the rest of the map, so neither
## team gets better cover. Each patch is an ellipse: its middle `pos` and its
## whole `size` (width, height), in world units, turned by `rot_deg` whole
## degrees. Vision turns an ellipse into whole fog cells (the cells whose
## centres lie inside it) when it is set up. On the standard map clouds lie in
## the jungle, in open ground beside the rock fields; pockets sit in the
## jungle's rock nooks that a small ship can reach. All keep well clear of
## every lane line, ore node, turret slot, camp and mothership
## (tests/cover_check.gd checks this on the finished map).
##
## To move or add a patch: change the map file's cover list, then run
## tests/cover_pick.gd (with --pockets for nooks) to see good spots and
## tests/cover_check.gd to check the rules.
##
## WHO USES IT: Vision.setup() reads patches() and marks the cells; CoverView
## and the Minimap draw the patches from Vision; tests/cover_check.gd reads
## patches().

## The kind name of a gas cloud.
const CLOUD := "cloud"
## The kind name of a hidden pocket.
const POCKET := "pocket"


## Every patch on the map, as dictionaries {"id", "kind", "pos", "size",
## "rot_deg"}: Halcyon's clouds, their copies for Vhorr (the id ends in "_m"),
## then Halcyon's pockets and theirs. A copy has the position
## MapLayout.partner() gives and the same size; its rotation is the source's under
## the half-turn and the source's negative under the mirror (a reflection turns
## the angle over). Vision.setup() adds them in this order, so a patch's number
## is its place in this list, counting from 1.
static func patches() -> Array:
	var out: Array = []
	for kind: String in [CLOUD, POCKET]:
		for c: Dictionary in MapLayout.PLAN_COVER:
			if c["kind"] == kind:
				out.append({"id": c["id"], "kind": kind, "pos": c["pos"], "size": c["size"], "rot_deg": int(c.get("rot_deg", 0))})
		for c: Dictionary in MapLayout.PLAN_COVER:
			if c["kind"] == kind:
				var rot := int(c.get("rot_deg", 0))
				if MapLayout.SYMMETRY != "half_turn":
					rot = -rot
				out.append({"id": str(c["id"]) + "_m", "kind": kind, "pos": MapLayout.partner(c["pos"]), "size": c["size"], "rot_deg": rot})
	return out
