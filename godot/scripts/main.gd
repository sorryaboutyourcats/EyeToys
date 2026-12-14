extends Node3D
## Entry point: XR setup (or desktop fallback), environment, gaze-driven menu,
## game manager, HUD, and splat backgrounds.
##
## Headset: look at a card for 1 s (or look + trigger) to select. Both thumbsticks pressed in and held = menu.
## Menu ("EyeToys"): pages main / tests / options, plus a "calibrate first?" prompt. All text uses UI.font().
## Desktop (no headset): mouse = gaze, click = select, A/D = turn, Esc = menu,
## C = cursor on/off, B = next background.

## Main page: the polished games plus Calibrate. The "Tests" page holds the earlier experiments.
## HIDDEN_GAMES are not on any page (still startable with --start=<id>, still in the autotest).
const MAIN_GAMES := [
	preload("res://scripts/games/lane_racer.gd"),
	preload("res://scripts/games/funny_face.gd"),
	preload("res://scripts/games/calibrate.gd"),
]
const TEST_GAMES := [
	preload("res://scripts/games/gaze_test.gd"),
	preload("res://scripts/games/orb_pop.gd"),
	preload("res://scripts/games/fire_ice.gd"),
	preload("res://scripts/games/stare_bloom.gd"),
]
const HIDDEN_GAMES := [
	preload("res://scripts/games/beat_tunnel.gd"),
	preload("res://scripts/games/eye_reader.gd"),
]
## Starting one of these never asks "calibrate first?".
const NO_CALIB_PROMPT := ["calibrate", "gazetest"]
const SETUP_COLOR := Color(0.04, 0.34, 0.36, 0.92)      # the Calibrate card: setup, not a game
const CURSOR_MODES := ["menus", "always", "off"]
var GAMES: Array = MAIN_GAMES + TEST_GAMES + HIDDEN_GAMES

var gaze: Gaze
var sfx: Sfx
var controllers := {}  # "left_hand"/"right_hand" -> XRController3D
var backgrounds: SplatBackgrounds
var environment: Environment
var osc: OscReceiver           # shared: SteamVR eyelid data over OSC (one listener for all games)
var pages := {}                # "main" | "tests" | "options" | "prompt" -> Node3D
var calib_asked := false       # the "calibrate first?" prompt was answered (or must not be shown) this session
var show_welcome := false      # show first-time welcome page on initial menu entry
var show_calib_on_start := false
var prompt_game: GDScript = null
var prompt_ask_panel: GazePanel
var prompt_no_btn: GazePanel
var warning_game: GDScript = null
var warning_panel: GazePanel
var _env_defaults := {}
var passthrough_active := false
var xr_interface: XRInterface
var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var desktop_camera: Camera3D
var _vr_watch_enabled := false
var _vr_log_path := ""
var _vr_watch_timer := 0.0
var _vr_watch_start_mtime := 0
var _vr_watch_start_size := -1
var _vr_watch_start_osc := 0
var _vr_switch_t := -1.0
var _vr_signals_connected := false
var _xr_focused_once := false
var _xr_dash_dismiss_stage := 0   # 0 = idle, 1 = tried vrcmd --hidedashboard, 2 = tried toggle fallback / done
var _xr_dash_dismiss_t := -1.0

var env_props: Array[Node3D] = []  # floor/stars: hidden when a splat background or Bliss menu is shown
var bliss_props: Array[Node3D] = []
var bliss_clouds: Array[Node3D] = []
var bliss_sky: Sky
var menu_env_active := false
var xp_dark := true
var xp_themed_panels: Array[GazePanel] = []
var xp_info_panels: Array[GazePanel] = []
var xp_win: GazePanel
var wordart_logo: Node3D
var stick_tip: GazePanel
var xp_min_tab: GazePanel
var menu_minimized := false
var current_page := "main"
var hills_mat: StandardMaterial3D
var hills_colors_light := PackedColorArray()
var cloud_top_mat: StandardMaterial3D
var cloud_base_mat: StandardMaterial3D
var grass_node: MultiMeshInstance3D
var grass_mat: ShaderMaterial
var grass_grow := 0.0
var grass_trail_pos := PackedVector3Array()
var grass_trail_age := PackedFloat32Array()
var grass_trail_dir := PackedVector3Array()
var grass_trail_idx := 0
var grass_last_hit := Vector3.ZERO
var grass_has_hit := false
var grass_emit_t := 0.0
var menu: Node3D
var result_root: Node3D
var result_run_panel: GazePanel
var result_board_panels: Array[GazePanel] = []
var result_toggle_cards: Array[GazePanel] = []
var result_data: Dictionary = {}
var result_view := "world"
var result_user_picked_view := false
var result_seq := 0
var _rig_base_yaw := 0.0
var _rig_base_xz := Vector3.ZERO
var _rig_offset := Vector3.ZERO
var hud: GazePanel
var status_panel: GazePanel
var bg_card: GazePanel
var cursor: DwellRing
var cursor_mode := "menus"
var cursor_card: GazePanel
var desktop_res := "720p"
var res_card: GazePanel
var cursor_hidden_by_game := false
var in_game_menu := false
var cards: Array[GazePanel] = []
var calib_card: GazePanel
var recenter_card: GazePanel
var recenter_timer := 0.0
var recenter_last_sec := 0

var mode := "menu"  # menu | game | result
## Cards by controller. A game can set `hand_cards` (Lane Racer does on its initials keyboard): then a
## controller that is moved or pressed takes over from the eyes. A laser from that hand shows what it points at,
## its trigger selects, and gaze dwell is off until the controller has been still for HAND_IDLE seconds.
const HAND_MOVE := 0.04        # metres within HAND_WINDOW seconds that count as "the controller is being used"
const HAND_WINDOW := 0.5
const HAND_IDLE := 6.0
var hand_cards := false
var pointer_hand := ""         # "" = the eyes select
var _hand_ref := {}            # hand -> [position, time]
var _pointer_t := 0.0
var laser: MeshInstance3D
const EXIT_HOLD := 0.6         # seconds both thumbsticks must be held in to leave a game
var _sticks := {}              # hand -> thumbstick pressed in
var exit_hold := 0.0
var exit_ring: DwellRing
var game: Node3D = null
var current_game: GDScript = null
var pending_face := false
var status_timer := 0.0
var fps_timer := 0.0
var autotest := false


func _ready() -> void:
	autotest = "--autotest" in OS.get_cmdline_user_args()
	var has_start := false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start=") or arg == "--autotest":
			calib_asked = true      # dev runs go straight in
		if arg.begins_with("--start="):
			has_start = true
	show_welcome = (not bool(UI.get_setting("ui", "welcome_seen", false)) and not autotest and not has_start) or ("--welcome" in OS.get_cmdline_user_args())
	show_calib_on_start = bool(UI.get_setting("ui", "ask_calib_on_start", true)) and not autotest and not has_start
	xp_dark = str(UI.get_setting("ui", "xp_theme", "dark")) != "light"
	cursor_mode = str(UI.get_setting("ui", "cursor_mode", "menus"))
	if not cursor_mode in CURSOR_MODES:
		cursor_mode = "menus"
	desktop_res = "1080p" if str(UI.get_setting("ui", "desktop_res", "720p")) == "1080p" else "720p"
	var has_res_arg := false
	for a in OS.get_cmdline_args():
		if a.begins_with("--resolution"):
			has_res_arg = true
			break
	if desktop_res == "1080p" and not OS.has_feature("headless") and not has_res_arg:
		_apply_desktop_res(desktop_res)
	gaze = Gaze.new()
	add_child(gaze)
	sfx = Sfx.new()
	add_child(sfx)
	sfx.prewarm()      # render every sound in the background now, so none is built in the middle of a game
	osc = OscReceiver.new()
	add_child(osc)
	_build_world()
	_setup_xr()
	backgrounds = SplatBackgrounds.new()
	add_child(backgrounds)
	backgrounds.status_changed.connect(_on_bg_status)
	backgrounds.background_changed.connect(_on_bg_changed)
	_build_menu()
	show_menu()
	print("[app] log file: ", ProjectSettings.globalize_path("user://logs/godot.log"))
	if autotest:
		_run_autotest()
	# Dev shortcut: godot --path . -- --start=fireice  (any game ID)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start="):
			var id := arg.trim_prefix("--start=")
			for g in GAMES:
				if g.ID == id:
					start_game.call_deferred(g)


# ---------------------------------------------------------------- XR / cameras

func _setup_xr() -> void:
	xr_origin = XROrigin3D.new()
	add_child(xr_origin)
	xr_camera = XRCamera3D.new()
	xr_origin.add_child(xr_camera)
	desktop_camera = Camera3D.new()
	desktop_camera.position = Vector3(0, 1.6, 0)
	desktop_camera.fov = 70
	add_child(desktop_camera)

	for hand in ["left_hand", "right_hand"]:
		var c := XRController3D.new()
		c.tracker = hand
		c.pose = &"aim"
		c.button_pressed.connect(_on_controller_button.bind(hand))
		c.button_released.connect(_on_controller_release.bind(hand))
		var m := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.03, 0.03, 0.12)
		m.mesh = box
		var cm := UI.unshaded(Color(0.6, 0.65, 0.75), false, true)
		cm.cull_mode = BaseMaterial3D.CULL_BACK
		cm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS
		cm.render_priority = 0
		m.material_override = cm
		c.add_child(m)
		xr_origin.add_child(c)
		controllers[hand] = c

	gaze.xr_origin = xr_origin
	gaze.xr_camera = xr_camera
	gaze.desktop_camera = desktop_camera

	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface and xr_interface.is_initialized():
		_activate_xr()
	else:
		desktop_camera.current = true
		print("[xr] no headset / OpenXR not running: desktop mode (mouse = gaze)")
		_arm_vr_watch(2.0)


func _activate_xr() -> void:
	get_viewport().use_xr = true
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	if not OS.has_feature("headless"):
		DisplayServer.window_move_to_foreground()
	xr_camera.current = true
	gaze.xr_active = true
	_vr_watch_enabled = false
	_vr_switch_t = -1.0
	_xr_focused_once = false
	_xr_dash_dismiss_stage = 0
	_xr_dash_dismiss_t = -1.0
	var oxr := xr_interface as OpenXRInterface
	if not _vr_signals_connected:
		_vr_signals_connected = true
		oxr.session_begun.connect(_on_session_begun)
		oxr.session_visible.connect(_on_session_visible)
		oxr.session_focussed.connect(_on_session_focussed)
		oxr.session_stopping.connect(_on_session_stopping)
		oxr.pose_recentered.connect(func():
			_rig_base_yaw = 0.0
			_rig_base_xz = Vector3.ZERO
			xr_origin.rotation = Vector3.ZERO
			xr_origin.position = _rig_offset
			pending_face = true)
	print("[xr] OpenXR initialised")


func _on_session_stopping() -> void:
	print("[xr] OpenXR session stopping: returning to desktop mode")
	_xr_focused_once = false
	_xr_dash_dismiss_stage = 0
	_xr_dash_dismiss_t = -1.0
	get_viewport().use_xr = false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
	desktop_camera.current = true
	gaze.xr_active = false
	_arm_vr_watch(3.0)


static func vr_log_tail_is_active(tail: String) -> bool:
	if tail.strip_edges() == "":
		return false
	if tail.contains("VR compositor shutting down") or tail.contains("Cleaning up") or tail.contains("Render thread ending"):
		return false
	return true


func _xr_disabled_by_cmdline() -> bool:
	if OS.has_feature("headless") or not OS.has_feature("windows") or autotest:
		return true
	if "--no-vr-watch" in OS.get_cmdline_user_args():
		return true
	var args := OS.get_cmdline_args()
	for i in args.size():
		if args[i] == "--xr-mode=off":
			return true
		if args[i] == "--xr-mode" and i + 1 < args.size() and args[i + 1] == "off":
			return true
	return false


func _find_vr_compositor_log() -> String:
	var local_app := OS.get_environment("LOCALAPPDATA")
	if local_app != "":
		var vrpath := local_app.path_join("openvr/openvrpaths.vrpath")
		if FileAccess.file_exists(vrpath):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(vrpath))
			if typeof(parsed) == TYPE_DICTIONARY:
				var logs: Variant = (parsed as Dictionary).get("log", [])
				if typeof(logs) == TYPE_ARRAY and not (logs as Array).is_empty():
					var candidate := str((logs as Array)[0]).path_join("vrcompositor.txt")
					if FileAccess.file_exists(candidate):
						return candidate
	for fallback in [
		"C:/Program Files (x86)/Steam/logs/vrcompositor.txt",
		"C:/Program Files/Steam/logs/vrcompositor.txt",
	]:
		if FileAccess.file_exists(fallback):
			return fallback
	return ""


