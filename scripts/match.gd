class_name Match
extends Node
## The rules of a session. On the host (or in solo) this is the authority: it owns players' health,
## items, doors, objectives, the creature's brain and the endings, and it tells everyone what happened
## as events plus a regular snapshot. On the other phones the same object only mirrors that state.

signal event(ev: Dictionary)          # something happened (every phone plays it)
signal send(msg: Dictionary)          # host -> everyone (Game forwards it to the network)

const PHASE_TEXT := {
	1: "قودوا السيارة… الطريق طويل والوقت متأخر.",
	2: "السيارة خربت. دوّروا على مساعدة — فيه بيت قديم شرق الطريق.",
	3: "محطة الوقود جنوب الطريق: وقود، عدّة، كهرباء وجهاز لاسلكي.",
	4: "الطريق مسكّر بحاجز. افتحوه من غرفة التحكم في نفق الصيانة.",
	5: "ارجعوا للسيارة، ركّبوا القطع وشغّلوها… واهربوا.",
}
const PARTS := ["car_battery", "fuse", "fuel", "engine_part"]
const PART_NAMES := {"car_battery": "بطارية السيارة", "fuse": "الفيوز", "fuel": "الوقود", "engine_part": "سير المحرك"}
const BLEED := 75.0
const GRAB_TIME := 9.0
const REVIVE_TIME := 4.0

var is_host := true
var me := ""
var world: World
var car: Car
var creature: Creature
var seed := 1
var rng := RandomNumberGenerator.new()
var t := 0.0                    # seconds since the start
var phase := 1
var players := {}               # name -> Dictionary
var items := {}                 # id -> {id, kind, pos, holder, full, lit}
var doors := {}                 # id -> {open, locked}
var req := {}                   # part -> required
var inst := {}                  # part -> installed
var tools_at_car := false
var generator_on := false
var radio_restored := false
var switches := [false, false, false, false]
var solution := [true, false, true, true]
var barrier_open := false
var evidence := 0
var evidence_found: Array = []
var glovebox_used := false
var engine_state := "running"
var car_power := 1.0
var ended := ""
var end_t := 0.0
var noises: Array = []          # [pos, radius, t]
var flares: Array = []          # [pos, until]
var breadcrumbs := {}           # name -> Array[Vector3]
var _crumb_t := 0.0
var _snap_t := 0.0
var _full_t := 0.0
var _gen_noise_t := 0.0
var house_event_done := false
var hitch_done := false
var breakdown_done := false
var drive_t := 0.0
var notes_read := {}
var _next_item := 1
var started := false

# ------------------------------------------------------------------ setup
func setup_host(seed_: int, roster: Array) -> void:
	is_host = true
	seed = seed_
	rng.seed = seed_
	for i in roster.size():
		var r: Dictionary = roster[i]
		_add_player(str(r.name), str(r.char), i)
	for id in world.doors:
		var d: Door = world.doors[id]
		doors[id] = {"open": false, "locked": d.locked}
	_randomize()
	world.refresh_graph_doors()
	started = true

func _add_player(n: String, c: String, seat: int) -> void:
	players[n] = {"name": n, "char": c, "pos": car.seat_eye(mini(seat, 3)) if car else Vector3.ZERO, "yaw": PI, "pitch": 0.0, "anim": "idle",
		"hp": "healthy", "bleed": 0.0, "seat": mini(seat, 3), "hide": "", "light": false, "inv": [], "sel": 0, "conn": true,
		"prot": 0.0, "grab": 0.0, "flash": false, "battery": 0.6, "crouch": false, "spd": 0.0, "lit_by": 0.0, "rescue": 0.0, "revive": {}}

func add_late_player(n: String, c: String) -> void:
	if players.has(n):
		players[n].conn = true
		return
	var used := []
	for p in players.values(): used.append(int(p.seat))
	var seat := -1
	for s in 4:
		if not s in used:
			seat = s
			break
	_add_player(n, c, maxi(seat, 0))
	if phase > 1:
		players[n].seat = -1
		players[n].pos = car.global_position + Vector3(2.5, 0.1, 0) if car else Vector3.ZERO

