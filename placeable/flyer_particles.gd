class_name FlyerParticles
extends CPUParticles3D

## Volantini lanciati tutto attorno all'unità.
## La mesh viene presa dal modello indicato (il primo MeshInstance3D che contiene),
## così basta il .fbx importato. Rotazione e scala del nodo nel modello vengono
## applicate alla mesh (VolantinoSingolo.fbx ha scala 100 e rotazione -90° sul nodo,
## non nei vertici), poi la mesh viene centrata e portata a flyer_size.
## Se assegni una Mesh nel campo "Mesh" dell'Inspector viene usata quella, così com'è.

@export var source_model: PackedScene = preload("res://Assets/Mesh/Torrette/VolantinoSingolo.fbx")
## Lato più lungo di un volantino, in metri (poi variato da Scale Amount Min/Max).
@export_range(0.05, 2.0, 0.01, "suffix:m") var flyer_size: float = 0.3

# Una sola conversione per modello e dimensione, condivisa da tutti i Volantinatori.
static var _mesh_cache: Dictionary = {}


func _ready() -> void:
	if mesh == null and source_model:
		mesh = _get_mesh(source_model, flyer_size)


static func _get_mesh(scene: PackedScene, size: float) -> Mesh:
	var key := "%s@%s" % [scene.resource_path, size]
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var root := scene.instantiate()
	var source: MeshInstance3D = root as MeshInstance3D
	if source == null:
		var instances := root.find_children("*", "MeshInstance3D", true, false)
		if not instances.is_empty():
			source = instances[0] as MeshInstance3D
	var result: Mesh = null
	if source and source.mesh:
		# Rotazione e scala dal nodo della mesh fino alla radice del modello (senza spostamenti).
		var chain := Basis.IDENTITY
		var node: Node = source
		while node is Node3D:
			chain = (node as Node3D).transform.basis * chain
			if node == root:
				break
			node = node.get_parent()
		var oriented := _bake(source, Transform3D(chain, Vector3.ZERO))
		var box := oriented.get_aabb()
		var longest := box.get_longest_axis_size()
		var k := size / longest if longest > 0.0 else 1.0
		# Centrata sull'origine e con il lato più lungo pari a size.
		result = _bake(source, Transform3D(chain.scaled(Vector3(k, k, k)), -box.get_center() * k))
	else:
		push_warning("FlyerParticles: nessuna mesh trovata in %s." % scene.resource_path)
	root.free()
	_mesh_cache[key] = result
	return result


# Copia le superfici della mesh applicando la trasformazione ai vertici; tiene i materiali.
static func _bake(source: MeshInstance3D, xform: Transform3D) -> ArrayMesh:
	var baked := ArrayMesh.new()
	for surface in source.mesh.get_surface_count():
		var st := SurfaceTool.new()
		st.append_from(source.mesh, surface, xform)
		st.set_material(source.get_active_material(surface))
		st.commit(baked)
	return baked
