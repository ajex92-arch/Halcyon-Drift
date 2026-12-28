class_name AdmiralBoardBuild
extends RefCounted
## WHAT THIS IS: the Build tab of the Admiral board: mining drones, the lane
## defense posts, turrets at resource nodes, repair bays and wards.
##
## HOW IT WORKS: build() makes the tab once, in five parts:
##   1. Mining drones (small robot ships that mine ore and bring it home):
##      a count line and a "Build a mining drone" button.
##   1b. Defense posts: one row per lane with the post's state (standing, the
##      time left before it may be rebuilt, ready, being rebuilt), a Rebuild button
##      that is off with the reason (the time left, enemy ships close, no money)
##      as its tooltip, and a "View" button.
##   2. Turrets: one row per node (an ore node or a turret site), except
##      the enemy's own nodes (their lane turret sites, "jungle_team" in
##      their jungle). A row
##      has the node's status line, a buy button per turret type allowed
##      there (PD, point-defence, at any node; torpedo turrets only at our
##      inner and inhibitor sites) and a "View" button that points the camera
##      at it.
##   3. Repair bays: a count line and a button that arms the "bay" map
##      tool (the Admiral then clicks the map to place one).
##   4. Wards (small, hidden lookout posts that let us see around them): a
##      count line and a button that arms the "ward" map tool.
## refresh() rewrites the lines 4 times a second. A turret button that
## can't be used is disabled, with the reason as its tooltip (the text
## that pops up when the mouse rests on it).
## This is a "static library": plain functions with no state of their
## own. As a part of AdmiralBoard it reads the board's fields directly.
##
## WHO USES IT: AdmiralBoard._set_tab() calls build() and
## AdmiralBoard._refresh() calls refresh() for the Build tab. Purchases go
## through AdmiralCommand (build_drone, build_turret; turret_blocker says
## why a turret can't be built).


## The tooltip of the repair bay's button. With damage_model "on" (`model`) drones repair ships that die by function, not
## hulls, and no sentence of it says "heal".
static func bay_words(model: bool) -> String:
	var heals := "Drones repair ships only while" if model else "Drones heal hull only while"
	var blurb := str(Structures.REPAIR_BAY["blurb"])
	if model:
		blurb = blurb.replace("drones heal nearby", "drones repair nearby")
	return "Repair bay: %s %s the bay's own hull isn't under fire (with Bay Defenses, it keeps repairing while only its shield is hit). Small enough to anchor in the jungle. Max %d." % [blurb, heals, int(Structures.REPAIR_BAY["max_per_team"])]