func _randomize() -> void:
	# repair requirements: at least three of four parts (all four now and then)
	var parts := PARTS.duplicate()
	for p in parts: req[p] = true
	if rng.randf() < 0.7:
		req[parts[rng.randi_range(0, 3)]] = false
	for p in PARTS: inst[p] = false
	# the breaker puzzle
	solution = []
	for i in 4: solution.append(rng.randf() < 0.5)
	if not true in solution: solution[rng.randi_range(0, 3)] = true
	var spots := {}
	for a in world.spots: spots[a] = (world.spots[a] as Array).duplicate()
	var take := func(areas: Array) -> Vector3:
		var pool := []
		for a in areas:
			for p in spots.get(a, []): pool.append([a, p])
		if pool.is_empty(): return Vector3(40, 0.5, -20)
		var pick: Array = pool[rng.randi_range(0, pool.size() - 1)]
		(spots[pick[0]] as Array).erase(pick[1])
		return pick[1]
	_spawn("key_workshop", take.call(["house"]))
	_spawn("key_control", take.call(["shop"]))
	_spawn("toolbox", take.call(["workshop"]))
	if req.fuel:
		var full := rng.randf() < 0.35
		var it := _spawn("fuel_can", take.call(["workshop", "lot"] if not full else ["porch", "roadside", "lot"]))
		it.full = full
	if req.car_battery: _spawn("car_battery", take.call(["tunnel"] if rng.randf() < 0.75 else ["workshop"]))
	if req.fuse: _spawn("fuse", take.call(["shop", "house"]))
	if req.engine_part: _spawn("engine_part", take.call(["workshop", "tunnel", "roadside"]))
	for i in 2: _spawn("flashlight", take.call(["house"]))
	_spawn("flashlight", take.call(["shop"]))
	for i in 7: _spawn("battery", take.call(["house", "shop", "workshop", "tunnel", "lot", "porch"]))
	_spawn("medkit", take.call(["house"]))
	_spawn("medkit", take.call(["shop"]))
	_spawn("medkit", take.call(["tunnel"]))
	_spawn("flare", take.call(["roadside"]))
	_spawn("flare", take.call(["workshop"]))
	_spawn("flare", take.call(["tunnel"]))
	for i in maxi(2, players.size()): _spawn("walkie", take.call(["shop"]))
	_spawn("ev_photos", take.call(["house"]))
	_spawn("ev_badge", take.call(["shop", "workshop"]))
	_spawn("ev_tape", take.call(["tunnel"]))

func _spawn(kind: String, pos: Vector3) -> Dictionary:
	var id := "i%d" % _next_item
	_next_item += 1
	var it := {"id": id, "kind": kind, "pos": pos, "holder": "", "full": false, "lit": 0.0}
	items[id] = it
	return it

func clue_text() -> String:
	var s := ""
	for i in 4:
		s += ("%d ⬆   " if solution[i] else "%d ⬇   ") % (i + 1)
	return s.strip_edges()

# ------------------------------------------------------------------ queries (every phone)
func me_p() -> Dictionary:
	return players.get(me, {})

func held_kind(n: String) -> String:
	var p: Dictionary = players.get(n, {})
	if p.is_empty(): return ""
	var inv: Array = p.inv
	var sel: int = p.sel
	if sel < inv.size() and items.has(inv[sel]): return str(items[inv[sel]].kind)
	return ""

func has_kind(n: String, kind: String) -> String:
	var p: Dictionary = players.get(n, {})
	if p.is_empty(): return ""
	for id in p.inv:
		if items.has(id) and str(items[id].kind) == kind: return str(id)
	return ""

func has_flashlight(n: String) -> bool:
	var p: Dictionary = players.get(n, {})
	return not p.is_empty() and bool(p.flash)

func hide_of(n: String) -> String:
	return str(players.get(n, {}).get("hide", ""))

func hide_taken(id: String) -> bool:
	for p in players.values():
		if p.hide == id: return true
	return false

func seat_taken(s: int) -> bool:
	for p in players.values():
		if int(p.seat) == s and alive(p): return true
	return false

func alive(p: Dictionary) -> bool:
	return p.hp != "taken" and p.hp != "escaped" and bool(p.conn)

func all_parts_in() -> bool:
	for p in PARTS:
		if req.get(p, false) and not inst.get(p, false): return false
	return true

func missing_parts() -> Array:
	var out := []
	for p in PARTS:
		if req.get(p, false) and not inst.get(p, false): out.append(PART_NAMES[p])
	return out

func checklist() -> Array:
	var out := []
	out.append([("✓ " if tools_at_car else "• ") + "ضعوا عدّة التصليح عند السيارة", tools_at_car])
	for p in PARTS:
		if req.get(p, false): out.append([("✓ " if inst[p] else "• ") + "ركّبوا " + PART_NAMES[p], inst[p]])
	out.append([("✓ " if generator_on else "• ") + "شغّلوا مولّد المحطة", generator_on])
	out.append([("✓ " if radio_restored else "• ") + "أصلحوا جهاز اللاسلكي (اختياري)", radio_restored])
	out.append([("✓ " if barrier_open else "• ") + "افتحوا الحاجز من غرفة التحكم", barrier_open])
	out.append(["• الأدلة: %d / 3" % evidence, evidence >= 3])
	return out

# ------------------------------------------------------------------ host: requests from players
func request(from: String, m: Dictionary) -> void:
	if not is_host or ended != "": return
	var p: Dictionary = players.get(from, {})
	if p.is_empty(): return
	var k: String = str(m.get("k", ""))
	match k:
		"st": _rq_state(p, m)
		"pick": _rq_pick(p, str(m.get("id", "")))
		"drop": _rq_drop(p, int(m.get("slot", 0)), _v3(m.get("at", [0, 0, 0])))
		"sel": p.sel = clampi(int(m.get("slot", 0)), 0, Items.SLOTS - 1)
		"use": _rq_use(p, int(m.get("slot", 0)))
		"door": _rq_door(p, str(m.get("id", "")))
		"hide": _rq_hide(p, str(m.get("id", "")))
		"unhide": _rq_unhide(p)
		"seat": _rq_seat(p, int(m.get("seat", -1)))
		"act": _rq_act(p, str(m.get("id", "")))
		"revive": _rq_revive(p, str(m.get("who", "")), bool(m.get("done", false)))
		"flash": p.flash_on = bool(m.get("on", false))
		"car": _rq_car(p, m)
		"radio_st":
			if p.seat >= 0: _emit({"k": "station", "i": int(m.get("i", 1))})
		"horn":
			if p.seat == 0:
				_emit({"k": "horn"})
				_noise(car.global_position, 90.0)
		"noise": _noise(_v3(m.get("at", [0, 0, 0])), clampf(float(m.get("r", 5.0)), 0.0, 30.0))
		"struggle":
			if p.hp == "grabbed":
				p.rescue = float(p.rescue) + (0.13 if players.size() == 1 else 0.08)
				if float(p.rescue) >= 1.6:
					release_player(p.name, "struggle")
					if creature: creature._retreat()
		"note": notes_read[str(m.get("id", ""))] = true
		"interior": _emit({"k": "interior", "on": bool(m.get("on", false))})

