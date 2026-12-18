"""Build the Cheeky Chase animation library (one GLB, many actions) on the shared Quaternius
humanoid rig: curated CC0 clips from Universal Animation Library 1+2 (renamed) plus custom
hand-keyed clips (boot kick, feint, ouch hop, victory flex) authored here procedurally.

blender -b --factory-startup --python build_animations.py
-> game/assets/animations/anims.glb , blender/source/animations.blend
"""
import bpy, math, os
from mathutils import Quaternion, Vector, Matrix, Euler

ROOT = r"C:\Users\ASUS\CheekyChase"
UAL1 = ROOT + r"\_downloads\ual\x\Universal_Animation_Library\Unreal-Godot\UAL1_Standard.glb"
UAL2 = ROOT + r"\_downloads\ual2\x\Universal_Animation_Library_2\Unreal-Godot\UAL2_Standard.glb"
OUT = ROOT + r"\game\assets\animations\anims.glb"
BLEND = ROOT + r"\blender\source\animations.blend"

KEEP = {
    # UAL 1
    "Idle_Loop": "idle", "Walk_Loop": "walk", "Jog_Fwd_Loop": "jog", "Sprint_Loop": "sprint",
    "Jump_Start": "jump_start", "Jump_Loop": "fall", "Jump_Land": "land",
    "Crouch_Idle_Loop": "crouch_idle", "Crouch_Fwd_Loop": "crouch_walk", "Roll": "roll",
    "Hit_Chest": "hit_front", "Hit_Head": "hit_head", "Dance_Loop": "dance", "Death01": "knockdown",
    "Punch_Jab": "shove", "Interact": "interact", "Idle_Talking_Loop": "idle_talk",
    "Sitting_Idle_Loop": "sit_idle", "Sitting_Talking_Loop": "sit_talk", "Push_Loop": "push",
    # UAL 2
    "Slide_Start": "slide_start", "Slide_Loop": "slide", "Slide_Exit": "slide_exit",
    "Hit_Knockback": "hit_knockback", "LayToIdle": "get_up", "Idle_FoldArms_Loop": "fold_arms",
    "Idle_No_Loop": "taunt_no", "Yes": "cheer", "Zombie_Idle_Loop": "dazed", "ClimbUp_1m": "climb",
    "OverhandThrow": "throw", "Consume": "drink", "Shield_Dash": "dash", "NinjaJump_Start": "flip_start",
    "NinjaJump_Idle_Loop": "flip_air", "NinjaJump_Land": "flip_land", "Idle_TalkingPhone_Loop": "phone",
}
LOOPING = {"idle", "walk", "jog", "sprint", "fall", "crouch_idle", "crouch_walk", "dance", "idle_talk",
           "sit_idle", "sit_talk", "push", "slide", "fold_arms", "taunt_no", "dazed", "flip_air", "phone",
           "ouch_hop", "flex"}


def log(*a):
    print("[anims]", *a, flush=True)


bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=UAL1)
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
arm.name = "Armature"
log("armature transform", tuple(round(x, 3) for x in arm.matrix_world.to_translation()),
    tuple(round(x, 3) for x in arm.matrix_world.to_scale()))
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=UAL2)
for o in set(bpy.data.objects) - before:
    bpy.data.objects.remove(o, do_unlink=True)

# keep only wanted actions; strip the armature-suffixes the importer may add
for act in list(bpy.data.actions):
    base = act.name.split("_Armature")[0]
    base = base[:-4] if base.endswith(".001") else base
    if base in KEEP and not bpy.data.actions.get(KEEP[base]):
        act.name = KEEP[base]
        act.use_fake_user = True
    else:
        bpy.data.actions.remove(act)
log("kept", len(bpy.data.actions), "actions")

# meshes: replace the mannequin with a tiny skinned triangle (Godot only builds a Skeleton3D for skinned glTF)
for o in list(bpy.data.objects):
    if o.type == "MESH":
        bpy.data.objects.remove(o, do_unlink=True)
