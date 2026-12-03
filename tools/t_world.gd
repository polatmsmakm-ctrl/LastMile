extends Node
func _ready() -> void:
	var t0 := Time.get_ticks_msec()
	var w := World.new()
	add_child(w)
	w.build_now(1234, 1)
	print("WORLD built ms=", Time.get_ticks_msec() - t0, " ia=", w.interactables.size(), " doors=", w.doors.size(), " hides=", w.hides.size(), " graph=", w.graph.get_point_count())
	for a in w.spots: print("spot ", a, " ", w.spots[a].size())
	var p := w.path(Vector3(0,0,0), Vector3(46.5, -6, -288))
	print("path len ", p.size())
	var p2 := w.path(Vector3(0,0,100), Vector3(-38.5, 0.15, -137.5))
	print("path2 len ", p2.size())
	# count unconnected graph points
	var lonely := 0
	for id in w.graph.get_point_ids():
		if w.graph.get_point_connections(id).size() == 0: lonely += 1
	print("lonely ", lonely)
	get_tree().quit()