static func _v3(a) -> Vector3:
	if a is Vector3: return a
	if a is Array and (a as Array).size() >= 3: return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO

func _rq_state(p: Dictionary, m: Dictionary) -> void:
	if p.hp == "grabbed" or p.hp == "taken": return
	var np := _v3(m.get("p", [0, 0, 0]))
	if p.seat < 0 and p.hide == "": p.pos = np
	p.yaw = float(m.get("y", 0.0))
	p.pitch = float(m.get("x", 0.0))
	p.anim = str(m.get("a", "idle"))
	p.light = bool(m.get("l", false))
	p.crouch = bool(m.get("c", false))
	p.spd = float(m.get("s", 0.0))
	p.battery = float(m.get("b", p.battery))

func _near(p: Dictionary, at: Vector3, r: float) -> bool:
	var from: Vector3 = p.pos
	if p.seat >= 0 and car: from = car.seat_eye(int(p.seat))
	return from.distance_to(at) <= r + 1.2

func _free_slots(p: Dictionary) -> int:
	return Items.SLOTS - (p.inv as Array).size()

func _rq_pick(p: Dictionary, id: String) -> void:
	if not items.has(id) or not _able(p): return
	var it: Dictionary = items[id]
	if it.holder != "" or not _near(p, it.pos, 2.0): return
	var kind: String = it.kind
	if Items.is_evidence(kind):
		it.holder = "#"
		evidence += 1
		evidence_found.append(kind)
		_emit({"k": "evidence", "id": id, "kind": kind, "by": p.name, "n": evidence})
		return
	if kind == "flashlight":
		if p.flash:
			# a second torch is a full battery
			p.battery = 1.0
		p.flash = true
		it.holder = "#"
		_emit({"k": "flashlight", "id": id, "by": p.name})
		return
	if _free_slots(p) <= 0:
		_emit({"k": "msg", "to": p.name, "text": "يدك مليانة — ارمِ شي أول"})
		return
	it.holder = p.name
	(p.inv as Array).append(id)
	p.sel = (p.inv as Array).size() - 1
	_emit({"k": "pick", "id": id, "by": p.name, "kind": kind})
	if kind == "toolbox" and tools_at_car: pass

func _rq_drop(p: Dictionary, slot: int, at: Vector3) -> void:
	var inv: Array = p.inv
	if slot < 0 or slot >= inv.size(): return
	var id: String = inv[slot]
	var it: Dictionary = items[id]
	inv.remove_at(slot)
	p.sel = clampi(int(p.sel), 0, maxi(0, inv.size() - 1))
	it.holder = ""
	var pos: Vector3 = p.pos
	if at.distance_to(pos) < 3.0: pos = at
	it.pos = pos
	_emit({"k": "drop", "id": id, "by": p.name, "at": [pos.x, pos.y, pos.z]})
	_noise(pos, 7.0 if str(it.kind) in ["toolbox", "car_battery", "fuel_can"] else 3.5)
	# the toolbox left by the car counts as "at the car"
	if str(it.kind) == "toolbox" and car and pos.distance_to(car.global_position) < 6.0 and phase >= 2:
		tools_at_car = true
		it.holder = "#car"
		_emit({"k": "tools_at_car", "id": id})

func _rq_use(p: Dictionary, slot: int) -> void:
	var inv: Array = p.inv
	if slot < 0 or slot >= inv.size(): return
	var id: String = inv[slot]
	var kind: String = items[id].kind
	if p.hp == "downed" and kind == "medkit":
		p.hp = "injured"
		p.bleed = 0.0
		p.prot = 6.0
		_consume(p, slot)
		_emit({"k": "revived", "who": p.name, "by": p.name, "kit": false})
		return
	if not _able(p): return
	match kind:
		"battery":
			if not p.flash: return
			p.battery = 1.0
			_consume(p, slot)
			_emit({"k": "battery", "by": p.name})
		"medkit":
			if p.hp != "injured": return
			p.hp = "healthy"
			_consume(p, slot)
			_emit({"k": "healed", "who": p.name, "by": p.name})
		"flare":
			var pos: Vector3 = p.pos
			_consume(p, slot)
			flares.append([pos, t + 55.0])
			_emit({"k": "flare", "at": [pos.x, pos.y, pos.z], "until": 55.0})
			_noise(pos, 10.0)

func _consume(p: Dictionary, slot: int) -> void:
	var inv: Array = p.inv
	var id: String = inv[slot]
	inv.remove_at(slot)
	items[id].holder = "#used"
	p.sel = clampi(int(p.sel), 0, maxi(0, inv.size() - 1))