me = bpy.data.meshes.new("AnimProxy")
me.from_pydata([(0, 0, 0.9), (0.01, 0, 0.9), (0, 0.01, 0.9)], [], [(0, 1, 2)])
proxy = bpy.data.objects.new("AnimProxy", me)
bpy.context.scene.collection.objects.link(proxy)
vg = proxy.vertex_groups.new(name="pelvis")
vg.add([0, 1, 2], 1.0, "REPLACE")
proxy.modifiers.new("Armature", "ARMATURE").object = arm
proxy.parent = arm

# ------------------------------------------------------------------ custom clip authoring helpers
bones = arm.data.bones
pbones = arm.pose.bones
REST = {b.name: b.matrix_local.to_3x3() for b in bones}
FPS = 30
bpy.context.scene.render.fps = FPS


def sample_pose(action, frame):
    """Evaluate an action at a frame -> {bone: (loc, quat)} in pose-bone local space."""
    arm.animation_data_create()
    arm.animation_data.action = action
    try:
        arm.animation_data.action_slot = action.slots[0]
    except Exception:
        pass
    bpy.context.scene.frame_set(frame)
    bpy.context.view_layer.update()
    return {pb.name: (pb.location.copy(), pb.rotation_quaternion.copy()) for pb in pbones}


def arm_rot(bone, axis, deg):
    """Rotation about an armature-space axis, expressed in the bone's rest frame."""
    r = REST[bone]
    q = Quaternion(Vector(axis), math.radians(deg)).to_matrix()
    return (r.inverted() @ q @ r).to_quaternion()


def arm_loc(bone, delta):
    return REST[bone].inverted() @ Vector(delta)


X, Y, Z = (1, 0, 0), (0, 1, 0), (0, 0, 1)
# character faces -Y in Blender: rotation about +X with positive angle swings a downward limb backwards


def _rotate_bone_about(pb, pivot, R3):
    R = R3.to_4x4()
    pb.matrix = Matrix.Translation(pivot) @ R @ Matrix.Translation(-pivot) @ pb.matrix
    bpy.context.view_layer.update()


def solve_arm_ik(upper, target_rel, pole_rel):
    """Analytic two-bone IK for an arm. target_rel is relative to the posed pelvis head,
    pole_rel relative to the shoulder (armature space)."""
    side = upper[-1]
    up, lo, hand = pbones[upper], pbones[f"lowerarm_{side}"], pbones[f"hand_{side}"]
    S = up.head.copy()
    E0 = lo.head.copy()
    H0 = hand.head.copy()
    L1, L2 = (E0 - S).length, (H0 - E0).length
    T = pbones["pelvis"].head + Vector(target_rel)
    d = T - S
    if os.environ.get("CC_IKLOG"):
        log("ik", upper, "shoulder", tuple(round(v, 3) for v in S), "pelvis", tuple(round(v, 3) for v in pbones["pelvis"].head), "target", tuple(round(v, 3) for v in T), "dist", round(d.length, 3), "reach", round(L1 + L2, 3))
    dist = min(d.length, (L1 + L2) * 0.999)
    dn = d.normalized()
    pole = (S + Vector(pole_rel)) - S
    pole = (pole - dn * pole.dot(dn)).normalized()
    a = (L1 * L1 + dist * dist - L2 * L2) / (2 * dist)
    h = math.sqrt(max(L1 * L1 - a * a, 0.0))
    E = S + dn * a + pole * h
    _rotate_bone_about(up, S, (E0 - S).normalized().rotation_difference((E - S).normalized()).to_matrix())
    E1 = lo.head.copy()
    H1 = hand.head.copy()
    _rotate_bone_about(lo, E1, (H1 - E1).normalized().rotation_difference((S + dn * dist - E1).normalized()).to_matrix())