## Build the Build tab's cards on board `b` (see HOW IT WORKS).
static func build(b: AdmiralBoard) -> void:
	var w := b._inner_w()
	# Step 1: mining drones: the count line, then the buy button.
	b._content.add_child(UiKit.heading("Mining drones"))
	var dr := UiKit.hbox(10)
	b._content.add_child(dr)
	var dl := UiKit.label("", 14, Palette.ICE)
	dl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dr.add_child(dl)
	b._cards["drones"] = dl
	var db := UiKit.button("Build a mining drone (%d)" % int(Structures.MINING_DRONE["cost"]), func() -> void:
		if b._ok():
			b.world.orders.submit(Order.make(OrderKinds.DRONE, b.team, Rules.ADMIRAL_SEAT, true, {"node": ""}))
			b._refresh(), 34)
	var share := float(Rules.tune("ore_treasury_share", Rules.ORE_TREASURY_SHARE))
	b._hover(db, "Drones fly to a safe resource node and stay there, mine ore and haul it home. Each delivery pays %d%% to team funds and %d%% to your living pilots. Enemy pilots hunt them; escorting pilots get a bonus." % [roundi(share * 100.0), 100 - roundi(share * 100.0)])
	dr.add_child(db)
	# Step 1b: the lane defense posts: one row per lane.
	b._content.add_child(UiKit.heading("Defense posts"))
	var pnote := UiKit.label("A defense post launches its lane's minion waves. If it is destroyed no new wave leaves that lane until you rebuild it, which you can do 5:00 after it fell (%d team funds, %d s to build). It is unarmed: your ships have to guard it." % [int(PostData.POST["cost"]), int(PostData.POST["build"])], 12, Palette.MIST, true)
	UiKit.pin_width(pnote, w)
	b._content.add_child(pnote)
	for lane: String in MapLayout.LANE_ORDER:
		_post_row(b, lane, w)
	# Step 2: turrets: a note on the rules, then one row per node.
	b._content.add_child(UiKit.heading("Turrets at resource nodes"))
	# The last sentence names the backdoor damage cut, so it is shown only
	# while the damage modifiers are kept.
	var note_text := "PD turrets can go at any node we can hold; torpedo turrets only at the inner and inhibitor turret sites near our mothership (needs Platform Missiles). Our lane turrets stand from the start; a lost one can be bought again when its site unlocks. You can't build with enemy ships within 1,500 of a lane node or 900 of a jungle node."
	if not Rules.damage_modifiers_removed():
		note_text += " Turrets are hard to kill without minions: enemy pilots attacking alone deal 30% damage."
	var note := UiKit.label(note_text, 12, Palette.MIST, true)
	UiKit.pin_width(note, w)
	b._content.add_child(note)
	for n: ResourceNode in b.world.nodes:
		_node_row(b, n, w)
	# Step 3: repair bays: the count line and the "pick a spot" button.
	b._content.add_child(UiKit.heading("Repair bays and wards"))
	var br := UiKit.hbox(10)
	b._content.add_child(br)
	var bl := UiKit.label("", 14, Palette.ICE)
	bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	br.add_child(bl)
	b._cards["bays"] = bl
	var bb := UiKit.button("Deploy a repair bay (%d): pick a spot" % int(Structures.REPAIR_BAY["cost"]), func() -> void: b._arm("bay"), 34)
	b._hover(bb, bay_words(Game.variant_for(Game.human_team, "damage_model") == "on"))
	br.add_child(bb)
	b._cards["bay_btn"] = bb
	# Step 4: wards: the count line and the "pick a lit spot" button.
	var wr := UiKit.hbox(10)
	b._content.add_child(wr)
	var wl := UiKit.label("", 14, Palette.ICE)
	wl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wr.add_child(wl)
	b._cards["wards"] = wl
	var wb := UiKit.button("Place a ward (%d): pick a lit spot" % int(Structures.WARD["cost"]), func() -> void: b._arm("ward"), 34)
	b._hover(wb, "Ward: %s It is fragile and hidden from enemies more than %d away unless they ping it. Max %d; the oldest shuts down when you place another." % [Structures.WARD["blurb"], int(Structures.WARD["stealth_radius"]), int(Structures.WARD["max_per_team"])])
	wr.add_child(wb)


## Add the row of our defense post on lane `lane`: its status line, a Rebuild
## button and a View button. `w` is the tab's width in pixels.
static func _post_row(b: AdmiralBoard, lane: String, w: float) -> void:
	var row := UiKit.hbox(8)
	b._content.add_child(row)
	var pmark := DangerMark.new(12.0)
	pmark.visible = false
	row.add_child(pmark)
	b._cards["pmark:" + lane] = pmark
	var pl := UiKit.label("", 13, Palette.ICE)
	pl.custom_minimum_size = Vector2(minf(520.0, w - 380.0), 0)
	row.add_child(pl)
	b._cards["post:" + lane] = pl
	var ln := lane
	var pb := UiKit.button("Rebuild (%d)" % int(PostData.POST["cost"]), func() -> void:
		if b._ok():
			b.world.orders.submit(Order.make(OrderKinds.POST, b.team, Rules.ADMIRAL_SEAT, true, {}, [], "lane", ln))
			b._refresh(), 30)
	b._hover(pb, "%s: %s" % [PostData.POST["label"], PostData.POST["blurb"]])
	row.add_child(pb)
	b._cards["pbtn:" + lane] = pb
	var pos := b.world.defense_posts.site_of(b.team, lane).pos
	row.add_child(UiKit.button("View", func() -> void: b._view(pos), 30))


