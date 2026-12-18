"""Re-encode the menu/match music to Ogg Vorbis at a web-friendly bitrate using Blender's
built-in FFmpeg mixdown (no extra tools needed).

    blender -b --factory-startup --python encode_music.py -- <src_dir> <dst_dir> [kbps]

Every *.mp3 in src_dir becomes <name>.ogg in dst_dir (stereo, 44.1 kHz).
"""
import os
import sys

import bpy

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
src_dir, dst_dir = argv[0], argv[1]
kbps = int(argv[2]) if len(argv) > 2 else 112
os.makedirs(dst_dir, exist_ok=True)

scene = bpy.context.scene
scene.render.fps = 30
scene.render.fps_base = 1.0
if scene.sequence_editor is None:
    scene.sequence_editor_create()
se = scene.sequence_editor
strips = se.strips if hasattr(se, "strips") else se.sequences

for name in sorted(os.listdir(src_dir)):
    if not name.lower().endswith(".mp3"):
        continue
    for s in list(strips):
        strips.remove(s)
    src = os.path.join(src_dir, name)
    strip = strips.new_sound(name="m", filepath=src, channel=1, frame_start=1)
    scene.frame_start = 1
    scene.frame_end = strip.frame_final_end - 1
    dst = os.path.join(dst_dir, os.path.splitext(name)[0] + ".ogg")
    bpy.ops.sound.mixdown(filepath=dst, check_existing=False, container="OGG", codec="VORBIS",
                          format="S16", bitrate=kbps, mixrate=44100, split_channels=False)
    secs = (scene.frame_end - scene.frame_start + 1) / scene.render.fps
    print("ENCODED %s -> %s  %.1fs  %.2f MB" % (name, dst, secs, os.path.getsize(dst) / 1048576.0))
print("ENCODE_DONE")
