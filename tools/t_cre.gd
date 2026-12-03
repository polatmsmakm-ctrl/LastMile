extends Node
func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.2, 0.2, 0.22)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var l := DirectionalLight3D.new()
	l.rotation_degrees = Vector3(-35, 30, 0)
	l.light_energy = 1.5
	add_child(l)
	var w := World.new()
	add_child(w)
	var floor_ := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(20, 20)
	floor_.mesh = pm
	add_child(floor_)
	var c := Creature.new()
	add_child(c)
	c.setup(w)
	c.global_position = Vector3(0, 0, 0)
	c._fade_want = 1.0
	c._set_visible(1.0)
	var r := CharacterRig.new()
	add_child(r)
	r.setup("survivor2")
	r.position = Vector3(1.2, 0, 0)
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(0.6, 1.4, 5.0)
	cam.look_at(Vector3(0.6, 1.2, 0))
	cam.current = true
	var poses := [["idle", 0.6], ["walk", 0.35], ["sprint", 0.3], ["attack", 0.45]]
	var i := 0
	for p in poses:
		c.play(p[0])
		r.play(p[0] if p[0] != "attack" else "idle")
		await get_tree().create_timer(p[1]).timeout
		for k in 3: await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("/tmp/shots/cre_%d.png" % i)
		i += 1
	cam.global_position = Vector3(1.6, 1.3, 2.5)
	cam.look_at(Vector3(0, 1.9, 0))
	for k in 4: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/tmp/shots/cre_4.png")
	get_tree().quit()