## Add the turret row for resource node `n` (nothing for the enemy's own
## nodes): its status line, a buy button per turret type allowed there,
## and a View button. `w` is the tab's width in pixels.
static func _node_row(b: AdmiralBoard, n: ResourceNode, w: float) -> void:
	if MapLayout.is_team_kind(n.node_kind) and n.side != b.team:
		return
	var row := UiKit.hbox(8)
	b._content.add_child(row)
	# Step 1: the status line: 520 pixels wide, less on a narrow board so
	# the buttons keep 380.
	var nmark := DangerMark.new(12.0)
	nmark.visible = false
	row.add_child(nmark)
	b._cards["nmark:" + n.node_id] = nmark
	var nl := UiKit.label("", 13, Palette.ICE)
	nl.custom_minimum_size = Vector2(minf(520.0, w - 380.0), 0)
	row.add_child(nl)
	b._cards["node:" + n.node_id] = nl
	var nid := n.node_id
	# Step 2: a buy button per turret type: PD everywhere, torpedo only at
	# inner nodes (which, here, are always ours).
	for ttype: String in ["pd", "torp"]:
		if ttype == "torp" and n.node_kind not in TurretData.TORP_SITE_KINDS:
			continue
		var td: Dictionary = TurretData.TURRETS[ttype]
		var tt := ttype
		var tb := UiKit.button("%s (%d)" % [td["label"], int(td["cost"])], func() -> void:
			if b._ok():
				b.world.orders.submit(Order.make(OrderKinds.TURRET, b.team, Rules.ADMIRAL_SEAT, true, {"ttype": tt}, [], "node", nid))
				b._refresh(), 30)
		b._hover(tb, "%s: %s" % [td["label"], TurretData.blurb(ttype)])
		row.add_child(tb)
		b._cards["tbtn:%s:%s" % [nid, ttype]] = tb
	# Step 3: the View button points the camera at the node.
	var pos := n.global_position
	row.add_child(UiKit.button("View", func() -> void: b._view(pos), 30))


## Rewrite the Build tab on board `b`: the drone line, each defense post's line
## and Rebuild button, each node's line and turret buttons, and the repair bay
## and ward counts.
static func refresh(b: AdmiralBoard) -> void:
	var ts := b._ts()
	# Step 1: drones: working / most allowed, being built, lost, ore delivered.
	if b._cards.has("drones"):
		var dl: Label = b._cards["drones"]
		dl.text = "%d / %d drones working  ·  %d being built  ·  %d lost  ·  %s ore delivered" % [b.world.mining_drone_count(b.team), int(Structures.MINING_DRONE["max"]), ts.drone_queue.size(), ts.drones_lost, Util.money(ts.ore_delivered)]
		var waiting := ts.production.idle_count(Production.DRONE)
		if waiting > 0:
			dl.text += "  ·  %d waiting" % waiting
	# Step 2: each node's line and turret buttons.
	for key: String in b._cards:
		if key.begins_with("node:"):
			_refresh_node_line(b, key.substr(5), b._cards[key])
		elif key.begins_with("tbtn:"):
			_refresh_turret_button(b, ts, key, b._cards[key])
		elif key.begins_with("post:"):
			_refresh_post_line(b, key.substr(5), b._cards[key])
		elif key.begins_with("pbtn:"):
			_refresh_post_button(b, ts, key.substr(5), b._cards[key])
	# Step 3: count our living repair bays.
	var bays := 0
	for bay: RepairBay in b.world.bays:
		if bay.team == b.team and bay.alive:
			bays += 1
	# Step 4: the bay line ("needs research" until Repair Bays is done);
	# the button is off without the research or at the limit.
	if b._cards.has("bays"):
		var bl: Label = b._cards["bays"]
		var drones_txt := "%d drone%s each" % [ts.bay_drones, "" if ts.bay_drones == 1 else "s"]
		bl.text = "Repair bays: %d / %d  ·  %s%s" % [bays, int(Structures.REPAIR_BAY["max_per_team"]), drones_txt, "  ·  defenses" if ts.bay_defenses else ""]
		var bays_open: bool = ts.repair_bays or UnlockAll.is_unlocked(ts)
		if not bays_open:
			bl.text = "Repair bays: needs Repair Bays research (General column)"
		var bb: Button = b._cards["bay_btn"]
		bb.disabled = not bays_open or bays >= int(Structures.REPAIR_BAY["max_per_team"])
	# Step 5: count our living wards for the ward line.
	if b._cards.has("wards"):
		var wards := 0
		for wd: Ward in b.world.wards:
			if wd.team == b.team and wd.alive:
				wards += 1
		var wl: Label = b._cards["wards"]
		wl.text = "Wards: %d / %d" % [wards, int(Structures.WARD["max_per_team"])]


