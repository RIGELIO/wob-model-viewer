# Copyright 2026 RIGELIO Studio. SPDX-License-Identifier: MIT
from pathlib import Path
import sys

import bpy


def export(source: Path, destination: Path) -> None:
    if Path(bpy.data.filepath).resolve() != source.resolve():
        raise RuntimeError("Blender did not open the requested scene.")
    available = {item.identifier for item in bpy.ops.export_scene.gltf.get_rna_type().properties}
    options = {
        "filepath": str(destination),
        "export_format": "GLB",
        "export_cameras": True,
        "export_lights": True,
        "export_animations": True,
        "export_influence_nb": 8,
        "export_all_vertex_colors": True,
        "export_animation_mode": "ACTIONS",
        "export_force_sampling": True,
        "use_active_scene": True,
    }
    print("WOB_BLEND_PREVIEW_EXPORT", flush=True)
    result = bpy.ops.export_scene.gltf(**{name: value for name, value in options.items() if name in available})
    if "FINISHED" not in result or not destination.is_file():
        raise RuntimeError("Blender did not produce a GLB preview.")
    destination.with_suffix(".ready").touch()


if __name__ == "__main__":
    source, destination = sys.argv[sys.argv.index("--") + 1:]
    export(Path(source), Path(destination))
