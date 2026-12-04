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
var GAMES: Array = MAIN_GAMES + TEST_GAMES + HIDDEN_GAMES

var gaze: Gaze
var sfx: Sfx
var controllers := {}  # "left_hand"/"right_hand" -> XRController3D
var backgrounds: SplatBackgrounds
var environment: Environment
var osc: OscReceiver           # shared: SteamVR eyelid data over OSC (one listener for all games)
var pages := {}                # "main" | "tests" | "options" | "prompt" -> Node3D
var calib_asked := false       # the "calibrate first?" prompt was answered (or must not be shown) this session
var prompt_game: GDScript = null
var _env_defaults := {}
var passthrough_active := false
var xr_interface: XRInterface
var xr_origin: XROrigin3D
var xr_camera: XRCamera3D
var desktop_camera: Camera3D

var env_props: Array[Node3D] = []  # floor/stars: hidden when a splat background is shown
var menu: Node3D
var result_root: Node3D
var hud: GazePanel
var status_panel: GazePanel
var bg_card: GazePanel
var cursor: DwellRing
var cursor_on := true
var cursor_hidden_by_game := false
var cards: Array[GazePanel] = []
var calib_card: GazePanel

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
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--start=") or arg == "--autotest":
			calib_asked = true      # dev runs go straight in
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
		m.material_override = UI.unshaded(Color(0.6, 0.65, 0.75), false, false)
		c.add_child(m)
		xr_origin.add_child(c)
		controllers[hand] = c

	gaze.xr_origin = xr_origin
	gaze.xr_camera = xr_camera
	gaze.desktop_camera = desktop_camera

	xr_interface = XRServer.find_interface("OpenXR")
	if xr_interface and xr_interface.is_initialized():
		get_viewport().use_xr = true
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		xr_camera.current = true
		gaze.xr_active = true
		var oxr := xr_interface as OpenXRInterface
		oxr.session_begun.connect(_on_session_begun)
		oxr.pose_recentered.connect(func(): pending_face = true)
		print("[xr] OpenXR initialised")
	else:
		desktop_camera.current = true
		print("[xr] no headset / OpenXR not running: desktop mode (mouse = gaze)")


func _on_session_begun() -> void:
	var oxr := xr_interface as OpenXRInterface
	print("[xr] session begun. eye gaze supported by runtime+device: ", oxr.is_eye_gaze_interaction_supported())
	print("[xr] refresh rate %.0f Hz, available: %s" % [oxr.display_refresh_rate, oxr.get_available_display_refresh_rates()])
	print("[xr] foveation supported: ", oxr.is_foveation_supported())
	if not oxr.is_eye_gaze_interaction_supported():
		push_warning("[xr] Eye gaze not reported as supported. On PC: check Steam Link / SteamVR eye tracking sharing settings.")
	pending_face = true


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
			KEY_C: cursor_on = not cursor_on
			KEY_B: backgrounds.cycle()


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
	_env_defaults = {"background_color": env.background_color, "glow_enabled": env.glow_enabled,
		"ambient_light_energy": env.ambient_light_energy}
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.2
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

	cursor = DwellRing.new(0.009, Color(1, 1, 1, 0.6), true)
	add_child(cursor)

	hud = GazePanel.new(Vector2(0.5, 0.15), "", 40, Color(0.04, 0.05, 0.07, 0.6))
	hud.visible = false
	add_child(hud)


func _on_bg_status(text: String) -> void:
	print("[splat] ", text)
	if bg_card:
		bg_card.set_text("Background:\n%s" % backgrounds.current_name())


func _on_bg_changed(active: bool) -> void:
	for p in env_props:
		p.visible = not active
	if bg_card:
		bg_card.set_text("Background:\n%s" % backgrounds.current_name())


# ---------------------------------------------------------------- menu