static func parse_steamvr_runtime_dir(vrpath_json: String) -> String:
	if vrpath_json.strip_edges() == "":
		return ""
	var j := JSON.new()
	if j.parse(vrpath_json) != OK:
		return ""
	var parsed: Variant = j.data
	if typeof(parsed) != TYPE_DICTIONARY:
		return ""
	var runtimes: Variant = (parsed as Dictionary).get("runtime", [])
	if typeof(runtimes) == TYPE_ARRAY:
		for r in runtimes:
			var s := str(r).strip_edges()
			if s != "":
				return s
	return ""


func _find_steamvr_dir() -> String:
	var vrpath := ""
	if OS.has_feature("windows"):
		var local_app := OS.get_environment("LOCALAPPDATA")
		if local_app != "":
			vrpath = local_app.path_join("openvr/openvrpaths.vrpath")
	else:
		var home := OS.get_environment("HOME")
		if home != "":
			vrpath = home.path_join(".config/openvr/openvrpaths.vrpath")
	if vrpath != "" and FileAccess.file_exists(vrpath):
		var dir := parse_steamvr_runtime_dir(FileAccess.get_file_as_string(vrpath))
		if dir != "" and DirAccess.dir_exists_absolute(dir):
			return dir
	var fallbacks: Array[String] = []
	if OS.has_feature("windows"):
		fallbacks = [
			"C:/Program Files (x86)/Steam/steamapps/common/SteamVR",
			"C:/Program Files/Steam/steamapps/common/SteamVR",
		]
	else:
		var home := OS.get_environment("HOME")
		if home != "":
			fallbacks = [
				home.path_join(".local/share/Steam/steamapps/common/SteamVR"),
				home.path_join(".steam/steam/steamapps/common/SteamVR"),
			]
	for fb in fallbacks:
		if DirAccess.dir_exists_absolute(fb):
			return fb
	return ""


func _find_steamvr_tool(win_rel: String, linux_rel: String) -> String:
	var dir := _find_steamvr_dir()
	if dir == "":
		return ""
	var rel := win_rel if OS.has_feature("windows") else linux_rel
	var p := dir.path_join(rel)
	return p if FileAccess.file_exists(p) else ""


static func next_dashboard_dismiss_action(focused_once: bool, session_state: int, stage: int) -> String:
	if focused_once or session_state == OpenXRInterface.SESSION_STATE_FOCUSED or stage >= 2:
		return ""
	if stage == 0:
		return "hide"
	if stage == 1:
		return "toggle"
	return ""


func _arm_vr_watch(initial_delay := 1.5) -> void:
	if _xr_disabled_by_cmdline():
		_vr_watch_enabled = false
		return
	_vr_log_path = _find_vr_compositor_log()
	if _vr_log_path != "" and FileAccess.file_exists(_vr_log_path):
		_vr_watch_start_mtime = int(FileAccess.get_modified_time(_vr_log_path))
		var fa := FileAccess.open(_vr_log_path, FileAccess.READ)
		_vr_watch_start_size = int(fa.get_length()) if fa != null else -1
	else:
		_vr_watch_start_mtime = 0
		_vr_watch_start_size = -1
	_vr_watch_start_osc = osc.packets if osc != null else 0
	var delay := initial_delay
	if "--vr-relaunch" in OS.get_cmdline_user_args():
		delay = maxf(delay, 15.0)
	_vr_watch_timer = delay
	_vr_switch_t = -1.0
	_vr_watch_enabled = true


func _vr_headset_connected_now() -> bool:
	if osc != null and osc.packets > _vr_watch_start_osc:
		return true
	if _vr_log_path == "":
		_vr_log_path = _find_vr_compositor_log()
	if _vr_log_path == "" or not FileAccess.file_exists(_vr_log_path):
		return false
	var mtime := int(FileAccess.get_modified_time(_vr_log_path))
	var fa := FileAccess.open(_vr_log_path, FileAccess.READ)
	if fa == null:
		return false
	var sz := int(fa.get_length())
	if mtime == _vr_watch_start_mtime and sz == _vr_watch_start_size:
		return false
	if sz > 1500:
		fa.seek(sz - 1500)
	var tail := fa.get_as_text()
	if vr_log_tail_is_active(tail):
		return true
	# Refresh snapshot on shutdown lines so a later reconnect triggers cleanly.
	_vr_watch_start_mtime = mtime
	_vr_watch_start_size = sz
	return false


func _poll_vr_watch(delta: float) -> void:
	if _vr_switch_t > 0.0:
		_vr_switch_t -= delta
		if is_instance_valid(status_panel) and menu.visible:
			status_panel.set_text("SteamVR detected — switching to VR...")
			status_panel.label.modulate = Color(0.85, 0.98, 1.0)
		if _vr_switch_t <= 0.0:
			_switch_to_vr()
		return
	_vr_watch_timer -= delta
	if _vr_watch_timer > 0.0:
		return
	_vr_watch_timer = 1.0
	if xr_interface and xr_interface.is_initialized():
		_activate_xr()
		return
	if _vr_headset_connected_now():
		print("[xr] SteamVR + headset detected in flatscreen mode; switching to VR in 2.0 s")
		_vr_switch_t = 2.0


func _switch_to_vr() -> void:
	_vr_watch_enabled = false
	_vr_switch_t = -1.0
	if xr_interface and (xr_interface.is_initialized() or xr_interface.initialize()):
		_activate_xr()
		return
	if osc != null:
		osc.close_ports()
	var args := PackedStringArray()
	if OS.has_feature("editor"):
		args.append("--path")
		args.append(ProjectSettings.globalize_path("res://"))
	args.append("--")
	args.append("--vr-relaunch")
	if mode == "game" and current_game != null:
		args.append("--start=%s" % current_game.ID)
	var pid := OS.create_process(OS.get_executable_path(), args)
	if pid > 0:
		print("[xr] relaunched into VR (pid=%d)" % pid)
		get_tree().quit()
	else:
		push_warning("[xr] failed to relaunch into VR; continuing in flatscreen")
		_arm_vr_watch(10.0)


func _on_session_begun() -> void:
	var oxr := xr_interface as OpenXRInterface
	print("[xr] session begun. eye gaze supported by runtime+device: ", oxr.is_eye_gaze_interaction_supported())
	print("[xr] refresh rate %.0f Hz, available: %s" % [oxr.display_refresh_rate, oxr.get_available_display_refresh_rates()])
	print("[xr] foveation supported: ", oxr.is_foveation_supported())
	if not oxr.is_eye_gaze_interaction_supported():
		push_warning("[xr] Eye gaze not reported as supported. On PC: check Steam Link / SteamVR eye tracking sharing settings.")
	if not OS.has_feature("headless"):
		DisplayServer.window_move_to_foreground()
	if oxr.get_session_state() == OpenXRInterface.SESSION_STATE_FOCUSED:
		_on_session_focussed()
	else:
		_xr_focused_once = false
		_xr_dash_dismiss_stage = 0
		_xr_dash_dismiss_t = 0.65
	pending_face = true


func _on_session_visible() -> void:
	print("[xr] session visible (focused_once=%s)" % _xr_focused_once)
	if not _xr_focused_once and _xr_dash_dismiss_stage == 0:
		_xr_dash_dismiss_t = 0.25 if _xr_dash_dismiss_t < 0.0 else minf(_xr_dash_dismiss_t, 0.25)


func _on_session_focussed() -> void:
	print("[xr] session focussed")
	var first_focus := not _xr_focused_once
	_xr_focused_once = true
	_xr_dash_dismiss_stage = 2
	_xr_dash_dismiss_t = -1.0
	if first_focus:
		pending_face = true


func _poll_xr_dashboard_dismiss(delta: float) -> void:
	if _xr_dash_dismiss_t < 0.0 or _xr_focused_once or autotest or OS.has_feature("headless"):
		return
	_xr_dash_dismiss_t -= delta
	if _xr_dash_dismiss_t > 0.0:
		return
	var oxr := xr_interface as OpenXRInterface
	var state := oxr.get_session_state() if oxr != null else OpenXRInterface.SESSION_STATE_UNKNOWN
	if state == OpenXRInterface.SESSION_STATE_FOCUSED:
		_on_session_focussed()
		return
	var action := next_dashboard_dismiss_action(_xr_focused_once, state, _xr_dash_dismiss_stage)
	if action == "hide":
		var vrcmd := _find_steamvr_tool("bin/win64/vrcmd.exe", "bin/linux64/vrcmd")
		if vrcmd != "":
			var pid := OS.create_process(vrcmd, PackedStringArray(["--hidedashboard"]), false)
			print("[xr] started behind SteamVR menu (state=%d); ran vrcmd --hidedashboard (pid=%d)" % [state, pid])
			_xr_dash_dismiss_stage = 1
			_xr_dash_dismiss_t = 0.9
		else:
			_xr_dash_dismiss_stage = 2
			_xr_dash_dismiss_t = -1.0
	elif action == "toggle":
		var tool := _find_steamvr_tool("bin/win64/vrmonitor.exe", "bin/linux64/vrmonitor.sh")
		var args := PackedStringArray(["vrmonitor://debugcommands/system_dashboard_toggle"])
		if tool == "":
			tool = _find_steamvr_tool("bin/win64/vrcmd.exe", "bin/linux64/vrcmd")
			args = PackedStringArray(["--compositorcmd", "system_dashboard_toggle"])
		if tool != "":
			var pid := OS.create_process(tool, args, false)
			print("[xr] still behind SteamVR menu (state=%d); fallback toggle via %s (pid=%d)" % [state, tool.get_file(), pid])
		_xr_dash_dismiss_stage = 2
		_xr_dash_dismiss_t = -1.0


func _on_controller_button(button: String, hand: String) -> void:
	_point_with(hand)
	if button == "primary_click":      # a thumbstick pressed in: both together, held, = back to the menu (_update_exit)
		_sticks[hand] = true
		return
	if _forward_button(button, hand):
		return
	match button:
		"trigger_click", "select_button", "ax_button":
			on_action()
		"menu_button":
			show_menu()


## Leaving a game from the controllers: press BOTH thumbsticks in and hold them for EXIT_HOLD seconds
## (a ring in front of you fills up). Nothing else on the controllers exits; grip and B / Y do nothing.
func _update_exit(delta: float) -> void:
	var both: bool = _sticks.get("left_hand", false) and _sticks.get("right_hand", false)
	exit_hold = exit_hold + delta if (both and mode != "menu") else 0.0
	if exit_ring == null:
		exit_ring = DwellRing.new(0.05, Color(1.0, 0.8, 0.3, 0.95))
		add_child(exit_ring)
	exit_ring.set_progress(exit_hold / EXIT_HOLD)
	if exit_hold > 0.0:
		exit_ring.global_position = gaze.head_origin + gaze.head_dir * 1.2
		exit_ring.look_at(gaze.head_origin, Vector3.UP, true)
	if exit_hold >= EXIT_HOLD:
		exit_hold = 0.0
		_sticks.clear()
		print("[menu] both thumbsticks held: back to the menu")
		show_menu()


## Lets the running game claim a button first (e.g. left trigger = fire, right trigger = ice).
func _forward_button(button: String, hand: String) -> bool:
	return mode == "game" and game != null and game.has_method("on_button") and game.on_button(button, hand)


func _on_controller_release(button: String, hand: String) -> void:
	if button == "primary_click":
		_sticks[hand] = false
		return
	if mode == "game" and game != null and game.has_method("on_button_release"):
		game.on_button_release(button, hand)


## Aim ray of a hand as [origin, direction]. "mouse" (and any hand on desktop) = the mouse ray.
func hand_ray(hand: String) -> Array:
	if _hand_live(hand):
		var t: Transform3D = (controllers[hand] as Node3D).global_transform
		return [t.origin, -t.basis.z.normalized()]
	var mp := get_viewport().get_mouse_position()
	return [desktop_camera.project_ray_origin(mp), desktop_camera.project_ray_normal(mp)]


## True if this hand's controller node can be used (in the headset; meta "sim" marks a stand-in made by a desktop test).
func _hand_live(hand: String) -> bool:
	return controllers.has(hand) and (gaze.xr_active or (controllers[hand] as Node).has_meta("sim"))


