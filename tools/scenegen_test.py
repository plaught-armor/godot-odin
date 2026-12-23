#!/usr/bin/env python3
"""Checks tools/odin_scenegen.py on scenes as the 4.9 editor writes them.

    tools/scenegen_test.py SCRATCH_DIR

It writes small projects into SCRATCH_DIR and compares the constants made from each, or the
refusal, with what the scene says. With `odin` on the PATH it also compiles what was made.
"""
import pathlib
import re
import shutil
import subprocess
import sys

TOOLS = pathlib.Path(__file__).resolve().parent

HEAD = '[gd_scene format=3 uid="uid://b1"]\n'
PLAIN = HEAD + '[node name="Root" type="Node2D" unique_id=1]\n'
BASE = HEAD + """
[node name="Base" type="Node2D" unique_id=1]

[node name="Arm" type="Node2D" parent="." unique_id=2]
unique_name_in_owner = true

[node name="Hand" type="Sprite2D" parent="Arm" unique_id=3]
"""


def ext(path, uid="1_a"):
    return f'[ext_resource type="PackedScene" uid="uid://c1" path="res://{path}" id="{uid}"]\n'


def model(root_type):
    return f'[remap]\n\nimporter="scene"\ntype="PackedScene"\n\n[params]\n\nnodes/root_type="{root_type}"\nnodes/root_name=""\n'


# name -> (files of the project, constants as (name, class, path), or the text of the refusal)
CASES = {
    "attributes": (
        {"main.tscn": HEAD + r"""
[node name="Root" type="Node2D" unique_id=1 node_paths=PackedStringArray("target", "a b]")]
target = NodePath("It\'s")

[node name="It\'s" type="Node2D" parent="." parent_id_path=PackedInt32Array(1, 2) index="0" unique_id=2 groups=["a", "b]"]]
metadata/some-key = "a \"quoted]\" text
[node name=\"not a node\"]"
"metadata/odd key" = {
"a": [1, 2]
}

[node name="Tab\there\\" type="Sprite2D" parent="It\'s" owner="." owner_uid_path=PackedInt32Array(1)]

[connection signal="ready" from="It\'s" to="." method="_on" flags=3 from_uid_path=PackedInt32Array(2) binds= [{
"k": "v]"
}, SubResource("x")]]
[editable path="It\'s"]
"""},
        [("main_root", "Node2D", "."), ("main_it_s", "Node2D", "It's"), ("main_it_s_tab_here", "Sprite2D", "It's/Tab\\there\\\\")],
    ),
    "inherited unique name": (
        {
            "base.tscn": BASE,
            "off.tscn": HEAD + ext("base.tscn") + """
[node name="Off" unique_id=1 instance=ExtResource("1_a")]

[node name="Arm" parent="." index="0"]
unique_name_in_owner = false
""",
            "same.tscn": HEAD + ext("base.tscn") + """
[node name="Same" unique_id=1 instance=ExtResource("1_a")]

[node name="Arm" parent="." index="0"]
position = Vector2(1, 2)
""",
        },
        [
            ("base_root", "Node2D", "."), ("base_arm", "Node2D", "%Arm"), ("base_arm_hand", "Sprite2D", "%Arm/Hand"),
            ("off_root", "Node2D", "."), ("off_arm", "Node2D", "Arm"), ("off_arm_hand", "Sprite2D", "Arm/Hand"),
            ("same_root", "Node2D", "."), ("same_arm", "Node2D", "%Arm"), ("same_arm_hand", "Sprite2D", "%Arm/Hand"),
        ],
    ),
    "imported models": (
        {
            "crate.glb": b"glTF\xff\xfe\x00", "crate.glb.import": model(""),
            "car.gltf": "{}", "car.gltf.import": model("VehicleBody3D"),
            "npc.fbx": b"\xff", "npc.fbx.import": model("ScriptedNpc"),
            "street.tscn": HEAD + ext("crate.glb") + ext("car.gltf", "2_b") + ext("npc.fbx", "3_c") + """
[node name="Street" type="Node3D" unique_id=1]

[node name="Crate" parent="." unique_id=2 instance=ExtResource("1_a")]

[node name="Mesh" parent="Crate" index="0" parent_id_path=PackedInt32Array(2)]
visible = false

[node name="Lamp" type="OmniLight3D" parent="Crate/Mesh" index="0"]

[node name="Car" parent="." unique_id=3 instance=ExtResource("2_b")]

[node name="Npc" parent="." unique_id=4 instance=ExtResource("3_c")]

[editable path="Crate"]
""",
            "crate_plus.tscn": HEAD + ext("crate.glb") + """
[node name="CratePlus" unique_id=1 instance=ExtResource("1_a")]

[node name="Mesh" parent="." index="0"]
visible = false

[node name="Deep" parent="Skeleton/Bone" index="0"]
visible = false

[node name="Label" type="Label3D" parent="." index="1"]
""",
        },
        [
            ("crate_plus_root", "Node3D", "."), ("crate_plus_label", "Label3D", "Label"),
            ("street_root", "Node3D", "."), ("street_crate", "Node3D", "Crate"), ("street_car", "VehicleBody3D", "Car"), ("street_npc", "Node", "Npc"),
        ],
    ),
    "folders Godot skips": (
        {
            "main.tscn": PLAIN, ".wt/copy/main.tscn": PLAIN, "art/.gdignore": "", "art/deep/main.tscn": PLAIN,
            "other/project.godot": "", "other/main.tscn": PLAIN, "addons/x/main.tscn": PLAIN, "game/addons/more.tscn": PLAIN,
        },
        [("more_root", "Node2D", "."), ("main_root", "Node2D", ".")],
    ),
    "names": (
        {
            "level_windows.tscn": PLAIN, "menu_js.tscn": PLAIN, "arm64.tscn": PLAIN,
            "town.tscn": PLAIN + '[node name="Ünï" type="Node" parent="."]\n[node name="プレイヤー2" type="Node" parent="."]\n',
        },
        [
            ("arm64_root", "Node2D", "."), ("level_windows_root", "Node2D", "."), ("menu_js_root", "Node2D", "."),
            ("town_root", "Node2D", "."), ("town_ünï", "Node", "Ünï"), ("town_プレイヤー2", "Node", "プレイヤー2"),
        ],
    ),
    "a binary scene": ({"b.scn": b"RSRC\xff", "main.tscn": HEAD + ext("b.scn") + '[node name="R" instance=ExtResource("1_a")]\n'}, "save it as .tscn"),
    "a model never imported": ({"b.glb": b"\xff", "main.tscn": HEAD + ext("b.glb") + '[node name="R" instance=ExtResource("1_a")]\n'}, "not imported"),
    "a placeholder": ({"main.tscn": PLAIN + '[node name="P" parent="." instance_placeholder="res://main.tscn"]\n'}, "placeholders are not supported"),
    "an unknown escape": ({"main.tscn": HEAD + '[node name="a\\q" type="Node"]\n'}, "escape \\q"),
    "an open section": ({"main.tscn": HEAD + '[node name="a" type="Node"\n'}, "without its closing bracket"),
    "an open value": ({"main.tscn": PLAIN + "x = [1,\n"}, "unbalanced brackets"),
}

