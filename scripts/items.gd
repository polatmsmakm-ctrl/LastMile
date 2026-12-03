class_name Items
extends RefCounted
## What can be carried: names, slots, meshes in the world and in the hand.

const DEFS := {
	"flashlight": {"name": "مصباح يدوي", "slot": false},
	"battery": {"name": "بطارية مصباح", "slot": true, "use": "تبديل البطارية"},
	"walkie": {"name": "جهاز لاسلكي", "slot": true},
	"fuel_can": {"name": "جالون وقود", "slot": true},
	"toolbox": {"name": "عدّة التصليح", "slot": true, "heavy": true},
	"medkit": {"name": "إسعافات أولية", "slot": true, "use": "عالج نفسك"},
	"fuse": {"name": "فيوز كهربائي", "slot": true},
	"car_battery": {"name": "بطارية سيارة", "slot": true, "heavy": true},
	"engine_part": {"name": "سير المحرك", "slot": true},
	"flare": {"name": "شعلة طوارئ", "slot": true, "use": "أشعل الشعلة"},
	"key_workshop": {"name": "مفتاح الورشة", "slot": true},
	"key_control": {"name": "مفتاح غرفة التحكم", "slot": true},
	"ev_photos": {"name": "ألبوم صور قديم", "slot": false, "evidence": true},
	"ev_tape": {"name": "شريط تسجيل", "slot": false, "evidence": true},
	"ev_badge": {"name": "بطاقة الحارس", "slot": false, "evidence": true},
}
const SLOTS := 4

static func label(kind: String) -> String:
	return DEFS.get(kind, {}).get("name", kind)

static func is_evidence(kind: String) -> bool:
	return DEFS.get(kind, {}).get("evidence", false)

static func takes_slot(kind: String) -> bool:
	return DEFS.get(kind, {}).get("slot", true)

static func use_label(kind: String) -> String:
	return DEFS.get(kind, {}).get("use", "")

static func hand_scale(kind: String) -> float:
	match kind:
		"toolbox", "car_battery", "fuel_can": return 0.45
		"medkit": return 0.5
		_: return 0.9

