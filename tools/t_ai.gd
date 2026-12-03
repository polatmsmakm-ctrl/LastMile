extends Node
## Headless: the creature's brain over a few minutes of a mid-game, with two players.
var _last := ""
func _ready() -> void:
	G.username = "A"
	Engine.time_scale = 4.0
	var g := Game.new()
	g.test_mode = true
	g.start(99, [{"name": "A", "char": "survivor2"}, {"name": "B", "char": "survivor1"}], "A", true)
	add_child(g)
	while not g.built: await get_tree().process_frame
	g._intro_done = true
	var m := g.match_
	var seen := {}
	var evs := {}
	m.event.connect(func(e): evs[str(e.k)] = int(evs.get(str(e.k), 0)) + 1)
	m.breakdown_done = true
	m.engine_state = "dead"
	m._set_phase(3)
	m.players.A.seat = -1
	m.players.B.seat = -1
	m.players.A.pos = Vector3(20, 0.5, -90)
	await get_tree().process_frame
	g.player.teleport(Vector3(20, 0.5, -90))
	m.players.B.pos = Vector3(-20, 0.3, -150)
	m.players.A.light = true
	g.creature.cooldown = 2.0
	var t := 0.0
	while t < 200.0:
		await get_tree().process_frame
		t += get_process_delta_time()
		# B wanders the gas station lot, A walks on the trail with the torch on
		m.players.B.pos = Vector3(-20 + sin(t * 0.2) * 10.0, 0.2, -150 + cos(t * 0.15) * 8.0)
		m.players.B.yaw = t
		g._test_move = Vector2(sin(t * 0.3), -1).normalized() * 0.7
		g.player.light_on = true
		g.player.has_flashlight = true
		g.player.battery = 1.0
		var sn: String = Creature.STATE_NAMES[g.creature.state]
		if not seen.has(sn) or _last != sn: print(snappedf(t,0.1), " -> ", sn, " cd=", snappedf(g.creature.cooldown,0.1), " pos=", g.creature.global_position.snapped(Vector3.ONE), " fade=", snappedf(g.creature.fade,0.01))
		_last = sn
		seen[sn] = true
		if sn == "hunting" and fmod(t, 2.0) < get_process_delta_time():
			print("   hunt d=", snappedf(g.creature.global_position.distance_to(g.player.global_position), 0.1), " target=", g.creature.target, " path=", g.creature.path.size(), "/", g.creature.path_i, " vel=", snappedf(Vector2(g.creature.velocity.x, g.creature.velocity.z).length(), 0.1), " lit=", snappedf(g.creature.lit_on, 0.1), " anim=", g.creature.cur_anim, " sees=", g.creature._can_see_point(g.player.global_position + Vector3(0,1,0), 50.0), " cpos=", g.creature.global_position.snapped(Vector3.ONE*0.1), " floor=", g.creature.is_on_floor(), " real=", g.creature.get_real_velocity().snapped(Vector3.ONE*0.1), " cols=", range(g.creature.get_slide_collision_count()).map(func(i): return [(g.creature.get_slide_collision(i).get_collider() as Node).name, g.creature.get_slide_collision(i).get_normal().snapped(Vector3.ONE*0.01)]))
		if m.players.A.hp == "downed" and t > 120.0: m.players.A.bleed = 1.0
	print("AI states: ", seen.keys())
	print("AI events: ", evs)
	print("A hp=", m.players.A.hp, " B hp=", m.players.B.hp, " creature at ", g.creature.global_position.snapped(Vector3.ONE), " ended=", m.ended)
	print("END ai ok")
	get_tree().quit()
