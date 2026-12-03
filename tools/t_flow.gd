extends Node
## Headless: a whole run, solo + a scripted second player, through every system.
var g: Game
var evs := {}
func _ready() -> void:
	G.username = "Tester"
	Engine.time_scale = 3.0
	g = Game.new()
	g.test_mode = true
	var sd := int(OS.get_environment("NF_SEED")) if OS.get_environment("NF_SEED") != "" else 4242
	g.start(sd, [{"name": "Tester", "char": "survivor2"}, {"name": "Bot", "char": "survivor1"}], "Tester", true)
	add_child(g)
	while not g.built: await get_tree().process_frame
	g.match_.event.connect(func(e): evs[str(e.k)] = int(evs.get(str(e.k), 0)) + 1)
	g._intro_done = true
	var m := g.match_
	print("REQ ", m.req, " sol ", m.solution, " items ", m.items.size())
	# ---- drive
	var z0 := g.car.global_position.z
	g._test_gas = 1.0
	for i in 120: await get_tree().physics_frame
	print("DRIVE dz=", snappedf(g.car.global_position.z - z0, 0.1), " speed=", snappedf(g.car.speed, 0.1), " x=", snappedf(g.car.global_position.x, 0.1))
	# steering: right stick should move the car to its right (-x when facing -z)
	g.car.global_position = Vector3(0, 0.2, 100)
	g.car.rotation.y = PI
	g.car.speed = 10.0
	g._test_gas = 1.0
	g.hud.move = Vector2(1, 0)
	for i in 60: await get_tree().physics_frame
	print("STEER right -> x=", snappedf(g.car.global_position.x, 0.1), " yaw=", snappedf(g.car.rotation.y, 0.01))
	g.hud.move = Vector2.ZERO
	g.car.global_position = Vector3(1.9, 0.2, World.BREAK_Z + 8)
	g.car.rotation.y = PI
	g.car.speed = 12.0
	for i in 200: await get_tree().physics_frame
	print("BREAKDOWN ev=", evs.get("breakdown", 0), " engine=", m.engine_state, " cstate=", Creature.STATE_NAMES[g.creature.state], " fade=", g.creature.fade)
	await get_tree().create_timer(8.0).timeout
	print("PHASE ", m.phase, " power ", m.car_power, " engine ", m.engine_state)
	# ---- out of the car
	m.request("Tester", {"k": "seat", "seat": -1})
	m.request("Bot", {"k": "seat", "seat": -1})
	await get_tree().physics_frame
	await get_tree().physics_frame
	print("SEAT after exit ", m.players.Tester.seat, " player at ", g.player.global_position.snapped(Vector3.ONE*0.1), " on floor ", g.player.is_on_floor())
	# ---- walk a bit (physics on terrain)
	g._test_move = Vector2(0, -1)
	for i in 90: await get_tree().physics_frame
	g._test_move = Vector2.ZERO
	print("WALK at ", g.player.global_position.snapped(Vector3.ONE*0.1), " anim ", g.player.anim)
	# ---- collect everything the repair needs
	var need := ["key_workshop", "key_control", "toolbox", "fuel_can", "car_battery", "fuse", "engine_part", "flashlight"]
	for id in m.items.keys():
		var it: Dictionary = m.items[id]
		if it.kind in need or Items.is_evidence(it.kind):
			_tp(it.pos)
			await get_tree().physics_frame
			m.request("Tester", {"k": "st", "p": [it.pos.x, it.pos.y, it.pos.z], "y": 0, "x": 0, "a": "idle", "l": false, "c": false, "s": 0, "b": 1})
			if (m.players.Tester.inv as Array).size() >= 4:
				# drop the walkie-like extras by the car later; give to Bot instead
				m.request("Bot", {"k": "st", "p": [it.pos.x, it.pos.y, it.pos.z], "y": 0, "x": 0, "a": "idle", "l": false, "c": false, "s": 0, "b": 1})
				m.request("Bot", {"k": "pick", "id": id})
			else:
				m.request("Tester", {"k": "pick", "id": id})
	print("INV T=", (m.players.Tester.inv as Array).map(func(i): return m.items[i].kind), " B=", (m.players.Bot.inv as Array).map(func(i): return m.items[i].kind), " evidence=", m.evidence, " flash=", m.players.Tester.flash)
	# ---- doors with keys
	var who_has := func(kind: String) -> String:
		if m.has_kind("Tester", kind) != "": return "Tester"
		return "Bot"
	for door in ["s_workshop", "t_control"]:
		var d: Door = g.world.doors[door]
		var w: String = who_has.call(d.key)
		_st(w, d.center())
		m.request(w, {"k": "door", "id": door})
		print("DOOR ", door, " locked=", m.doors[door].locked, " open=", m.doors[door].open)
	# ---- generator, pump, radio
	_st("Tester", g.world.generator_pos)
	for i in 3: m.request("Tester", {"k": "act", "id": "generator"})
	print("GEN ", m.generator_on)
	var can_owner: String = who_has.call("fuel_can")
	_st(can_owner, g.world.pump_pos[0])
	m.request(can_owner, {"k": "act", "id": "pump0"})
	_st("Tester", g.world.radio_pos)
	m.request("Tester", {"k": "act", "id": "radio_set"})
	print("RADIO ", m.radio_restored)
	# ---- the breaker puzzle: wrong, then right
	_st("Tester", g.world.interactables["lever"].pos)
	m.request("Tester", {"k": "act", "id": "lever"})
	print("WRONG lever spark=", evs.get("spark", 0), " barrier=", m.barrier_open)
	for i in 4:
		if m.switches[i] != m.solution[i]:
			_st("Tester", g.world.interactables["switch%d" % i].pos)
			m.request("Tester", {"k": "act", "id": "switch%d" % i})
	_st("Tester", g.world.interactables["lever"].pos)
	m.request("Tester", {"k": "act", "id": "lever"})
	print("RIGHT lever barrier=", m.barrier_open, " phase=", m.phase)
	# ---- repairs at the car
	for w in ["Tester", "Bot"]:
		_st(w, g.car.hood_pos())
	m.request("Tester", {"k": "act", "id": "hood"})
	var tb: String = who_has.call("toolbox")
	m.request(tb, {"k": "act", "id": "tools"})
	for part in ["car_battery", "engine_part"]:
		var w2: String = who_has.call(part)
		_st(w2, g.car.hood_pos())
		m.request(w2, {"k": "act", "id": part})
	var wf: String = who_has.call("fuse")
	_st(wf, g.car.fuse_pos())
	m.request(wf, {"k": "act", "id": "fuse"})
	var wc: String = who_has.call("fuel_can")
	_st(wc, g.car.fuel_pos())
	m.request(wc, {"k": "act", "id": "fuel"})
	print("INST ", m.inst, " req ", m.req, " tools ", m.tools_at_car, " all=", m.all_parts_in(), " missing=", m.missing_parts())
	# ---- creature: hit, down, grab, rescue by light, revive
	m.players.Bot.pos = g.car.global_position + Vector3(10, 0, 0)
	m.hit_player("Bot")
	m.players.Bot.prot = 0.0
	m.hit_player("Bot")
	print("BOT hp=", m.players.Bot.hp, " bleed=", m.players.Bot.bleed)
	_st("Tester", m.players.Bot.pos)
	m.request("Tester", {"k": "revive", "who": "Bot", "done": true})
	print("BOT revived hp=", m.players.Bot.hp)
	# ---- everyone in, start, drive out
	_st("Tester", g.car.seat_door(0))
	m.request("Tester", {"k": "seat", "seat": 0})
	_st("Bot", g.car.seat_door(1))
	m.request("Bot", {"k": "seat", "seat": 1})
	await get_tree().physics_frame
	m.request("Tester", {"k": "act", "id": "ignite"})
	await get_tree().create_timer(3.0).timeout
	print("ENGINE ", m.engine_state, " car.engine ", g.car.engine, " crank ev ", evs.get("crank", 0))
	g.car.global_position = Vector3(0, 0.3, World.BARRIER_Z + 20)
	g.car.rotation.y = PI
	g._test_gas = 1.0
	for i in 400:
		await get_tree().physics_frame
		if m.ended != "": break
	print("END ", m.ended, " car z ", snappedf(g.car.global_position.z, 0.1), " evidence ", m.evidence, " radio ", m.radio_restored)
	print("EVENTS ", evs)
	await get_tree().create_timer(2.0).timeout
	print("DONE")
	get_tree().quit()

func _tp(p: Vector3) -> void:
	g.player.teleport(p + Vector3(0, 0.1, 0))

func _st(who: String, p: Vector3) -> void:
	g.match_.request(who, {"k": "st", "p": [p.x, p.y, p.z], "y": 0, "x": 0, "a": "idle", "l": false, "c": false, "s": 0, "b": 1})