## A controller was pressed or moved: while `hand_cards` is on, it now selects the cards.
func _point_with(hand: String) -> void:
	if not hand_cards or mode != "game":
		return
	if pointer_hand != hand:
		print("[cards] controller input: %s" % hand)
	pointer_hand = hand
	_pointer_t = Time.get_ticks_msec() / 1000.0


## Watch a controller's position: more than HAND_MOVE within HAND_WINDOW seconds counts as using it.
func _hand_motion(hand: String, pos: Vector3) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if not _hand_ref.has(hand) or now - float(_hand_ref[hand][1]) > HAND_WINDOW:
		_hand_ref[hand] = [pos, now]
	elif pos.distance_to(_hand_ref[hand][0]) > HAND_MOVE:
		_hand_ref[hand] = [pos, now]
		_point_with(hand)


func _update_pointer() -> void:
	if mode != "game":
		hand_cards = false
	if hand_cards:
		for hand: String in controllers:
			var c: Node3D = controllers[hand]
			if _hand_live(hand) and (not c is XRController3D or (c as XRController3D).get_is_active()):
				_hand_motion(hand, c.global_position)
	if pointer_hand != "" and (not hand_cards or Time.get_ticks_msec() / 1000.0 - _pointer_t > HAND_IDLE):
		print("[cards] gaze input")
		pointer_hand = ""
	if laser == null:
		var bm := BoxMesh.new()
		bm.size = Vector3(0.006, 0.006, 1.0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.render_priority = 4
		m.albedo_color = Color(0.45, 0.95, 1.0)
		laser = MeshInstance3D.new()
		laser.mesh = bm
		laser.material_override = m
		laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(laser)
	laser.visible = pointer_hand != ""
	if laser.visible:
		var ray := hand_ray(pointer_hand)
		var o: Vector3 = ray[0]
		var d: Vector3 = ray[1]
		var length := 4.0
		for c in cards:      # stop at the card it points at
			if c.is_visible_in_tree() and _card_hit(c):
				length = minf(length, o.distance_to(c.global_position))
		laser.global_transform = Transform3D(Basis.looking_at(d, Vector3.UP if absf(d.y) < 0.99 else Vector3.RIGHT).scaled_local(Vector3(1, 1, length)), o + d * length * 0.5)


## Where a hand is, for effects that start at the controller. Desktop: below the camera.
func hand_position(hand: String) -> Vector3:
	if _hand_live(hand):
		return (controllers[hand] as Node3D).global_position
	var side := -0.25 if hand == "left_hand" else 0.25
	return gaze.head_origin + gaze.head_basis * Vector3(side, -0.3, -0.2)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		# Desktop: in games that take input, the mouse acts as a controller trigger.
		var wants := mode == "game" and game != null and game.has_method("on_button_release")
		if event.pressed:
			if not (wants and _forward_button("trigger_click", "mouse")):
				on_action()
		elif wants:
			game.on_button_release("trigger_click", "mouse")
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE: show_menu()
			KEY_F: _forward_button("trigger_click", "left_hand")
			KEY_I: _forward_button("trigger_click", "right_hand")
			KEY_C: _cycle_cursor_mode()
			KEY_F10: _toggle_desktop_res()
			KEY_B: backgrounds.cycle()


static func next_cursor_mode(cur: String) -> String:
	var idx := CURSOR_MODES.find(cur)
	return CURSOR_MODES[0] if idx < 0 else CURSOR_MODES[(idx + 1) % CURSOR_MODES.size()]


static func cursor_mode_label(m: String) -> String:
	match m:
		"always": return "Cursor:\nAlways ON"
		"off": return "Cursor:\nAlways OFF"
		_: return "Cursor:\nMenus only"


static func should_show_cursor(c_mode: String, ptr_hand: String, recentering: bool, in_game: bool, in_menu_overlay: bool) -> bool:
	if ptr_hand != "" or recentering:
		return false
	match c_mode:
		"always": return true
		"off": return false
		_: return (not in_game) or in_menu_overlay


static func desktop_res_size(res_id: String) -> Vector2i:
	return Vector2i(1920, 1080) if res_id == "1080p" else Vector2i(1280, 720)


func _apply_desktop_res(res_id: String) -> void:
	if OS.has_feature("headless"):
		return
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		return
	var target := desktop_res_size(res_id)
	var screen := DisplayServer.window_get_current_screen()
	var usable := DisplayServer.screen_get_usable_rect(screen)
	var sz := Vector2i(mini(target.x, usable.size.x), mini(target.y, usable.size.y))
	DisplayServer.window_set_size(sz)
	DisplayServer.window_set_position(usable.position + (usable.size - sz) / 2)


func _cycle_cursor_mode() -> void:
	cursor_mode = next_cursor_mode(cursor_mode)
	UI.set_setting("ui", "cursor_mode", cursor_mode)
	if is_instance_valid(cursor_card):
		cursor_card.set_text(cursor_mode_label(cursor_mode))


func _toggle_desktop_res() -> void:
	desktop_res = "1080p" if desktop_res != "1080p" else "720p"
	UI.set_setting("ui", "desktop_res", desktop_res)
	_apply_desktop_res(desktop_res)
	if is_instance_valid(res_card):
		res_card.set_text("Window:\n%s" % desktop_res)


# ---------------------------------------------------------------- world

func _build_world() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.055, 0.065, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.65, 0.8)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment = env
	_env_defaults = {"background_mode": env.background_mode, "background_color": env.background_color, "sky": null,
		"ambient_light_color": env.ambient_light_color, "ambient_light_energy": env.ambient_light_energy,
		"glow_enabled": env.glow_enabled}
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, 28, 0)
	sun.light_energy = 1.25
	add_child(sun)

	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(30, 30)
	var floor_node := MeshInstance3D.new()
	floor_node.mesh = floor_mesh
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.11, 0.125, 0.16)
	fm.roughness = 1.0
	floor_node.material_override = fm
	add_child(floor_node)
	env_props.append(floor_node)

	# Distant stars for depth cues: one draw call.
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_POINTS)
	for i in 700:
		var v := Vector3(randf_range(-1, 1), randf_range(-0.2, 1), randf_range(-1, 1)).normalized() * 25.0
		im.surface_add_vertex(v)
	im.surface_end()
	var stars := MeshInstance3D.new()
	stars.mesh = im
	var sm := UI.unshaded(Color(0.6, 0.67, 0.85), false, false)
	sm.use_point_size = true
	sm.point_size = 2.0
	stars.material_override = sm
	add_child(stars)
	env_props.append(stars)

	_build_bliss_world()

	cursor = DwellRing.new(0.009, Color(1, 1, 1, 0.6), true)
	add_child(cursor)

	hud = GazePanel.new(Vector2(0.92, 0.24), "", 40, Color(0.04, 0.05, 0.08, 0.78))
	hud.visible = false
	add_child(hud)


