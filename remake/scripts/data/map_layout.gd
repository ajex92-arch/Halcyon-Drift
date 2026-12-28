class_name MapLayout
extends RefCounted
## WHAT THIS IS: the hand-made plan of the battlefield ("theater"): how big
## it is, where the motherships start, where the three lanes run, and where
## the ore nodes, monster camps and jungle entrances are. DESIGN.md A4.
##
## HOW IT WORKS: the plan is read from a map file by MapPlan (the standard
## map's file is data/maps/standard.json) and this class shows the active plan's
## numbers under the names below (W, H, LANES, NODES and so on), so every reader
## keeps reading MapLayout.W and the like. Until use_plan() picks another plan
## the active plan is the standard map. Aurelian's half is authored in the file;
## MapBuilder makes Vhorr's half from it with the plan's symmetry, so neither
## side gets a better map. There are two symmetries: "mirror" flips left to right
## across the centre line x = CX, like a reflection (the standard map), and
## "half_turn" turns the map through half a circle about its centre, so the
## top lane's partner is the bottom lane. partner() gives the other half's copy
## of a point under either one. Lanes are shared polylines from Aurelian's
## mothership to Vhorr's (a "polyline" is a path of straight pieces joining the
## listed points in order). Asteroids are generated around this skeleton by
## MapBuilder from SEED, or come written out in the plan. Positions are in world
## units (1 world unit is about one pixel at normal zoom). (0, 0) is the top-left
## corner: x grows to the right and y grows downward, so the "top" lane has small
## y values.
##
## WHO USES IT: MapBuilder and its parts (MapBuilderNodes, MapBuilderJungle,
## MapBuilderWalls, MapBuilderFill, MapBuilderRoute) build the map from it;
## MapInfo, MapDecor, the Minimap and the CameraRig read the sizes and
## lanes; WorldSetup sizes the spatial hashes (grids for finding nearby
## units) with W and H; Vision sizes its grid; ResourceNode reads the ore
## numbers; Mulberry and AsteroidField start from SEED; the AI (AdmiralLanes,
## PilotGoals, TeamSiege), MinionDirector and WorldQueries walk the lanes.
##
## To change the standard map: change its map file, then check that the
## jungle chokes still stop big ships and that strike craft can still reach
## every camp (tests/map_check.gd and tests/cover_check.gd).

## The standard map's plan, read once from its file.
static var _standard: MapPlan = MapPlan.load_standard()
## The plan in use now: the standard one until use_plan() picks another.
static var _plan: MapPlan = _standard

## The map's width (world units).
static var W: float = _plan.w
## The map's height (world units).
static var H: float = _plan.h
## The x of the map's centre line (W / 2). Under the mirror symmetry Vhorr's
## half is Aurelian's half mirrored across it.
static var CX: float = _plan.w / 2.0
## The y of the map's horizontal middle line (H / 2). On the standard map both
## motherships start on it and the mid lane runs along it; the top and bottom
## lanes lie the same distance above and below it.
static var CY: float = _plan.h / 2.0
## The "seed" number that starts the map's random number sequence, so the
## generated asteroids come out the same in every match (MapBuilder; the
## asteroid shapes use SEED + 77).
static var SEED: int = _plan.rng_seed

## Where each mothership starts, by team (0 Aurelian, 1 Vhorr): its
## position and its facing, an angle in radians (0 = pointing right, PI =
## pointing left, so they face each other).
static var MOTHERSHIPS: Array = _plan.motherships
## No random asteroids within this distance (world units) of a mothership's
## starting spot, so each base has open space. MapDecor draws this circle
## faintly in the team colour.
static var BASE_CLEAR_RADIUS: float = _plan.base_clear_radius

## Lane polylines run Aurelian -> Vhorr. half = corridor half-width.
## lane id -> label (the name players see), half (half the corridor's
## width, in world units: on the standard map the top and bottom lanes are 1800
## wide, the mid lane 5400) and points (the polyline). All three lanes start at
## Aurelian's mothership and end at Vhorr's. On the standard map the middle lane
## has a small bend around the centre, and the top and bottom lanes lie 11400
## above and below the middle line, which leaves a rock field 3300 deep outside
## each of them, along the map's edge.
static var LANES: Dictionary = _plan.lanes
## The lane ids in their usual order, top to bottom.
const LANE_ORDER := ["top", "mid", "bot"]