## Node `node_id`'s line `l`: name, who holds it ("ours", "ENEMY",
## "unclaimed"), turrets out of its slots (the bigger of the two teams'
## counts) and the share of its ore left. The danger colour with its triangle when the
## enemy holds it.
static func _refresh_node_line(b: AdmiralBoard, node_id: String, l: Label) -> void:
	var n := b.world.node_by_id(node_id)
	# Step 1: who holds it (owner_team is -1 for nobody).
	var holder := n.owner_team()
	var who := "unclaimed"
	if holder == b.team:
		who = "ours"
	elif holder >= 0:
		who = "ENEMY"
	# Step 2: the line and its colour.
	l.text = "%s  ·  %s  ·  turrets %d/%d  ·  ore %d%%" % [Rules.display_label(n.node_name), who, maxi(n.turret_count(0), n.turret_count(1)), n.slots.size(), int(100.0 * n.total_ore() / maxf(1.0, n.total_ore_max()))]
	# A shared jungle site, and any site being built or locked, adds its state
	# word (the same word the map shows: SiteMarks).
	var word := SiteMarks.word(SiteMarks.view(b.world, n, b.team))
	if word != "":
		l.text += "  ·  " + word
	var enemy := holder >= 0 and holder != b.team
	l.add_theme_color_override("font_color", Palette.DANGER if enemy else Palette.ICE)
	(b._cards["nmark:" + node_id] as Control).visible = enemy


## Our defense post on `lane`'s line `l`: its lane, and "standing" (with its hull),
## the time left before it may be rebuilt, "ready to rebuild" or "being rebuilt"
## (with the seconds left). The danger colour with its triangle when it is not standing.
static func _refresh_post_line(b: AdmiralBoard, lane: String, l: Label) -> void:
	var ps := b.world.defense_posts.site_of(b.team, lane)
	var status := ""
	match ps.state:
		PostSite.STANDING:
			status = "standing  ·  hull %d%%" % int(ps.post.hull_frac() * 100.0) if ps.post != null else "standing"
		PostSite.BUILDING:
			status = "being rebuilt  ·  %d s left" % int(ceil(ps.post.build_left)) if ps.post != null else "being rebuilt"
		PostSite.DESTROYED:
			status = "destroyed  ·  %s" % PostData.rebuild_text(ps.ticks_left(b.world.tick_count))
		_:
			status = "destroyed  ·  ready to rebuild"
	l.text = "%s defense post  ·  %s" % [str(MapLayout.LANES[lane]["label"]), status]
	var down := not (ps.state == PostSite.STANDING or ps.state == PostSite.BUILDING)
	l.add_theme_color_override("font_color", Palette.DANGER if down else Palette.ICE)
	(b._cards["pmark:" + lane] as Control).visible = down


## The Rebuild button `pb` of our post on `lane`: off, with the reason as its
## tooltip, when the order is not allowed now (AdmiralCommand.post_blocker: it
## stands, is being rebuilt, the time left, enemy ships close) or the treasury
## cannot pay.
static func _refresh_post_button(b: AdmiralBoard, ts: TeamState, lane: String, pb: Button) -> void:
	var reason := b.world.command.post_blocker(b.team, lane)
	if reason == "" and not ts.can_afford(float(PostData.POST["cost"])):
		reason = "Not enough team funds"
	pb.disabled = reason != ""
	pb.tooltip_text = reason


## Turret button `tb`, whose `key` is "tbtn:<node id>:<turret type>":
## disable it when AdmiralCommand gives a reason not to build, or when the
## treasury can't pay. The reason becomes its tooltip.
static func _refresh_turret_button(b: AdmiralBoard, ts: TeamState, key: String, tb: Button) -> void:
	var parts := key.split(":")
	var reason := b.world.command.turret_blocker(b.team, parts[1], parts[2])
	if reason == "" and not ts.can_afford(float(TurretData.TURRETS[parts[2]]["cost"])):
		reason = "Not enough team funds"
	tb.disabled = reason != ""
	tb.tooltip_text = reason
