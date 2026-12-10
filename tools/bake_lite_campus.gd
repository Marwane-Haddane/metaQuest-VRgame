extends SceneTree
## Bakes the Auditorium edition's campus sections from the full campus.
## Run from the FULL game's folder (it owns the imported campus.glb):
##   Godot --headless --path ../campus-game -s <copy of this file> -- --keep=<lite_keep.json> --out=<abs folder>
## Sections are self-contained (bundled resources) with pre-cooked triangle
## shapes, so the lite game never imports or parses the 41 MB campus GLB.
const Runtime = preload("res://scripts/campus_runtime.gd")
var source_path := "res://assets/campus.glb"
var keep_path := ""
var folder := ""
var keep: Dictionary = {}
var runtime
var removed := 0

func _init() -> void: call_deferred("bake")

func bake() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--keep="): keep_path = arg.trim_prefix("--keep=")
		elif arg.begins_with("--out="): folder = arg.trim_prefix("--out=")
	for name: String in JSON.parse_string(FileAccess.get_file_as_string(keep_path)): keep[name] = true
	runtime = Runtime.new()
	runtime._load_manifest()
	var source := (load(source_path) as PackedScene).instantiate() as Node3D
	for child: Node in source.get_children(): prune(child)
	var meshes: Array[MeshInstance3D] = []
	collect(source,meshes)
	var shape_cache: Dictionary = {}
	for mesh: MeshInstance3D in meshes:
		var key: String = str(mesh.mesh.get_instance_id())
		mesh.set_meta("derived_mesh_key",key)
		for idx: int in range(mesh.mesh.get_surface_count()):
			var material: Material = mesh.get_active_material(idx)
			if material != null: material.set_meta("derived_material_key",str(material.get_instance_id()))
		var record: Dictionary = runtime._record_for(mesh)
		var name: String = str(record.get("name",mesh.name))
		var role: String = str(record.get("role","detail"))
		if role in ["architecture","walkable","glass"] and not runtime._is_passable_door(name,role):
			if not shape_cache.has(key):
				var faces := mesh.mesh.get_faces()
				var pieces: Array[ConcavePolygonShape3D] = []
				for offset: int in range(0,faces.size(),6144):
					var shape := ConcavePolygonShape3D.new()
					shape.set_faces(faces.slice(offset,mini(offset+6144,faces.size())))
					shape.backface_collision = true
					pieces.append(shape)
				shape_cache[key] = pieces
			mesh.set_meta("derived_triangle_shapes",shape_cache[key])
	DirAccess.make_dir_recursive_absolute(folder)
	var manifest := {"version":1,"edition":"auditorium","source_sha256":FileAccess.get_sha256(source_path),"source_meshes":meshes.size(),"removed_nodes":removed,"chunks":[],"triangle_shapes":shape_cache.size()}
	var index := 0
	while source.get_child_count()>0:
		var chunk := Node3D.new()
		chunk.name = "CampusSection%03d" % index
		chunk.transform = source.transform
		for count: int in range(96):
			if source.get_child_count()==0: break
			var child: Node = source.get_child(0)
			source.remove_child(child)
			chunk.add_child(child)
			set_owners(child,chunk)
		var scene := PackedScene.new()
		var result := scene.pack(chunk)
		var file := "section_%03d.scn" % index
		if result == OK: result = ResourceSaver.save(scene,folder.path_join(file),ResourceSaver.FLAG_BUNDLE_RESOURCES|ResourceSaver.FLAG_COMPRESS)
		if result != OK:
			push_error("Lite chunk bake failed: "+file)
			quit(1)
			return
		manifest.chunks.append("res://assets/runtime_campus/"+file)
		chunk.free()
		index += 1
	FileAccess.open(folder.path_join("manifest.json"),FileAccess.WRITE).store_string(JSON.stringify(manifest,"  "))
	print("LITE_CHUNKS_BAKED ",JSON.stringify(manifest).left(400))
	source.free()
	runtime.free()
	quit()

## Deletes subtrees whose meshes are all outside the kept set. Returns true if freed.
func prune(node: Node) -> bool:
	for child: Node in node.get_children(): prune(child)
	var drop := node.get_child_count() == 0
	if node is MeshInstance3D and node.mesh != null:
		var name := str(runtime._record_for(node).get("name",node.name))
		drop = drop and not keep.has(name)
	if drop:
		node.get_parent().remove_child(node)
		node.free()
		removed += 1
	return drop

func collect(node: Node,result: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh != null: result.append(node)
	for child: Node in node.get_children(): collect(child,result)

func set_owners(node: Node,owner_node: Node) -> void:
	node.owner = owner_node
	for child: Node in node.get_children(): set_owners(child,owner_node)