## The nodes: the ore nodes of the jungle (listed in NODES) and the turret sites in the lanes (made by lane_sites()). A
## node is a round area (NODE_RADIUS) with turret slots next to it; an ore node
## also holds ore rocks that mining drones harvest. The kinds:
##   "jungle_team"    an ore node in the jungle that belongs to one team: only
##                    that team may build its turret (PD only). Authored for
##                    Aurelian and copied for Vhorr by the plan's symmetry.
##   "jungle_shared"  an ore node in the jungle on the centre line, shared:
##                    either team may build its turret (PD only). Made once.
##   "outer"          a lane turret site, the one of the team's three on a lane
##                    that lies nearest the lane's middle, with no ore: only
##                    that team may build there. One turret slot. Not in NODES:
##                    lane_sites() makes it.
##   "inner"          the team's middle lane turret site on a lane (see
##                    "outer").
##   "inhibitor"      the team's lane turret site nearest its mothership (see
##                    "outer").
## Fields:
##   id, name   the node's id and the name players see. A copy for Vhorr
##              gets "cin" instead of "h" in its id and "Cinder" instead of
##              "Halcyon" in its name (Halcyon's own copy gets "hal"); see
##              copy_id().
##   pos        its centre [world units]
##   kind       one of the kinds above
##   lane       the lane it sits on, or the lane its jungle lies by
##   value      ore multiplier: each rock holds ORE_PER_ROCK x value and
##              regrows ORE_REGEN x value per second
##   slots      how many turrets can stand there
##   ore        how many ore rocks it has (a node without this field has
##              ORE_ROCKS); 0 for a turret site
##   gate       (jungle nodes) the index in ENTRANCES of the gate whose inside
##              point the node's road starts from; the road and the node's ore
##              rocks leave a straight lane between them free of rocks
##   slot_dir   (optional) the direction from the node's centre to its first
##              turret slot; without it the slots face the nearest lane
## There are 8 ore nodes, all in the jungle: 2 per team ("jungle_team", one in
## the top jungle and one in the bottom jungle) and 4 shared ("jungle_shared",
## two in each jungle, on the centre line); the 18 turret sites in the lanes (an
## "outer", an "inner" and an "inhibitor" for each team on each lane) are made by
## lane_sites(). There is no turret site in the middle of a lane.
static var NODES: Array = _plan.nodes
## The size of a node's area (world units): its ore rocks lie inside this
## circle, normal asteroids are kept out of it, and the turret slots sit
## just outside it (140 further out).
const NODE_RADIUS := 560.0
## Ore rocks per node that has no "ore" field of its own in NODES.
const ORE_ROCKS := 5
## Ore in one full rock, before the node's value multiplier (1 ore is
## worth 1 credit when a drone brings it home).
const ORE_PER_ROCK := 1200.0
## Ore each rock regrows per second (times the node's value), up to full.
const ORE_REGEN := 6.0

## Monster camps on Aurelian's side (top-left and bottom-left quadrants).
## id, type (a camp type from Jungle.CAMPS: "gunship" or "carrier"), pos
## [world units] and quad ("tl" = top-left quarter, "bl" = bottom-left).
## Under the mirror symmetry the copies become "tr" and "br" (ids like
## "tr_a"); under the half-turn, "tl" becomes "br" and "bl" becomes "tr"
## (partner_quad()).
static var CAMPS: Array = _plan.camps
## The camps on the centre line (x = CX), one in the top jungle and one in the
## bottom jungle, which the two halves share: each is made once, not mirrored
## (a mirror copy would stand on top of it). Same fields as CAMPS; quad "tc" =
## top centre, "bc" = bottom centre. MapBuilderJungle links each into its
## half's winding paths, and the mirror copies of those paths join the two
## halves of the jungle across the centre line there.
static var CAMPS_CENTRE: Array = _plan.camps_centre
## The extra camps of the "camp4" variant (fork teamfights_jungle, idea D7):
## one more camp per quadrant on Halcyon's side, between the lane-side
## clearing (tl_a / bl_a) and the centre (tl_c / bl_c), in the open part of
## the jungle. MapBuilderJungle adds them to CAMPS ONLY while
## Game.variant("camp4") is on (the map is then built differently); with it
## off this list is never read. Same fields as CAMPS; the type is the
## existing medium camp, the carrier.
static var CAMPS_EXTRA: Array = _plan.camps_extra
## Asteroids are kept at least this far (world units) from each camp's
## spot (MapBuilderJungle).
const CAMP_CLEAR_RADIUS := 650.0

