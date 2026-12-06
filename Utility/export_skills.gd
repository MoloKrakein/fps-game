@tool
extends EditorScript

const OUTPUT_DIR: String = "res://Resources/Skills"


func _run() -> void:
	var resolver := PlayerBuildResolver.new()
	var skills: Array[SkillNodeData] = resolver._make_demo_skills()
	var absolute_dir: String = ProjectSettings.globalize_path(OUTPUT_DIR)
	var mkdir_error: Error = DirAccess.make_dir_recursive_absolute(absolute_dir)
	if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
		push_error("Could not create %s (error %d)." % [OUTPUT_DIR, mkdir_error])
		resolver.free()
		return

	for skill: SkillNodeData in skills:
		var resource_path: String = "%s/%s.tres" % [OUTPUT_DIR, skill.node_id]
		var save_error: Error = ResourceSaver.save(skill, resource_path)
		if save_error != OK:
			push_error("Could not export %s (error %d)." % [resource_path, save_error])
		else:
			print("Exported skill: ", resource_path)
	resolver.free()
