# RegularFigure: a regular standing about outside the restaurant (Cheddar by his
# car, or at the beach): their own model at their own height, idling, or
# talking while `talking` is set, or in a pose ("walk", "sit": an outing), with its animations named as in
# regular_settings.model_animations (like CustomerDisplay). Just for looks.
class_name RegularFigure
extends Node3D

const TALK_TURN_SPEED := 8.0  # How quickly a model eases round for its talk clip (its "talk_turn").

var talking := false
var pose := ""  # "walk" or "sit" (its clip), or "" to idle.
var _animations: AnimationPlayer = null
var _model: Node3D = null
var _clips := {}  # What this model calls walk, idle, talk...
var _talk_turn := 0.0  # How far round its talk clip needs turning, to face who it's talking to.


static func make(regular_id: String) -> RegularFigure:
	return make_from(GameData.characters.get(regular_id, {}).get("model", {}), regular_id)


# Anyone from their model settings ({ path, height, animations?, talk_turn? }):
# a townsfolk's own, or one of their species' (DeliveryDrive's doorsteps).
static func make_from(settings: Dictionary, label: String) -> RegularFigure:
	var figure := RegularFigure.new()
	figure.name = "Figure_" + label
	var path: String = settings.get("path", "")
	if path.is_empty() or not ResourceLoader.exists(path):
		return figure
	figure._model = load(path).instantiate()
	figure.add_child(figure._model)
	var height := _height_of(figure._model)
	if height > 0.0:
		figure._model.scale = Vector3.ONE * (float(settings.get("height", 1.0)) / height)
	var players := figure._model.find_children("*", "AnimationPlayer", true, false)
	figure._animations = players[0] if not players.is_empty() else null
	figure._clips = settings.get("animations", GameData.regular_settings.get("model_animations", {}))
	figure._talk_turn = deg_to_rad(float(settings.get("talk_turn", 0.0)))
	HeadTurn.attach(figure._model)  # Looks at a chef nearby.
	return figure


func _process(delta: float) -> void:
	if _animations == null:
		return
	_model.rotation.y = lerp_angle(_model.rotation.y, _talk_turn if talking else 0.0, 1.0 - exp(-TALK_TURN_SPEED * delta))
	var key := ("sit_talk" if pose == "sit" else "talk") if talking else (pose if not pose.is_empty() else "idle")
	var animation_name: String = _clips.get(key, key)
	if not _animations.has_animation(animation_name) or _animations.current_animation == animation_name:
		return
	_animations.get_animation(animation_name).loop_mode = Animation.LOOP_LINEAR
	_animations.play(animation_name, 0.25)


static func _height_of(node: Node) -> float:
	var top := -INF
	var bottom := INF
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = mesh.get_aabb()
		if mesh.skin == null:  # A rigged mesh is drawn by its bones, at its own size whatever the nodes above it say.
			box = mesh.transform * box  # Into the model's own space (it isn't in the tree yet).
			var parent: Node = mesh.get_parent()
			while parent != node and parent is Node3D:
				box = (parent as Node3D).transform * box
				parent = parent.get_parent()
		top = maxf(top, box.end.y)
		bottom = minf(bottom, box.position.y)
	return top - bottom if top > bottom else 0.0