## Jungle entrances on Aurelian's side: `lane` is a point on the corridor
## centreline, `inside` is just inside the jungle. The path between them
## passes a choke 70 u wide (strike craft only).
## ("u" = world units; a "choke" is a narrow gap between rocks.) `quad`
## says which jungle quarter the entrance leads into. An entry may carry
## `partner_closed` true: the entrance's partner is shut by a drawn rock, so the
## plan step makes no partner entrance for it.
static var ENTRANCES: Array = _plan.entrances

## The active plan's symmetry: "mirror" (the standard map) or "half_turn".
static var SYMMETRY: String = _plan.symmetry
## Each lane's partner lane under the active symmetry (lane id to lane id): the
## lane itself under the mirror, the top lane for the bottom lane (and the
## other way round) under the half-turn.
static var LANE_PARTNER: Dictionary = _plan.lane_partner
## Which parts of the map the map maker generates from SEED ("jungle", "edge",
## "walls", "fill" to true or false); a part that is false comes from the plan.
static var GENERATE: Dictionary = _plan.generate
## The plan's own lane turret sites (empty on the standard map, whose sites are
## placed at fractions of each lane's length).
static var PLAN_SITES: Array = _plan.sites
## The plan's stations, one per lane (empty on the standard map): where each
## lane's defense post stands.
static var PLAN_STATIONS: Array = _plan.stations
## The cover patches the plan authors (MapCover turns them into patches()).
static var PLAN_COVER: Array = _plan.cover
## The rocks the plan writes out, each [x, y, radius, kind]; each gets a
## partner copy when the map is built (empty on the standard map).
static var PLAN_ROCKS: Array = _plan.rocks
## The rocks the plan writes out that have no partner (empty on the standard map).
static var PLAN_ROCKS_UNPAIRED: Array = _plan.rocks_unpaired
## The pebbles the plan writes out, each [x, y, radius]; each gets a half-turn
## partner copy after every other rock when the map is built (empty on the
## standard map).
static var PLAN_PEBBLES: Array = _plan.pebbles
## How big the plan's turrets are as a multiple of the usual size (1.0 on the standard
## map): Turret.setup() multiplies its radius by it, so the hit area grows with the
## turret. The plan's `scales` key gives it in thousandths.
static var TURRET_SCALE: float = float(_plan.turret_scale_milli) / 1000.0
## How big the plan's defense posts are as a multiple of the usual size (1.0 on the
## standard map): DefensePost.setup() multiplies its radius by it.
static var POST_SCALE: float = float(_plan.post_scale_milli) / 1000.0
## Whether the plan's rocks can be destroyed (true on the standard map): when false,
## AsteroidField.damage() changes nothing.
static var ROCKS_BREAKABLE: bool = _plan.rocks_breakable
## The circles the plan keeps clear of rocks, each {"pos", "r"} (empty on the
## standard map). The plan step adds them to the map builder's keep-out list.
static var KEEP_CLEAR: Array = _plan.keep_clear
## The ids of the nodes whose roads are size level 3 (empty on the standard map).
static var LEVEL3_ROADS: Array = _plan.level3_roads
## The plan's gate wall records, each {"id", "points", "gaps" (as [entrance id,
## copy 0 or 1, index in ENTRANCES]), "mirror", "square"} (empty on the standard
## map): MapBuilderPlan lays them as rocks.
static var GATE_WALLS: Array = _plan.gate_walls
## Jungle path half-width and choke opening (gap between rock edges).
## Half the width of the jungle paths kept clear of filler asteroids
## (world units).
const PATH_HALF := 150.0
## The choke opening: the gap between the edges of the two rocks at each
## entrance (world units). Small ships (radius up to 17) pass; corvettes
## and bigger (radius 44 and more) do not. The rocks' hit circles are 5%
## smaller than they are drawn, which makes the gap a ship really meets
## 15 wider: 85, under the 88 a corvette needs.
const CHOKE_GAP := 70.0