func _build_menu() -> void:
	menu = Node3D.new()
	add_child(menu)
	result_root = Node3D.new()
	add_child(result_root)
	var eye := Vector3(0, 1.6, 0)

	var title := GazePanel.new(Vector2(1.6, 0.26), "EyeToys", 110, Color(0, 0, 0, 0))
	title.position = Vector3(0, 2.14, -2.2)
	menu.add_child(title)

	# Below the buttons: which gaze source is in use.
	status_panel = GazePanel.new(Vector2(1.0, 0.07), "", 22, Color(0, 0, 0, 0))
	status_panel.position = Vector3(0, 0.95, -2.1)
	menu.add_child(status_panel)
	status_panel.look_at(eye, Vector3.UP, true)

	for id: String in ["main", "tests", "options", "prompt"]:
		var page := Node3D.new()
		page.visible = id == "main"
		menu.add_child(page)
		pages[id] = page

	# Main page: the games (name + screenshot), then Calibrate / Tests / Options. Cards stay within about
	# +-20 degrees so the eyes reach them without turning.
	var games: Array = [MAIN_GAMES[0], MAIN_GAMES[1]]
	for i in games.size():
		_game_card(pages.main, games[i], Vector2(0.68, 0.5), Vector3((i - 0.5) * 0.74, 1.66, -2.15))
	var calib := GazePanel.new(Vector2(0.46, 0.2), "Calibrate", 40, SETUP_COLOR)
	calib.position = Vector3(-0.52, 1.22, -2.15)
	_add_card(pages.main, calib, 1.0, start_game.bind(MAIN_GAMES[2]))
	var tests := GazePanel.new(Vector2(0.46, 0.2), "Tests", 40)
	tests.position = Vector3(0, 1.22, -2.15)
	_add_card(pages.main, tests, 1.0, func(): _show_page("tests"))
	var options := GazePanel.new(Vector2(0.46, 0.2), "Options", 40)
	options.position = Vector3(0.52, 1.22, -2.15)
	_add_card(pages.main, options, 1.0, func(): _show_page("options"))

	# Tests page: the earlier experiments, the same way.
	for i in TEST_GAMES.size():
		_game_card(pages.tests, TEST_GAMES[i], Vector2(0.52, 0.42), Vector3((i - (TEST_GAMES.size() - 1) / 2.0) * 0.56, 1.66, -2.15))
	var back := GazePanel.new(Vector2(0.46, 0.2), "< Back", 40)
	back.position = Vector3(0, 1.22, -2.15)
	_add_card(pages.tests, back, 0.8, func(): _show_page("main"))

	# Options page. (The Background option is hidden: `bg_card` stays null; B still cycles on desktop.)
	var toggles := []
	var cursor_card := GazePanel.new(Vector2(0.5, 0.2), "Cursor: ON", 34)
	toggles.append([cursor_card, func():
		cursor_on = not cursor_on
		cursor_card.set_text("Cursor: %s" % ("ON" if cursor_on else "OFF"))])
	var gaze_card := GazePanel.new(Vector2(0.5, 0.2), "Gaze: auto", 34)
	toggles.append([gaze_card, func():
		gaze.force_head = not gaze.force_head
		print("[gaze] force_head=", gaze.force_head)
		gaze_card.set_text("Gaze: %s" % ("HEAD (forced)" if gaze.force_head else "auto"))])
	calib_card = GazePanel.new(Vector2(0.5, 0.2), "", 30)
	toggles.append([calib_card, func():
		gaze.calib_enabled = not gaze.calib_enabled
		print("[calib] enabled=", gaze.calib_enabled)
		_refresh_calib_card()])
	var units_card := GazePanel.new(Vector2(0.5, 0.2), "Units: %s" % UI.units().to_upper(), 34)
	toggles.append([units_card, func():
		UI.set_units("km" if UI.units() == "mph" else "mph")
		units_card.set_text("Units: %s" % UI.units().to_upper())])
	for i in toggles.size():
		var c: GazePanel = toggles[i][0]
		c.position = Vector3((i % 2 - 0.5) * 0.6, 1.8 - (i / 2) * 0.26, -2.15)
		_add_card(pages.options, c, 0.8, toggles[i][1])
	var back2 := GazePanel.new(Vector2(0.46, 0.2), "< Back", 40)
	back2.position = Vector3(0, 1.2, -2.15)
	_add_card(pages.options, back2, 0.8, func(): _show_page("main"))

	# "Calibrate first?": shown once when a game is started without a saved calibration.
	var ask := GazePanel.new(Vector2(1.1, 0.3), "You haven't calibrated yet.\nCalibrate now?", 44)
	ask.position = Vector3(0, 1.74, -2.15)
	pages.prompt.add_child(ask)
	var yes := GazePanel.new(Vector2(0.56, 0.24), "Calibrate", 40, SETUP_COLOR)
	yes.position = Vector3(-0.34, 1.34, -2.15)
	_add_card(pages.prompt, yes, 1.0, func(): start_game(MAIN_GAMES[2]))
	var no := GazePanel.new(Vector2(0.56, 0.24), "Play anyway", 40)
	no.position = Vector3(0.34, 1.34, -2.15)
	_add_card(pages.prompt, no, 1.0, func():
		calib_asked = true
		start_game(prompt_game))

	for id: String in pages:
		for c in (pages[id] as Node3D).get_children():
			(c as Node3D).look_at(eye, Vector3.UP, true)
	_refresh_calib_card()