ROW = re.compile(r'^(\S+) +:: godot\.Scene_Path\(godot\.(\w+), "[^"]*", "(.*)"\)\{\}$', re.M)


def run(name, files, want, folder):
    """What is wrong with the case, or None."""
    shutil.rmtree(folder, ignore_errors=True)
    out = folder / "pkg" / "src"
    out.mkdir(parents=True)
    for path, content in ({"project.godot": ""} | files).items():
        f = folder / "game" / path
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(content if isinstance(content, bytes) else content.encode())
    tool = subprocess.run(
        [sys.executable, TOOLS / "odin_scenegen.py", "--package", "src", "--classes", out, folder / "game", out],
        capture_output=True, text=True,
    )
    if isinstance(want, str):
        if tool.returncode != 1 or want not in tool.stderr or "Traceback" in tool.stderr:
            return f"wanted the refusal {want!r}, got exit {tool.returncode}: {tool.stderr.strip()[-300:]}"
        return None
    if tool.returncode != 0:
        return tool.stderr.strip()[-300:]
    made = sorted(out.glob("*.odin"))
    got = [row for f in made for row in ROW.findall(f.read_text(encoding="utf-8"))]
    if sorted(got) != sorted(want):
        return f"made {sorted(got)}\n  want {sorted(want)}"
    if not shutil.which("odin"):
        return None
    # Every constant is there on this system, whatever its scene is called.
    uses = "\n".join(f"\t_ = {row[0]}" for row in got)
    (out / "use.odin").write_text(f"package src\n\nuse :: proc() {{\n{uses}\n}}\n", encoding="utf-8")
    check = subprocess.run(["odin", "check", out, "-no-entry-point"], capture_output=True, text=True)
    return check.stderr.strip()[:400] if check.returncode != 0 else None


def main():
    scratch = pathlib.Path(sys.argv[1]).resolve()
    failed = 0
    for name, (files, want) in CASES.items():
        wrong = run(name, files, want, scratch / name.replace(" ", "_"))
        if wrong:
            failed += 1
            print(f"scene cases: FAIL {name}: {wrong}")
    if failed == 0:
        print(f"scene cases: PASS ({len(CASES)})")
    sys.exit(failed != 0)


if __name__ == "__main__":
    main()