def make_clip(name, base_pose, keys, length):
    """keys: {frame: {bone: [(axis, deg), ...] or ('loc', (x,y,z))}} applied on top of base_pose."""
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for pb in pbones:
        pb.rotation_mode = "QUATERNION"
    order = []

    def walk(b):
        order.append(b.name)
        for c in b.children:
            walk(c)
    for b in bones:
        if b.parent is None:
            walk(b)
    for frame in sorted(keys):
        offs = keys[frame]
        # 1) base pose
        for pb in pbones:
            loc, quat = base_pose[pb.name]
            pb.rotation_quaternion = quat
            pb.location = loc
        bpy.context.view_layer.update()
        # 2) offsets applied in armature space on the *posed* matrices, parents before children
        for name in order:
            if name not in offs:
                continue
            if offs[name] and offs[name][0][0] == "ik":
                solve_arm_ik(name, offs[name][0][1], offs[name][0][2])
                continue
            pb = pbones[name]
            M = pb.matrix.copy()
            h = M.to_translation()
            for op in offs[name]:
                if op[0] == "loc":
                    M = Matrix.Translation(Vector(op[1])) @ M
                else:
                    R = Quaternion(Vector(op[0]), math.radians(op[1])).to_matrix().to_4x4()
                    M = Matrix.Translation(h) @ R @ Matrix.Translation(-h) @ M
            pb.matrix = M
            bpy.context.view_layer.update()
        for pb in pbones:
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb.keyframe_insert("location", frame=frame)
    act.frame_range = (min(keys), length)
    log("authored", name, len(keys), "keys")
    return act


idle = bpy.data.actions["idle"]
base = sample_pose(idle, 1)

# ------------------------------------------------------------------ poke (primary tag action)
# One-handed comedic "gotcha" poke: knees bend, the right hand drops low with the index finger extended
# (other fingers curled into a fist, thumb tucked), then a quick upward jab toward the target's clothed
# seat of the pants, and back. Both feet stay planted (leg IK). Contact frame = POKE_CONTACT.
POKE_CONTACT = 9          # 0.30 s at 30 fps - mirrored by Player.POKE_CONTACT in GDScript
FINGERS_CURL = ["middle", "ring", "pinky", "thumb"]
fist = sample_pose(bpy.data.actions["shove"], 6)   # UAL Punch_Jab: closed fist


def solve_two_bone(up_name, lo_name, end_name, T, pole_dir):
    up, lo, end = pbones[up_name], pbones[lo_name], pbones[end_name]
    S = up.head.copy()
    E0 = lo.head.copy()
    H0 = end.head.copy()
    L1, L2 = (E0 - S).length, (H0 - E0).length
    d = T - S
    dist = min(d.length, (L1 + L2) * 0.999)
    dn = d.normalized()
    pole = Vector(pole_dir)
    pole = (pole - dn * pole.dot(dn)).normalized()
    a = (L1 * L1 + dist * dist - L2 * L2) / (2 * dist)
    h = math.sqrt(max(L1 * L1 - a * a, 0.0))
    E = S + dn * a + pole * h
    _rotate_bone_about(up, S, (E0 - S).normalized().rotation_difference((E - S).normalized()).to_matrix())
    E1 = lo.head.copy()
    H1 = end.head.copy()
    _rotate_bone_about(lo, E1, (H1 - E1).normalized().rotation_difference((S + dn * dist - E1).normalized()).to_matrix())


def plant_feet(foot_mats):
    """Re-solve both legs so each foot returns to its recorded armature-space matrix (no sliding)."""
    for side in "lr":
        M0 = foot_mats[side]
        solve_two_bone(f"thigh_{side}", f"calf_{side}", f"foot_{side}", M0.to_translation(), (0, -1, 0.15))
        pf = pbones[f"foot_{side}"]
        pf.matrix = Matrix.Translation(pf.matrix.to_translation()) @ M0.to_3x3().to_4x4()
        bpy.context.view_layer.update()


