extends Node
## Screenshots of key places: NF_SHOTS=dir xvfb-run godot --rendering-driver opengl3 res://tools/t_shot.tscn
var g: Game
func _ready() -> void:
	G.username = "Shot"
	g = Game.new()
	g.test_mode = true
	g.start(777, [{"name": "Shot", "char": "survivor2"}, {"name": "Sara", "char": "survivor1"}], "Shot", true)
	add_child(g)
	while not g.built: await get_tree().process_frame
	g._intro_done = true
	g.hud.dark = 0.0
	var dir := OS.get_environment("NF_SHOTS")
	if dir == "": dir = "/tmp/shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var shots := [
		["road_ahead", "pos", Vector3(1.0, 1.6, 30.0), 0.0, -0.05],
		["house", "pos", Vector3(22, 1.6, -21), -PI * 0.5 + 0.0, 0.0],
		["house_in", "pos", Vector3(36.0, 2.0, -22.5), -PI * 0.5, -0.1],
		["station", "pos", Vector3(-5, 1.7, -128), PI * 0.5 + 0.6, 0.0],
		["tunnel_ramp", "pos", Vector3(40, 1.7, -218), 0.0, -0.3],
		["tunnel_in", "pos", Vector3(40, -4.4, -246), 0.0, -0.05],
		["control", "pos", Vector3(44.5, -4.4, -287.5), -PI * 0.5, -0.1],
		["barrier", "pos", Vector3(1.5, 1.6, -312), 0.0, -0.05],
		["creature", "creature", Vector3(2.0, 1.6, 6.0), 0.0, 0.0],
	]
	for s in shots:
		var name: String = s[0]
		g.player.light_on = true
		g.player.has_flashlight = true
		g.player.battery = 1.0
		if s[1] == "car":
			g.player.seat = 0
			g.car.show_inside(true)
			g.player.yaw = g.car.rotation.y + PI
			g.player.pitch = s[4]
			g.player.light_on = false
		elif s[1] == "creature":
			g.match_.players.Shot.seat = -1
			g.player.seat = -1
			g.car.show_inside(false)
			g.player.teleport(Vector3(2.0, 0.2, 6.0))
			g.player.yaw = 0.0
			g.player.pitch = 0.0
			g.creature.global_position = Vector3(2.0, 0.0, 1.0)
			g.creature.rotation.y = 0.0
			g.creature._fade_want = 1.0
			g.creature._set_visible(1.0)
			g.creature.play("walk")
		else:
			g.match_.players.Shot.seat = -1
			g.player.seat = -1
			g.car.show_inside(false)
			var p: Vector3 = s[2]
			g.player.teleport(p - Vector3(0, 1.62, 0))
			g.player.yaw = s[3]
			g.player.pitch = s[4]
		for i in 12: await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(dir + "/" + name + ".png")
		print("SHOT ", name)
	get_tree().quit()
