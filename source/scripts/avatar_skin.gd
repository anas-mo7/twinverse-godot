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
            if String(child.name) == "Mouth":
                child.visible = false
            if String(child.name) in ["LeftEye", "RightEye"]:
                # Replaced by sclera + pupil geometry added in dress().
                child.visible = false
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
    # Eyes: white sclera with a dark pupil in front of it, which reads as a face
    # at gameplay distance instead of two flat dots.
    for side in [-1.0, 1.0]:
        _add_box(root, "EyeWhite", Vector3(0.105 * side, 1.50, -0.215),
            Vector3(0.095, 0.075, 0.02), Color(0.96, 0.96, 0.94))
        _add_box(root, "EyePupil", Vector3(0.105 * side + 0.008, 1.50, -0.228),
            Vector3(0.045, 0.055, 0.02), Color(0.10, 0.08, 0.07))
    # Nose and a smaller mouth, so the face is not just two eyes on a slab.
    _add_box(root, "Nose", Vector3(0.0, 1.47, -0.222), Vector3(0.07, 0.075, 0.055),
        (palette["skin"] as Color).darkened(0.10))
    _add_box(root, "MouthSmall", Vector3(0.0, 1.405, -0.214), Vector3(0.105, 0.032, 0.02),
        (palette["mouth"] as Color).darkened(0.25))
    # Hair that frames the face: sides and back, so the face reads as an opening
    # in the hair rather than a flat bright square.
    for side in [-1.0, 1.0]:
        _add_box(root, "HairSide", Vector3(0.205 * side, 1.50, 0.02),
            Vector3(0.06, 0.36, 0.42), palette["hair"])
    _add_box(root, "HairBack", Vector3(0.0, 1.50, 0.21), Vector3(0.42, 0.36, 0.07),
        palette["hair"])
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


## Outfits are data: a palette per outfit, keyed by character. Adding an outfit
## is a new entry here (or a .tres loaded into it), never a change to the mesh.
const OUTFITS: Dictionary = {
    "anas": {
        "classic": {
            "skin": Color(0.86, 0.65, 0.47), "hair": Color(0.32, 0.20, 0.12),
            "eye": Color(0.06, 0.05, 0.04), "mouth": Color(0.36, 0.12, 0.10),
            "shirt": Color(0.34, 0.18, 0.52), "sleeve": Color(0.42, 0.24, 0.62),
            "pants": Color(0.13, 0.14, 0.24), "boots": Color(0.36, 0.22, 0.12),
            "shorts": Color(0.13, 0.14, 0.24),
        },
        "explorer": {
            "skin": Color(0.86, 0.65, 0.47), "hair": Color(0.28, 0.17, 0.10),
            "eye": Color(0.06, 0.05, 0.04), "mouth": Color(0.36, 0.12, 0.10),
            "shirt": Color(0.52, 0.40, 0.22), "sleeve": Color(0.60, 0.47, 0.27),
            "pants": Color(0.24, 0.30, 0.20), "boots": Color(0.28, 0.18, 0.10),
            "shorts": Color(0.24, 0.30, 0.20),
        },
        "night": {
            "skin": Color(0.84, 0.63, 0.46), "hair": Color(0.10, 0.09, 0.09),
            "eye": Color(0.06, 0.05, 0.04), "mouth": Color(0.32, 0.12, 0.12),
            "shirt": Color(0.10, 0.11, 0.14), "sleeve": Color(0.16, 0.17, 0.22),
            "pants": Color(0.09, 0.10, 0.12), "boots": Color(0.06, 0.06, 0.07),
            "shorts": Color(0.09, 0.10, 0.12),
        },
        "ice": {
            "skin": Color(0.88, 0.68, 0.52), "hair": Color(0.45, 0.33, 0.20),
            "eye": Color(0.08, 0.07, 0.06), "mouth": Color(0.38, 0.16, 0.14),
            "shirt": Color(0.30, 0.52, 0.66), "sleeve": Color(0.38, 0.62, 0.76),
            "pants": Color(0.20, 0.26, 0.34), "boots": Color(0.30, 0.30, 0.34),
            "shorts": Color(0.20, 0.26, 0.34),
        },
    },
    "malak": {
        "classic": {
            "skin": Color(0.94, 0.78, 0.66), "hair": Color(0.40, 0.26, 0.15),
            "eye": Color(0.10, 0.06, 0.04), "mouth": Color(0.52, 0.18, 0.20),
            "shirt": Color(0.62, 0.20, 0.34), "sleeve": Color(0.70, 0.26, 0.40),
            "pants": Color(0.22, 0.34, 0.52), "boots": Color(0.90, 0.42, 0.60),
            "shorts": Color(0.22, 0.34, 0.52),
        },
        "rose": {
            "skin": Color(0.94, 0.78, 0.66), "hair": Color(0.30, 0.16, 0.10),
            "eye": Color(0.10, 0.06, 0.04), "mouth": Color(0.58, 0.20, 0.22),
            "shirt": Color(0.74, 0.30, 0.36), "sleeve": Color(0.82, 0.38, 0.44),
            "pants": Color(0.30, 0.26, 0.34), "boots": Color(0.86, 0.52, 0.44),
            "shorts": Color(0.30, 0.26, 0.34),
        },
        "sky": {
            "skin": Color(0.94, 0.78, 0.66), "hair": Color(0.34, 0.22, 0.14),
            "eye": Color(0.10, 0.06, 0.04), "mouth": Color(0.50, 0.20, 0.22),
            "shirt": Color(0.36, 0.58, 0.78), "sleeve": Color(0.44, 0.66, 0.86),
            "pants": Color(0.24, 0.30, 0.44), "boots": Color(0.80, 0.86, 0.94),
            "shorts": Color(0.24, 0.30, 0.44),
        },
        "forest": {
            "skin": Color(0.93, 0.77, 0.65), "hair": Color(0.26, 0.18, 0.12),
            "eye": Color(0.10, 0.06, 0.04), "mouth": Color(0.50, 0.18, 0.20),
            "shirt": Color(0.26, 0.44, 0.30), "sleeve": Color(0.32, 0.52, 0.36),
            "pants": Color(0.20, 0.24, 0.20), "boots": Color(0.44, 0.34, 0.22),
            "shorts": Color(0.20, 0.24, 0.20),
        },
    },
}


static func outfit_ids(character_id: String) -> Array:
    var table: Dictionary = OUTFITS.get(character_id, {})
    return table.keys()


static func outfit_palette(character_id: String, outfit_id: String) -> Dictionary:
    var table: Dictionary = OUTFITS.get(character_id, {})
    if table.has(outfit_id):
        return table[outfit_id] as Dictionary
    return PALETTES[DEFAULT_PALETTE] as Dictionary


## Recolour a live character into an outfit. Safe to call repeatedly: it swaps
## the material overrides in place rather than rebuilding any geometry.
static func apply_outfit(root: Node, character_id: String, outfit_id: String) -> void:
    _apply_recursive(root, outfit_palette(character_id, outfit_id))
