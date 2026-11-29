# Regenerates res://openxr_action_map.tres: Godot's default action map plus an
# `eye_gaze_pose` action bound to the OpenXR eye gaze interaction profile.
#
# Why: Godot's built-in default map has no eye-gaze binding, so without this
# file the eyes never produce data. The action name `eye_gaze_pose` is what
# Godot's eye-tracked foveation looks up, so the same binding drives both the
# game's gaze (tracker "/user/eyes_ext", pose "eye_gaze_pose") and foveation.
#
# Run from the godot/ folder:
#   godot --headless --xr-mode off --path . --script res://tools/make_action_map.gd
extends SceneTree

func _init() -> void:
	var am := OpenXRActionMap.new()
	am.create_default_action_sets()
	var action_set: OpenXRActionSet = am.find_action_set("godot")

	var eye_action := OpenXRAction.new()
	eye_action.resource_name = "eye_gaze_pose"
	eye_action.localized_name = "Eye gaze pose"
	eye_action.action_type = OpenXRAction.OPENXR_ACTION_POSE
	eye_action.toplevel_paths = PackedStringArray(["/user/eyes_ext"])
	action_set.add_action(eye_action)

	var profile := OpenXRInteractionProfile.new()
	profile.interaction_profile_path = "/interaction_profiles/ext/eye_gaze_interaction"
	var binding := OpenXRIPBinding.new()
	binding.action = eye_action
	binding.binding_path = "/user/eyes_ext/input/gaze_ext/pose"
	profile.bindings = [binding]
	am.add_interaction_profile(profile)

	for p in am.interaction_profiles:
		print("  ", p.interaction_profile_path, " bindings=", p.bindings.size())
	var err := ResourceSaver.save(am, "res://openxr_action_map.tres")
	print("saved openxr_action_map.tres: ", error_string(err))
	quit(err)