func _able(p: Dictionary) -> bool:
	return p.hp == "healthy" or p.hp == "injured"

func _rq_door(p: Dictionary, id: String) -> void:
	if not doors.has(id) or not _able(p): return
	var d: Dictionary = doors[id]
	var node: Door = world.doors[id]
	if not _near(p, node.center(), 2.4): return
	if d.locked:
		var key := has_kind(p.name, node.key)
		if key == "":
			_emit({"k": "locked", "id": id, "by": p.name})
			return
		d.locked = false
		node.locked = false
		world.refresh_graph_doors()
		_emit({"k": "unlock", "id": id, "by": p.name})
	d.open = not d.open
	_emit({"k": "door", "id": id, "open": d.open, "by": p.name})
	_noise(node.center(), 6.0)

func set_door(id: String, open: bool, by := "") -> void:
	if not doors.has(id): return
	doors[id].open = open
	_emit({"k": "door", "id": id, "open": open, "by": by})

func _rq_hide(p: Dictionary, id: String) -> void:
	if not world.hides.has(id) or not _able(p): return
	for o in players.values():
		if o.hide == id: return
	var h: Dictionary = world.hides[id]
	if not _near(p, h.pos, 2.2): return
	p.hide = id
	_emit({"k": "hide", "who": p.name, "id": id})
	if creature: creature.saw_hide(p.name, id)

func _rq_unhide(p: Dictionary) -> void:
	if p.hide == "": return
	var h: Dictionary = world.hides.get(p.hide, {})
	p.hide = ""
	if not h.is_empty(): p.pos = h.pos
	_emit({"k": "unhide", "who": p.name})

func _rq_seat(p: Dictionary, seat: int) -> void:
	if not _able(p): return
	if seat < 0:
		if p.seat < 0: return
		var out := car.seat_door(int(p.seat))
		out.y = world.height(out.x, out.z) + 0.1
		p.pos = out
		p.seat = -1
		_emit({"k": "seat", "who": p.name, "seat": -1, "at": [out.x, out.y, out.z]})
		return
	if seat > 3: return
	for o in players.values():
		if o.seat == seat: return
	if not _near(p, car.seat_door(seat), 2.6): return
	p.seat = seat
	_emit({"k": "seat", "who": p.name, "seat": seat})

func _rq_car(p: Dictionary, m: Dictionary) -> void:
	if p.seat != 0: return
	# the driver's phone simulates the car; the host takes its word for where it is
	if not car.driver_local:
		car.follow(_v3(m.get("p", [0, 0, 0])), float(m.get("y", 0.0)), float(m.get("s", 0.0)), 0.0)
		car.steer = float(m.get("st", 0.0))

## Finished hold actions and taps on world objects.
func _rq_act(p: Dictionary, id: String) -> void:
	if not _able(p): return
	var n: String = p.name
	match id:
		"glovebox":
			if glovebox_used or p.seat < 0: return
			glovebox_used = true
			if p.flash: p.battery = 1.0
			p.flash = true
			_emit({"k": "glovebox", "by": n})
		"hood":
			if not _near(p, car.hood_pos(), 2.0) or engine_state == "running": return
			car.set_hood(not car.hood_open)
			_emit({"k": "hood", "open": car.hood_open})
			_noise(car.hood_pos(), 6.0)
		"tools":
			var tb := has_kind(n, "toolbox")
			if tb == "" or not _near(p, car.hood_pos(), 3.0): return
			var inv: Array = p.inv
			inv.erase(tb)
			items[tb].holder = "#car"
			tools_at_car = true
			_emit({"k": "tools_at_car", "id": tb, "by": n})
		"car_battery", "engine_part", "fuse":
			var at := car.fuse_pos() if id == "fuse" else car.hood_pos()
			if not _near(p, at, 2.2) or inst.get(id, false) or not req.get(id, false): return
			if id != "fuse" and not car.hood_open: return
			if not tools_at_car and has_kind(n, "toolbox") == "": return
			var part := has_kind(n, id)
			if part == "": return
			(p.inv as Array).erase(part)
			items[part].holder = "#used"
			inst[id] = true
			if id == "car_battery": car_power = 1.0
			_emit({"k": "install", "part": id, "by": n})
			_noise(at, 9.0)
		"fuel":
			if not _near(p, car.fuel_pos(), 2.2) or inst.fuel or not req.fuel: return
			var can := ""
			for iid in p.inv:
				if items[iid].kind == "fuel_can" and items[iid].full: can = iid
			if can == "": return
			items[can].full = false
			inst.fuel = true
			_emit({"k": "install", "part": "fuel", "by": n})
		"ignite":
			if p.seat != 0 or engine_state == "running" or engine_state == "cranking": return
			var ok := all_parts_in() and tools_at_car or (all_parts_in() and has_kind(n, "toolbox") != "")
			engine_state = "cranking"
			_emit({"k": "crank", "ok": ok, "missing": missing_parts()})
			_noise(car.global_position, 30.0)
		"generator":
			if generator_on or not _near(p, world.generator_pos, 2.6): return
			_noise(world.generator_pos, 30.0)
			if rng.randf() < 0.4 and not p.get("gen_tried", false):
				p.gen_tried = true
				_emit({"k": "gen_fail"})
				return
			generator_on = true
			_emit({"k": "generator"})
		"radio_set":
			if radio_restored or not _near(p, world.radio_pos, 2.0): return
			if not generator_on:
				_emit({"k": "msg", "to": n, "text": "الجهاز ما فيه كهرباء… لازم المولّد يشتغل"})
				return
			radio_restored = true
			_emit({"k": "radio"})
		"pump0", "pump1":
			if not generator_on:
				_emit({"k": "msg", "to": n, "text": "المضخة ما تشتغل بدون كهرباء"})
				return
			for iid in p.inv:
				if items[iid].kind == "fuel_can" and not items[iid].full:
					items[iid].full = true
					_emit({"k": "filled", "by": n, "id": iid})
					_noise(world.pump_pos[0], 8.0)
					return
		"switch0", "switch1", "switch2", "switch3":
			var i := int(id.substr(6))
			if not _near(p, world.interactables[id].pos, 2.0) or barrier_open: return
			switches[i] = not switches[i]
			_emit({"k": "switch", "i": i, "up": switches[i]})
		"lever":
			if not _near(p, world.interactables["lever"].pos, 2.2) or barrier_open: return
			if switches == solution:
				barrier_open = true
				_emit({"k": "barrier"})
				_noise(world.interactables["lever"].pos, 18.0)
			else:
				_emit({"k": "spark"})
				_noise(world.interactables["lever"].pos, 45.0)
				switches = [false, false, false, false]
				for i in 4: _emit({"k": "switch", "i": i, "up": false})
		_:
			if id.begins_with("pick:"): _rq_pick(p, id.substr(5))