def point_index(side, direction):
    """Curl middle/ring/pinky/thumb into a fist, straighten the index and aim it along `direction`
    with the knuckles kept level (palm facing inward)."""
    hand = pbones[f"hand_{side}"]
    D = Vector(direction).normalized()
    # 1) aim the hand: wrist -> index knuckle along D
    cur = (pbones[f"index_01_{side}"].head - hand.head).normalized()
    _rotate_bone_about(hand, hand.head.copy(), cur.rotation_difference(D).to_matrix())
    # 2) roll about D so the knuckle line is horizontal (palm facing inward, like a finger-gun)
    across = pbones[f"pinky_01_{side}"].head - pbones[f"index_01_{side}"].head
    across = (across - D * across.dot(D)).normalized()
    want = D.cross(Vector((0, 0, 1)))
    if want.length > 1e-3:
        want = want.normalized()
        if want.dot(across) < 0:
            want = -want
        axis, ang = across.rotation_difference(want).to_axis_angle()
        _rotate_bone_about(hand, hand.head.copy(), Quaternion(D, ang if axis.dot(D) >= 0 else -ang).to_matrix())
    # 3) straighten the index: every segment points along D
    for i in (1, 2, 3):
        b = pbones[f"index_0{i}_{side}"]
        _rotate_bone_about(b, b.head.copy(), (b.tail - b.head).normalized().rotation_difference(D).to_matrix())
    # 4) curl middle/ring/pinky into a fist: bend each segment about the knuckle line toward the palm
    #    (the side the thumb sits on), 80/95/70 degrees per segment
    knuckles = (pbones[f"pinky_01_{side}"].head - pbones[f"index_01_{side}"].head).normalized()
    thumb_ref = pbones[f"thumb_02_{side}"].head.copy()
    for f in ("middle", "ring", "pinky"):
        for i, deg in ((1, 80), (2, 95), (3, 70)):
            b = pbones[f"{f}_0{i}_{side}"]
            best = None
            for sgn in (1, -1):
                R = Quaternion(knuckles, math.radians(deg * sgn)).to_matrix()
                M_old = b.matrix.copy()
                _rotate_bone_about(b, b.head.copy(), R)
                d = (pbones[f"{f}_03_{side}"].tail - thumb_ref).length
                b.matrix = M_old
                bpy.context.view_layer.update()
                if best is None or d < best[0]:
                    best = (d, R)
            _rotate_bone_about(b, b.head.copy(), best[1])
    # 5) thumb tucked over the curled middle finger
    tgt = pbones[f"middle_02_{side}"].head.copy()
    for n in (f"thumb_02_{side}", f"thumb_03_{side}"):
        b = pbones[n]
        cur_dir = (b.tail - b.head).normalized()
        new_dir = (cur_dir * 0.4 + (tgt - b.head).normalized() * 0.6).normalized()
        _rotate_bone_about(b, b.head.copy(), cur_dir.rotation_difference(new_dir).to_matrix())


def make_custom_clip(name, base_pose, keys, length, planted=True):
    """keys: {frame: dict(body=[(bone, ops)], arms={side: (target_rel, pole_rel)}, point={side: dir}, pelvis=(x,y,z))}"""
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    for pb in pbones:
        pb.rotation_mode = "QUATERNION"
    for frame in sorted(keys):
        k = keys[frame]
        for pb in pbones:
            loc, quat = base_pose[pb.name]
            pb.rotation_quaternion = quat
            pb.location = loc
        bpy.context.view_layer.update()
        feet = {s: pbones[f"foot_{s}"].matrix.copy() for s in "lr"}
        if "pelvis" in k:
            pp = pbones["pelvis"]
            pp.matrix = Matrix.Translation(Vector(k["pelvis"])) @ pp.matrix
            bpy.context.view_layer.update()
        for bone, ops in k.get("body", []):
            pb = pbones[bone]
            M = pb.matrix.copy()
            h = M.to_translation()
            for ax, deg in ops:
                R = Quaternion(Vector(ax), math.radians(deg)).to_matrix().to_4x4()
                M = Matrix.Translation(h) @ R @ Matrix.Translation(-h) @ M
            pb.matrix = M
            bpy.context.view_layer.update()
        if planted and k.get("plant", True):
            plant_feet(feet)
        for bone, ops in k.get("legs", []):
            pb = pbones[bone]
            M = pb.matrix.copy()
            h = M.to_translation()
            for ax, deg in ops:
                R = Quaternion(Vector(ax), math.radians(deg)).to_matrix().to_4x4()
                M = Matrix.Translation(h) @ R @ Matrix.Translation(-h) @ M
            pb.matrix = M
            bpy.context.view_layer.update()
        for side, (tgt, pole) in k.get("arms", {}).items():
            solve_arm_ik(f"upperarm_{side}", tgt, pole)
        for side, d in k.get("point", {}).items():
            point_index(side, d)
        for pb in pbones:
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb.keyframe_insert("location", frame=frame)
    act.frame_range = (min(keys), length)
    log("authored", name, len(keys), "keys")
    return act


