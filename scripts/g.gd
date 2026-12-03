extends Node
## Global settings, the player's profile and shared constants (autoload "G").

signal settings_changed

const VERSION := "1.0.0"
const CFG := "user://settings.cfg"
const DEFAULT_SERVER := "wss://lastmile-server.onrender.com"

## The four friends. Character ids are the owner's models in assets/chars.
const CHARS := ["survivor2", "survivor1", "survivor3", "survivor8"]
const CHAR_NAMES := {"survivor1": "سارة", "survivor2": "فهد", "survivor3": "خالد", "survivor8": "نورة"}
const MALE := ["survivor2", "survivor3"]
const ACCENT := Color(0.86, 0.62, 0.32)       # warm amber, the one accent of the interface
const DANGER := Color(0.78, 0.16, 0.12)

# ---------------- settings ----------------
var username := ""
var server_url := DEFAULT_SERVER
var char_id := "survivor2"
var look_sens := 1.0
var invert_y := false
var brightness := 1.0          # exposure multiplier, 0.6 .. 1.6
var vol_master := 0.9
var vol_sfx := 1.0
var vol_ambience := 0.85
var vol_voice := 1.0
var vol_music := 0.75
var voice_enabled := true
var open_mic := false          # false: push to talk
var mimic_consent := false     # the creature may imitate my voice to the others (session only, never saved)
var haptics := true
var quality := 1               # 0 low, 1 high, 2 ultra
var subtitles := true
var friends: PackedStringArray = []
# stats
var games := 0
var escapes := 0
var endings_seen: PackedStringArray = []
var best_time := 0.0

func _ready() -> void:
	load_settings()
	process_mode = Node.PROCESS_MODE_ALWAYS

func load_settings() -> void:
	var c := ConfigFile.new()
	if c.load(CFG) != OK: return
	username = c.get_value("p", "username", username)
	server_url = c.get_value("p", "server", server_url)
	char_id = c.get_value("p", "char", char_id)
	if not char_id in CHARS: char_id = CHARS[0]
	look_sens = c.get_value("s", "sens", look_sens)
	invert_y = c.get_value("s", "invert", invert_y)
	brightness = c.get_value("s", "bright", brightness)
	vol_master = c.get_value("s", "vm", vol_master)
	vol_sfx = c.get_value("s", "vs", vol_sfx)
	vol_ambience = c.get_value("s", "va", vol_ambience)
	vol_voice = c.get_value("s", "vv", vol_voice)
	vol_music = c.get_value("s", "vmu", vol_music)
	voice_enabled = c.get_value("s", "voice", voice_enabled)
	open_mic = c.get_value("s", "openmic", open_mic)
	mimic_consent = c.get_value("s", "mimic", mimic_consent)
	haptics = c.get_value("s", "haptics", haptics)
	quality = c.get_value("s", "quality", quality)
	subtitles = c.get_value("s", "subs", subtitles)
	friends = PackedStringArray(c.get_value("p", "friends", []))
	games = c.get_value("st", "games", 0)
	escapes = c.get_value("st", "escapes", 0)
	endings_seen = PackedStringArray(c.get_value("st", "endings", []))
	best_time = c.get_value("st", "best", 0.0)

func save_settings() -> void:
	var c := ConfigFile.new()
	c.set_value("p", "username", username)
	c.set_value("p", "server", server_url)
	c.set_value("p", "char", char_id)
	c.set_value("p", "friends", Array(friends))
	c.set_value("s", "sens", look_sens)
	c.set_value("s", "invert", invert_y)
	c.set_value("s", "bright", brightness)
	c.set_value("s", "vm", vol_master)
	c.set_value("s", "vs", vol_sfx)
	c.set_value("s", "va", vol_ambience)
	c.set_value("s", "vv", vol_voice)
	c.set_value("s", "vmu", vol_music)
	c.set_value("s", "voice", voice_enabled)
	c.set_value("s", "openmic", open_mic)
	c.set_value("s", "mimic", mimic_consent)
	c.set_value("s", "haptics", haptics)
	c.set_value("s", "quality", quality)
	c.set_value("s", "subs", subtitles)
	c.set_value("st", "games", games)
	c.set_value("st", "escapes", escapes)
	c.set_value("st", "endings", Array(endings_seen))
	c.set_value("st", "best", best_time)
	c.save(CFG)
	Sfx.apply_volumes()
	settings_changed.emit()

## Backup: the whole profile as one line of text on the clipboard (paste it into Notes / Files).
func export_backup() -> String:
	var d := {"v": 1, "username": username, "char": char_id, "friends": Array(friends), "sens": look_sens,
		"invert": invert_y, "bright": brightness, "vm": vol_master, "vs": vol_sfx, "va": vol_ambience, "vv": vol_voice,
		"voice": voice_enabled, "openmic": open_mic, "haptics": haptics, "quality": quality, "subs": subtitles,
		"games": games, "escapes": escapes, "endings": Array(endings_seen), "best": best_time, "server": server_url}
	var s := "LASTMILE1:" + Marshalls.utf8_to_base64(JSON.stringify(d))
	DisplayServer.clipboard_set(s)
	return s

func import_backup(s: String) -> bool:
	s = s.strip_edges()
	if not s.begins_with("LASTMILE1:"): return false
	var js := Marshalls.base64_to_utf8(s.substr(10))
	var d = JSON.parse_string(js)
	if typeof(d) != TYPE_DICTIONARY: return false
	username = str(d.get("username", username))
	char_id = str(d.get("char", char_id))
	if not char_id in CHARS: char_id = CHARS[0]
	friends = PackedStringArray(d.get("friends", []))
	look_sens = float(d.get("sens", look_sens))
	invert_y = bool(d.get("invert", invert_y))
	brightness = float(d.get("bright", brightness))
	vol_master = float(d.get("vm", vol_master))
	vol_sfx = float(d.get("vs", vol_sfx))
	vol_ambience = float(d.get("va", vol_ambience))
	vol_voice = float(d.get("vv", vol_voice))
	voice_enabled = bool(d.get("voice", voice_enabled))
	open_mic = bool(d.get("openmic", open_mic))
	haptics = bool(d.get("haptics", haptics))
	quality = int(d.get("quality", quality))
	subtitles = bool(d.get("subs", subtitles))
	games = int(d.get("games", games))
	escapes = int(d.get("escapes", escapes))
	endings_seen = PackedStringArray(d.get("endings", []))
	best_time = float(d.get("best", best_time))
	server_url = str(d.get("server", server_url))
	save_settings()
	return true

func record_ending(kind: String, escaped: bool, secs: float) -> void:
	games += 1
	if escaped:
		escapes += 1
		if best_time <= 0.0 or secs < best_time: best_time = secs
	if not kind in endings_seen: endings_seen.append(kind)
	save_settings()

func vibrate(ms: int, amp := 0.5) -> void:
	if haptics: Input.vibrate_handheld(ms, amp)

func char_name(c: String) -> String:
	return CHAR_NAMES.get(c, c)

func display_name() -> String:
	return username if username != "" else "لاعب"

## Seconds → "12:05"
static func clock(secs: float) -> String:
	var s := int(secs)
	return "%d:%02d" % [s / 60, s % 60]

static func is_mobile() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("ios") or OS.has_feature("android")