static func _mi(mesh: Mesh, mat: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	return m

static func _box(s: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = s
	return b

static func _cyl(r: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = h
	c.radial_segments = 10
	c.rings = 1
	return c

## A small mesh of the item, resting on its own bottom at y = 0.
static func mesh(kind: String) -> Node3D:
	var root := Node3D.new()
	match kind:
		"flashlight":
			var b := _mi(_cyl(0.022, 0.2), Mats.get_mat("black_plastic"), Vector3(0, 0.025, 0))
			b.rotation.z = PI * 0.5
			root.add_child(b)
		"battery":
			for i in 2:
				var c := _mi(_cyl(0.012, 0.05), Mats.get_mat("painted_yellow"), Vector3(i * 0.03, 0.025, 0))
				root.add_child(c)
		"walkie":
			root.add_child(_mi(_box(Vector3(0.06, 0.13, 0.035)), Mats.get_mat("black_plastic"), Vector3(0, 0.065, 0)))
			root.add_child(_mi(_cyl(0.005, 0.1), Mats.get_mat("black_plastic"), Vector3(0.02, 0.18, 0)))
			root.add_child(_mi(_box(Vector3(0.02, 0.01, 0.002)), Mats.emissive(Color(0.2, 1.0, 0.3), 1.5), Vector3(0, 0.11, 0.018)))
		"fuel_can":
			root.add_child(_mi(_box(Vector3(0.18, 0.32, 0.26)), Mats.get_mat("painted_red"), Vector3(0, 0.16, 0)))
			root.add_child(_mi(_box(Vector3(0.04, 0.05, 0.16)), Mats.get_mat("painted_red"), Vector3(0, 0.35, 0)))
			root.add_child(_mi(_cyl(0.02, 0.06), Mats.get_mat("painted_yellow"), Vector3(0, 0.34, 0.1)))
		"toolbox":
			root.add_child(_mi(_box(Vector3(0.45, 0.2, 0.22)), Mats.get_mat("painted_red"), Vector3(0, 0.1, 0)))
			root.add_child(_mi(_box(Vector3(0.3, 0.04, 0.03)), Mats.get_mat("metal"), Vector3(0, 0.24, 0)))
		"medkit":
			if ResourceLoader.exists("res://assets/props/medkit.glb"):
				var n := (load("res://assets/props/medkit.glb") as PackedScene).instantiate() as Node3D
				n.scale = Vector3.ONE * 0.6
				root.add_child(n)
			else:
				root.add_child(_mi(_box(Vector3(0.28, 0.12, 0.2)), Mats.get_mat("painted_white"), Vector3(0, 0.06, 0)))
				root.add_child(_mi(_box(Vector3(0.1, 0.002, 0.03)), Mats.get_mat("painted_red"), Vector3(0, 0.121, 0)))
				root.add_child(_mi(_box(Vector3(0.03, 0.002, 0.1)), Mats.get_mat("painted_red"), Vector3(0, 0.121, 0)))
		"fuse":
			root.add_child(_mi(_cyl(0.012, 0.06), Mats.get_mat("glass"), Vector3(0, 0.012, 0)))
			var cap := _mi(_cyl(0.013, 0.012), Mats.get_mat("metal"), Vector3(0, 0.012, 0.03))
			cap.rotation.x = PI * 0.5
			root.add_child(cap)
			root.get_child(0).rotation.x = PI * 0.5
			root.add_child(_mi(_box(Vector3(0.06, 0.02, 0.09)), Mats.emissive(Color(0.9, 0.4, 0.1), 0.6), Vector3(0, 0.01, 0)))
		"car_battery":
			root.add_child(_mi(_box(Vector3(0.3, 0.22, 0.18)), Mats.get_mat("black_plastic"), Vector3(0, 0.11, 0)))
			root.add_child(_mi(_cyl(0.015, 0.03), Mats.get_mat("painted_red"), Vector3(0.1, 0.235, 0)))
			root.add_child(_mi(_cyl(0.015, 0.03), Mats.get_mat("metal"), Vector3(-0.1, 0.235, 0)))
		"engine_part":
			var tor := TorusMesh.new()
			tor.inner_radius = 0.12
			tor.outer_radius = 0.14
			root.add_child(_mi(tor, Mats.get_mat("rubber"), Vector3(0, 0.012, 0)))
		"flare":
			var f := _mi(_cyl(0.017, 0.25), Mats.get_mat("painted_red"), Vector3(0, 0.017, 0))
			f.rotation.z = PI * 0.5
			root.add_child(f)
		"key_workshop", "key_control":
			var col := Mats.get_mat("painted_yellow") if kind == "key_workshop" else Mats.get_mat("metal")
			var ring := TorusMesh.new()
			ring.inner_radius = 0.012
			ring.outer_radius = 0.02
			root.add_child(_mi(ring, col, Vector3(-0.03, 0.004, 0)))
			root.add_child(_mi(_box(Vector3(0.05, 0.006, 0.012)), col, Vector3(0.01, 0.004, 0)))
			var tag := _mi(_box(Vector3(0.04, 0.003, 0.025)), Mats.get_mat("paper"), Vector3(-0.07, 0.003, 0.01))
			root.add_child(tag)
		"ev_photos":
			root.add_child(_mi(_box(Vector3(0.24, 0.05, 0.3)), Mats.get_mat("fabric"), Vector3(0, 0.025, 0)))
		"ev_tape":
			root.add_child(_mi(_box(Vector3(0.11, 0.015, 0.07)), Mats.get_mat("black_plastic"), Vector3(0, 0.008, 0)))
			root.add_child(_mi(_box(Vector3(0.07, 0.002, 0.03)), Mats.get_mat("paper"), Vector3(0, 0.017, 0)))
		"ev_badge":
			root.add_child(_mi(_box(Vector3(0.09, 0.004, 0.06)), Mats.get_mat("paper"), Vector3(0, 0.002, 0)))
			root.add_child(_mi(_box(Vector3(0.03, 0.002, 0.035)), Mats.get_mat("painted_red"), Vector3(-0.02, 0.005, 0)))
		_:
			root.add_child(_mi(_box(Vector3(0.1, 0.1, 0.1)), Mats.get_mat("metal"), Vector3(0, 0.05, 0)))
	return root