## A game's card: its name and a screenshot (assets/thumbs/<id>.png), nothing else.
func _game_card(page: Node3D, g: GDScript, card_size: Vector2, pos: Vector3) -> void:
	var card := GazePanel.new(card_size, g.TITLE, 40 if card_size.x > 0.6 else 32)
	card.position = pos
	var thumb := "res://assets/thumbs/%s.png" % g.ID
	if ResourceLoader.exists(thumb):
		card.set_image(load(thumb))
	_add_card(page, card, 1.0, start_game.bind(g))


func _show_page(page: String) -> void:
	for id: String in pages:
		(pages[id] as Node3D).visible = id == page
	_reset_cards(0.4)


func _refresh_calib_card() -> void:
	if not gaze.has_calibration():
		calib_card.set_text("Calibration:\nnot done")
	else:
		calib_card.set_text("Calibration:\n%s" % ("ON" if gaze.calib_enabled else "OFF"))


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
	group.position = Vector3(gaze.head_origin.x, 0, gaze.head_origin.z)
	group.rotation = Vector3(0, UI.yaw_of(gaze.head_dir), 0)


func show_menu() -> void:
	_clear_game()
	mode = "menu"
	menu.visible = true
	hud.visible = false
	_refresh_calib_card()
	_show_page("tests" if current_game in TEST_GAMES else "main")
	_face_player(menu)
	_reset_cards(0.6)


func _reset_cards(delay: float) -> void:
	for c in cards:
		_reset_card(c, delay)


func _reset_card(c: GazePanel, delay: float) -> void:
	c.dwell = 0.0
	c.ring.set_progress(0.0)
	c.enabled_at = Time.get_ticks_msec() / 1000.0 + delay
	c.set_meta("needs_release", false)


# ---------------------------------------------------------------- games

func start_game(g: GDScript) -> void:
	# No saved calibration yet: ask once per session before the first game (not for Calibrate / Gaze Test).
	if not calib_asked and not gaze.has_calibration() and not g.ID in NO_CALIB_PROMPT:
		prompt_game = g
		_clear_game()
		mode = "menu"
		menu.visible = true
		_show_page("prompt")
		print("[menu] no calibration yet: asking before %s" % g.ID)
		return
	_clear_game()
	print("[game] start %s (gaze source: %s)" % [g.ID, gaze.source])
	sfx.play("start")
	mode = "game"
	menu.visible = false
	hud.visible = false  # shown once the game sets HUD text
	hud.global_position = gaze.head_origin + Vector3(0, -0.66, -1.4)
	current_game = g
	var consts := g.get_script_constant_map()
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
		# A glanceable result: the run on the left (one huge number), the board on the right (a small table).
		var run := _run_panel(result)
		run.position = Vector3(-0.4, 1.78, -2.1)
		result_root.add_child(run)
		run.look_at(eye, Vector3.UP, true)
		var board := _board_panel(result)
		board.position = Vector3(0.4, 1.78, -2.1)
		result_root.add_child(board)
		board.look_at(eye, Vector3.UP, true)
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
	_add_card(result_root, again, 1.0, start_game.bind(g))
	again.look_at(eye, Vector3.UP, true)
	if not extra.is_empty():
		var more := GazePanel.new(Vector2(card_w, 0.24), extra.label, 40)
		more.position = Vector3(0, card_y, -2.0)
		_add_card(result_root, more, 1.0, extra.call)
		more.look_at(eye, Vector3.UP, true)
	var back := GazePanel.new(Vector2(card_w, 0.24), "Menu", 40)
	back.position = Vector3(card_x, card_y, -2.0)
	_add_card(result_root, back, 1.0, show_menu)
	back.look_at(eye, Vector3.UP, true)
	_reset_cards(1.2)