## Where each team's three lane turrets stand on a side or mid lane, as
## fractions (0 to 1) of the lane's length measured from that team's own
## mothership: the inhibitor turret nearest the mothership, the inner turret,
## and the outer turret, which is the one nearest the lane's middle. A team's
## turrets are at these fractions; the other team's are at 1 minus them. The
## openings of the edge fields (EDGE_OPENING_FRACTIONS) lie between them.
const LANE_TURRET_FRACTIONS := {"inhibitor": 0.30, "inner": 0.38, "outer": 0.46}
## The kinds of lane turret site, from the lane's middle toward the team's own
## mothership. Each team has one of each on each of the three lanes: 9 sites a
## team, 18 in all, and a turret stands on each from the first second.
const LANE_SITE_KINDS := ["outer", "inner", "inhibitor"]
## The lane site kinds nearer the team's own mothership than the "outer" one:
## the home end of a lane (torpedo turrets may stand there, TurretData).
const HOME_SITE_KINDS := ["inner", "inhibitor"]
## The name of each lane site kind as players read it.
const LANE_SITE_LABELS := {"outer": "Outer", "inner": "Inner", "inhibitor": "Inhibitor"}
## Which side of its lane's centre line a lane turret stands on: +1 is the side
## to the south of a lane that runs east (the lane's points run from
## Aurelian's mothership to Vhorr's), -1 the side to the north. The turrets of
## the top and bottom lanes stand on the side toward the middle of the map, the
## mid lane's to the south.
const LANE_SITE_SIDE := {"top": 1.0, "mid": 1.0, "bot": -1.0}
## How far (world units) off its lane's centre line a lane turret stands: never
## on the line, where a ship passes. 400 in the narrow top and bottom lanes
## (their walls are 900 off the line), 500 in the wide mid lane.
const LANE_SITE_OFFSET := {"top": 400.0, "mid": 500.0, "bot": 400.0}
## Where the openings in the outer walls of the top and bottom lanes are, as
## fractions of the lane's length measured from Aurelian's mothership. Each lies
## between two lane turrets (0.34 between Aurelian's inhibitor and inner turret,
## 0.42 between its inner and outer turret, 0.50 between the two outer
## turrets); the openings of Vhorr's half are the mirror images, at 1 minus
## these fractions, and the one at 0.50 is on the centre line and made once.
## Each opening is a gate like a jungle gate (CHOKE_GAP wide: small craft only)
## into one edge field cluster of its own: a few open pockets joined by
## short channels, with no way from one cluster to another except the lane, so
## no route leads round a lane turret.
const EDGE_OPENING_FRACTIONS := [0.34, 0.42, 0.50]
## How far (world units) inside an edge opening the road into its cluster
## starts, measured from the lane's edge (the same distance as a jungle gate).
const EDGE_GATE_DEPTH := 500.0
## The pockets of one edge field cluster, in the order they are joined: each is
## `depth` (world units from the lane's edge, away from the lane), `side`
## (world units sideways from the opening toward the centre line; the cluster
## of the opening on the centre line has none) and `radius` (the open room:
## no rock lies within it). A channel as wide as a
## jungle path (2 x PATH_HALF plus the filler rocks' gap) joins each pocket to
## the one before, the first to the opening.
const EDGE_POCKETS := [
	{"depth": 1300.0, "side": 0.0, "radius": 480.0},
	{"depth": 2300.0, "side": 800.0, "radius": 420.0},
]


## Make `plan` the active plan: every static member above now shows its numbers.
## Two ways to use it. A check, or any code that builds a map from another plan,
## swaps and restores at once: nothing may wait between use_plan() and the call that
## puts the earlier plan back, or another script would read the other plan's numbers.
## The launch option --map keeps one plan for the whole match: WorldSetup.build()
## makes it the active plan at the start of every match and nothing swaps it after.
static func use_plan(plan: MapPlan) -> void:
	_plan = plan
	W = plan.w
	H = plan.h
	CX = plan.w / 2.0
	CY = plan.h / 2.0
	SEED = plan.rng_seed
	MOTHERSHIPS = plan.motherships
	BASE_CLEAR_RADIUS = plan.base_clear_radius
	LANES = plan.lanes
	NODES = plan.nodes
	CAMPS = plan.camps
	CAMPS_CENTRE = plan.camps_centre
	CAMPS_EXTRA = plan.camps_extra
	ENTRANCES = plan.entrances
	SYMMETRY = plan.symmetry
	LANE_PARTNER = plan.lane_partner
	GENERATE = plan.generate
	PLAN_SITES = plan.sites
	PLAN_STATIONS = plan.stations
	PLAN_COVER = plan.cover
	PLAN_ROCKS = plan.rocks
	PLAN_ROCKS_UNPAIRED = plan.rocks_unpaired
	PLAN_PEBBLES = plan.pebbles
	KEEP_CLEAR = plan.keep_clear
	LEVEL3_ROADS = plan.level3_roads
	GATE_WALLS = plan.gate_walls
	TURRET_SCALE = float(plan.turret_scale_milli) / 1000.0
	POST_SCALE = float(plan.post_scale_milli) / 1000.0
	ROCKS_BREAKABLE = plan.rocks_breakable