func _rq_revive(p: Dictionary, who: String, done: bool) -> void:
	if not players.has(who) or not _able(p): return
	var o: Dictionary = players[who]
	if o.hp != "downed" or not _near(p, o.pos, 2.2): return
	if not done:
		_emit({"k": "reviving", "who": who, "by": p.name})
		return
	o.hp = "injured"
	o.bleed = 0.0
	o.prot = 7.0
	var mk := has_kind(p.name, "medkit")
	if mk != "":
		(p.inv as Array).erase(mk)
		items[mk].holder = "#used"
		o.hp = "healthy"
	_emit({"k": "revived", "who": who, "by": p.name, "kit": mk != ""})

# ------------------------------------------------------------------ host: called by the creature
func hit_player(n: String) -> void:
	var p: Dictionary = players.get(n, {})
	if p.is_empty() or float(p.prot) > 0.0: return
	if p.hide != "": _rq_unhide(p)
	if p.seat >= 0: return
	if p.hp == "healthy":
		p.hp = "injured"
		p.prot = 3.0
		_emit({"k": "hit", "who": n, "hp": "injured"})
	elif p.hp == "injured":
		p.hp = "downed"
		p.bleed = BLEED
		p.prot = 4.0
		_emit({"k": "hit", "who": n, "hp": "downed"})

func grab_player(n: String) -> bool:
	var p: Dictionary = players.get(n, {})
	if p.is_empty() or p.hp != "downed": return false
	for o in players.values():
		if o.hp == "grabbed": return false
	p.hp = "grabbed"
	p.grab = GRAB_TIME
	p.rescue = 0.0
	_emit({"k": "grabbed", "who": n})
	return true

func release_player(n: String, why: String) -> void:
	var p: Dictionary = players.get(n, {})
	if p.is_empty() or p.hp != "grabbed": return
	p.hp = "downed"
	p.bleed = maxf(float(p.bleed), 30.0)
	p.prot = 6.0
	_emit({"k": "released", "who": n, "why": why})

func pull_from_hide(n: String) -> void:
	var p: Dictionary = players.get(n, {})
	if p.is_empty() or p.hide == "": return
	_rq_unhide(p)
	p.prot = 0.0
	_emit({"k": "found", "who": n})
	hit_player(n)

func creature_event(ev: Dictionary) -> void:
	_emit(ev)

