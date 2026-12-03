extends Node
func _ready() -> void:
	G.username = "T"
	var g := Game.new()
	g.test_mode = true
	g.start(4242, [{"name": "T", "char": "survivor2"}], "T", true)
	add_child(g)
	while not g.built: await get_tree().process_frame
	g._intro_done = true
	g._test_gas = 1.0
	for i in 240:
		await get_tree().physics_frame
		if i % 20 == 0:
			var cols := []
			for k in g.car.get_slide_collision_count():
				var c := g.car.get_slide_collision(k)
				cols.append([c.get_normal().snapped(Vector3.ONE*0.01), (c.get_collider() as Node).name if c.get_collider() else "?"])
			print(i, " z=", snappedf(g.car.global_position.z, 0.01), " y=", snappedf(g.car.global_position.y, 0.01), " spd=", snappedf(g.car.speed, 0.01), " floor=", g.car.is_on_floor(), " cols=", cols, " eng=", g.car.engine, " ms=", g.match_.engine_state)
	get_tree().quit()
