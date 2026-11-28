# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
import sys
from pathlib import Path
import bpy

output = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
scene = bpy.context.scene
if scene.camera is None:
    raise RuntimeError("The Blender scene has no active camera.")
if scene.use_nodes and scene.node_tree:
    for node in scene.node_tree.nodes:
        if node.type == "OUTPUT_FILE":
            node.mute = True
scene.render.image_settings.file_format = "PNG"
scene.render.filepath = str(output)
scene.render.use_file_extension = False
bpy.ops.render.render(write_still=True)
if not output.is_file():
    raise RuntimeError("Blender did not produce a render.")
