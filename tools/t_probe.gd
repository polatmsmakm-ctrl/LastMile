extends Node
func _ready() -> void:
	var ps := load("res://assets/chars/survivor3.glb") as PackedScene
	var m := ps.instantiate() as Node3D
	add_child(m)
	var sk := m.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	print("skel path ", m.get_path_to(sk), " skel xform ", sk.global_transform)
	var p := sk.get_parent() as Node3D
	while p != null and p != self:
		print("  parent ", p.name, " ", p.transform)
		p = p.get_parent() as Node3D
	for i in sk.get_bone_count():
		var n := sk.get_bone_name(i)
		if "Thumb" in n or "Index" in n or "Middle" in n or "Ring" in n or "Pinky" in n:
			if not n.ends_with("1"): continue
		print(i, " ", n, " parent=", sk.get_bone_parent(i), " world=", (sk.global_transform * sk.get_bone_global_rest(i)).origin.snapped(Vector3.ONE*0.01))
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		print("mesh ", mi.name, " aabb ", (mi as MeshInstance3D).get_aabb())
	get_tree().quit()