# character faces -Y (forward), right side is -X. Arm targets are relative to the posed pelvis head.
lean = [("spine_01", [(X, 24)]), ("spine_02", [(X, 12)]), ("spine_03", [(X, 4)]), ("neck_01", [(X, -12)]), ("Head", [(X, -20)])]
left_balance = ((0.30, -0.12, 0.02), (0.55, 0.35, -0.2))
poke = {
    0: {},
    4: {"pelvis": (0, 0.0, -0.12), "body": lean + [("spine_03", [(Z, -8)])],
        "arms": {"r": ((-0.175, -0.106, -0.157), (-0.45, 0.4, -0.15)), "l": left_balance},
        "point": {"r": (0.0, -0.45, 0.89)}},
    7: {"pelvis": (0, -0.03, -0.13), "body": lean + [("spine_03", [(Z, -4)])],
        "arms": {"r": ((0.0, -0.22, -0.02), (-0.5, 0.3, -0.25)), "l": left_balance},
        "point": {"r": (0.0, -0.72, 0.69)}},
    POKE_CONTACT: {"pelvis": (0, -0.05, -0.13), "body": lean + [("spine_03", [(Z, 2)])],
                   "arms": {"r": ((0.0, -0.30, 0.05), (-0.55, 0.2, -0.3)), "l": ((0.32, -0.05, 0.10), (0.6, 0.3, -0.2))},
                   "point": {"r": (0.0, -0.82, 0.57)}},
    11: {"pelvis": (0, -0.05, -0.11), "body": lean,
         "arms": {"r": ((0.0, -0.28, 0.08), (-0.55, 0.2, -0.3)), "l": ((0.32, -0.05, 0.12), (0.6, 0.3, -0.2))},
         "point": {"r": (0.0, -0.6, 0.8)}},
    15: {"pelvis": (0, -0.01, -0.05), "body": [("spine_01", [(X, 4)]), ("Head", [(X, -4)])],
         "arms": {"r": ((-0.12, -0.12, -0.10), (-0.45, 0.35, -0.2))}, "point": {"r": (0.0, -0.4, 0.92)}},
    22: {},
}
make_custom_clip("poke", base, poke, 22)

# Feint: same dip and wind-up, but the hand pulls back without the jab (fake attack), 14 frames
feint = {0: {}, 4: poke[4], 7: {**poke[4], "pelvis": (0, 0.0, -0.06), "arms": {"r": ((-0.20, -0.02, -0.30), (-0.45, 0.4, -0.15)), "l": left_balance}}, 14: {}}
make_custom_clip("feint", base, feint, 14)