## A line of text on a result panel. `align`: -1 left, 0 centre, 1 right (the text starts / ends at `pos`).
func _text(parent: Node3D, text: String, font_size: int, pos: Vector2, color := Color(0.92, 0.94, 0.97), align := 0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font = UI.font()
	l.font_size = font_size
	l.pixel_size = 0.0015
	l.outline_size = 0
	l.modulate = color
	l.render_priority = 2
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
const MEDALS := [Color(1.0, 0.82, 0.3), Color(0.8, 0.84, 0.9), Color(0.85, 0.55, 0.3)]

## The run: {title, hero (the one big number), label (what it is), rank, facts (one short line), record}.
func _run_panel(r: Dictionary) -> GazePanel:
	var p := GazePanel.new(Vector2(0.74, 0.78), "", 30)
	p.set_accent(r.get("is_best", false))
	_text(p, r.get("title", ""), 30, Vector2(-0.33, 0.31), Color(0.75, 0.8, 0.9), -1)
	_text(p, r.hero, 150, Vector2(0, 0.1))
	_text(p, r.get("label", ""), 34, Vector2(0, -0.06), Color(0.75, 0.8, 0.9))
	if int(r.get("rank", 0)) > 0:
		_strip(p, Vector2(0.17, 0.1), Vector2(0.26, 0.31), GOLD if int(r.rank) <= 3 else Color(0.3, 0.34, 0.42))
		_text(p, "#%d" % int(r.rank), 44, Vector2(0.26, 0.31), Color(0.08, 0.08, 0.12) if int(r.rank) <= 3 else Color(0.92, 0.94, 0.97))
	_text(p, r.get("facts", ""), 30, Vector2(0, -0.19))
	_text(p, r.get("record", ""), 26, Vector2(0, -0.31), GOLD)
	return p


## The board: {board_title, rule, rows: [{rank, name, main, sub, me}]} as a table (separate labels, so columns line up).
func _board_panel(r: Dictionary) -> GazePanel:
	var p := GazePanel.new(Vector2(0.74, 0.78), "", 30)
	_text(p, r.get("board_title", "Leaderboard"), 30, Vector2(0, 0.325), Color(0.75, 0.8, 0.9))
	_text(p, r.get("rule", ""), 22, Vector2(0, 0.275), Color(0.6, 0.65, 0.75))
	var rows: Array = r.get("rows", [])
	if rows.is_empty():
		_text(p, "no runs yet", 30, Vector2(0, 0.0), Color(0.6, 0.65, 0.75))
	var y := 0.2
	for row: Dictionary in rows:
		if row.get("gap", false):
			_text(p, "...", 28, Vector2(-0.3, y + 0.01), Color(0.6, 0.65, 0.75), -1)
			y -= 0.045
			continue
		var rank: int = row.rank
		var col := Color(0.92, 0.94, 0.97)
		if row.get("me", false):
			_strip(p, Vector2(0.7, 0.058), Vector2(0, y), Color(GOLD, 0.92))
			col = Color(0.08, 0.08, 0.12)
		if rank <= 3:
			_strip(p, Vector2(0.05, 0.044), Vector2(-0.315, y), MEDALS[rank - 1])
		_text(p, str(rank), 28, Vector2(-0.315, y), Color(0.08, 0.08, 0.12) if rank <= 3 else col)
		_text(p, row.name, 32, Vector2(-0.26, y), col, -1)
		_text(p, row.main, 32, Vector2(0.16, y), col, 1)
		_text(p, row.get("sub", ""), 22, Vector2(0.34, y), Color(col, 0.75), 1)
		y -= 0.062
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
	if passthrough_active:
		set_passthrough(false)
	set_rig_offset(Vector3.ZERO)
	for k in _env_defaults:
		environment.set(k, _env_defaults[k])
	set_env_props_visible(backgrounds.splat_node == null)
	for c in result_root.get_children():
		cards.erase(c)
		c.queue_free()


# ---------------------------------------------------------------- helpers for games

## Move the player's rig (XR origin, or the desktop camera) by an offset, e.g. to
## follow a car sideways or raise the viewpoint. Reset to zero when the game ends.
func set_rig_offset(offset: Vector3) -> void:
	# Keep this frame's head / gaze positions in step (menus are placed from them right after a reset).
	var d := offset - xr_origin.position
	gaze.head_origin += d
	gaze.origin += d
	xr_origin.position = offset
	desktop_camera.position = Vector3(0, 1.6, 0) + offset


func set_env_props_visible(on: bool) -> void:
	for p in env_props:
		p.visible = on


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
		p.visible = not passthrough_active and backgrounds.splat_node == null
	if backgrounds.splat_node:
		backgrounds.splat_node.visible = not passthrough_active
	print("[passthrough] active=", passthrough_active)
	return passthrough_active


# ---------------------------------------------------------------- selection

func on_action() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for c in cards:
		if c.is_visible_in_tree() and now >= c.enabled_at and _card_hit(c):
			c.on_select.call()
			return


func _card_hit(c: GazePanel) -> bool:
	# Intersect the gaze ray (or the pointing controller's) with the card's plane; accept a small angular margin.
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
		return false
	var d := n.dot(t.origin - ro) / denom
	if d <= 0.0:
		return false
	var local := t.affine_inverse() * (ro + rd * d)
	var margin := d * tan(deg_to_rad(slack))
	return absf(local.x) <= c.size.x / 2.0 + margin and absf(local.y) <= c.size.y / 2.0 + margin


func _update_cards(delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for c in cards:
		if not c.is_visible_in_tree():
			continue
		var looking := now >= c.enabled_at and _card_hit(c)
		# After a card fires, it waits until you look away before it can fire again.
		if c.get_meta("needs_release", false):
			if not looking:
				c.set_meta("needs_release", false)
			c.set_hover(looking)
			continue
		if pointer_hand != "":      # a controller is pointing: it highlights, only its trigger selects
			c.dwell = 0.0
			c.ring.set_progress(0.0)
			c.set_hover(looking)
			continue
		c.dwell = c.dwell + delta if looking else maxf(0.0, c.dwell - delta * 3.0)
		c.ring.set_progress(c.dwell / c.dwell_time)
		c.set_hover(looking)
		if c.dwell >= c.dwell_time:
			c.dwell = 0.0
			c.ring.set_progress(0.0)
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
	if pending_face and gaze.source != "mouse":
		pending_face = false
		if mode == "menu":
			_face_player(menu)

	cursor.visible = cursor_on and not cursor_hidden_by_game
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
		var fwd := Vector3(gaze.head_dir.x, 0, gaze.head_dir.z).normalized()
		var target := gaze.head_origin + fwd * 1.4 + Vector3(0, -0.66, 0)
		hud.global_position = hud.global_position.lerp(target, 1.0 - exp(-delta * 3.0))
		hud.look_at(gaze.head_origin, Vector3.UP, true)

	status_timer -= delta
	if status_timer <= 0.0 and menu.visible:
		status_timer = 0.5
		status_panel.set_text("Gaze source: %s" % gaze.label())
		status_panel.label.modulate = Color(0.49, 0.95, 1.0) if gaze.source == "eyes" else Color(0.92, 0.94, 0.97)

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