# ------------------------------------------------------------------ host tick
func host_tick(dt: float) -> void:
	if not is_host or not started: return
	t += dt
	if ended != "":
		return
	# players: protection, bleeding, grabs
	for p in players.values():
		p.prot = maxf(0.0, float(p.prot) - dt)
		if p.hp == "downed":
			p.bleed = float(p.bleed) - dt
			# alone, you can still drag yourself up after a while
			if players.size() == 1 and float(p.bleed) < BLEED - 28.0 and p.hp == "downed":
				p.hp = "injured"
				p.prot = 6.0
				_emit({"k": "revived", "who": p.name, "by": p.name, "kit": false})
				continue
			if p.bleed <= 0.0:
				p.hp = "taken"
				_drop_all(p)
				_emit({"k": "taken", "who": p.name, "why": "bleed"})
		elif p.hp == "grabbed":
			p.grab = float(p.grab) - dt
			if creature: p.pos = creature.hold_point()
			if p.grab <= 0.0:
				p.hp = "taken"
				_drop_all(p)
				_emit({"k": "taken", "who": p.name, "why": "grab"})
	# breadcrumbs (the creature follows trails)
	_crumb_t -= dt
	if _crumb_t <= 0.0:
		_crumb_t = 2.0
		for p in players.values():
			if not alive(p) or p.seat >= 0: continue
			if not breadcrumbs.has(p.name): breadcrumbs[p.name] = []
			var bc: Array = breadcrumbs[p.name]
			bc.append(p.pos)
			if bc.size() > 15: bc.pop_front()
	# noises expire
	var keep := []
	for nz in noises:
		if t - float(nz[2]) < 6.0: keep.append(nz)
	noises = keep
	var fk := []
	for f in flares:
		if t < float(f[1]): fk.append(f)
	flares = fk
	# the generator hums loudly: every so often it is a noise the creature hears
	if generator_on:
		_gen_noise_t -= dt
		if _gen_noise_t <= 0.0:
			_gen_noise_t = 35.0
			_noise(world.generator_pos, 28.0)
	_story(dt)
	if creature: creature.brain(dt, self)
	_check_end()
	_snap_t -= dt
	if _snap_t <= 0.0:
		_snap_t = 0.1
		send.emit({"t": "snap", "d": snapshot_fast()})
	_full_t -= dt
	if _full_t <= 0.0:
		_full_t = 1.0
		send.emit({"t": "full", "d": snapshot_full()})

func _drop_all(p: Dictionary) -> void:
	for id in (p.inv as Array).duplicate():
		items[id].holder = ""
		items[id].pos = p.pos + Vector3(randf_range(-0.5, 0.5), 0.05, randf_range(-0.5, 0.5))
		_emit({"k": "drop", "id": id, "by": p.name, "at": [items[id].pos.x, items[id].pos.y, items[id].pos.z]})
	p.inv = []
	if p.hide != "": p.hide = ""
	p.seat = -1

func _noise(pos: Vector3, radius: float) -> void:
	noises.append([pos, radius, t])

## The story beats and the phase.
func _story(dt: float) -> void:
	if phase == 1:
		drive_t += dt
		if car and not hitch_done and car.global_position.z < world.hitch_pos.z + 70.0:
			hitch_done = true
			if creature: creature.cue("hitch", world.hitch_pos)
		if car and not breakdown_done and (car.global_position.z < World.BREAK_Z or drive_t > 300.0):
			breakdown_done = true
			engine_state = "failing"
			_emit({"k": "breakdown"})
			if creature: creature.cue("breakdown", car.global_position + car.fwd() * 38.0)
			get_tree().create_timer(6.0).timeout.connect(func():
				engine_state = "dead"
				car_power = 0.0 if req.car_battery else 0.35
				_set_phase(2))
		return
	# phase from progress
	var want := phase
	if phase == 2:
		for p in players.values():
			if alive(p) and Vector2(p.pos.x, p.pos.z).distance_to(Vector2(-30, -140)) < 30.0: want = 3
		if has_any("key_workshop") or generator_on: want = 3
	if phase == 3:
		for p in players.values():
			if alive(p) and world.is_underground(p.pos): want = 4
	if barrier_open or (all_parts_in() and phase >= 3): want = maxi(want, 5)
	if want > phase: _set_phase(want)
	# the house: the first big scare when someone walks in
	if not house_event_done:
		for p in players.values():
			if alive(p) and World.HOUSE_RECT.has_point(Vector2(p.pos.x, p.pos.z)):
				house_event_done = true
				get_tree().create_timer(4.0).timeout.connect(_house_scare)
				break

func has_any(kind: String) -> bool:
	for it in items.values():
		if it.kind == kind and str(it.holder) != "" and not str(it.holder).begins_with("#"): return true
	return false

func _house_scare() -> void:
	if ended != "": return
	set_door("h_front", false, "#slam")
	_emit({"k": "scare_house"})
	if creature: creature.cue("knock_house", Vector3(38.0, 0.5, -12.6))

func _set_phase(p: int) -> void:
	phase = p
	_emit({"k": "phase", "p": p})
	if creature: creature.on_phase(p)

func _check_end() -> void:
	# a team wipe
	var standing := 0
	var present := 0
	for p in players.values():
		if not bool(p.conn): continue
		present += 1
		if p.hp == "healthy" or p.hp == "injured": standing += 1
	if present > 0 and standing == 0 and phase >= 2:
		var any_down := false
		for p in players.values():
			if p.hp == "downed" or p.hp == "grabbed": any_down = true
		if not any_down or _wipe_t(present):
			_end("fail")
			return
	else:
		_wipe_since = -1.0
	# the escape: the car is through the barrier and past the line
	if car and phase >= 2 and car.global_position.z < World.ESCAPE_Z:
		var all_in := true
		for p in players.values():
			if not bool(p.conn): continue
			if p.hp == "taken" or p.seat < 0: all_in = false
		for p in players.values():
			if p.seat >= 0: p.hp = "escaped" if p.hp != "taken" else p.hp
		if not all_in: _end("lost")
		elif evidence >= 3: _end("secret")
		elif not radio_restored: _end("loop")
		else: _end("escape")

var _wipe_since := -1.0
func _wipe_t(present: int) -> bool:
	if _wipe_since < 0.0: _wipe_since = t
	return t - _wipe_since > (8.0 if present > 1 else 2.0)

