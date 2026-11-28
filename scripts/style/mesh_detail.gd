# MeshDetail: the shapes built in code (balls, rings, capsules, cylinders)
# come at Godot's default detail, which is far more than they need: a SphereMesh
# is 4,096 triangles, so a lamp bulb or a bubble costs as much as a whole
# character. Every one that's still at those defaults (nobody chose its detail)
# is brought down as it arrives (Settings watches for new nodes, MeshMerge
# trims before merging), by how big it is: small things very little, big
# things (a tree's canopy) less so. A cooking close-up's food (seen from a
# hand's width away, and only a small spot is drawn) keeps its detail, and so
# does a shape whose detail was set on purpose. In the restaurant this took the
# scene from 352k triangles to 210k.
class_name MeshDetail
extends RefCounted

const BIG := 0.6  # Meters across (scaled): at or over this, a ball keeps more segments.


# Settings calls this for every node added to the tree; it waits a frame so a
# mesh given just after add_child (and the node's final scale) are there.
static func watch(node: Node) -> void:
	if node is MeshInstance3D:
		_trim_later.call_deferred(weakref(node))


static func _trim_later(ref: WeakRef) -> void:
	var node := ref.get_ref() as MeshInstance3D
	if node != null and node.is_inside_tree() and not _in_close_up(node):
		trim(node.mesh, _size_of(node))


# Lowers a primitive mesh still at Godot's default detail. `size`: meters
# across as drawn.
static func trim(mesh: Mesh, size: float) -> void:
	var fine := size >= BIG
	if mesh is SphereMesh:
		if mesh.radial_segments == 64 and mesh.rings == 32:
			mesh.radial_segments = 32 if fine else (20 if size >= 0.15 else 14)
			mesh.rings = 16 if fine else (10 if size >= 0.15 else 7)
	elif mesh is CapsuleMesh:
		if mesh.radial_segments == 64 and mesh.rings == 8:
			mesh.radial_segments = 32 if fine else 16
			mesh.rings = 6 if fine else 4
	elif mesh is CylinderMesh:
		if mesh.radial_segments == 64 and mesh.rings == 4:
			mesh.radial_segments = 32 if fine else 20
			mesh.rings = 1
	elif mesh is TorusMesh:
		if mesh.rings == 64 and mesh.ring_segments == 32:
			mesh.rings = 40 if fine else 24
			mesh.ring_segments = 16 if fine else 10


# How big it is: its biggest side, times its scale in the world.
static func _size_of(node: Node3D) -> float:
	var mesh: Mesh = node.mesh
	if mesh == null:
		return 0.0
	var box := mesh.get_aabb()
	var scale := node.global_basis.get_scale()
	return maxf(box.size.x * absf(scale.x), maxf(box.size.y * absf(scale.y), box.size.z * absf(scale.z)))


static func _in_close_up(node: Node) -> bool:
	var up := node.get_parent()
	while up != null:
		if up is CookSession:
			return true
		up = up.get_parent()
	return false