## Make the standard map's plan the active plan again.
static func use_standard() -> void:
	use_plan(_standard)


## The mirror image of point `p` across the centre line: (W - x, y). This
## is how Aurelian's half becomes Vhorr's under the mirror symmetry. MapBuilder
## and its parts use partner() for the copy, which calls this one for the mirror.
static func mirror(p: Vector2) -> Vector2:
	return Vector2(W - p.x, p.y)


## The other half's copy of point `p` under the active plan's symmetry: the
## mirror image (W - x, y) for "mirror", the half-turn (W - x, H - y) for
## "half_turn". MapBuilder and its parts use it for everything they copy for Vhorr.
static func partner(p: Vector2) -> Vector2:
	if SYMMETRY == "half_turn":
		return Vector2(W - p.x, H - p.y)
	return mirror(p)


## The lane that is lane `lane`'s partner under the active symmetry: itself under
## the mirror, the other side lane (top and bottom) under the half-turn, and the
## mid lane is its own partner in both.
static func partner_lane(lane: String) -> String:
	return str(LANE_PARTNER.get(lane, lane))


## The name Vhorr's copy of a lane turret site gets. `plan_name` is the copy's name still saying the authored lane `lane`
## ("Cinder Top Inner"). The copy stands on partner_lane(lane), so the lane word becomes that lane's ("Cinder Bottom
## Inner" under the half-turn). Where the lane is its own partner the name comes back unchanged.
static func partner_site_name(plan_name: String, lane: String) -> String:
	var other := partner_lane(lane)
	if other == lane:
		return plan_name
	var from := str(LANES[lane]["label"]).trim_suffix(" lane")
	var to := str(LANES[other]["label"]).trim_suffix(" lane")
	return plan_name.replace(" %s " % from, " %s " % to)


## The jungle quarter that is quarter `q`'s partner: under the mirror "tl" and
## "tr" swap and so do "bl" and "br"; under the half-turn "tl" and "br" swap and
## so do "bl" and "tr" (so "t" still means "by the top lane" for both teams). The
## centre quarters "tc" and "bc" have no partner (each is made once): asking for
## one is an error and `q` comes back.
static func partner_quad(q: String) -> String:
	var table := {"tl": "tr", "tr": "tl", "bl": "br", "br": "bl"}
	if SYMMETRY == "half_turn":
		table = {"tl": "br", "br": "tl", "bl": "tr", "tr": "bl"}
	if not table.has(q):
		push_error("MapLayout.partner_quad: quarter %s has no partner" % q)
		return q
	return str(table[q])


## Which team's half of the map point `p` lies in: 0 (Aurelian) or 1 (Vhorr). Under
## the mirror that is the left half (x < CX), as it always was; under the
## half-turn it is the side of the diagonal through the map's centre that holds
## Aurelian's mothership (a point on the diagonal counts for Vhorr).
static func home_side(p: Vector2) -> int:
	if SYMMETRY == "half_turn":
		return 0 if (p.y - CY) > (p.x - CX) else 1
	return 0 if p.x < CX else 1


## The id the built copy of the plan node `plan_id` gets for team `team`: the plan
## id with its first letter replaced by "hal" (Aurelian's own copy) or "cin"
## (Vhorr's copy), as always. Under the half-turn a lane turret site "h_<lane>_<kind>"
## of Vhorr's stands on the partner lane, so its id names that lane:
## "cin_<partner lane>_<kind>".
static func copy_id(plan_id: String, team: int) -> String:
	if team == 0:
		return "hal" + plan_id.substr(1)
	if SYMMETRY == "half_turn" and plan_id.begins_with("h_"):
		var rest := plan_id.substr(2)
		for lane: String in LANE_ORDER:
			if rest.begins_with(lane + "_"):
				return "cin_%s_%s" % [partner_lane(lane), rest.substr(lane.length() + 1)]
	return "cin" + plan_id.substr(1)