func _bliss_hill_h(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	var flat := smoothstep(6.0, 22.0, r)
	var back_boost := smoothstep(4.0, -40.0, z)
	var h1 := (sin(x * 0.042 + 0.7) * cos(z * 0.036 - 0.2) * 0.5 + 0.5) * 13.0
	var h2 := (sin((x - z) * 0.07) * 0.5 + 0.5) * 3.8
	var ridge := exp(-pow((z + 64.0) / 30.0, 2.0)) * (11.0 + 5.5 * sin(x * 0.04 - 0.5))
	return (h1 * (0.4 + 0.6 * back_boost) + h2 + ridge) * flat - 1.2


func _build_bliss_world() -> void:
	var psky := ProceduralSkyMaterial.new()
	psky.sky_top_color = Color(0.06, 0.34, 0.86)
	psky.sky_horizon_color = Color(0.50, 0.78, 0.98)
	psky.ground_bottom_color = Color(0.18, 0.44, 0.06)
	psky.ground_horizon_color = Color(0.36, 0.66, 0.14)
	bliss_sky = Sky.new()
	bliss_sky.sky_material = psky

	# Rolling sunlit Windows XP Bliss 3D green hills.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid := 80
	var extent := 220.0
	var step := extent / grid
	var verts: Array = []
	for iz in grid + 1:
		var row: Array = []
		var z := -extent * 0.5 + iz * step
		for ix in grid + 1:
			var x := -extent * 0.5 + ix * step
			row.append(Vector3(x, _bliss_hill_h(x, z), z))
		verts.append(row)
	for iz in grid:
		for ix in grid:
			var a: Vector3 = verts[iz][ix]
			var b: Vector3 = verts[iz][ix + 1]
			var c: Vector3 = verts[iz + 1][ix]
			var d: Vector3 = verts[iz + 1][ix + 1]
			for tri: Array in [[a, b, c], [b, d, c]]:
				for p: Vector3 in tri:
					var ht := clampf((p.y + 1.2) / 16.0, 0.0, 1.0)
					var wave := clampf(0.84 + 0.16 * sin(p.x * 0.11 + p.z * 0.08), 0.74, 1.0)
					var col := Color(0.09, 0.36, 0.04).lerp(Color(0.42, 0.74, 0.09), pow(ht, 0.85)) * wave
					st.set_color(col)
					st.add_vertex(p)
	st.generate_normals()
	var hills := MeshInstance3D.new()
	hills.mesh = st.commit()
	hills_mat = StandardMaterial3D.new()
	hills_mat.vertex_color_use_as_albedo = true
	hills_mat.roughness = 0.96
	hills.material_override = hills_mat
	hills.visible = false
	add_child(hills)
	bliss_props.append(hills)

	# Soft fluffy 3D cumulus clouds drifting gently across the sky.
	var cloud_root := Node3D.new()
	cloud_root.visible = false
	add_child(cloud_root)
	bliss_props.append(cloud_root)
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 16
	sphere.rings = 10
	cloud_top_mat = StandardMaterial3D.new()
	cloud_top_mat.albedo_color = Color(0.99, 0.995, 1.0)
	cloud_top_mat.emission_enabled = true
	cloud_top_mat.emission = Color(0.75, 0.83, 0.94)
	cloud_top_mat.emission_energy_multiplier = 0.55
	cloud_top_mat.roughness = 1.0
	cloud_base_mat = StandardMaterial3D.new()
	cloud_base_mat.albedo_color = Color(0.78, 0.86, 0.96)
	cloud_base_mat.emission_enabled = true
	cloud_base_mat.emission = Color(0.55, 0.66, 0.82)
	cloud_base_mat.emission_energy_multiplier = 0.4
	cloud_base_mat.roughness = 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 2001
	for ci in 14:
		var cl := Node3D.new()
		var ang := (float(ci) / 14.0) * TAU + rng.randf_range(-0.15, 0.15)
		var rad := rng.randf_range(44.0, 74.0)
		var base_pos := Vector3(sin(ang) * rad, rng.randf_range(12.0, 27.0), -cos(ang) * rad)
		cl.position = base_pos
		cl.look_at_from_position(base_pos, Vector3(0, base_pos.y, 0), Vector3.UP, true)
		var sc := rng.randf_range(2.8, 5.2)
		var puffs := [[Vector3(0, 0.45, 0), 1.35, true], [Vector3(-1.3, 0.05, 0.1), 1.05, false], [Vector3(1.35, 0.1, -0.1), 1.1, false],
			[Vector3(-0.65, 0.55, 0.2), 1.0, true], [Vector3(0.75, 0.5, 0.15), 1.02, true], [Vector3(-2.1, -0.2, 0.0), 0.78, false], [Vector3(2.2, -0.15, 0.0), 0.82, false]]
		for pf: Array in puffs:
			var mi := MeshInstance3D.new()
			mi.mesh = sphere
			mi.material_override = cloud_top_mat if bool(pf[2]) else cloud_base_mat
			var r: float = float(pf[1]) * sc
			mi.position = (pf[0] as Vector3) * sc
			mi.scale = Vector3(r * 1.15, r * 0.82, r * 0.95)
			cl.add_child(mi)
		cloud_root.add_child(cl)
		bliss_clouds.append(cl)
	_build_bliss_grass()


func _build_bliss_grass() -> void:
	for i in 16:
		grass_trail_pos.append(Vector3.ZERO)
		grass_trail_age.append(99.0)
		grass_trail_dir.append(Vector3.ZERO)
	# Tapered 4-segment blade mesh (base width 0.085 -> tip 0.0, height 1.0).
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 4
	for i in segs:
		var t0 := float(i) / segs
		var t1 := float(i + 1) / segs
		var w0 := 0.045 * (1.0 - t0 * 0.92)
		var w1 := 0.045 * (1.0 - t1)
		var z0 := t0 * t0 * 0.08
		var z1 := t1 * t1 * 0.08
		var p00 := Vector3(-w0, t0, z0)
		var p01 := Vector3(w0, t0, z0)
		var p10 := Vector3(-w1, t1, z1)
		var p11 := Vector3(w1, t1, z1)
		for tri: Array in [[p00, p01, p10], [p01, p11, p10]]:
			for idx in tri.size():
				var v: Vector3 = tri[idx]
				st.set_uv(Vector2(0.5, v.y))
				st.set_normal(Vector3(0, 0.4, 0.92).normalized())
				st.add_vertex(v)
	var blade_mesh := st.commit()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform float grow = 0.0;
uniform float dark_mode = 1.0;
uniform vec3 trail_pos[16];
uniform float trail_age[16];
uniform vec3 trail_dir[16];
varying float v_tip;
varying float v_bent;

void vertex() {
	float t = clamp(UV.y, 0.0, 1.0);
	v_tip = t;
	vec3 world_base = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float r = length(world_base.xz);
	float stagger = clamp(grow * 1.35 - (r / 22.0) * 0.35, 0.0, 1.0);
	float blade_grow = stagger * stagger * (3.0 - 2.0 * stagger);

	vec3 p = VERTEX;
	p.y *= blade_grow;
	float wind = sin(TIME * 2.1 + world_base.x * 0.55 + world_base.z * 0.45) * 0.12;
	vec2 sway = vec2(wind, cos(TIME * 1.7 + world_base.z * 0.6) * 0.07) * (t * t) * blade_grow;

	vec2 push = vec2(0.0);
	float max_b = 0.0;
	for (int i = 0; i < 16; i++) {
		float age = trail_age[i];
		if (age < 1.8) {
			vec2 d = world_base.xz - trail_pos[i].xz;
			float dist = length(d);
			float rad = 2.6;
			if (dist < rad) {
				float fade = 1.0 - smoothstep(0.0, 1.8, age);
				float radial = 1.0 - dist / rad;
				float strength = radial * fade;
				vec2 out_dir = dist > 0.05 ? normalize(d) : vec2(0.0, -1.0);
				vec2 sweep = trail_dir[i].xz;
				float sl = length(sweep);
				vec2 bend_dir = sl > 0.01 ? normalize(mix(out_dir, sweep / sl + out_dir * 0.45, 0.65)) : out_dir;
				push += bend_dir * strength;
				max_b = max(max_b, strength);
			}
		}
	}
	v_bent = clamp(max_b, 0.0, 1.0);
	float bend = clamp(max_b, 0.0, 1.0);
	p.xz += sway + push * (0.72 * t * t * blade_grow);
	p.y *= (1.0 - 0.58 * bend * t);
	VERTEX = p;
}

void fragment() {
	vec3 base_l = vec3(0.10, 0.42, 0.06);
	vec3 tip_l = vec3(0.48, 0.84, 0.14);
	vec3 base_d = vec3(0.06, 0.24, 0.08);
	vec3 tip_d = vec3(0.24, 0.64, 0.24);
	vec3 col = mix(mix(base_l, tip_l, v_tip), mix(base_d, tip_d, v_tip), dark_mode);
	col = mix(col, col + vec3(0.18, 0.24, 0.09), v_bent * v_tip);
	ALBEDO = col;
	ROUGHNESS = 0.85;
}
"""
	grass_mat = ShaderMaterial.new()
	grass_mat.shader = sh
	grass_mat.set_shader_parameter("grow", 0.0)
	grass_mat.set_shader_parameter("dark_mode", 1.0 if xp_dark else 0.0)
	grass_mat.set_shader_parameter("trail_pos", grass_trail_pos)
	grass_mat.set_shader_parameter("trail_age", grass_trail_age)
	grass_mat.set_shader_parameter("trail_dir", grass_trail_dir)

	var count := 2200
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blade_mesh
	mm.instance_count = count
	var grng := RandomNumberGenerator.new()
	grng.seed = 4096
	for i in count:
		var ang := grng.randf_range(0.0, TAU)
		var rad := 1.4 + pow(grng.randf(), 0.72) * 19.6
		var gx := sin(ang) * rad
		var gz := cos(ang) * rad
		var gy := _bliss_hill_h(gx, gz)
		var h := grng.randf_range(0.45, 0.75)
		var w := grng.randf_range(0.85, 1.35)
		var b := Basis(Vector3.UP, grng.randf_range(0.0, TAU)).scaled(Vector3(w, h, w))
		mm.set_instance_transform(i, Transform3D(b, Vector3(gx, gy, gz)))

	grass_node = MultiMeshInstance3D.new()
	grass_node.multimesh = mm
	grass_node.material_override = grass_mat
	grass_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	grass_node.visible = false
	add_child(grass_node)


func _on_bg_status(text: String) -> void:
	print("[splat] ", text)
	if bg_card:
		bg_card.set_text("Background:\n%s" % backgrounds.current_name())


func _on_bg_changed(active: bool) -> void:
	_set_menu_env(mode == "menu" and not active)
	if bg_card:
		bg_card.set_text("Background:\n%s" % backgrounds.current_name())


func _build_wordart_logo(parent: Node3D, eye: Vector3) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1024, 320)
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	parent.add_child(vp)

	var holder := Node2D.new()
	holder.transform = Transform2D(Vector2(1.0, -0.13), Vector2(-0.14, 1.0), Vector2(512.0, 168.0))
	vp.add_child(holder)

	for i in range(8, 0, -1):
		var sh_lbl := Label.new()
		sh_lbl.text = "EyeToys"
		sh_lbl.position = Vector2(-340.0 - i * 2.5, -100.0 + i * 2.5)
		sh_lbl.size = Vector2(680, 200)
		sh_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sh_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sh_lbl.add_theme_font_override("font", UI.font())
		sh_lbl.add_theme_font_size_override("font_size", 156)
		sh_lbl.add_theme_color_override("font_color", Color(0.28, 0.07, 0.01))
		sh_lbl.add_theme_constant_override("outline_size", 18)
		sh_lbl.add_theme_color_override("font_outline_color", Color(0.20, 0.04, 0.01))
		holder.add_child(sh_lbl)

	var out_lbl := Label.new()
	out_lbl.text = "EyeToys"
	out_lbl.position = Vector2(-340.0, -100.0)
	out_lbl.size = Vector2(680, 200)
	out_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	out_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	out_lbl.add_theme_font_override("font", UI.font())
	out_lbl.add_theme_font_size_override("font_size", 156)
	out_lbl.add_theme_color_override("font_color", Color(0.28, 0.07, 0.01))
	out_lbl.add_theme_constant_override("outline_size", 18)
	out_lbl.add_theme_color_override("font_outline_color", Color(0.20, 0.04, 0.01))
	holder.add_child(out_lbl)

	var grad_sh := Shader.new()
	grad_sh.code = """
shader_type canvas_item;
varying float v_y;
void vertex() {
	v_y = VERTEX.y;
}
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	float t = clamp((v_y - 32.0) / 128.0, 0.0, 1.0);
	vec3 top_y = vec3(1.0, 0.96, 0.22);
	vec3 mid_o = vec3(1.0, 0.62, 0.04);
	vec3 bot_r = vec3(0.90, 0.24, 0.0);
	vec3 grad = t < 0.55 ? mix(top_y, mid_o, t / 0.55) : mix(mid_o, bot_r, (t - 0.55) / 0.45);
	COLOR = vec4(grad * COLOR.rgb, tex.a * COLOR.a);
}
"""
	var gmat := ShaderMaterial.new()
	gmat.shader = grad_sh
	var fg := Label.new()
	fg.text = "EyeToys"
	fg.position = Vector2(-340.0, -100.0)
	fg.size = Vector2(680, 200)
	fg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fg.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fg.add_theme_font_override("font", UI.font())
	fg.add_theme_font_size_override("font_size", 156)
	fg.add_theme_color_override("font_color", Color(1, 1, 1))
	fg.material = gmat
	holder.add_child(fg)

	wordart_logo = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.72, 0.52)
	wordart_logo.mesh = q
	var lm := UI.unshaded(Color(1, 1, 1), false, true)
	lm.albedo_texture = vp.get_texture()
	lm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	lm.render_priority = 2
	wordart_logo.material_override = lm
	wordart_logo.position = Vector3(0, 2.41, -2.20)
	parent.add_child(wordart_logo)
	wordart_logo.look_at(eye, Vector3.UP, true)


func _xp_style(p: GazePanel, kind: String) -> GazePanel:
	p.apply_xp_style(kind, xp_dark)
	xp_themed_panels.append(p)
	return p


func _apply_menu_theme() -> void:
	for p in xp_themed_panels:
		if is_instance_valid(p):
			p.set_xp_dark(xp_dark)
	for info in xp_info_panels:
		if is_instance_valid(info):
			info._base_color = Color(0.11, 0.14, 0.20, 0.96) if xp_dark else Color(0.99, 0.99, 0.97, 0.96)
			info.set_accent(false)
			info.label.modulate = Color(0.92, 0.95, 1.0) if xp_dark else Color(0.06, 0.10, 0.20)
	if grass_mat:
		grass_mat.set_shader_parameter("dark_mode", 1.0 if xp_dark else 0.0)
	if mode == "menu":
		_set_menu_env(true)


# ---------------------------------------------------------------- menu

func _build_menu() -> void:
	menu = Node3D.new()
	add_child(menu)
	result_root = Node3D.new()
	add_child(result_root)
	var eye := Vector3(0, 1.6, 0)

	_build_wordart_logo(menu, eye)

	# Main Windows XP window frame holding the menu cards & buttons.
	xp_win = _xp_style(GazePanel.new(Vector2(2.04, 1.24), "", 24), "window")
	xp_win.position = Vector3(0, 1.54, -2.26)
	menu.add_child(xp_win)
	xp_win.look_at(eye, Vector3.UP, true)

	# Subtitle inside the XP window's blue top titlebar so it never fights the skewed WordArt.
	var subtitle := GazePanel.new(Vector2(1.60, 0.09), "a sorryaboutyourcats experiment for testing the Steam Frame", 24, Color(0, 0, 0, 0))
	subtitle.position = Vector3(-0.16, 0.565, 0.005)
	subtitle.label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	subtitle.label.position.x = -0.80
	subtitle.label.modulate = Color(1.0, 1.0, 1.0)
	subtitle.label.outline_size = 4
	subtitle.label.outline_modulate = Color(0.0, 0.14, 0.46, 0.9)
	xp_win.add_child(subtitle)

	# Real working Minimize (_) and Close (X) titlebar buttons (3 s stare + wiggle), spaced apart.
	var min_btn := _xp_style(GazePanel.new(Vector2(0.082, 0.082), "_", 34), "min_btn")
	min_btn.position = Vector3(0.79, 0.565, 0.008)
	min_btn.ring.position = Vector3(0.0, 0.0, 0.006)
	min_btn.wiggle_on_dwell = true
	_add_card(xp_win, min_btn, 3.0, func(): _set_minimized(true))

	var close_btn := _xp_style(GazePanel.new(Vector2(0.082, 0.082), "X", 30), "close_btn")
	close_btn.position = Vector3(0.945, 0.565, 0.008)
	close_btn.ring.position = Vector3(0.0, 0.0, 0.006)
	close_btn.wiggle_on_dwell = true
	_add_card(xp_win, close_btn, 3.0, func(): _show_page("quit"))

	# Classic XP taskbar below the window: dark badge, sticks-in tip / minimized restore tab, and system tray.
	var xp_bar := _xp_style(GazePanel.new(Vector2(2.04, 0.13), "", 20), "taskbar")
	xp_bar.position = Vector3(0, 0.78, -2.16)
	menu.add_child(xp_bar)
	xp_bar.look_at(eye, Vector3.UP, true)

	var xp_badge := GazePanel.new(Vector2(0.28, 0.105), "EyeToys", 24, Color(0.06, 0.07, 0.09, 0.96))
	xp_badge.label.modulate = Color(0.92, 0.95, 1.0)
	xp_badge.position = Vector3(-0.865, 0.0, 0.004)
	xp_bar.add_child(xp_badge)

	stick_tip = GazePanel.new(Vector2(0.96, 0.09), "Press both analog sticks in at any time to return to the menu.", 19, Color(0, 0, 0, 0))
	stick_tip.position = Vector3(-0.22, 0.0, 0.005)
	stick_tip.label.modulate = Color(0.96, 0.98, 1.0)
	stick_tip.label.outline_size = 3
	stick_tip.label.outline_modulate = Color(0.02, 0.14, 0.42, 0.9)
	xp_bar.add_child(stick_tip)

	xp_min_tab = _xp_style(GazePanel.new(Vector2(0.96, 0.105), "EyeToys Menu  (look 3s to restore)", 21), "tray")
	xp_min_tab.position = Vector3(-0.22, 0.0, 0.006)
	xp_min_tab.ring.position = Vector3(0.42, 0.0, 0.006)
	xp_min_tab.wiggle_on_dwell = true
	xp_min_tab.wiggle_scale = 0.14
	xp_min_tab.visible = false
	_add_card(xp_bar, xp_min_tab, 3.0, func(): _set_minimized(false))

	var xp_tray := _xp_style(GazePanel.new(Vector2(0.72, 0.105), "", 20), "tray")
	xp_tray.position = Vector3(0.645, 0.0, 0.004)
	xp_bar.add_child(xp_tray)

	status_panel = GazePanel.new(Vector2(0.69, 0.08), "", 18, Color(0, 0, 0, 0))
	status_panel.position = Vector3(0, 0, 0.004)
	status_panel.label.outline_size = 3
	status_panel.label.outline_modulate = Color(0.02, 0.18, 0.44, 0.9)
	xp_tray.add_child(status_panel)

	for id: String in ["main", "tests", "options", "prompt", "welcome", "quit", "warning"]:
		var page := Node3D.new()
		page.visible = id == "main"
		menu.add_child(page)
		pages[id] = page

	# Main page: the games (name + screenshot, border-sweep dwell), then Calibrate / Tests / Options inside the XP window.
	var games: Array = [MAIN_GAMES[0], MAIN_GAMES[1]]
	for i in games.size():
		_game_card(pages.main, games[i], Vector2(0.76, 0.54), Vector3((i - 0.5) * 0.86, 1.69, -2.15), true)
	var calib := _xp_style(GazePanel.new(Vector2(0.46, 0.21), "Calibrate", 40, SETUP_COLOR), "start")
	calib.position = Vector3(-0.54, 1.15, -2.15)
	_add_card(pages.main, calib, 1.5, start_game.bind(MAIN_GAMES[2]))
	var tests := _xp_style(GazePanel.new(Vector2(0.46, 0.21), "Tests", 40), "button")
	tests.position = Vector3(0, 1.15, -2.15)
	_add_card(pages.main, tests, 1.5, func(): _show_page("tests"))
	var options := _xp_style(GazePanel.new(Vector2(0.46, 0.21), "Options", 40), "button")
	options.position = Vector3(0.54, 1.15, -2.15)
	_add_card(pages.main, options, 1.5, func(): _show_page("options"))
	recenter_card = _xp_style(GazePanel.new(Vector2(0.78, 0.38), "Recenter", 42), "button")
	recenter_card.position = Vector3(0.0, 0.02, -2.65)
	_add_card(pages.main, recenter_card, 1.5, _start_recenter_timer)

	# Tests page: the earlier experiments, the same way.
	for i in TEST_GAMES.size():
		_game_card(pages.tests, TEST_GAMES[i], Vector2(0.44, 0.42), Vector3((i - (TEST_GAMES.size() - 1) / 2.0) * 0.47, 1.69, -2.15))
	var back := _xp_style(GazePanel.new(Vector2(0.46, 0.2), "< Back", 40), "button")
	back.position = Vector3(0, 1.15, -2.15)
	_add_card(pages.tests, back, 1.3, func(): _show_page("main"))

	# Options page (9 toggles in a symmetric 3x3 grid).
	var toggles := []
	cursor_card = GazePanel.new(Vector2(0.56, 0.175), cursor_mode_label(cursor_mode), 22)
	toggles.append([cursor_card, _cycle_cursor_mode])
	res_card = GazePanel.new(Vector2(0.56, 0.175), "Window:\n%s" % desktop_res, 24)
	toggles.append([res_card, _toggle_desktop_res])
	var gaze_card := GazePanel.new(Vector2(0.56, 0.175), "Gaze:\nauto", 22)
	toggles.append([gaze_card, func():
		gaze.force_head = not gaze.force_head
		print("[gaze] force_head=", gaze.force_head)
		gaze_card.set_text("Gaze:\n%s" % ("HEAD (forced)" if gaze.force_head else "auto"))])
	calib_card = GazePanel.new(Vector2(0.56, 0.175), "", 22)
	toggles.append([calib_card, func():
		gaze.calib_enabled = not gaze.calib_enabled
		print("[calib] enabled=", gaze.calib_enabled)
		_refresh_calib_card()])
	var units_card := GazePanel.new(Vector2(0.56, 0.175), "Units:\n%s" % UI.units().to_upper(), 24)
	toggles.append([units_card, func():
		UI.set_units("km" if UI.units() == "mph" else "mph")
		units_card.set_text("Units:\n%s" % UI.units().to_upper())])
	var eye_hud_on := bool(UI.get_setting("laneracer", "eye_hud", false))
	var eye_hud_card := GazePanel.new(Vector2(0.56, 0.175), "Eye HUD:\n%s" % ("ON" if eye_hud_on else "OFF"), 24)
	toggles.append([eye_hud_card, func():
		var cur := not bool(UI.get_setting("laneracer", "eye_hud", false))
		UI.set_setting("laneracer", "eye_hud", cur)
		eye_hud_card.set_text("Eye HUD:\n%s" % ("ON" if cur else "OFF"))])
	var theme_card := GazePanel.new(Vector2(0.56, 0.175), "Theme:\n%s" % ("DARK" if xp_dark else "LIGHT"), 24)
	toggles.append([theme_card, func():
		xp_dark = not xp_dark
		UI.set_setting("ui", "xp_theme", "dark" if xp_dark else "light")
		theme_card.set_text("Theme:\n%s" % ("DARK" if xp_dark else "LIGHT"))
		_apply_menu_theme()])
	var ask_cal_on := bool(UI.get_setting("ui", "ask_calib_on_start", true))
	var ask_cal_card := GazePanel.new(Vector2(0.56, 0.175), "Ask to calibrate\non start: %s" % ("ON" if ask_cal_on else "OFF"), 20)
	toggles.append([ask_cal_card, func():
		var cur := not bool(UI.get_setting("ui", "ask_calib_on_start", true))
		UI.set_setting("ui", "ask_calib_on_start", cur)
		ask_cal_card.set_text("Ask to calibrate\non start: %s" % ("ON" if cur else "OFF"))])
	var open_steer_on := bool(UI.get_setting("laneracer", "open_to_steer", false))
	var open_steer_card := GazePanel.new(Vector2(0.56, 0.175), "Open eyes to\nswitch lanes: %s" % ("ON" if open_steer_on else "OFF"), 20)
	toggles.append([open_steer_card, func():
		var cur := not bool(UI.get_setting("laneracer", "open_to_steer", false))
		UI.set_setting("laneracer", "open_to_steer", cur)
		open_steer_card.set_text("Open eyes to\nswitch lanes: %s" % ("ON" if cur else "OFF"))])
	for i in toggles.size():
		var c: GazePanel = _xp_style(toggles[i][0], "button")
		c.position = Vector3((i % 3 - 1) * 0.60, 1.88 - (i / 3) * 0.22, -2.15)
		_add_card(pages.options, c, 1.3, toggles[i][1])
	var back2 := _xp_style(GazePanel.new(Vector2(0.48, 0.16), "< Back", 34), "button")
	back2.position = Vector3(0, 1.14, -2.15)
	_add_card(pages.options, back2, 1.3, func(): _show_page("main"))

	# "Calibrate first?": shown once when a game is started without a saved calibration (or at startup when enabled).
	prompt_ask_panel = GazePanel.new(Vector2(1.25, 0.34), "You haven't calibrated yet.\nCalibrate now?", 44)
	xp_info_panels.append(prompt_ask_panel)
	prompt_ask_panel.position = Vector3(0, 1.73, -2.15)
	pages.prompt.add_child(prompt_ask_panel)
	var yes := _xp_style(GazePanel.new(Vector2(0.56, 0.22), "Calibrate", 40, SETUP_COLOR), "start")
	yes.position = Vector3(-0.34, 1.24, -2.15)
	_add_card(pages.prompt, yes, 1.5, func():
		calib_asked = true
		prompt_game = null
		start_game(MAIN_GAMES[2]))
	prompt_no_btn = _xp_style(GazePanel.new(Vector2(0.56, 0.22), "Play anyway", 40), "button")
	prompt_no_btn.position = Vector3(0.34, 1.24, -2.15)
	_add_card(pages.prompt, prompt_no_btn, 1.5, func():
		calib_asked = true
		if prompt_game != null:
			var target := prompt_game
			prompt_game = null
			start_game(target)
		else:
			_show_page("main"))

	# First-time welcome page: brief game overview + recommendation to calibrate first.
	var welcome_text := "Welcome to Steam Frame Eyes!\n\nGames:\n- race: drive, steer & race with your eyes and winks\n- face: make expressions at reactive faces\n- Tests: inspect gaze, blink, pupil & calibration accuracy\n\nIt is recommended to calibrate first before playing.\nPress both analog sticks in at any time to return to the menu."
	var welcome_panel := GazePanel.new(Vector2(1.66, 0.62), welcome_text, 26)
	xp_info_panels.append(welcome_panel)
	welcome_panel.position = Vector3(0, 1.68, -2.15)
	pages.welcome.add_child(welcome_panel)
	var w_cal := _xp_style(GazePanel.new(Vector2(0.56, 0.22), "Calibrate", 40, SETUP_COLOR), "start")
	w_cal.position = Vector3(-0.34, 1.16, -2.15)
	_add_card(pages.welcome, w_cal, 1.5, func():
		UI.set_setting("ui", "welcome_seen", true)
		start_game(MAIN_GAMES[2]))
	var w_close := _xp_style(GazePanel.new(Vector2(0.56, 0.22), "Close", 40), "button")
	w_close.position = Vector3(0.34, 1.16, -2.15)
	_add_card(pages.welcome, w_close, 1.5, func():
		UI.set_setting("ui", "welcome_seen", true)
		_show_page("main"))

	# Quit confirmation dialog (opened by titlebar X): big Yes (left) and No (right).
	var quit_panel := GazePanel.new(Vector2(1.42, 0.36), "Are you sure you want to quit?", 48)
	xp_info_panels.append(quit_panel)
	quit_panel.position = Vector3(0, 1.72, -2.15)
	pages.quit.add_child(quit_panel)
	var q_yes := _xp_style(GazePanel.new(Vector2(0.68, 0.30), "Yes", 54), "close_btn")
	q_yes.position = Vector3(-0.42, 1.24, -2.15)
	_add_card(pages.quit, q_yes, 1.6, func(): get_tree().quit())
	var q_no := _xp_style(GazePanel.new(Vector2(0.68, 0.30), "No", 54), "start")
	q_no.position = Vector3(0.42, 1.24, -2.15)
	_add_card(pages.quit, q_no, 1.4, func(): _show_page("main"))

	# Photosensitivity / seizure warning page (shown before games that declare SEIZURE_WARNING).
	warning_panel = GazePanel.new(Vector2(1.66, 0.58), "", 26)
	xp_info_panels.append(warning_panel)
	warning_panel.position = Vector3(0, 1.70, -2.15)
	pages.warning.add_child(warning_panel)
	var warn_back := _xp_style(GazePanel.new(Vector2(0.56, 0.22), "< Back", 38), "button")
	warn_back.position = Vector3(-0.36, 1.18, -2.15)
	_add_card(pages.warning, warn_back, 1.5, func():
		var target := warning_game
		warning_game = null
		_show_page("tests" if target in TEST_GAMES else "main"))
	var warn_go := _xp_style(GazePanel.new(Vector2(0.56, 0.22), "Continue", 38), "start")
	warn_go.position = Vector3(0.36, 1.18, -2.15)
	_add_card(pages.warning, warn_go, 1.6, func():
		var target := warning_game
		warning_game = null
		if target != null:
			start_game(target, true))

	for id: String in pages:
		for c in (pages[id] as Node3D).get_children():
			if c == recenter_card:
				continue
			(c as Node3D).look_at(eye, Vector3.UP, true)
	recenter_card.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	_apply_menu_theme()
	_refresh_calib_card()


## A game's card: its name and a screenshot (assets/thumbs/<id>.png), nothing else.
func _game_card(page: Node3D, g: GDScript, card_size: Vector2, pos: Vector3, use_border_sweep := false) -> void:
	var card := _xp_style(GazePanel.new(card_size, g.TITLE, 36 if card_size.x > 0.6 else 28), "card")
	card.position = pos
	card.border_sweep = use_border_sweep
	var thumb := "res://assets/thumbs/%s.png" % g.ID
	if ResourceLoader.exists(thumb):
		card.set_image(load(thumb))
	_add_card(page, card, 1.5, start_game.bind(g))


func _set_minimized(on: bool) -> void:
	menu_minimized = on
	if is_instance_valid(xp_win):
		xp_win.visible = not on
	if is_instance_valid(wordart_logo):
		wordart_logo.visible = not on
	if is_instance_valid(stick_tip):
		stick_tip.visible = not on
	if is_instance_valid(xp_min_tab):
		xp_min_tab.visible = on
	if on:
		_cancel_recenter_timer()
		for id: String in pages:
			(pages[id] as Node3D).visible = false
		if is_instance_valid(grass_node):
			grass_node.visible = true
	else:
		_show_page(current_page if (current_page != "quit" and current_page != "warning") else "main")
	_reset_cards(0.4)


func _show_page(page: String) -> void:
	current_page = page
	if page != "main":
		_cancel_recenter_timer()
	if menu_minimized:
		_set_minimized(false)
		return
	for id: String in pages:
		(pages[id] as Node3D).visible = id == page
	_reset_cards(0.4)


func _refresh_calib_card() -> void:
	if not gaze.has_calibration():
		calib_card.set_text("Calibration:\nnot done")
	else:
		calib_card.set_text("Calibration:\n%s" % ("ON" if gaze.calib_enabled else "OFF"))


func _refresh_prompt_page() -> void:
	if is_instance_valid(prompt_ask_panel):
		if prompt_game == null:
			prompt_ask_panel.set_text("Calibrate eye tracking now?")
		else:
			prompt_ask_panel.set_text("You haven't calibrated yet.\nCalibrate now?")
	if is_instance_valid(prompt_no_btn):
		prompt_no_btn.set_text("Skip" if prompt_game == null else "Play anyway")


func _add_card(parent: Node3D, card: GazePanel, dwell_time: float, on_select: Callable) -> void:
	card.dwell_time = dwell_time
	card.on_select = on_select
	parent.add_child(card)
	cards.append(card)


## For games: register a gaze card that lives inside the game.
func add_card(parent: Node3D, card: GazePanel, dwell_time: float, on_select: Callable) -> void:
	_add_card(parent, card, dwell_time, on_select)
	_reset_card(card, 0.5)


func remove_card(card: GazePanel) -> void:
	cards.erase(card)
	if is_instance_valid(card):
		card.queue_free()


func _face_player(group: Node3D) -> void:
	group.position = Vector3.ZERO
	group.rotation = Vector3.ZERO


func show_menu() -> void:
	_cancel_recenter_timer()
	_clear_game()
	mode = "menu"
	menu.visible = true
	hud.visible = false
	_set_minimized(false)
	_set_menu_env(true)
	_refresh_calib_card()
	if show_welcome:
		show_welcome = false
		show_calib_on_start = false
		_show_page("welcome")
	elif show_calib_on_start:
		show_calib_on_start = false
		prompt_game = null
		_refresh_prompt_page()
		_show_page("prompt")
	else:
		_show_page("tests" if current_game in TEST_GAMES else "main")
	_face_player(menu)
	_reset_cards(0.6)


func _reset_cards(delay: float) -> void:
	for c in cards:
		_reset_card(c, delay)


func _reset_card(c: GazePanel, delay: float) -> void:
	c.dwell = 0.0
	c.set_dwell_progress(0.0)
	c.enabled_at = Time.get_ticks_msec() / 1000.0 + delay
	c.set_meta("needs_release", false)


# ---------------------------------------------------------------- games

func start_game(g: GDScript, warning_accepted := false) -> void:
	_cancel_recenter_timer()
	# No saved calibration yet: ask once per session before the first game (not for Calibrate / Gaze Test).
	if not calib_asked and not gaze.has_calibration() and not g.ID in NO_CALIB_PROMPT:
		prompt_game = g
		_clear_game()
		mode = "menu"
		menu.visible = true
		_refresh_prompt_page()
		_show_page("prompt")
		print("[menu] no calibration yet: asking before %s" % g.ID)
		return
	var consts := g.get_script_constant_map()
	if not warning_accepted and not autotest and consts.has("SEIZURE_WARNING"):
		warning_game = g
		_clear_game()
		mode = "menu"
		menu.visible = true
		warning_panel.set_text(str(consts.SEIZURE_WARNING))
		_show_page("warning")
		print("[menu] seizure warning before %s" % g.ID)
		return
	_clear_game()
	set_rig_offset(Vector3.ZERO)
	gaze.sync_head()
	print("[game] start %s (gaze source: %s)" % [g.ID, gaze.source])
	sfx.play("start")
	mode = "game"
	menu.visible = false
	_set_menu_env(false)
	hud.visible = false  # shown once the game sets HUD text
	hud.global_position = gaze.head_origin + Vector3(0, -0.66, -1.4)
	current_game = g
	cursor_hidden_by_game = consts.get("HIDE_CURSOR", false)
	if consts.get("PASSTHROUGH", false):
		set_passthrough(true)
	game = g.new()
	add_child(game)
	game.start(self)


func set_hud(text: String) -> void:
	hud.set_text(text)
	if mode == "game":
		hud.visible = true


## `result` (optional) lets a game present its own result: {headline: String, is_best: bool} for a plain
## panel, or the glanceable two-panel layout with {hero, label, title, rank, facts, record, board_title,
## rule, rows, next: {label, call} = an extra card between Play again and Menu} (see _run_panel / _board_panel; Lane Racer uses it). With either, the points-based "best" is not used.
func finish_game(score: int, detail: String, result := {}) -> void:
	if mode != "game":
		return
	mode = "result"
	result_seq += 1
	var custom := result.has("headline") or result.has("hero")
	var prev := UI.get_best(current_game.ID)
	var is_best: bool = result.get("is_best", false) if custom else (score > prev and not autotest)
	if is_best and not custom:
		UI.set_best(current_game.ID, score)
	print("[game] %s finished score=%d best=%d gaze=%s" % [current_game.ID, score, maxi(prev, score), gaze.source])
	sfx.play("win" if is_best else "end")
	hud.visible = false
	if game:
		game.visible = current_game.ID == "gazetest"  # keep the accuracy markers visible

	_face_player(result_root)
	var eye := result_root.to_global(Vector3(0, 1.6, 0))
	var wide := result.has("hero")
	if wide:
		result_data = result
		result_user_picked_view = false
		result_view = str(result.get("active_view", "world"))
		_place_wide_result(result, eye)
	else:
		var text := "%s: %d\n%s\n%s" % [current_game.TITLE, score, "NEW BEST!" if is_best else "best: %d" % maxi(prev, score), detail]
		if custom:
			text = "%s\n%s" % [result.headline, detail]
		var panel := GazePanel.new(Vector2(1.2, 0.5), text, 36)
		panel.position = Vector3(0, 1.72, -2.1)
		panel.set_accent(is_best)
		result_root.add_child(panel)
		panel.look_at(eye, Vector3.UP, true)

	var g := current_game
	# Cards under the result: Play again, (a game's own extra card, e.g. "Next level",) Menu.
	var extra: Dictionary = result.get("next", {})
	var card_w := 0.5 if not extra.is_empty() else 0.62
	var card_x := 0.6 if not extra.is_empty() else 0.4
	var again := GazePanel.new(Vector2(card_w, 0.24), "Play again", 40)
	var card_y := 1.18 if wide else 1.26
	again.position = Vector3(-card_x, card_y, -2.0)
	_add_card(result_root, again, 1.5, start_game.bind(g))
	again.look_at(eye, Vector3.UP, true)
	if not extra.is_empty():
		var more := GazePanel.new(Vector2(card_w, 0.24), extra.label, 40)
		more.position = Vector3(0, card_y, -2.0)
		_add_card(result_root, more, 1.5, extra.call)
		more.look_at(eye, Vector3.UP, true)
	var back := GazePanel.new(Vector2(card_w, 0.24), "Menu", 40)
	back.position = Vector3(card_x, card_y, -2.0)
	_add_card(result_root, back, 1.5, show_menu)
	back.look_at(eye, Vector3.UP, true)
	_reset_cards(1.2)


func _clear_wide_result() -> void:
	for tc in result_toggle_cards:
		remove_card(tc)
	result_toggle_cards.clear()
	if is_instance_valid(result_run_panel):
		result_run_panel.queue_free()
	result_run_panel = null
	for bp in result_board_panels:
		if is_instance_valid(bp):
			bp.queue_free()
	result_board_panels.clear()


func _set_result_view(view_name: String, by_user := false) -> void:
	if mode != "result" or not result_data.has("views"):
		return
	if by_user:
		result_user_picked_view = true
	result_view = view_name
	_clear_wide_result()
	_place_wide_result(result_data, result_root.to_global(Vector3(0, 1.6, 0)))


func _place_wide_result(result: Dictionary, eye: Vector3) -> void:
	var active := result
	var is_local := false
	if result.has("views"):
		var views: Dictionary = result.views
		var view: Dictionary = views.get(result_view, views.get("local", {}))
		is_local = result_view == "local"
		active = result.duplicate()
		for k in ["boards", "rank", "is_best"]:
			if view.has(k):
				active[k] = view[k]
	var boards: Array = active.get("boards", [])
	var dual := boards.size() >= 2
	var run := _run_panel(active, is_local)
	run.position = Vector3(-0.78, 1.80, -2.35) if dual else Vector3(-0.4, 1.80, -2.1)
	result_root.add_child(run)
	run.look_at(eye, Vector3.UP, true)
	result_run_panel = run
	if dual:
		var xs := [0.0, 0.78]
		for i in 2:
			var b := _board_panel(boards[i], is_local)
			b.position = Vector3(xs[i], 1.80, -2.35)
			result_root.add_child(b)
			b.look_at(eye, Vector3.UP, true)
			result_board_panels.append(b)
	else:
		var board := _board_panel(active, is_local)
		board.position = Vector3(0.4, 1.80, -2.1)
		result_root.add_child(board)
		board.look_at(eye, Vector3.UP, true)
		result_board_panels.append(board)


## Replace the wide result screen's run & board panels in place when an async online leaderboard response arrives.
func update_result_board(seq: int, result: Dictionary) -> void:
	if mode != "result" or seq != result_seq:
		return
	result_data = result
	_clear_wide_result()
	_place_wide_result(result, result_root.to_global(Vector3(0, 1.6, 0)))


func update_result_world_view(seq: int, world_view: Dictionary, prefer_world := true) -> void:
	if mode != "result" or seq != result_seq or not result_data.has("views"):
		return
	var views: Dictionary = result_data.views
	views["world"] = world_view
	if prefer_world and not result_user_picked_view:
		result_view = "world"
	_clear_wide_result()
	_place_wide_result(result_data, result_root.to_global(Vector3(0, 1.6, 0)))


## A line of text on a result panel. `align`: -1 left, 0 centre, 1 right (the text starts / ends at `pos`).
func _text(parent: Node3D, text: String, font_size: int, pos: Vector2, color := Color(0.92, 0.94, 0.97), align := 0, max_w := 0.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.font()
	l.font_size = font_size
	l.pixel_size = 0.0015
	l.outline_size = 0
	l.modulate = color
	l.render_priority = 2
	if max_w > 0.0:
		l.width = max_w / l.pixel_size
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = [HORIZONTAL_ALIGNMENT_LEFT, HORIZONTAL_ALIGNMENT_CENTER, HORIZONTAL_ALIGNMENT_RIGHT][align + 1]
	l.position = Vector3(pos.x, pos.y, 0.004)
	parent.add_child(l)
	return l


func _strip(parent: Node3D, size: Vector2, pos: Vector2, color: Color) -> void:
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = size
	m.mesh = q
	var sm := UI.unshaded(color)
	sm.render_priority = 1      # over the panel's own background, under the text
	m.material_override = sm
	m.position = Vector3(pos.x, pos.y, 0.002)
	parent.add_child(m)


const GOLD := Color(1.0, 0.82, 0.3)
const PURPLE := Color(0.58, 0.26, 0.92)
const MEDALS := [Color(1.0, 0.82, 0.3), Color(0.8, 0.84, 0.9), Color(0.85, 0.55, 0.3)]

## The run: {title, hero (the one big number), label (what it is), rank, facts (one short line), record / views}.
func _run_panel(r: Dictionary, is_local := false) -> GazePanel:
	var p := GazePanel.new(Vector2(0.74, 0.84), "", 30)
	var accent := PURPLE if is_local else GOLD
	var on_accent := Color(0.98, 0.96, 1.0) if is_local else Color(0.08, 0.08, 0.12)
	p.set_accent(bool(r.get("is_best", false)), accent)
	_text(p, r.get("title", ""), 30, Vector2(-0.33, 0.34), Color(0.75, 0.8, 0.9), -1)
	_text(p, r.hero, 146, Vector2(0, 0.16))
	_text(p, r.get("label", ""), 32, Vector2(0, 0.01), Color(0.75, 0.8, 0.9))
	if int(r.get("rank", 0)) > 0:
		_strip(p, Vector2(0.17, 0.1), Vector2(0.26, 0.34), accent if int(r.rank) <= 3 else Color(0.3, 0.34, 0.42))
		_text(p, "#%d" % int(r.rank), 44, Vector2(0.26, 0.34), on_accent if int(r.rank) <= 3 else Color(0.92, 0.94, 0.97))
	_text(p, r.get("facts", ""), 24, Vector2(0, -0.085), Color(0.92, 0.94, 0.97), 0, 0.68)
	var note_txt := str(r.get("note", ""))
	if note_txt != "":
		_text(p, note_txt, 18, Vector2(0, -0.145), Color(0.75, 0.8, 0.9), 0, 0.68)
	if r.has("views"):
		var views: Dictionary = r.views
		var wv: Dictionary = views.get("world", {})
		var lv: Dictionary = views.get("local", {})
		var world_btn := GazePanel.new(Vector2(0.68, 0.084), str(wv.get("label", "World: no runs yet")), 21,
			Color(GOLD, 0.95) if not is_local else Color(0.14, 0.16, 0.22, 0.94))
		world_btn.label.width = 0.63 / world_btn.label.pixel_size
		world_btn.label.modulate = Color(0.08, 0.08, 0.12) if not is_local else Color(0.98, 0.86, 0.45)
		world_btn.position = Vector3(0, -0.235, 0.005)
		if is_local:
			world_btn.ring.scale = Vector3.ONE * 0.48
			world_btn.ring.position = Vector3(0.30, 0.0, 0.006)
			_add_card(p, world_btn, 1.0, func(): _set_result_view("world", true))
			_reset_card(world_btn, 0.4)
			result_toggle_cards.append(world_btn)
		else:
			p.add_child(world_btn)

		var local_btn := GazePanel.new(Vector2(0.68, 0.084), str(lv.get("label", "Local: no runs yet")), 21,
			Color(PURPLE, 0.95) if is_local else Color(0.14, 0.16, 0.22, 0.94))
		local_btn.label.width = 0.63 / local_btn.label.pixel_size
		local_btn.label.modulate = Color(0.98, 0.96, 1.0) if is_local else Color(0.84, 0.66, 1.0)
		local_btn.position = Vector3(0, -0.345, 0.005)
		if not is_local:
			local_btn.ring.scale = Vector3.ONE * 0.48
			local_btn.ring.position = Vector3(0.30, 0.0, 0.006)
			_add_card(p, local_btn, 1.0, func(): _set_result_view("local", true))
			_reset_card(local_btn, 0.4)
			result_toggle_cards.append(local_btn)
		else:
			p.add_child(local_btn)
	else:
		_text(p, r.get("record", ""), 24, Vector2(0, -0.31), accent, 0, 0.68)
	return p


## The board: {board_title, rule, rows: [{rank, name, main, sub, me}]} as a table (separate labels, so columns line up).
func _board_panel(r: Dictionary, is_local := false) -> GazePanel:
	var p := GazePanel.new(Vector2(0.74, 0.84), "", 30)
	var accent := PURPLE if is_local else GOLD
	var on_accent := Color(0.98, 0.96, 1.0) if is_local else Color(0.08, 0.08, 0.12)
	_text(p, r.get("board_title", "Leaderboard"), 30, Vector2(0, 0.355), Color(0.75, 0.8, 0.9), 0, 0.68)
	_text(p, r.get("rule", ""), 22, Vector2(0, 0.305), Color(0.6, 0.65, 0.75), 0, 0.68)
	var rows: Array = r.get("rows", [])
	if rows.is_empty():
		_text(p, "no runs yet", 30, Vector2(0, 0.0), Color(0.6, 0.65, 0.75))
	var y := 0.23
	for row: Dictionary in rows:
		if row.get("gap", false):
			_text(p, "...", 28, Vector2(-0.3, y + 0.01), Color(0.6, 0.65, 0.75), -1)
			y -= 0.045
			continue
		var rank: int = row.rank
		var col := Color(0.92, 0.94, 0.97)
		if row.get("me", false):
			_strip(p, Vector2(0.7, 0.058), Vector2(0, y), Color(accent, 0.92))
			col = on_accent
		if rank <= 3:
			var mcol: Color = accent if rank == 1 else MEDALS[rank - 1]
			_strip(p, Vector2(0.05, 0.044), Vector2(-0.315, y), mcol)
		var rcol := (on_accent if rank == 1 else Color(0.08, 0.08, 0.12)) if rank <= 3 else col
		_text(p, str(rank), 28, Vector2(-0.315, y), rcol)
		_text(p, row.name, 32, Vector2(-0.26, y), col, -1)
		_text(p, row.main, 32, Vector2(0.16, y), col, 1)
		_text(p, row.get("sub", ""), 22, Vector2(0.34, y), Color(col, 0.75), 1)
		y -= 0.064
	return p


func _clear_game() -> void:
	if game:
		if game.has_method("stop"):
			game.stop()
		for c in cards.duplicate():
			if game.is_ancestor_of(c):
				cards.erase(c)
		game.queue_free()
		game = null
	cursor_hidden_by_game = false
	in_game_menu = false
	if passthrough_active:
		set_passthrough(false)
	set_rig_offset(Vector3.ZERO)
	for k in _env_defaults:
		environment.set(k, _env_defaults[k])
	set_env_props_visible(backgrounds.splat_node == null)
	result_seq += 1
	result_data = {}
	result_view = "world"
	result_user_picked_view = false
	_clear_wide_result()
	for c in result_root.get_children():
		cards.erase(c)
		c.queue_free()


# ---------------------------------------------------------------- helpers for games

## Auto-center XR origin (or desktop camera) so the HMD's current horizontal position and yaw become (0,0) looking -Z.
func recenter_to_hmd() -> void:
	_rig_offset = Vector3.ZERO
	if gaze.xr_active:
		var h_fwd := -xr_camera.basis.z
		h_fwd.y = 0.0
		if h_fwd.length_squared() > 1e-4:
			_rig_base_yaw = -UI.yaw_of(h_fwd)
		var h_pos := xr_camera.position
		_rig_base_xz = -(Basis(Vector3.UP, _rig_base_yaw) * Vector3(h_pos.x, 0.0, h_pos.z))
		xr_origin.rotation = Vector3(0.0, _rig_base_yaw, 0.0)
		xr_origin.position = _rig_base_xz
	else:
		desktop_camera.rotation = Vector3.ZERO
		desktop_camera.position = Vector3(0, 1.6, 0)
	gaze.sync_head()


func _start_recenter_timer() -> void:
	if mode != "menu" or current_page != "main" or menu_minimized or recenter_timer > 0.0:
		return
	recenter_timer = 3.0
	recenter_last_sec = 3
	_reset_cards(0.0)
	if is_instance_valid(recenter_card):
		recenter_card.set_text("Recentering in 3...")
	_show_recenter_hud(3)
	sfx.play("tick")
	print("[menu] recenter countdown started (3 s)")


func _show_recenter_hud(sec: int) -> void:
	if not is_instance_valid(hud):
		return
	var raw_fwd := Vector3(gaze.head_dir.x, 0.0, gaze.head_dir.z)
	var fwd := raw_fwd.normalized() if raw_fwd.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
	if not hud.visible:
		hud.global_position = gaze.head_origin + fwd * 1.4 + Vector3(0.0, -0.25, 0.0)
		hud.look_at(gaze.head_origin, Vector3.UP, true)
	hud.set_text("Look forward...\nRecentering in %d" % sec)
	hud.visible = true


func _cancel_recenter_timer() -> void:
	if recenter_timer <= 0.0 and recenter_last_sec == 0:
		return
	recenter_timer = 0.0
	recenter_last_sec = 0
	if is_instance_valid(recenter_card):
		recenter_card.set_text("Recenter")
	if is_instance_valid(hud) and mode == "menu":
		hud.visible = false


func _update_recenter(delta: float) -> void:
	if recenter_timer <= 0.0:
		return
	if mode != "menu" or current_page != "main" or menu_minimized:
		_cancel_recenter_timer()
		return
	recenter_timer -= delta
	if recenter_timer <= 0.0:
		recenter_timer = 0.0
		recenter_last_sec = 0
		recenter_to_hmd()
		_face_player(menu)
		if is_instance_valid(recenter_card):
			recenter_card.set_text("Recenter")
		if is_instance_valid(hud):
			hud.visible = false
		sfx.play("start")
		_reset_cards(0.6)
		print("[menu] recentered to current pose")
		return
	var sec := int(ceil(recenter_timer))
	if sec != recenter_last_sec:
		recenter_last_sec = sec
		if is_instance_valid(recenter_card):
			recenter_card.set_text("Recentering in %d..." % sec)
		_show_recenter_hud(sec)
		sfx.play("tick")


## Move the player's rig (XR origin, or the desktop camera) by an offset, e.g. to
## follow a car sideways or raise the viewpoint. Reset to zero when the game ends.
func set_rig_offset(offset: Vector3) -> void:
	# Keep this frame's head / gaze positions in step (menus are placed from them right after a reset).
	_rig_offset = offset
	var target := _rig_base_xz + _rig_offset
	var d := target - xr_origin.position
	gaze.head_origin += d
	gaze.origin += d
	xr_origin.position = target
	desktop_camera.position = Vector3(0, 1.6, 0) + _rig_offset


func _set_menu_env(on: bool) -> void:
	var show_bliss := on and not passthrough_active and backgrounds.splat_node == null
	menu_env_active = show_bliss
	if environment:
		if show_bliss:
			var psky := bliss_sky.sky_material as ProceduralSkyMaterial
			if xp_dark:
				psky.sky_top_color = Color(0.03, 0.08, 0.24)
				psky.sky_horizon_color = Color(0.14, 0.30, 0.56)
				psky.ground_bottom_color = Color(0.04, 0.14, 0.06)
				psky.ground_horizon_color = Color(0.12, 0.28, 0.12)
				environment.ambient_light_color = Color(0.48, 0.62, 0.88)
				environment.ambient_light_energy = 0.20
				if hills_mat:
					hills_mat.albedo_color = Color(0.32, 0.44, 0.38)
				if cloud_top_mat:
					cloud_top_mat.albedo_color = Color(0.48, 0.58, 0.78)
					cloud_top_mat.emission = Color(0.22, 0.32, 0.52)
					cloud_base_mat.albedo_color = Color(0.28, 0.36, 0.56)
					cloud_base_mat.emission = Color(0.12, 0.18, 0.34)
			else:
				psky.sky_top_color = Color(0.06, 0.34, 0.86)
				psky.sky_horizon_color = Color(0.50, 0.78, 0.98)
				psky.ground_bottom_color = Color(0.18, 0.44, 0.06)
				psky.ground_horizon_color = Color(0.36, 0.66, 0.14)
				environment.ambient_light_color = Color(0.76, 0.86, 1.0)
				environment.ambient_light_energy = 0.42
				if hills_mat:
					hills_mat.albedo_color = Color(1.0, 1.0, 1.0)
				if cloud_top_mat:
					cloud_top_mat.albedo_color = Color(0.99, 0.995, 1.0)
					cloud_top_mat.emission = Color(0.75, 0.83, 0.94)
					cloud_base_mat.albedo_color = Color(0.78, 0.86, 0.96)
					cloud_base_mat.emission = Color(0.55, 0.66, 0.82)
			environment.background_mode = Environment.BG_SKY
			environment.sky = bliss_sky
			environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		else:
			environment.background_mode = _env_defaults.get("background_mode", Environment.BG_COLOR)
			environment.background_color = _env_defaults.get("background_color", Color(0.055, 0.065, 0.09))
			environment.sky = null
			environment.ambient_light_color = _env_defaults.get("ambient_light_color", Color(0.6, 0.65, 0.8))
			environment.ambient_light_energy = _env_defaults.get("ambient_light_energy", 0.6)
	for p in bliss_props:
		p.visible = show_bliss
	if not show_bliss and is_instance_valid(grass_node):
		grass_grow = 0.0
		grass_node.visible = false
	for p in env_props:
		p.visible = not show_bliss and not passthrough_active and backgrounds.splat_node == null


func set_env_props_visible(on: bool) -> void:
	for p in bliss_props:
		p.visible = menu_env_active and on
	for p in env_props:
		p.visible = on and not menu_env_active


func has_eyelid_data() -> bool:
	return osc.eyelids().x >= 0.0


## Eyelid openness per eye (1 open, 0 shut), with fallbacks:
## - SteamVR eyelid data (OSC) when available;
## - desktop: Space = both closed, S = squint, G = right wink, H = left wink;
## - headset without eyelid data: both closed during tracking gaps, else open.
func eye_openness() -> Vector2:
	var lids := osc.eyelids()
	if lids.x >= 0.0:
		return lids
	if not gaze.xr_active:
		if Input.is_key_pressed(KEY_SPACE):
			return Vector2(0.0, 0.0)
		if Input.is_key_pressed(KEY_S):
			return Vector2(0.5, 0.5)
		if Input.is_key_pressed(KEY_G):
			return Vector2(1.0, 0.0)
		if Input.is_key_pressed(KEY_H):
			return Vector2(0.0, 1.0)
		return Vector2(1.0, 1.0)
	if gaze.source == "eyes" and not gaze.eye_fresh and gaze.eye_gap > 0.12:
		return Vector2(0.0, 0.0)
	return Vector2(1.0, 1.0)


# ---------------------------------------------------------------- passthrough

## Switch the headset to camera passthrough (alpha blend). Returns whether it worked.
func set_passthrough(on: bool) -> bool:
	if not gaze.xr_active:
		passthrough_active = false
		return false
	var modes: Array = xr_interface.get_supported_environment_blend_modes()
	if on:
		print("[passthrough] supported blend modes: ", modes, " (0=opaque 1=additive 2=alpha)")
		if XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in modes:
			xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			get_viewport().transparent_bg = true
			environment.background_mode = Environment.BG_COLOR
			environment.background_color = Color(0, 0, 0, 0)
			passthrough_active = true
		else:
			push_warning("[passthrough] alpha-blend passthrough not offered by this runtime")
			passthrough_active = false
	else:
		xr_interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		get_viewport().transparent_bg = false
		environment.background_color = Color(0.055, 0.065, 0.09)
		passthrough_active = false
	for p in env_props:
		p.visible = not passthrough_active and backgrounds.splat_node == null and not menu_env_active
	for p in bliss_props:
		p.visible = not passthrough_active and backgrounds.splat_node == null and menu_env_active
	if not on and mode == "menu":
		_set_menu_env(true)
	if backgrounds.splat_node:
		backgrounds.splat_node.visible = not passthrough_active
	print("[passthrough] active=", passthrough_active)
	return passthrough_active


# ---------------------------------------------------------------- selection

func on_action() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var hovered := _hovered_card(now)
	if hovered != null:
		hovered.on_select.call()


func _card_hit(c: GazePanel) -> bool:
	return _card_hit_score(c) < INF


func _card_hit_score(c: GazePanel) -> float:
	# Intersect the gaze ray (or the pointing controller's) with the card's plane; accept a small angular margin.
	# Returns INF on miss, or a tie-breaker score (lower = closer to the center / frontmost) for single-hover.
	var ro := gaze.origin
	var rd := gaze.dir
	var slack := 1.5 if gaze.source == "eyes" else 0.8
	if pointer_hand != "":
		var ray := hand_ray(pointer_hand)
		ro = ray[0]
		rd = ray[1]
		slack = 0.4
	var t := c.global_transform
	var n := t.basis.z.normalized()
	var denom := n.dot(rd)
	if absf(denom) < 1e-4:
		return INF
	var d := n.dot(t.origin - ro) / denom
	if d <= 0.0:
		return INF
	var local := t.affine_inverse() * (ro + rd * d)
	var margin := d * tan(deg_to_rad(slack))
	var hx := c.size.x * 0.5
	var hy := c.size.y * 0.5
	if absf(local.x) > hx + margin or absf(local.y) > hy + margin:
		return INF
	var ox := maxf(0.0, absf(local.x) - hx)
	var oy := maxf(0.0, absf(local.y) - hy)
	if ox == 0.0 and oy == 0.0:
		return Vector2(local.x / maxf(hx, 0.001), local.y / maxf(hy, 0.001)).length() + d * 0.01
	return 10.0 + sqrt(ox * ox + oy * oy) + d * 0.01


func _hovered_card(now: float) -> GazePanel:
	if recenter_timer > 0.0:
		return null
	var best: GazePanel = null
	var best_score := INF
	for c in cards:
		if not c.is_visible_in_tree() or now < c.enabled_at:
			continue
		var score := _card_hit_score(c)
		if score < best_score:
			best_score = score
			best = c
	return best


func _update_cards(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var hovered := _hovered_card(now)
	for c in cards:
		if not c.is_visible_in_tree():
			continue
		var looking := c == hovered
		# After a card fires, it waits until you look away before it can fire again.
		if c.get_meta("needs_release", false):
			if not looking:
				c.set_meta("needs_release", false)
			c.set_hover(looking)
			c.update_wiggle(delta, false)
			continue
		if pointer_hand != "":      # a controller is pointing: it highlights, only its trigger selects
			c.dwell = 0.0
			c.set_dwell_progress(0.0)
			c.set_hover(looking)
			c.update_wiggle(delta, false)
			continue
		c.dwell = c.dwell + delta if looking else maxf(0.0, c.dwell - delta * 3.0)
		c.set_dwell_progress(c.dwell / c.dwell_time)
		c.set_hover(looking)
		c.update_wiggle(delta, looking)
		if c.dwell >= c.dwell_time:
			c.dwell = 0.0
			c.set_dwell_progress(0.0)
			c.update_wiggle(delta, false)
			c.set_meta("needs_release", true)
			sfx.play("tick")
			c.on_select.call()
			return  # selection may rebuild the card list


# ---------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if not gaze.xr_active:
		var turn := Input.get_axis("ui_right", "ui_left")
		if Input.is_key_pressed(KEY_A):
			turn += 1.0
		if Input.is_key_pressed(KEY_D):
			turn -= 1.0
		desktop_camera.rotation.y += clampf(turn, -1, 1) * delta * 1.8

	gaze.update(delta)
	_update_recenter(delta)
	if pending_face and gaze.source != "mouse":
		pending_face = false
		if mode == "menu":
			recenter_to_hmd()
			_face_player(menu)

	cursor.visible = should_show_cursor(cursor_mode, pointer_hand, recenter_timer > 0.0, mode == "game", in_game_menu)
	if cursor.visible:
		cursor.global_position = gaze.point_at(1.5)
		cursor.look_at(gaze.origin, Vector3.UP, true)
		var col := Color(0.49, 0.95, 1.0, 0.7) if gaze.source == "eyes" else Color(1, 1, 1, 0.55)
		(cursor.material_override as StandardMaterial3D).albedo_color = col

	if mode == "game" and game:
		game.tick(delta)
	_update_pointer()
	_update_exit(delta)
	_update_cards(delta)

	if hud.visible:
		var raw_fwd := Vector3(gaze.head_dir.x, 0.0, gaze.head_dir.z)
		var fwd := raw_fwd.normalized() if raw_fwd.length_squared() > 1e-4 else Vector3(0.0, 0.0, -1.0)
		var hud_y := -0.25 if recenter_timer > 0.0 else -0.66
		var target := gaze.head_origin + fwd * 1.4 + Vector3(0.0, hud_y, 0.0)
		hud.global_position = hud.global_position.lerp(target, 1.0 - exp(-delta * 3.0))
		hud.look_at(gaze.head_origin, Vector3.UP, true)

	if gaze.xr_active and _xr_dash_dismiss_t >= 0.0:
		_poll_xr_dashboard_dismiss(delta)
	if not gaze.xr_active and _vr_watch_enabled:
		_poll_vr_watch(delta)

	status_timer -= delta
	if status_timer <= 0.0 and menu.visible and _vr_switch_t <= 0.0:
		status_timer = 0.5
		status_panel.set_text("Gaze: %s" % gaze.label())
		status_panel.label.modulate = Color(0.85, 0.98, 1.0) if gaze.source == "eyes" else Color(0.98, 0.99, 1.0)

	if menu_env_active and not bliss_clouds.is_empty():
		var ang_d := delta * 0.008
		for cl in bliss_clouds:
			var p := cl.position
			var ca := cos(ang_d)
			var sa := sin(ang_d)
			cl.position = Vector3(p.x * ca - p.z * sa, p.y, p.x * sa + p.z * ca)
			cl.look_at(Vector3(0, p.y, 0), Vector3.UP, true)

	if menu_env_active and (menu_minimized or grass_grow > 0.001):
		_update_bliss_grass(delta)


func _update_bliss_grass(delta: float) -> void:
	if not is_instance_valid(grass_node) or not grass_mat:
		return
	grass_grow = move_toward(grass_grow, 1.0 if menu_minimized else 0.0, delta * 0.85)
	grass_node.visible = grass_grow > 0.001
	if not grass_node.visible:
		grass_has_hit = false
		return
	for i in 16:
		grass_trail_age[i] += delta
	if menu_minimized and grass_grow > 0.15:
		grass_emit_t += delta
		var ro := gaze.origin
		var rd := gaze.dir
		var hit_found := false
		var hit_p := Vector3.ZERO
		var t := 1.2
		while t <= 22.0:
			var p := ro + rd * t
			var hy := _bliss_hill_h(p.x, p.z)
			if p.y <= hy + 0.35:
				hit_p = Vector3(p.x, hy, p.z)
				hit_found = true
				break
			t += 0.9
		if hit_found:
			var move_d := (hit_p - grass_last_hit) if grass_has_hit else Vector3.ZERO
			if not grass_has_hit or move_d.length() >= 0.25 or grass_emit_t >= 0.07:
				var sweep := move_d.normalized() if move_d.length() > 0.05 else Vector3.ZERO
				grass_trail_pos[grass_trail_idx] = hit_p
				grass_trail_age[grass_trail_idx] = 0.0
				grass_trail_dir[grass_trail_idx] = sweep
				grass_trail_idx = (grass_trail_idx + 1) % 16
				grass_last_hit = hit_p
				grass_has_hit = true
				grass_emit_t = 0.0
	grass_mat.set_shader_parameter("grow", grass_grow)
	grass_mat.set_shader_parameter("trail_pos", grass_trail_pos)
	grass_mat.set_shader_parameter("trail_age", grass_trail_age)
	grass_mat.set_shader_parameter("trail_dir", grass_trail_dir)

	fps_timer += delta
	if fps_timer >= 5.0:
		fps_timer = 0.0
		if gaze.xr_active:
			print("[perf] fps ~%d mode=%s gaze=%s" % [Engine.get_frames_per_second(), mode, gaze.source])


# ---------------------------------------------------------------- self-test

## godot --path . -- --autotest : runs each game briefly and cycles backgrounds,
## then quits. Used to catch script errors without a headset.
func _run_autotest() -> void:
	print("[autotest] start")
	await get_tree().create_timer(0.5).timeout
	for g in GAMES:
		start_game(g)
		await get_tree().create_timer(2.0).timeout
		if g.ID == "laneracer":
			# Also start every other level (the first run used the saved one).
			for n in range(1, RacerLevel.COUNT + 1):
				g.set("level_override", n)
				start_game(g)
				await get_tree().create_timer(2.0).timeout
			g.set("level_override", 0)
		if g.ID == "fireice":
			game._start_play()
			await get_tree().create_timer(6.0).timeout
			_forward_button("trigger_click", "left_hand")
			_forward_button("trigger_click", "right_hand")
			await get_tree().create_timer(4.0).timeout
		if mode == "game" and not g.get_script_constant_map().get("ENDLESS", false):
			finish_game(1, "autotest")
		await get_tree().create_timer(0.3).timeout
		show_menu()
	for i in backgrounds.files.size() + 1:
		backgrounds.cycle()
		var waited := 0.0
		while backgrounds.loading and waited < 60.0:
			await get_tree().create_timer(0.2).timeout
			waited += 0.2
		await get_tree().create_timer(1.0).timeout  # visible in recorded frames
	print("[autotest] background now: ", backgrounds.current_name())
	print("[autotest] done")
	get_tree().quit()