func _end(kind: String) -> void:
	if ended != "": return
	ended = kind
	end_t = t
	var rows := []
	for p in players.values(): rows.append({"name": p.name, "char": p.char, "hp": p.hp})
	_emit({"k": "end", "kind": kind, "time": t, "rows": rows, "evidence": evidence})

func _emit(ev: Dictionary) -> void:
	apply_event(ev)
	send.emit({"t": "ev", "d": ev})

# ------------------------------------------------------------------ every phone: events
func apply_event(ev: Dictionary) -> void:
	var k: String = str(ev.get("k", ""))
	match k:
		"pick":
			if items.has(ev.id):
				items[ev.id].holder = ev.by
				if not is_host and players.has(ev.by) and not (players[ev.by].inv as Array).has(ev.id): (players[ev.by].inv as Array).append(ev.id)
		"drop":
			if items.has(ev.id):
				items[ev.id].holder = ""
				items[ev.id].pos = _v3(ev.at)
				if not is_host and players.has(ev.by): (players[ev.by].inv as Array).erase(ev.id)
		"evidence", "flashlight":
			if items.has(ev.id): items[ev.id].holder = "#"
			if k == "evidence" and not is_host:
				evidence = int(ev.n)
				if not str(ev.kind) in evidence_found: evidence_found.append(ev.kind)
			if k == "flashlight" and not is_host and players.has(ev.by): players[ev.by].flash = true
		"glovebox":
			glovebox_used = true
			if not is_host and players.has(ev.by): players[ev.by].flash = true
		"door":
			if doors.has(ev.id): doors[ev.id].open = ev.open
			var d: Door = world.doors.get(ev.id)
			if d: d.set_open(bool(ev.open))
		"unlock":
			if doors.has(ev.id): doors[ev.id].locked = false
			var d2: Door = world.doors.get(ev.id)
			if d2: d2.locked = false
			world.refresh_graph_doors()
		"hide":
			if players.has(ev.who): players[ev.who].hide = ev.id
		"unhide":
			if players.has(ev.who): players[ev.who].hide = ""
		"seat":
			if players.has(ev.who):
				players[ev.who].seat = int(ev.seat)
				if ev.has("at"): players[ev.who].pos = _v3(ev.at)
		"hit":
			if players.has(ev.who): players[ev.who].hp = ev.hp
		"grabbed":
			if players.has(ev.who): players[ev.who].hp = "grabbed"
		"released", "revived":
			if players.has(ev.who):
				players[ev.who].hp = "downed" if k == "released" else ("healthy" if ev.get("kit", false) else "injured")
		"healed":
			if players.has(ev.who): players[ev.who].hp = "healthy"
		"taken":
			if players.has(ev.who):
				players[ev.who].hp = "taken"
				players[ev.who].seat = -1
				players[ev.who].hide = ""
				if not is_host: players[ev.who].inv = []
		"tools_at_car":
			tools_at_car = true
			if items.has(ev.id): items[ev.id].holder = "#car"
			if not is_host and ev.has("by") and players.has(ev.by): (players[ev.by].inv as Array).erase(ev.id)
		"install":
			inst[ev.part] = true
			if car and ev.part != "fuel": car.set_installed(ev.part)
			if ev.part == "car_battery": car_power = 1.0
		"hood":
			if car: car.set_hood(bool(ev.open))
		"generator":
			generator_on = true
			world.set_station_power(true)
		"radio":
			radio_restored = true
			world.set_radio_on(true)
		"switch":
			switches[int(ev.i)] = bool(ev.up)
			world.set_switch(int(ev.i), bool(ev.up))
		"barrier":
			barrier_open = true
			world.set_barrier_open(true)
			world.set_lever(true)
			world.set_tunnel_power(true)
		"spark":
			world.set_lever(true)
			get_tree().create_timer(1.0).timeout.connect(func(): world.set_lever(false))
		"breakdown":
			if car: car.start_breakdown()
			engine_state = "failing"
		"phase":
			phase = int(ev.p)
			if phase >= 2 and engine_state == "failing": engine_state = "dead"
		"crank":
			if car: car.crank(bool(ev.ok))
			var ok := bool(ev.ok)
			get_tree().create_timer(2.3).timeout.connect(func(): engine_state = "running" if ok else "dead")
		"station":
			if car: car.set_station(int(ev.i))
		"horn":
			if car: car.horn()
		"interior":
			if car: car.interior_on = bool(ev.on)
		"end":
			ended = ev.kind
	event.emit(ev)

# ------------------------------------------------------------------ snapshots
func snapshot_fast() -> Dictionary:
	var ps := {}
	for p in players.values():
		var pos: Vector3 = p.pos
		ps[p.name] = [snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01), snappedf(float(p.yaw), 0.01), snappedf(float(p.pitch), 0.01),
			p.anim, p.hp, int(p.seat), p.hide, 1 if p.light else 0, held_kind(p.name), snappedf(float(p.bleed), 0.1), snappedf(float(p.grab), 0.1)]
	var d := {"t": snappedf(t, 0.01), "p": ps, "ph": phase, "en": engine_state, "pw": car_power}
	if creature: d["c"] = creature.row()
	if car: d["car"] = car.state_row()
	return d