## How many ore rocks the plan's node `nd` (an entry of NODES) has.
static func ore_rocks_of(nd: Dictionary) -> int:
	return int(nd.get("ore", ORE_ROCKS))


## Aurelian's nine lane turret sites in the form of an entry of NODES, in the
## order top lane, mid lane, bottom lane and on each lane outer, inner,
## inhibitor (MapBuilderNodes mirrors them for Vhorr). Site `kind` of a lane
## stands at LANE_TURRET_FRACTIONS[kind] of the lane's length from Aurelian's
## mothership, LANE_SITE_OFFSET off the centre line on the LANE_SITE_SIDE side.
## The node's centre lies a turret slot's reach (NODE_RADIUS + 140) behind that
## spot, so the node's one slot ("slot_dir" faces away from the centre) is the
## spot itself. The ids are "h_<lane>_<kind>" ("h_top_outer"), the names
## "Halcyon <Lane> <Kind>" ("Halcyon Top Outer"). No random numbers. A plan that
## lists its own sites (PLAN_SITES) gives those instead, in file order and in the
## same form: the plan's `pos` is the node centre, "slot_dir" is there only for a
## site that has one (without it the slots face the nearest lane). A plan site's
## entry carries "slot_on_centre": true: the site's one turret slot stands exactly
## on its node centre (the plan's `pos` is the turret's spot), not NODE_RADIUS + 140
## away from it as on the standard map.
static func lane_sites() -> Array:
	var out: Array = []
	if not PLAN_SITES.is_empty():
		for site: Dictionary in PLAN_SITES:
			var lane_id := str(site["lane"])
			var label := str(LANES[lane_id]["label"]).trim_suffix(" lane")
			var entry := {"id": site["id"], "name": "Halcyon %s %s" % [label, LANE_SITE_LABELS[site["kind"]]], "pos": site["pos"],
				"kind": site["kind"], "lane": lane_id, "value": 1.0, "slots": 1, "ore": 0, "slot_on_centre": true}
			if site.has("slot_dir"):
				entry["slot_dir"] = site["slot_dir"]
			out.append(entry)
		return out
	for lane: String in LANE_ORDER:
		var pts := PackedVector2Array(LANES[lane]["points"])
		var total := Util.polyline_length(pts)
		var short := str(LANES[lane]["label"]).trim_suffix(" lane")
		for kind: String in LANE_SITE_KINDS:
			# Step 1: the spot on the lane line, and the way across the lane.
			var s := total * float(LANE_TURRET_FRACTIONS[kind])
			var on_line := Util.polyline_at(pts, s)
			var along := (Util.polyline_at(pts, s + 1.0) - Util.polyline_at(pts, s - 1.0)).normalized()
			var across := Vector2(-along.y, along.x) * float(LANE_SITE_SIDE[lane])
			# Step 2: where the turret stands, and the node centre behind it.
			var stands := on_line + across * float(LANE_SITE_OFFSET[lane])
			var centre := (stands - across * (NODE_RADIUS + 140.0)).round()
			out.append({"id": "h_%s_%s" % [lane, kind], "name": "Halcyon %s %s" % [short, LANE_SITE_LABELS[kind]], "pos": centre,
				"kind": kind, "lane": lane, "value": 1.0, "slots": 1, "ore": 0, "slot_dir": across})
	return out


## Where team `team`'s defense post on lane `lane` stands and its minions
## launch, as a dictionary: "pos" (the post's centre, on the same side of the
## lane's centre line as the lane's inhibitor turret, PostData.BACK along the
## lane toward the team's own mothership from that turret), "launch" (the
## centre of the five launch spots, on the lane's centre line PostData.
## LAUNCH_AHEAD toward the enemy from the post), "side" (a length-1 arrow across
## the lane, along which the launch spots are spread) and "along" (a length-1
## arrow along the lane toward the enemy). Vhorr's are the mirror images of
## Aurelian's (the copies by partner() of Aurelian's post on the partner lane,
## with "along" and "side" turned round, for a plan that lists its stations).
## No random numbers. A plan with stations (PLAN_STATIONS) puts Aurelian's post
## at the lane's station instead of working it out from the lane's turret
## fractions.
static func lane_post(lane: String, team: int) -> Dictionary:
	if not PLAN_STATIONS.is_empty():
		if team == Rules.CINDER:
			var src := _station_post(partner_lane(lane))
			return {"pos": partner(src["pos"]), "launch": partner(src["launch"]), "side": -(src["side"] as Vector2), "along": -(src["along"] as Vector2)}
		return _station_post(lane)
	var pts := PackedVector2Array(LANES[lane]["points"])
	var s := Util.polyline_length(pts) * float(LANE_TURRET_FRACTIONS["inhibitor"]) - PostData.BACK
	var on_line := Util.polyline_at(pts, s)
	var along := (Util.polyline_at(pts, s + 1.0) - Util.polyline_at(pts, s - 1.0)).normalized()
	var side := Vector2(-along.y, along.x)
	var stands := on_line + side * float(LANE_SITE_SIDE[lane]) * float(LANE_SITE_OFFSET[lane])
	var launch := Util.polyline_at(pts, s + PostData.LAUNCH_AHEAD)
	if team == Rules.CINDER:
		stands = mirror(stands)
		launch = mirror(launch)
		along = Vector2(-along.x, along.y)
		side = Vector2(-side.x, side.y)
	return {"pos": stands, "launch": launch, "side": side, "along": along}