# Surprised jump (victim reaction), 20 frames: startle, hips snap forward with an arched back and arms
# thrown up, legs tuck in the air, then a crouched landing. Game code adds the vertical launch.
arms_up = {"l": ((0.36, 0.02, 0.78), (0.6, 0.3, -0.1)), "r": ((-0.36, 0.02, 0.78), (-0.6, 0.3, -0.1))}
arch = [("pelvis", [(X, -12)]), ("spine_01", [(X, -10)]), ("spine_02", [(X, -8)]), ("Head", [(X, -14)])]
surprised = {
    0: {},
    2: {"pelvis": (0, 0.03, -0.05), "body": arch, "arms": {"l": ((0.30, 0.0, 0.55), (0.6, 0.3, -0.1)), "r": ((-0.30, 0.0, 0.55), (-0.6, 0.3, -0.1))}},
    5: {"body": arch, "arms": arms_up, "plant": False, "legs": [("thigh_l", [(X, -20)]), ("thigh_r", [(X, -8)]), ("calf_l", [(X, 35)]), ("calf_r", [(X, 20)])]},
    9: {"body": arch + [("Head", [(X, -6)])], "arms": {"l": ((0.42, -0.05, 0.70), (0.6, 0.3, -0.1)), "r": ((-0.40, 0.08, 0.82), (-0.6, 0.3, -0.1))},
        "plant": False, "legs": [("thigh_l", [(X, -55)]), ("thigh_r", [(X, -40)]), ("calf_l", [(X, 85)]), ("calf_r", [(X, 75)])]},
    13: {"body": [("spine_01", [(X, -4)])], "arms": {"l": ((0.42, -0.10, 0.45), (0.6, 0.3, -0.1)), "r": ((-0.42, -0.05, 0.50), (-0.6, 0.3, -0.1))},
         "plant": False, "legs": [("thigh_l", [(X, -18)]), ("thigh_r", [(X, -12)]), ("calf_l", [(X, 25)]), ("calf_r", [(X, 20)])]},
    16: {"pelvis": (0, 0.0, -0.10), "body": [("spine_01", [(X, 10)]), ("spine_02", [(X, 6)])],
         "arms": {"l": ((0.36, -0.12, 0.05), (0.6, 0.3, -0.2)), "r": ((-0.36, -0.12, 0.05), (-0.6, 0.3, -0.2))}},
    20: {},
}
make_custom_clip("surprised_jump", base, surprised, 20)

# Ouch hop: clutching the seat of the pants with both hands, hopping on alternate feet (loop, 24 frames)
hold = {"upperarm_l": [("ik", (0.10, 0.15, -0.06), (0.35, 0.45, 0.0))], "upperarm_r": [("ik", (-0.10, 0.15, -0.06), (-0.35, 0.45, 0.0))],
        "spine_02": [(X, -14)], "spine_03": [(X, -8)],
        "Head": [(X, -22)], "neck_01": [(X, -8)]}


def hop(frame_up_leg, z):
    d = {k: list(v) for k, v in hold.items()}
    other = "thigh_l" if frame_up_leg == "thigh_r" else "thigh_r"
    d[frame_up_leg] = [(X, -45)]
    d[frame_up_leg.replace("thigh", "calf")] = [(X, 70)]
    d[other] = [(X, 6)]
    d["pelvis"] = [("loc", (0, 0.02, z))]
    return d


ouch = {0: hop("thigh_l", 0.0), 6: hop("thigh_l", 0.09), 12: hop("thigh_r", 0.0), 18: hop("thigh_r", 0.09), 24: hop("thigh_l", 0.0)}
make_clip("ouch_hop", base, ouch, 24)

# Victory flex (loop, 40 frames): double biceps pose with a little bounce
flex_pose = {"upperarm_l": [("ik", (0.26, -0.02, 0.62), (0.6, 0.05, -0.25))], "upperarm_r": [("ik", (-0.26, -0.02, 0.62), (-0.6, 0.05, -0.25))],
             "spine_02": [(X, -6)], "Head": [(X, -10)]}
flex = {0: flex_pose, 20: {k: list(v) for k, v in flex_pose.items()} | {"pelvis": [("loc", (0, 0, -0.03))], "spine_03": [(X, -6)]}, 40: flex_pose}
make_clip("flex", base, flex, 40)

# ------------------------------------------------------------------ export
arm.animation_data.action = bpy.data.actions["idle"]
bpy.context.scene.frame_set(1)
os.makedirs(os.path.dirname(OUT), exist_ok=True)
os.makedirs(os.path.dirname(BLEND), exist_ok=True)
bpy.ops.wm.save_as_mainfile(filepath=BLEND)
bpy.ops.object.select_all(action="DESELECT")
arm.select_set(True)
proxy.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True, export_animations=True,
                          export_animation_mode="ACTIONS", export_force_sampling=True, export_skins=True,
                          export_frame_range=False, export_reset_pose_bones=True, export_def_bones=False,
                          export_optimize_animation_size=True)
log("exported", OUT, sorted(a.name for a in bpy.data.actions))
log("looping:", sorted(LOOPING))
