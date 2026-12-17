class_name AvatarSkin
extends RefCounted

## Per-character skin palettes for the boxy player avatar.
##
## The avatar in scenes/character.tscn is built from coloured boxes, so a "skin"
## is a set of colours, one per body part. Applying a palette duplicates the
## material of every mesh instance and assigns it as a material_override, so two
## avatars in the same scene can wear different colours even though the scene's
## meshes are shared resources.

## Which palette slot each mesh in character.tscn takes its colour from.
const PART_OF_NODE: Dictionary = {
    "Head": "skin",
    "LeftHand": "skin",
    "RightHand": "skin",
    "Hair": "hair",
    "LeftEyebrow": "hair",
    "RightEyebrow": "hair",
    "LeftEye": "eye",
    "RightEye": "eye",
    "Mouth": "mouth",
    "Torso": "shirt",
    "LeftUpperArm": "sleeve",
    "RightUpperArm": "sleeve",
    "LeftLeg": "pants",
    "RightLeg": "pants",
    "LeftFoot": "boots",
    "RightFoot": "boots",
}

const PALETTES: Dictionary = {
    "anas": {
        "skin": Color(0.86, 0.65, 0.47),
        "hair": Color(0.32, 0.20, 0.12),
        "eye": Color(0.06, 0.05, 0.04),
        "mouth": Color(0.36, 0.12, 0.10),
        "shirt": Color(0.34, 0.18, 0.52),
        "sleeve": Color(0.42, 0.24, 0.62),
        "pants": Color(0.13, 0.14, 0.24),
        "boots": Color(0.36, 0.22, 0.12),
        "shorts": Color(0.13, 0.14, 0.24),
    },
    "malak": {
        "skin": Color(0.94, 0.78, 0.66),
        "hair": Color(0.40, 0.26, 0.15),
        "eye": Color(0.10, 0.06, 0.04),
        "mouth": Color(0.52, 0.18, 0.20),
        "shirt": Color(0.62, 0.20, 0.34),
        "sleeve": Color(0.70, 0.26, 0.40),
        "pants": Color(0.22, 0.25, 0.36),
        "boots": Color(0.90, 0.42, 0.60),
        "shorts": Color(0.22, 0.34, 0.52),
    },
}

const DEFAULT_PALETTE: String = "anas"


static func palette_ids() -> Array:
    return PALETTES.keys()


static func apply(root: Node, palette_id: String) -> void:
    var id: String = palette_id if PALETTES.has(palette_id) else DEFAULT_PALETTE
    _apply_recursive(root, PALETTES[id])


static func _apply_recursive(node: Node, palette: Dictionary) -> void:
    for child in node.get_children():
        if child is MeshInstance3D:
            var part: String = String(PART_OF_NODE.get(String(child.name), ""))
            if part != "" and palette.has(part):
                _recolor(child, palette[part])
            if String(child.name) in ["LeftEye", "RightEye"]:
                # A slightly larger eye reads as a face at gameplay distance.
                child.scale = Vector3(1.7, 1.5, 1.0)
        _apply_recursive(child, palette)


static func _recolor(mesh_instance: MeshInstance3D, color: Color) -> void:
    var mesh: Mesh = mesh_instance.mesh
    var base: Material = null
    if mesh != null and mesh.get_surface_count() > 0:
        base = mesh.surface_get_material(0)
    var material: StandardMaterial3D
    if base is StandardMaterial3D:
        material = base.duplicate()
    else:
        material = StandardMaterial3D.new()
        material.roughness = 0.9
    material.albedo_color = color
    mesh_instance.material_override = material


## Extra clothing geometry layered on top of the shared avatar: a hood at the
## back of the neck, longer hair for Malak, bare lower legs with denim shorts,
## and a shoulder bag. These are a few dozen triangles of extra boxes, which is
## free next to terrain cost, and they give each character its own silhouette.
static func dress(root: Node, palette_id: String) -> void:
    var id: String = palette_id if PALETTES.has(palette_id) else DEFAULT_PALETTE
    var palette: Dictionary = PALETTES[id]
    _add_box(root, "Hood", Vector3(0.0, 1.30, 0.17), Vector3(0.36, 0.24, 0.16),
        (palette["shirt"] as Color).darkened(0.12))
    # Hair fringe across the top of the face.
    _add_box(root, "Fringe", Vector3(0.0, 1.63, -0.205), Vector3(0.40, 0.10, 0.05),
        palette["hair"])
    if id == "malak":
        _add_box(root, "LongHair", Vector3(0.0, 1.36, 0.21), Vector3(0.40, 0.52, 0.12),
            palette["hair"])
        for side in [-1.0, 1.0]:
            _add_box(root, "BareLeg", Vector3(0.11 * side, 0.28, 0.0),
                Vector3(0.175, 0.34, 0.175), palette["skin"])
        _add_box(root, "Bag", Vector3(0.29, 0.96, 0.02), Vector3(0.13, 0.20, 0.22),
            Color(0.30, 0.22, 0.34))
        _add_box(root, "BagStrap", Vector3(0.10, 1.16, 0.02), Vector3(0.05, 0.34, 0.20),
            Color(0.30, 0.22, 0.34))


static func _add_box(root: Node, box_name: String, pos: Vector3, size: Vector3,
        color: Color) -> void:
    var mesh_instance := MeshInstance3D.new()
    mesh_instance.name = box_name
    var box := BoxMesh.new()
    box.size = size
    var material := StandardMaterial3D.new()
    material.albedo_color = color
    material.roughness = 0.9
    box.material = material
    mesh_instance.mesh = box
    mesh_instance.position = pos
    root.add_child(mesh_instance)