## Aurelian's post on lane `lane` for a plan with stations: it stands at the
## lane's station; "along" is the lane's direction there (toward Vhorr), "side"
## the arrow across the lane that points to the station's side of the line, and
## "launch" the point on the lane PostData.LAUNCH_AHEAD further along.
static func _station_post(lane: String) -> Dictionary:
	var station := Vector2.ZERO
	for st: Dictionary in PLAN_STATIONS:
		if str(st["lane"]) == lane:
			station = st["pos"]
	var pts := lane_points(lane, 0)
	var proj := Util.project_on_polyline(station, pts)
	var s0 := float(proj["s"])
	var along := (Util.polyline_at(pts, s0 + 1.0) - Util.polyline_at(pts, s0 - 1.0)).normalized()
	var side := Vector2(-along.y, along.x)
	if (station - (proj["point"] as Vector2)).dot(side) < 0.0:
		side = -side
	var launch := Util.polyline_at(pts, s0 + PostData.LAUNCH_AHEAD)
	return {"pos": station, "launch": launch, "side": side, "along": along}


## Every node of the plan in the order the map maker builds them: the lane turret
## sites first (lane_sites()), then NODES.
static func plan_nodes() -> Array:
	var out := lane_sites()
	out.append_array(NODES)
	return out


## Does a node of kind `kind` belong to one team (only that team may build
## there, and the map maker writes it once for each team)? True for the lane
## turret sites and the team's own jungle nodes; false for the shared nodes.
static func is_team_kind(kind: String) -> bool:
	return kind in LANE_SITE_KINDS or kind == "jungle_team"


## Is `kind` one of the lane turret sites ("outer", "inner" or "inhibitor")?
static func is_lane_site_kind(kind: String) -> bool:
	return kind in LANE_SITE_KINDS


## The entry of the plan (plan_nodes()) that the built node with id `node_id`
## comes from: the entry with that id, or, for a team's copy of a mirrored node
## ("hal_top_outer" and "cin_top_outer" come from "h_top_outer"), the entry it
## was made from. Under the half-turn a copy is found through copy_id(), because
## Vhorr's copy of "h_top_outer" is "cin_bot_outer" (the prefix rule would answer
## the wrong site there). An empty dictionary if there is none.
static func plan_node(node_id: String) -> Dictionary:
	for nd: Dictionary in plan_nodes():
		var plan_id := str(nd["id"])
		if plan_id == node_id:
			return nd
		if SYMMETRY == "half_turn":
			if node_id == copy_id(plan_id, 0) or node_id == copy_id(plan_id, 1):
				return nd
		elif plan_id.begins_with("h") and (node_id.begins_with("hal") or node_id.begins_with("cin")) and node_id.substr(3) == plan_id.substr(1):
			return nd
	return {}


## The starting position of `team`'s mothership. (No script calls this at
## the moment.)
static func mothership_pos(team: int) -> Vector2:
	return MOTHERSHIPS[team]["pos"]


## Lane polyline as walked by `team` (Aurelian walks it as authored).
## Vhorr walks it backwards, so for both teams the list starts at their
## own mothership and ends at the enemy's.
static func lane_points(lane: String, team: int) -> PackedVector2Array:
	var pts := PackedVector2Array(LANES[lane]["points"])
	if team == Rules.CINDER:
		pts.reverse()
	return pts
