extends SceneTree

## Temporary diagnostic: verifies the navigation bake actually produces polygons.
## Run with: godot --headless --script res://scripts/debug_nav_probe.gd

func _initialize() -> void:
	var level := LevelBuilder.new()
	root.add_child(level)
	print("level added, children=", level.get_child_count())
	for i in 8:
		await process_frame
		if i == 3:
			var region: NavigationRegion3D = level.get_node_or_null("Navigation")
			if region == null:
				print("NO REGION")
				quit()
				return
			var nm: NavigationMesh = region.navigation_mesh
			print("polys before bake=", nm.get_polygon_count())
			region.bake_navigation_mesh(false)
			await process_frame
			var nm2: NavigationMesh = region.navigation_mesh
			print("polys after bake=", nm2.get_polygon_count(), " verts=", nm2.get_vertices().size())
			print("map=", region.get_navigation_map())
			var map := region.get_navigation_map()
			print("map path ok=", NavigationServer3D.map_get_path(map, Vector3(0, 1, 20), Vector3(0, 1, -20), true))
	quit()
