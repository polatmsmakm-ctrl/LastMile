extends Node
func _ready() -> void:
	var w := World.new()
	add_child(w)
	w.build_now(5, 1)
	w.env.fog_enabled = false
	w.env.volumetric_fog_enabled = false
	w.moon.light_energy = 3.0
	w.env.ambient_light_energy = 1.0
	var cam := Camera3D.new()
	add_child(cam)
	cam.global_position = Vector3(10, 60, -60)
	cam.look_at(Vector3(10, 0, -110), Vector3.FORWARD)
	cam.current = true
	cam.far = 500
	for i in 8: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/tmp/shots/top.png")
	cam.global_position = Vector3(6, 3, 40)
	cam.look_at(Vector3(0, 0, 0))
	for i in 6: await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("/tmp/shots/low.png")
	get_tree().quit()
