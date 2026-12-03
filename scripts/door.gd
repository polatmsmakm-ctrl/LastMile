class_name Door
extends Node3D
## A hinged door. The node sits on the hinge; the panel swings around local Y.
## State changes come from the match authority (`set_open`), every phone animates it the same way.

var id := ""
var open := false
var locked := false
var key := ""            # item kind that unlocks it ("" = never locked)
var swing := 1.6         # radians when open (sign picks the direction)
var width := 0.9
var height := 2.05
var surface := "wood"
var metal := false
var angle := 0.0
var panel: Node3D
var body: StaticBody3D
var _target := 0.0
var _speed := 2.2
var label_open := "افتح الباب"
var label_close := "سكّر الباب"

func build(w: float, h: float, mat: Material, thick := 0.05, is_metal := false, knob := true) -> void:
	width = w
	height = h
	metal = is_metal
	panel = Node3D.new()
	add_child(panel)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w - 0.02, h - 0.02, thick)
	mi.mesh = bm
	mi.material_override = mat
	mi.position = Vector3(w * 0.5, h * 0.5, 0)
	panel.add_child(mi)
	if knob:
		var k := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.035
		sm.height = 0.07
		k.mesh = sm
		k.material_override = Mats.get_mat("metal")
		k.position = Vector3(w - 0.1, 1.0, thick * 0.5 + 0.03)
		panel.add_child(k)
		var k2 := k.duplicate() as MeshInstance3D
		k2.position.z = -thick * 0.5 - 0.03
		panel.add_child(k2)
	body = StaticBody3D.new()
	body.collision_layer = 32
	body.collision_mask = 0
	body.set_meta("surface", "metal" if is_metal else "wood")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h, maxf(thick, 0.08))
	cs.shape = bs
	cs.position = Vector3(w * 0.5, h * 0.5, 0)
	body.add_child(cs)
	panel.add_child(body)

func set_open(on: bool, instant := false) -> void:
	open = on
	_target = swing if on else 0.0
	if instant:
		angle = _target
		panel.rotation.y = angle

func _process(dt: float) -> void:
	if panel == null: return
	if absf(angle - _target) > 0.001:
		angle = move_toward(angle, _target, dt * _speed)
		panel.rotation.y = angle

## World position in front of the middle of the door (for interaction distance).
func center() -> Vector3:
	return global_transform * Vector3(width * 0.5, 1.0, 0)
