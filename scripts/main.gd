extends Node
## The root: the menu or a game, and the hand-over between them.

var menu: Menu
var game: Game

func _ready() -> void:
	get_tree().root.theme = UIKit.theme()
	Net.start_game.connect(_on_net_start)
	_show_menu()

func _show_menu(page := "main") -> void:
	if game:
		game.queue_free()
		game = null
	Sfx.root3d = null
	menu = Menu.new()
	menu.name = "Menu"
	add_child(menu)
	menu.play_solo.connect(_start_solo)
	menu.open(page)

func _start_solo(char_id: String) -> void:
	Net.online = false
	Net.in_game = false
	var name := G.display_name()
	_start(randi_range(1, 2000000000), [{"name": name, "char": char_id}], name, true)

func _on_net_start(seed: int, host: String, roster: Array) -> void:
	var rs := []
	for r in roster: rs.append({"name": str(r.name), "char": str(r.get("char", "survivor1"))})
	_start(seed, rs, Net.me, host == Net.me)

func _start(seed: int, roster: Array, me: String, host: bool) -> void:
	if game: return
	if menu:
		menu.queue_free()
		menu = null
	game = Game.new()
	game.name = "Game"
	game.start(seed, roster, me, host)
	game.finished.connect(_on_finished)
	add_child(game)

func _on_finished(kind: String) -> void:
	var online := Net.online
	Net.end_game()
	_show_menu.call_deferred("lobby" if online and not Net.room.is_empty() else "main")
