class_name HeadScaler
extends SkeletonModifier3D
## Scales the Head bone after the animation (and ragdoll) have posed it, for the "BIG HEAD" Wild Card
## event. Hair and caps are skinned to the head, so they grow with it. Eases toward `target`.

var target := 1.0
var current := 1.0
var _bone := -1


func _process_modification_with_delta(delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _bone < 0:
		_bone = sk.find_bone("Head")
		if _bone < 0:
			return
	# springy overshoot on the way up, quick settle on the way down
	current = move_toward(current, target, delta * (2.6 if target > current else 3.5))
	if is_equal_approx(current, 1.0):
		return
	var k := current
	if target > 1.0 and current < target:
		k += sin(current * 9.0) * 0.06 * (target - current)
	sk.set_bone_pose_scale(_bone, sk.get_bone_pose_scale(_bone) * k)
