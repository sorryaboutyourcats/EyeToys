# Re-saves project.godot exactly as the Godot editor would write it.
# Run before committing changes to project settings, so the committed file
# matches what the editor writes on everyone's machine (no spurious diffs that
# block `git pull`):
#   godot --headless --editor --xr-mode off --path . --script res://tools/save_project_settings.gd
extends SceneTree

func _init() -> void:
	print("project.godot saved: ", error_string(ProjectSettings.save()))
	quit()