func snapshot_full() -> Dictionary:
	var its := []
	for it in items.values():
		var pos: Vector3 = it.pos
		its.append([it.id, it.kind, snappedf(pos.x, 0.01), snappedf(pos.y, 0.01), snappedf(pos.z, 0.01), it.holder, 1 if it.full else 0])
	var ds := {}
	for id in doors: ds[id] = [1 if doors[id].open else 0, 1 if doors[id].locked else 0]
	var ps := {}
	for p in players.values():
		ps[p.name] = {"char": p.char, "inv": p.inv, "sel": p.sel, "flash": p.flash, "battery": snappedf(float(p.battery), 0.01), "conn": p.conn}
	return {"items": its, "doors": ds, "ps": ps, "req": req, "inst": inst, "tools": tools_at_car, "gen": generator_on, "radio": radio_restored,
		"sw": switches, "sol": solution, "bar": barrier_open, "ev": evidence, "evf": evidence_found, "glove": glovebox_used, "ph": phase,
		"hood": car.hood_open if car else false, "t": t, "seed": seed, "brk": breakdown_done, "hitch": hitch_done, "house": house_event_done, "next": _next_item,
		"flares": flares.map(func(f): return [f[0].x, f[0].y, f[0].z, f[1]])}

## A client (or a new host after a migration) takes the host's word for everything.
func apply_full(d: Dictionary) -> void:
	for row in d.get("items", []):
		var id := str(row[0])
		if not items.has(id): items[id] = {"id": id, "kind": str(row[1]), "pos": Vector3.ZERO, "holder": "", "full": false, "lit": 0.0}
		var it: Dictionary = items[id]
		it.kind = str(row[1])
		it.pos = Vector3(float(row[2]), float(row[3]), float(row[4]))
		it.holder = str(row[5])
		it.full = int(row[6]) == 1
	for id in d.get("doors", {}):
		var dd: Array = d.doors[id]
		var open := int(dd[0]) == 1
		var locked := int(dd[1]) == 1
		if not doors.has(id): doors[id] = {"open": false, "locked": false}
		var node: Door = world.doors.get(id)
		if node:
			if node.open != open: node.set_open(open)
			node.locked = locked
		doors[id].open = open
		doors[id].locked = locked
	for n in d.get("ps", {}):
		var pd: Dictionary = d.ps[n]
		if not players.has(n): _add_player(n, str(pd.char), -1)
		var p: Dictionary = players[n]
		p.char = str(pd.char)
		p.inv = (pd.inv as Array).duplicate()
		p.sel = int(pd.sel)
		p.flash = bool(pd.flash)
		if n != me: p.battery = float(pd.battery)
		p.conn = bool(pd.get("conn", true))
	req = d.get("req", req)
	inst = d.get("inst", inst)
	if car:
		for part in inst:
			if inst[part] and part != "fuel" and not car.installed.get(part, false): car.set_installed(part)
		if car.hood_open != bool(d.get("hood", false)): car.set_hood(bool(d.get("hood", false)))
	tools_at_car = bool(d.get("tools", false))
	if bool(d.get("gen", false)) and not generator_on:
		generator_on = true
		world.set_station_power(true)
	if bool(d.get("radio", false)) and not radio_restored:
		radio_restored = true
		world.set_radio_on(true)
	var sw: Array = d.get("sw", switches)
	for i in 4:
		if bool(sw[i]) != bool(switches[i]): world.set_switch(i, bool(sw[i]))
		switches[i] = bool(sw[i])
	solution = d.get("sol", solution)
	if bool(d.get("bar", false)) and not barrier_open:
		barrier_open = true
		world.set_barrier_open(true, true)
		world.set_tunnel_power(true)
	evidence = int(d.get("ev", evidence))
	evidence_found = d.get("evf", evidence_found)
	glovebox_used = bool(d.get("glove", glovebox_used))
	phase = maxi(phase, int(d.get("ph", phase)))
	seed = int(d.get("seed", seed))
	breakdown_done = bool(d.get("brk", breakdown_done))
	hitch_done = bool(d.get("hitch", hitch_done))
	house_event_done = bool(d.get("house", house_event_done))
	_next_item = maxi(_next_item, int(d.get("next", _next_item)))
	if not is_host: t = float(d.get("t", t))
	flares = []
	for f in d.get("flares", []): flares.append([Vector3(float(f[0]), float(f[1]), float(f[2])), float(f[3])])
	world.refresh_graph_doors()
	world.set_clue(clue_text())
	started = true

func apply_fast(d: Dictionary) -> void:
	phase = maxi(phase, int(d.get("ph", phase)))
	engine_state = str(d.get("en", engine_state))
	car_power = float(d.get("pw", car_power))
	for n in d.get("p", {}):
		var r: Array = d.p[n]
		if not players.has(n): continue
		var p: Dictionary = players[n]
		if n != me:
			p.pos = Vector3(float(r[0]), float(r[1]), float(r[2]))
			p.yaw = float(r[3])
			p.pitch = float(r[4])
			p.anim = str(r[5])
			p.light = int(r[9]) == 1
		elif str(r[6]) == "grabbed":
			p.pos = Vector3(float(r[0]), float(r[1]), float(r[2]))
		p.hp = str(r[6])
		p.seat = int(r[7])
		p.hide = str(r[8])
		p.held = str(r[10])
		p.bleed = float(r[11])
		p.grab = float(r[12])
