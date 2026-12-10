# WalkAround: how the delivery courier and the staff (Juno, the prep cook) get
# past people instead of walking through them. Each step heads for where
# they're going, edging sideways round anyone in the way just ahead (a chef, a
# customer on their feet, another courier or helper), and slowing right down
# when someone's close in front, so they pass at a polite distance and come
# back to their way once clear. Customers, for their part, wait for them as they
# do for a chef (Customer._blocked: ON_FOOT).
class_name WalkAround
extends RefCounted

const ON_FOOT := "on_foot"   # Group: couriers and staff, whom customers wait for.
const LOOK_AHEAD := 1.3      # Meters ahead they watch for people.
const CLEARANCE := 0.6       # How far to the side they keep from someone they pass.
const SWERVE := 1.6          # How hard they edge sideways.
const CLOSE := 0.45          # Someone this near, right ahead: nearly stop.


# How far to move this tick (y 0) for `walker` heading to `target` at `speed`.
static func step(walker: Node3D, target: Vector3, speed: float, delta: float) -> Vector3:
	var to := target - walker.global_position
	to.y = 0.0
	if to.length() < 0.001:
		return Vector3.ZERO
	var ahead := to.normalized()
	var aside := Vector3.ZERO
	var slow := 1.0
	for other in people(walker):
		var rel := other.global_position - walker.global_position
		rel.y = 0.0
		var along := rel.dot(ahead)
		if along <= 0.05 or along > minf(LOOK_AHEAD, to.length() + 0.4):
			continue
		var lateral := rel - ahead * along
		var off := lateral.length()
		if off >= CLEARANCE:
			continue
		var away := -lateral / off if off > 0.02 else ahead.cross(Vector3.UP)  # Dead ahead: always the same way round (to their right).
		aside += away * (CLEARANCE - off) / CLEARANCE * (1.0 - along / LOOK_AHEAD)
		if along < CLOSE and off < CLEARANCE * 0.6:
			slow = minf(slow, 0.25)
	var way := (ahead + aside * SWERVE).normalized()
	return way * minf(speed * slow * delta, to.length())


# Everyone on foot that `walker` should get round.
static func people(walker: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	var tree := walker.get_tree()
	for node in tree.get_nodes_in_group(Player.GROUP) + tree.get_nodes_in_group(ON_FOOT):
		if node != walker and node is Node3D and (node as Node3D).is_visible_in_tree():
			found.append(node)
	for node in tree.get_nodes_in_group(Customer.GROUP):
		var customer := node as Customer
		if customer != null and not customer.is_seated() and customer.state != Customer.State.GONE and customer.is_visible_in_tree():
			found.append(customer)
	return found
