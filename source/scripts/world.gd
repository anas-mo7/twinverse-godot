class_name World
extends Node3D

## Infinite, chunk-streamed voxel world.
##
## Terrain is a pure deterministic function of (x, y, z) and world_seed. Broad
## noise regions form plains and stepped plateaus, masked ridged noise forms tall
## mountain chains, and 3D noise carves caves below the surface. The world is
## split into CHUNK_SIZE x CHUNK_SIZE column chunks that stream around the player.
## Player edits are kept separately and re-applied when a chunk regenerates.
##
## Performance:
## - The expensive part of chunk generation (noise sampling for terrain and
##   trees) runs on WorkerThreadPool threads. It is a pure function of the
##   chunk coordinate, so workers touch no shared state; the main thread only
##   merges the finished block data and updates visuals/colliders, inside a
##   per-frame time budget, so streaming never blocks a frame for long.
## - Each loaded chunk owns one greedy ArrayMesh containing only visible faces.
##   This gives Godot chunk-level frustum culling and merges adjacent coplanar
##   faces of the same material into large quads.
## - Nearby chunks each own one concave collision shape generated from that same
##   mesh. Block edits immediately rebuild their chunk (and a border neighbor
##   when needed), so rendering and collision remain in sync.

const CHUNK_SIZE: int = 16
## Chunks (chebyshev radius) kept loaded around the player. 3 = 48 m, which is
## the budget-phone profile; a desktop can raise it at runtime.
var render_distance: int = 3
const RENDER_DISTANCE_MIN: int = 2
const RENDER_DISTANCE_MAX: int = 6
const UNLOAD_DISTANCE: int = 4  # one-chunk hysteresis beyond the render radius
const INITIAL_SYNC_RADIUS: int = 1  # 3x3 generated synchronously (ground under spawn)
const INITIAL_STREAM_RADIUS: int = 3  # match the normal 7x7 render window
const COLLISION_DISTANCE: int = 2  # small window around the player; keeps physics cheap
const GEN_BUDGET_USEC: int = 3500  # per-frame time budget for chunk work
# Leave CPU capacity for rendering, physics, and the main thread. Dispatching the
# entire 11x11 startup window at once saturates every worker for several seconds.
const MAX_CONCURRENT_GEN_TASKS: int = 2

const SURFACE_DEPTH: int = 24  # enough underground volume for explorable caves
const DEFAULT_SEED: int = 1337
const RUNTIME_SEED_SETTING: String = "game/runtime_world_seed"
const SEA_LEVEL: int = 0  # surface at-or-below this is sand (beaches)
const SNOW_LINE: int = 18  # above this, mountain tops turn to bare stone
const STORY_MESSAGE_RANGE: float = 18.0
const COURT_HALF: int = 7
const APPROACH_Z: int = -10   # the path runs this far back, so the view can stand there
const SIGN_X: int = 8   # signpost off the side of the path
const SIGN_Z: int = 5
const LANDMARK_X: int = 6
const LANDMARK_Z: int = 6
const SPAWN_CLEAR_RADIUS: int = 6  # no trees this close to spawn
const CAVE_MIN_DEPTH: int = 4  # preserve a solid roof and safe spawn surface
const CAVE_BOTTOM_MARGIN: int = 2  # never open the generated world's underside

# A midpoint of 0.567 (down from 0.60) expands plateau regions by roughly 25%
# across representative seeds while preserving rolling plains and mountains.
const PLATEAU_MASK_LOW: float = 0.447
const PLATEAU_MASK_HIGH: float = 0.687
const PLATEAU_BLEND_STRENGTH: float = 0.95

# Biome ids (derived from temperature/moisture noise per column).
const BIOME_PLAINS: int = 0
const BIOME_FOREST: int = 1
const BIOME_DESERT: int = 2
const BIOME_MOUNTAINS: int = 3

# Trees use a jittered grid: one candidate spot per TREE_CELL x TREE_CELL cell,
# accepted with a per-biome percent chance. Pure function of position, so
# chunks can generate in any order and always agree.
const TREE_CELL: int = 4
const TREE_CELL_CHANCE: Dictionary = {
    BIOME_PLAINS: 14,
    BIOME_FOREST: 80,
    BIOME_DESERT: 0,
    BIOME_MOUNTAINS: 22,
}

## Multiplied into each block texture so the world shares one muted palette.
const BLOCK_TINT: Dictionary = {
    "dirt": Color(0.86, 0.78, 0.70),
    "grass": Color(0.48, 0.60, 0.40),
    "cobble": Color(0.84, 0.84, 0.86),
    "wood": Color(0.86, 0.76, 0.64),
    "leaves": Color(0.40, 0.55, 0.37),
    "sand": Color(0.92, 0.87, 0.74),
}

const TYPE_DIRT: String = "dirt"
const TYPE_GRASS: String = "grass"
const TYPE_COBBLE: String = "cobble"
const TYPE_WOOD: String = "wood"
const TYPE_LEAVES: String = "leaves"
const TYPE_SAND: String = "sand"

const ALL_BODY_TYPES: Array = [
    TYPE_DIRT, TYPE_GRASS, TYPE_COBBLE, TYPE_WOOD, TYPE_LEAVES, TYPE_SAND,
]
const CHUNK_NEIGHBOR_DIRS: Array[Vector2i] = [
    Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN,
]

@export var world_seed: int = DEFAULT_SEED
@export var dirt_texture: Texture2D
@export var grass_top_texture: Texture2D
@export var cobble_texture: Texture2D
@export var wood_texture: Texture2D
@export var leaves_texture: Texture2D
@export var sand_texture: Texture2D

var _collision_body: StaticBody3D
var _materials: Dictionary = {}  # render key → StandardMaterial3D
var _chunk_meshes: Dictionary = {}  # Vector2i → MeshInstance3D
var _chunk_collision_shapes: Dictionary = {}  # Vector2i → CollisionShape3D

# World data. _block_types holds every loaded block (visible or buried).
var _block_types: Dictionary = {}  # Vector3i → String

# Chunk streaming state.
var _chunk_blocks: Dictionary = {}  # Vector2i → Dictionary(Vector3i → true)
var _loaded: Dictionary = {}  # Vector2i → true (fully generated)
var _queued: Dictionary = {}  # Vector2i → true (job in queue)
var _job_queue: Array = []  # Array[Dictionary] streaming jobs (FIFO)
var _edits: Dictionary = {}  # Vector3i → String; "" means block removed
var _column_cache: Dictionary = {}  # Vector2i → Array [height, biome]

# Threaded generation. Workers compute pure chunk data and drop it into
# _gen_results under _gen_mutex; the main thread picks results up in _job_step.
var _gen_mutex: Mutex = Mutex.new()
var _gen_tasks: Dictionary = {}  # Vector2i → int (WorkerThreadPool task id)
var _gen_results: Dictionary = {}  # Vector2i → {"blocks": ..., "columns": ...}
var _mesh_mutex: Mutex = Mutex.new()
var _mesh_tasks: Dictionary = {}  # Vector2i → int (WorkerThreadPool task id)
var _mesh_results: Dictionary = {}  # Vector2i → greedy surface data

# _job_step outcomes.
const STEP_PROGRESS: int = 0  # did some work, call again
const STEP_DONE: int = 1  # job finished, remove from queue
const STEP_BLOCKED: int = 2  # waiting on a worker thread, skip for now

# Absolute usec deadline for the current _run_jobs pass. Batch loops check it
# so a step can stop mid-batch instead of overshooting the frame budget.
# Sync generation paths leave it at "infinity".
var _job_deadline_usec: int = 9223372036854775807

var _player: Node3D
var _last_player_chunk: Vector2i = Vector2i(1000000, 1000000)
var _collision_center: Vector2i = Vector2i.ZERO  # chunk the collider window follows
var _collided: Dictionary = {}  # Vector2i → true (chunks whose exposed blocks have colliders)
var _spawn_height: int = 0
var _story_message: Label3D = null

# Noise layers (built once in _ready).
var _n_continental: FastNoiseLite
var _n_erosion: FastNoiseLite
var _n_hills: FastNoiseLite
var _n_plateau: FastNoiseLite
var _n_plateau_mask: FastNoiseLite
var _n_ridges: FastNoiseLite
var _n_mountain_mask: FastNoiseLite
var _n_detail: FastNoiseLite
var _n_temperature: FastNoiseLite
var _n_moisture: FastNoiseLite
var _n_cave_tunnels: FastNoiseLite
var _n_cave_warp: FastNoiseLite
var _n_cave_chambers: FastNoiseLite


func _ready() -> void:
    add_to_group("voxel_world")
    var net: Node = get_node_or_null("/root/Net")
    if net != null:
        net.connect("edit_received", _on_net_edit)
    var profile: Node = get_node_or_null("/root/PerfProfile")
    if profile != null:
        render_distance = clampi(int(profile.get("render_distance")), RENDER_DISTANCE_MIN, RENDER_DISTANCE_MAX)
    add_to_group("world")
    if ProjectSettings.has_setting(RUNTIME_SEED_SETTING):
        world_seed = int(ProjectSettings.get_setting(RUNTIME_SEED_SETTING, DEFAULT_SEED))
    _build_noises()
    _build_resources()
    print("Generating deterministic world with seed %d" % world_seed)
    _spawn_height = _column_info(0, 0)[0]
    _place_story_markers()
    # Generate a small core synchronously so the player has ground to stand on
    # from frame one, then queue a much larger initial area that streams in
    # over the next seconds without hurting the frame rate.
    for cx in range(-INITIAL_SYNC_RADIUS, INITIAL_SYNC_RADIUS + 1):
        for cz in range(-INITIAL_SYNC_RADIUS, INITIAL_SYNC_RADIUS + 1):
            _generate_chunk_sync(Vector2i(cx, cz))
    _queue_initial_area()


func _on_net_edit(pos: Vector3i, block_type: String) -> void:
    # A block change from the other player: apply it exactly as a local edit, so
    # the mesh and the collision shape both update.
    if block_type.is_empty():
        remove_block(pos)
    else:
        add_block(pos, block_type)


func set_render_distance(chunks: int) -> void:
    var clamped: int = clampi(chunks, RENDER_DISTANCE_MIN, RENDER_DISTANCE_MAX)
    if clamped == render_distance:
        return
    render_distance = clamped
    _refresh_desired_chunks(_last_player_chunk)


func _exit_tree() -> void:
    # Every WorkerThreadPool task must be waited on before we go away.
    _flush_gen_tasks()
    _flush_mesh_tasks()


## Queues the rest of the starting world (out to INITIAL_STREAM_RADIUS),
## nearest chunks first, to be generated by the per-frame job budget.
func _queue_initial_area() -> void:
    var wanted: Array = []
    for cx in range(-INITIAL_STREAM_RADIUS, INITIAL_STREAM_RADIUS + 1):
        for cz in range(-INITIAL_STREAM_RADIUS, INITIAL_STREAM_RADIUS + 1):
            var c: Vector2i = Vector2i(cx, cz)
            if not _loaded.has(c) and not _queued.has(c):
                wanted.append(c)
    wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        return _chebyshev(a, Vector2i.ZERO) < _chebyshev(b, Vector2i.ZERO))
    for c in wanted:
        _queued[c] = true
        _job_queue.append(_make_gen_job(c))


func _process(_delta: float) -> void:
    if _story_message != null and is_instance_valid(_story_message):
        # The message is for her to find, not to read from across the map.
        if _player == null or not is_instance_valid(_player):
            _story_message.visible = false
        else:
            _story_message.visible = _player.global_position.distance_to(
                _story_message.global_position) < STORY_MESSAGE_RANGE
    if _player == null or not is_instance_valid(_player):
        _player = get_tree().get_first_node_in_group("player") as Node3D
        if _player == null:
            return
    var pc: Vector2i = _chunk_of_xz(
        int(floor(_player.global_position.x)),
        int(floor(_player.global_position.z))
    )
    if pc != _last_player_chunk:
        _last_player_chunk = pc
        _refresh_collision_window(pc)
        _refresh_desired_chunks(pc)
    # Safety net: never let the player stand in an ungenerated chunk
    # (teleports / extreme speed). Rare, so a one-off hitch is fine.
    if not _loaded.has(pc):
        _generate_chunk_sync(pc)
    _run_jobs(GEN_BUDGET_USEC)


# ------------------------- chunk streaming -------------------------

func _chunk_of_xz(x: int, z: int) -> Vector2i:
    return Vector2i(x >> 4, z >> 4)  # floor division by CHUNK_SIZE (16)


func _chunk_of(pos: Vector3i) -> Vector2i:
    return Vector2i(pos.x >> 4, pos.z >> 4)


func _refresh_desired_chunks(pc: Vector2i) -> void:
    # Queue missing chunks within render_distance, nearest first.
    var wanted: Array = []
    for dx in range(-render_distance, render_distance + 1):
        for dz in range(-render_distance, render_distance + 1):
            var c: Vector2i = pc + Vector2i(dx, dz)
            if not _loaded.has(c) and not _queued.has(c):
                wanted.append(c)
    wanted.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
        return _chebyshev(a, pc) < _chebyshev(b, pc))
    for c in wanted:
        _queued[c] = true
        # Chunks the player is about to stand in get high-priority workers.
        _job_queue.append(_make_gen_job(c, _chebyshev(c, pc) <= 1))
    # Queue unloads for chunks that drifted too far.
    for c_variant in _loaded.keys():
        var c: Vector2i = c_variant
        if _chebyshev(c, pc) > UNLOAD_DISTANCE and not _queued.has(c):
            _queued[c] = true
            _job_queue.append({"kind": "unload", "coord": c, "phase": 0, "idx": 0, "list": []})
    # Re-order the whole queue: collider window first, then generation
    # nearest-to-player first, unloads last. Without this, chunks in the
    # flight path sit behind stale jobs and the player outruns streaming,
    # hitting the expensive synchronous fallback.
    _job_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
        return _job_priority(a, pc) < _job_priority(b, pc))


func _job_priority(job: Dictionary, pc: Vector2i) -> int:
    match String(job["kind"]):
        "collide_on", "collide_off":
            return -1000
        "gen":
            return _chebyshev(job["coord"], pc)
        _:
            return 1000  # unloads can always wait


func _chebyshev(a: Vector2i, b: Vector2i) -> int:
    return maxi(absi(a.x - b.x), absi(a.y - b.y))


## Colliders only exist in a small window of chunks around the player.
## When the window moves, chunks entering/leaving it get high-priority jobs
## that add/remove colliders for their exposed blocks in budgeted batches.
func _refresh_collision_window(pc: Vector2i) -> void:
    _collision_center = pc
    var priority_jobs: Array = []
    for c_variant in _loaded.keys():
        var c: Vector2i = c_variant
        var want: bool = _chebyshev(c, pc) <= COLLISION_DISTANCE
        if want and not _collided.has(c):
            _collided[c] = true
            priority_jobs.append({"kind": "collide_on", "coord": c, "phase": 0, "idx": 0, "list": []})
        elif not want and _collided.has(c):
            _collided.erase(c)
            priority_jobs.append({"kind": "collide_off", "coord": c, "phase": 0, "idx": 0, "list": []})
     # Front of the queue: the player may be walking toward these blocks.
    for i in range(priority_jobs.size() - 1, -1, -1):
        _job_queue.push_front(priority_jobs[i])


func _collide_step(job: Dictionary, enable: bool) -> bool:
    # Collision-window changes can leave the opposite job queued behind the new
    # one. Drop stale work before it undoes the current desired state.
    var coord: Vector2i = job["coord"]
    if enable != _collided.has(coord):
        return true
    if enable:
        _rebuild_chunk_collision(coord)
    else:
        _remove_chunk_collision(coord)
    return true


func _make_gen_job(
    coord: Vector2i, high_priority: bool = false, synchronous: bool = false
) -> Dictionary:
    return {
        "kind": "gen",
        "coord": coord,
        "phase": 0,
        "idx": 0,
        "list": [],
        "high_priority": high_priority,
        "synchronous": synchronous,
    }


## Kicks off pure chunk computation while preserving capacity for frame work.
func _dispatch_gen(coord: Vector2i, high_priority: bool = false) -> bool:
    if _gen_tasks.has(coord):
        return true
    if _gen_tasks.size() >= MAX_CONCURRENT_GEN_TASKS:
        return false
    _gen_tasks[coord] = WorkerThreadPool.add_task(
        _thread_generate.bind(coord), high_priority, "chunk gen")
    return true


## Worker-thread entry point. Only reads noise objects and constants.
func _thread_generate(coord: Vector2i) -> void:
    var result: Dictionary = _compute_chunk(coord)
    _gen_mutex.lock()
    _gen_results[coord] = result
    _gen_mutex.unlock()


## Removes and returns the worker result for coord ({} if none).
func _take_gen_result(coord: Vector2i) -> Dictionary:
    _gen_mutex.lock()
    var result: Dictionary = _gen_results.get(coord, {})
    _gen_results.erase(coord)
    _gen_mutex.unlock()
    return result


## Retires the worker task for coord: STEP_BLOCKED while it is still running,
## STEP_DONE once it has been waited upon (and its result discarded if asked).
func _retire_gen_task(coord: Vector2i, discard_result: bool) -> int:
    var task_id: int = _gen_tasks.get(coord, -1)
    if task_id != -1:
        if not WorkerThreadPool.is_task_completed(task_id):
            return STEP_BLOCKED
        WorkerThreadPool.wait_for_task_completion(task_id)
        _gen_tasks.erase(coord)
    if discard_result:
        _take_gen_result(coord)
    return STEP_DONE


## Blocks until every outstanding worker task finished, then drops all results.
func _flush_gen_tasks() -> void:
    for coord_variant in _gen_tasks.keys():
        WorkerThreadPool.wait_for_task_completion(_gen_tasks[coord_variant])
    _gen_tasks.clear()
    _gen_mutex.lock()
    _gen_results.clear()
    _gen_mutex.unlock()


func _dispatch_mesh(coord: Vector2i) -> void:
    if _mesh_tasks.has(coord):
        return
    var input: Dictionary = _capture_mesh_input(coord)
    _mesh_tasks[coord] = WorkerThreadPool.add_task(
        _thread_build_mesh.bind(coord, input), false, "chunk mesh")


func _capture_mesh_input(coord: Vector2i) -> Dictionary:
    var source_owned: Dictionary = _chunk_blocks.get(coord, {})
    var owned: Dictionary = {}
    var blocks: Dictionary = {}
    var min_y: int = 2147483647
    var max_y: int = -2147483648
    for pos_variant: Variant in source_owned.keys():
        var pos: Vector3i = pos_variant
        owned[pos] = true
        blocks[pos] = _block_types[pos]
        min_y = mini(min_y, pos.y)
        max_y = maxi(max_y, pos.y)
    var bottoms: Dictionary = {}
    var base_x: int = coord.x * CHUNK_SIZE
    var base_z: int = coord.y * CHUNK_SIZE
    for x: int in range(base_x, base_x + CHUNK_SIZE):
        for z: int in range(base_z, base_z + CHUNK_SIZE):
            bottoms[Vector2i(x, z)] = _column_info(x, z)[0] - SURFACE_DEPTH
    if not owned.is_empty():
        # Only 64 outside columns can affect horizontal border visibility. Fixed
        # coordinate scans are substantially cheaper than walking four complete
        # neighboring chunk dictionaries.
        for y: int in range(min_y, max_y + 1):
            for offset: int in CHUNK_SIZE:
                _copy_mesh_border_block(blocks, Vector3i(base_x - 1, y, base_z + offset))
                _copy_mesh_border_block(blocks, Vector3i(base_x + CHUNK_SIZE, y, base_z + offset))
                _copy_mesh_border_block(blocks, Vector3i(base_x + offset, y, base_z - 1))
                _copy_mesh_border_block(blocks, Vector3i(base_x + offset, y, base_z + CHUNK_SIZE))
    return {"blocks": blocks, "owned": owned, "bottoms": bottoms}


func _copy_mesh_border_block(blocks: Dictionary, pos: Vector3i) -> void:
    if _block_types.has(pos):
        blocks[pos] = _block_types[pos]


func _thread_build_mesh(coord: Vector2i, input: Dictionary) -> void:
    var surfaces: Dictionary = VoxelChunkMesher.build(
        coord,
        input["blocks"] as Dictionary,
        input["owned"] as Dictionary,
        input["bottoms"] as Dictionary,
        CHUNK_SIZE,
        TYPE_GRASS,
        TYPE_DIRT
    )
    _mesh_mutex.lock()
    _mesh_results[coord] = surfaces
    _mesh_mutex.unlock()


func _take_mesh_result(coord: Vector2i) -> Dictionary:
    _mesh_mutex.lock()
    var result: Dictionary = _mesh_results.get(coord, {})
    _mesh_results.erase(coord)
    _mesh_mutex.unlock()
    return result


func _retire_mesh_task(coord: Vector2i) -> int:
    var task_id: int = _mesh_tasks.get(coord, -1)
    if task_id == -1:
        return STEP_DONE
    if not WorkerThreadPool.is_task_completed(task_id):
        return STEP_BLOCKED
    WorkerThreadPool.wait_for_task_completion(task_id)
    _mesh_tasks.erase(coord)
    return STEP_DONE


func _flush_mesh_tasks() -> void:
    for coord_variant: Variant in _mesh_tasks.keys():
        WorkerThreadPool.wait_for_task_completion(int(_mesh_tasks[coord_variant]))
    _mesh_tasks.clear()
    _mesh_mutex.lock()
    _mesh_results.clear()
    _mesh_mutex.unlock()


func _run_jobs(budget_usec: int) -> void:
    var start: int = Time.get_ticks_usec()
    _job_deadline_usec = start + budget_usec
    var i: int = 0
    while i < _job_queue.size():
        var job: Dictionary = _job_queue[i]
        var status: int = _job_step(job)
        if status == STEP_DONE:
            _job_queue.remove_at(i)
            var kind: String = String(job["kind"])
            if kind == "gen" or kind == "unload":
                _queued.erase(job["coord"])
            # If an unload had already started when the player returned, rebuild
            # the chunk without waiting for another chunk-boundary crossing.
            if kind == "unload" and not _loaded.has(job["coord"]) \
                    and _chebyshev(job["coord"], _last_player_chunk) <= render_distance:
                var coord: Vector2i = job["coord"]
                _queued[coord] = true
                _job_queue.append(_make_gen_job(coord, true))
        elif status == STEP_BLOCKED:
            i += 1  # let jobs behind it run while the worker finishes
        if Time.get_ticks_usec() >= _job_deadline_usec:
            break
    _job_deadline_usec = 9223372036854775807


func _generate_chunk_sync(coord: Vector2i) -> void:
    if _loaded.has(coord):
        return
    # Drop any queued gen job for this coord; we're doing it now.
    for i in range(_job_queue.size() - 1, -1, -1):
        if _job_queue[i]["kind"] == "gen" and _job_queue[i]["coord"] == coord:
            _job_queue.remove_at(i)
            _queued.erase(coord)
    # If a worker is already computing this chunk, block on it (cheaper than
    # recomputing); otherwise phase 0 computes it on the main thread.
    var task_id: int = _gen_tasks.get(coord, -1)
    if task_id != -1:
        # Keep the completed task registered so phase 0 can retire it and consume
        # its result instead of recomputing the same chunk synchronously.
        WorkerThreadPool.wait_for_task_completion(task_id)
    var job: Dictionary = _make_gen_job(coord, true, true)
    while _job_step(job) != STEP_DONE:
        pass


## Runs one small batch of work for a job (see STEP_* constants).
func _job_step(job: Dictionary) -> int:
    var coord: Vector2i = job["coord"]
    if job["kind"] == "unload":
        # The player may have returned while this low-priority job waited.
        if job["phase"] == 0 and _chebyshev(coord, _last_player_chunk) <= UNLOAD_DISTANCE:
            return STEP_DONE
        return STEP_DONE if _unload_step(job, coord) else STEP_PROGRESS
    if job["kind"] == "collide_on":
        return STEP_DONE if _collide_step(job, true) else STEP_PROGRESS
    if job["kind"] == "collide_off":
        return STEP_DONE if _collide_step(job, false) else STEP_PROGRESS
    if _loaded.has(coord):
        return _retire_gen_task(coord, true)
    # Abandon generation of chunks the player has left behind (once the worker
    # is done — its result is simply discarded).
    if job["phase"] <= 1 and _last_player_chunk.x != 1000000 \
            and _chebyshev(coord, _last_player_chunk) > UNLOAD_DISTANCE:
        return _retire_gen_task(coord, true)
    match int(job["phase"]):
        0:
            # Streaming jobs wait for a bounded worker slot instead of spilling
            # expensive terrain generation onto the frame's main-thread budget.
            if not _gen_tasks.has(coord):
                if bool(job.get("synchronous", false)):
                    var sync_result: Dictionary = _compute_chunk(coord)
                    _gen_mutex.lock()
                    _gen_results[coord] = sync_result
                    _gen_mutex.unlock()
                elif _dispatch_gen(coord, bool(job.get("high_priority", false))):
                    return STEP_BLOCKED
                else:
                    return STEP_BLOCKED
            if _retire_gen_task(coord, false) == STEP_BLOCKED:
                return STEP_BLOCKED
            var result: Dictionary = _take_gen_result(coord)
            if result.is_empty():
                return STEP_BLOCKED
            _column_cache.merge(result["columns"], true)
            job["blocks"] = result["blocks"]
            job["list"] = (result["blocks"] as Dictionary).keys()
            job["phase"] = 1
            job["idx"] = 0
        1:
            _gen_step_merge(job, coord)
        2:
            _gen_step_edits(coord)
            if _chebyshev(coord, _collision_center) <= COLLISION_DISTANCE:
                _collided[coord] = true
            _dispatch_mesh(coord)
            job["phase"] = 3
        3:
            if _retire_mesh_task(coord) == STEP_BLOCKED:
                return STEP_BLOCKED
            var surface_data: Dictionary = _take_mesh_result(coord)
            _apply_chunk_surface_data(coord, surface_data)
            _loaded[coord] = true
            # Do not synchronously remesh older neighbors here. The newly loaded
            # chunk already suppresses its own shared faces; one hidden face left in
            # an older neighbor is harmless and disappears on its next normal rebuild.
            # Remeshing up to four neighbors here caused 50–100 ms startup frames.
            return STEP_DONE
    return STEP_PROGRESS


## Pure chunk computation: terrain, landmarks and trees for one chunk.
## Touches no shared mutable state (local column cache, reads only noise
## objects), so it is safe to run on a worker thread. Player edits are
## deliberately ignored here; the main-thread merge step applies them.
func _compute_chunk(coord: Vector2i) -> Dictionary:
    var cache: Dictionary = {}
    var blocks: Dictionary = {}
    var base_x: int = coord.x * CHUNK_SIZE
    var base_z: int = coord.y * CHUNK_SIZE
    for x in range(base_x, base_x + CHUNK_SIZE):
        for z in range(base_z, base_z + CHUNK_SIZE):
            var info: Array = _column_info_cached(x, z, cache)
            var surface_y: int = info[0]
            var biome: int = info[1]
            for dy in range(0, SURFACE_DEPTH + 1):
                var y: int = surface_y - dy
                if _is_cave(x, y, z, surface_y):
                    continue
                blocks[Vector3i(x, y, z)] = _block_for_depth(biome, surface_y, dy)
    _level_approach(coord, blocks, cache)
    _place_landmarks(coord, blocks, cache)
    # Scan the chunk plus a 2-column border so trees rooted in neighboring
    # chunks still drop their leaves into this one.
    for x in range(base_x - 2, base_x + CHUNK_SIZE + 2):
        for z in range(base_z - 2, base_z + CHUNK_SIZE + 2):
            if not _tree_at(x, z, cache):
                continue
            var surface_y: int = _column_info_cached(x, z, cache)[0]
            for entry in _tree_blocks(x, z, surface_y):
                var pos: Vector3i = entry[0]
                if _chunk_of(pos) != coord or blocks.has(pos):
                    continue
                blocks[pos] = entry[1]
    return {"blocks": blocks, "columns": cache}


## Levels the approach corridor to the station. Runs per chunk, because the path
## starts in one chunk and the station stands in another, and a corridor levelled
## in only one of them leaves a wall across the walk.
func _level_approach(coord: Vector2i, blocks: Dictionary, cache: Dictionary) -> void:
    var base_x: int = coord.x * CHUNK_SIZE
    var base_z: int = coord.y * CHUNK_SIZE
    var target: int = int(_column_info_cached(LANDMARK_X, LANDMARK_Z, cache)[0])
    for x in range(base_x, base_x + CHUNK_SIZE):
        for z in range(base_z, base_z + CHUNK_SIZE):
            var on_second_arm: bool = x >= LANDMARK_X - 2 and x <= LANDMARK_X + 2 and z >= APPROACH_Z and z <= LANDMARK_Z + 2
            var on_first_arm: bool = z >= -2 and z <= 2 and x >= APPROACH_Z and x <= LANDMARK_X + 2
            if not on_second_arm and not on_first_arm:
                continue
            _level_column(x, z, target, blocks, cache)


## The travel station: a small stone plinth and an arch on open, level ground,
## with a path leading to it from spawn and trees around it, so arriving there
## reads as arriving somewhere rather than as walking into a quarry.
func _place_landmarks(coord: Vector2i, blocks: Dictionary, cache: Dictionary) -> void:
    if coord != _chunk_of_xz(LANDMARK_X, LANDMARK_Z):
        return
    var surface_y: int = int(_column_info_cached(LANDMARK_X, LANDMARK_Z, cache)[0])

    # Level the courtyard and the approach to one height, so the station sits in
    # a clearing and the path is walked rather than climbed. Grass goes back on
    # top; stone is kept for the station itself so it reads as built.
    for dx in range(-COURT_HALF, COURT_HALF + 1):
        for dz in range(-COURT_HALF, COURT_HALF + 1):
            _level_column(LANDMARK_X + dx, LANDMARK_Z + dz, surface_y, blocks, cache)

    # Path from spawn to the station: two arms of three-wide stone that follow
    # the ground under them, so the path is walked rather than climbed.
    for step in range(0, LANDMARK_X + 1):
        for wide in range(-1, 2):
            var arm_a: int = int(_column_info_cached(step, wide, cache)[0])
            blocks[Vector3i(step, arm_a, wide)] = TYPE_COBBLE
            blocks.erase(Vector3i(step, arm_a + 1, wide))
    for step in range(APPROACH_Z, LANDMARK_Z + 1):
        for wide in range(-1, 2):
            var arm_b: int = int(_column_info_cached(LANDMARK_X + wide, step, cache)[0])
            blocks[Vector3i(LANDMARK_X + wide, arm_b, step)] = TYPE_COBBLE
            blocks.erase(Vector3i(LANDMARK_X + wide, arm_b + 1, step))

    # Stone only where the station touches the ground: a small pad under the
    # walkway and a footing under each pillar, so the arch stands on the lawn
    # instead of on a stone apron.
    for dx in range(-1, 2):
        for dz in range(-1, 2):
            blocks[Vector3i(LANDMARK_X + dx, surface_y, LANDMARK_Z + dz)] = TYPE_COBBLE
    for side in [-2, 2]:
        blocks[Vector3i(LANDMARK_X + side, surface_y, LANDMARK_Z)] = TYPE_COBBLE

    # Pillars, lintel and wooden caps.
    for side in [-2, 2]:
        for dy in range(1, 6):
            blocks[Vector3i(LANDMARK_X + side, surface_y + dy, LANDMARK_Z)] = TYPE_COBBLE
    for dx in range(-2, 3):
        blocks[Vector3i(LANDMARK_X + dx, surface_y + 6, LANDMARK_Z)] = TYPE_COBBLE
    for side in [-2, 2]:
        blocks[Vector3i(LANDMARK_X + side, surface_y + 5, LANDMARK_Z)] = TYPE_WOOD

    # A signpost beside the path, where the message will be written.
    for dy in range(1, 4):
        blocks[Vector3i(SIGN_X, surface_y + dy, SIGN_Z)] = TYPE_WOOD
    for dx in range(-1, 2):
        for dy in range(3, 5):
            blocks[Vector3i(SIGN_X + dx, surface_y + dy, SIGN_Z)] = TYPE_WOOD

    # Trees standing around the courtyard, so the station has company.
    for spot: Vector2i in [Vector2i(-9, -8), Vector2i(15, -9), Vector2i(-9, 14), Vector2i(15, 14)]:
        var tx: int = LANDMARK_X + spot.x
        var tz: int = LANDMARK_Z + spot.y
        var t_top: int = int(_column_info_cached(tx, tz, cache)[0])
        for entry: Array in _tree_blocks(tx, tz, t_top):
            blocks[entry[0] as Vector3i] = entry[1] as String


## Forces one column to a single height: dirt fills up, blocks above come off,
## grass on top. Used to give the station a level clearing to stand in.
func _level_column(x: int, z: int, target_y: int, blocks: Dictionary, cache: Dictionary) -> void:
    var here: int = int(_column_info_cached(x, z, cache)[0])
    if here < target_y:
        for y in range(here + 1, target_y):
            blocks[Vector3i(x, y, z)] = TYPE_DIRT
    else:
        for y in range(target_y + 1, here + 1):
            blocks.erase(Vector3i(x, y, z))
    blocks[Vector3i(x, target_y, z)] = TYPE_GRASS


## Merges worker-computed blocks into the world dictionaries in small batches,
## skipping positions the player has edited.
func _gen_step_merge(job: Dictionary, coord: Vector2i) -> void:
    var blocks: Dictionary = job["blocks"]
    var list: Array = job["list"]
    var idx: int = job["idx"]
    var end: int = mini(idx + 512, list.size())
    var chunk_dict: Dictionary = _chunk_blocks.get_or_add(coord, {})
    while idx < end and Time.get_ticks_usec() < _job_deadline_usec:
        var pos: Vector3i = list[idx]
        idx += 1
        if _edits.has(pos) or _block_types.has(pos):
            continue
        _block_types[pos] = blocks[pos]
        chunk_dict[pos] = true
    job["idx"] = idx
    if idx >= list.size():
        job["phase"] = 2
        job["idx"] = 0


func _gen_step_edits(coord: Vector2i) -> void:
    # Player-placed blocks inside this chunk (removals were already skipped).
    var chunk_dict: Dictionary = _chunk_blocks.get_or_add(coord, {})
    for pos_variant in _edits.keys():
        var pos: Vector3i = pos_variant
        if _chunk_of(pos) != coord:
            continue
        var type: String = _edits[pos]
        if type.is_empty():
            _block_types.erase(pos)
            chunk_dict.erase(pos)
        elif not _block_types.has(pos):
            _block_types[pos] = type
            chunk_dict[pos] = true


func _unload_step(job: Dictionary, coord: Vector2i) -> bool:
    match int(job["phase"]):
        0:
            _remove_chunk_mesh(coord)
            _remove_chunk_collision(coord)
            job["list"] = _chunk_blocks.get(coord, {}).keys()
            job["phase"] = 1
            job["idx"] = 0
        1:
            var blocks_to_remove: Array = job["list"]
            var block_index: int = job["idx"]
            var block_end: int = mini(block_index + 256, blocks_to_remove.size())
            while block_index < block_end and Time.get_ticks_usec() < _job_deadline_usec:
                _block_types.erase(blocks_to_remove[block_index])
                block_index += 1
            job["idx"] = block_index
            if block_index >= blocks_to_remove.size():
                _chunk_blocks.erase(coord)
                _loaded.erase(coord)
                _collided.erase(coord)
                _evict_column_cache(coord)
                var rebuilds: Array[Vector2i] = []
                for direction: Vector2i in CHUNK_NEIGHBOR_DIRS:
                    var neighbor: Vector2i = coord + direction
                    if _loaded.has(neighbor) and _collided.has(neighbor):
                        rebuilds.append(neighbor)
                job["list"] = rebuilds
                job["phase"] = 2
                job["idx"] = 0
        2:
            var rebuild_list: Array = job["list"]
            var rebuild_index: int = job["idx"]
            if rebuild_index >= rebuild_list.size():
                return true
            _rebuild_chunk(rebuild_list[rebuild_index])
            job["idx"] = rebuild_index + 1
    return false


func _evict_column_cache(coord: Vector2i) -> void:
    var base_x: int = coord.x * CHUNK_SIZE
    var base_z: int = coord.y * CHUNK_SIZE
    for x in range(base_x, base_x + CHUNK_SIZE):
        for z in range(base_z, base_z + CHUNK_SIZE):
            _column_cache.erase(Vector2i(x, z))


# ------------------------- terrain functions (pure) -------------------------

func _make_noise(seed_offset: int, freq: float, octaves: int, type: FastNoiseLite.NoiseType = FastNoiseLite.TYPE_SIMPLEX_SMOOTH) -> FastNoiseLite:
    var n: FastNoiseLite = FastNoiseLite.new()
    n.seed = world_seed + seed_offset
    n.noise_type = type
    n.frequency = freq
    n.fractal_octaves = octaves
    n.fractal_lacunarity = 2.0
    n.fractal_gain = 0.5
    return n


func _build_noises() -> void:
    _n_continental = _make_noise(0, 0.0065, 3)
    _n_erosion = _make_noise(31, 0.014, 2)
    _n_hills = _make_noise(67, 0.035, 3)
    _n_plateau = _make_noise(89, 0.009, 2)
    _n_plateau_mask = _make_noise(97, 0.006, 2)
    _n_ridges = _make_noise(103, 0.022, 4, FastNoiseLite.TYPE_SIMPLEX)
    _n_ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
    _n_mountain_mask = _make_noise(139, 0.008, 2)
    _n_detail = _make_noise(173, 0.14, 2)
    _n_temperature = _make_noise(211, 0.009, 2)
    _n_moisture = _make_noise(251, 0.011, 2)
    _n_cave_tunnels = _make_noise(307, 0.075, 3, FastNoiseLite.TYPE_SIMPLEX)
    _n_cave_warp = _make_noise(349, 0.028, 2)
    _n_cave_chambers = _make_noise(383, 0.045, 2)


## Returns [surface_height, biome] for a column. Pure + cached.
func _column_info(x: int, z: int) -> Array:
    return _column_info_cached(x, z, _column_cache)


## Same as _column_info but with an explicit cache dictionary, so worker
## threads can use a private cache without touching shared state.
func _column_info_cached(x: int, z: int, cache: Dictionary) -> Array:
    var key: Vector2i = Vector2i(x, z)
    var cached: Array = cache.get(key, [])
    if not cached.is_empty():
        return cached
    var fx: float = float(x)
    var fz: float = float(z)

    var c: float = (_n_continental.get_noise_2d(fx, fz) + 1.0) * 0.5
    var e: float = (_n_erosion.get_noise_2d(fx, fz) + 1.0) * 0.5
    var mmask: float = (_n_mountain_mask.get_noise_2d(fx, fz) + 1.0) * 0.5
    var plateau_mask: float = smoothstep(
        PLATEAU_MASK_LOW, PLATEAU_MASK_HIGH,
        (_n_plateau_mask.get_noise_2d(fx, fz) + 1.0) * 0.5)

    # Continental elevation supplies large lowlands and uplands. Eroded regions
    # stay broad and calm instead of turning every noise bump into a hill.
    var h: float = lerpf(-4.0, 8.0, smoothstep(0.12, 0.88, c))
    h += _n_hills.get_noise_2d(fx, fz) * lerpf(1.0, 4.5, e)

    # Quantize broad plateau noise into four-block shelves, then blend it into the
    # base terrain. This creates wide walkable tops with recognizable escarpments
    # while the mask keeps normal rolling plains elsewhere.
    var plateau_raw: float = h + _n_plateau.get_noise_2d(fx, fz) * 11.0 + 4.0
    var plateau_height: float = round(plateau_raw / 4.0) * 4.0
    h = lerpf(h, plateau_height, plateau_mask * PLATEAU_BLEND_STRENGTH)

    # Mountain chains use a much broader mask than their ridges. A minimum massif
    # lift produces foothills and pow() sharpens only the high ridges into peaks.
    var mstrength: float = smoothstep(0.56, 0.78, mmask)
    if mstrength > 0.0:
        var ridge: float = clampf((_n_ridges.get_noise_2d(fx, fz) + 1.0) * 0.5, 0.0, 1.0)
        var peak_height: float = 8.0 + pow(ridge, 1.7) * 30.0
        h += peak_height * mstrength * lerpf(0.72, 1.0, e)

    # Fine roughness is intentionally subdued on plateau tops.
    h += _n_detail.get_noise_2d(fx, fz) * lerpf(0.9, 0.2, plateau_mask)

    var surface_y: int = int(round(h))

    var temp: float = (_n_temperature.get_noise_2d(fx, fz) + 1.0) * 0.5
    var moist: float = (_n_moisture.get_noise_2d(fx, fz) + 1.0) * 0.5
    var biome: int
    if mstrength > 0.5 and surface_y > 8:
        biome = BIOME_MOUNTAINS
    elif temp > 0.62 and moist < 0.42:
        biome = BIOME_DESERT
    elif moist > 0.55:
        biome = BIOME_FOREST
    else:
        biome = BIOME_PLAINS

    var info: Array = [surface_y, biome]
    cache[key] = info
    return info


## Deterministic 3D cave field. Thin absolute-noise bands make connected winding
## tunnels; a second low-frequency field varies their width and occasionally
## opens chambers. Keeping a roof and floor avoids unsafe spawn holes and voids.
func _is_cave(x: int, y: int, z: int, surface_y: int) -> bool:
    var depth: int = surface_y - y
    if depth < CAVE_MIN_DEPTH or depth > SURFACE_DEPTH - CAVE_BOTTOM_MARGIN:
        return false
    var fx: float = float(x)
    var fy: float = float(y) * 0.78
    var fz: float = float(z)
    var warp: float = _n_cave_warp.get_noise_3d(fx, fy, fz)
    var tunnel: float = absf(_n_cave_tunnels.get_noise_3d(
        fx + warp * 11.0, fy, fz - warp * 11.0))
    var width: float = lerpf(0.065, 0.13, smoothstep(-0.45, 0.55, warp))
    var chamber: float = _n_cave_chambers.get_noise_3d(fx, fy, fz)
    return tunnel < width or chamber > 0.68


func _block_for_depth(biome: int, surface_y: int, dy: int) -> String:
    # Deserts: deep sand over stone, like real Minecraft deserts.
    if biome == BIOME_DESERT:
        return TYPE_SAND if dy <= 3 else TYPE_COBBLE
    # High mountain tops are bare stone above the snow line.
    if biome == BIOME_MOUNTAINS and surface_y >= SNOW_LINE:
        return TYPE_COBBLE
    if dy == 0:
        # Beaches: anything at or below sea level gets sand.
        return TYPE_GRASS if surface_y > SEA_LEVEL else TYPE_SAND
    if dy <= 3:
        return TYPE_DIRT if surface_y > SEA_LEVEL else TYPE_SAND
    return TYPE_COBBLE


## Pure per-column tree test: one jittered candidate spot per 4x4 cell,
## accepted with a per-biome chance, only on grass, never near spawn.
func _tree_at(x: int, z: int, cache: Dictionary) -> bool:
    if absi(x) <= SPAWN_CLEAR_RADIUS and absi(z) <= SPAWN_CLEAR_RADIUS:
        return false
    var cell: Vector2i = Vector2i(x >> 2, z >> 2)
    var h: int = absi(hash(Vector3i(cell.x, cell.y, world_seed)))
    var jx: int = cell.x * TREE_CELL + ((h >> 8) % TREE_CELL)
    var jz: int = cell.y * TREE_CELL + ((h >> 16) % TREE_CELL)
    if x != jx or z != jz:
        return false
    var info: Array = _column_info_cached(x, z, cache)
    if _block_for_depth(info[1], info[0], 0) != TYPE_GRASS:
        return false
    return (h % 100) < int(TREE_CELL_CHANCE[info[1]])


## Pure list of [Vector3i, type] pairs for a tree rooted at (x, surface_y, z).
func _tree_blocks(x: int, z: int, surface_y: int) -> Array:
    var out: Array = []
    var trunk_h: int = 4 + (absi(hash(Vector3i(x, z, world_seed))) % 3)  # 4-6 blocks tall
    for dh in range(1, trunk_h + 1):
        out.append([Vector3i(x, surface_y + dh, z), TYPE_WOOD])
    var top_y: int = surface_y + trunk_h
    # 5x3x5 leaves cluster, corners + tapered top removed.
    for dx in range(-2, 3):
        for dz in range(-2, 3):
            for dy in range(-1, 2):
                if absi(dx) == 2 and absi(dz) == 2:
                    continue
                if dy == 1 and (absi(dx) >= 2 or absi(dz) >= 2):
                    continue
                if dx == 0 and dz == 0 and dy <= 0:
                    continue  # trunk occupies the center column
                out.append([Vector3i(x + dx, top_y + dy, z + dz), TYPE_LEAVES])
    return out


# ------------------------- chunk meshes + collision -------------------------

func _rebuild_chunk(coord: Vector2i) -> void:
    var input: Dictionary = _capture_mesh_input(coord)
    var surface_data: Dictionary = VoxelChunkMesher.build(
        coord,
        input["blocks"] as Dictionary,
        input["owned"] as Dictionary,
        input["bottoms"] as Dictionary,
        CHUNK_SIZE,
        TYPE_GRASS,
        TYPE_DIRT
    )
    _apply_chunk_surface_data(coord, surface_data)


func _apply_chunk_surface_data(coord: Vector2i, surface_data: Dictionary) -> void:
    _remove_chunk_collision(coord)
    _remove_chunk_mesh(coord)
    if surface_data.is_empty():
        return
    var mesh: ArrayMesh = _array_mesh_from_surface_data(surface_data)
    if mesh.get_surface_count() == 0:
        return
    var mesh_instance: MeshInstance3D = MeshInstance3D.new()
    mesh_instance.name = "Chunk_%d_%d" % [coord.x, coord.y]
    mesh_instance.position = Vector3(coord.x * CHUNK_SIZE, 0.0, coord.y * CHUNK_SIZE)
    mesh_instance.mesh = mesh
    add_child(mesh_instance)
    _chunk_meshes[coord] = mesh_instance
    if _collided.has(coord):
        _rebuild_chunk_collision(coord)


func _array_mesh_from_surface_data(surface_data: Dictionary) -> ArrayMesh:
    var mesh: ArrayMesh = ArrayMesh.new()
    for render_key: String in ALL_BODY_TYPES:
        if not surface_data.has(render_key) or not _materials.has(render_key):
            continue
        var data: Dictionary = surface_data[render_key] as Dictionary
        var arrays: Array = []
        arrays.resize(Mesh.ARRAY_MAX)
        arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(data["vertices"] as Array)
        arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array(data["normals"] as Array)
        arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array(data["uvs"] as Array)
        if data.has("colors"):
            arrays[Mesh.ARRAY_COLOR] = PackedColorArray(data["colors"] as Array)
        arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(data["indices"] as Array)
        mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
        mesh.surface_set_material(mesh.get_surface_count() - 1, _materials[render_key] as Material)
    return mesh


func _remove_chunk_mesh(coord: Vector2i) -> void:
    var mesh_instance: MeshInstance3D = _chunk_meshes.get(coord) as MeshInstance3D
    if mesh_instance != null and is_instance_valid(mesh_instance):
        mesh_instance.queue_free()
    _chunk_meshes.erase(coord)


func _rebuild_chunk_collision(coord: Vector2i) -> void:
    _remove_chunk_collision(coord)
    if not _collided.has(coord):
        return
    var mesh_instance: MeshInstance3D = _chunk_meshes.get(coord) as MeshInstance3D
    if mesh_instance == null or mesh_instance.mesh == null:
        return
    var shape: Shape3D = mesh_instance.mesh.create_trimesh_shape()
    if shape == null:
        return
    var collision_shape: CollisionShape3D = CollisionShape3D.new()
    collision_shape.name = "ChunkCollision_%d_%d" % [coord.x, coord.y]
    collision_shape.position = mesh_instance.position
    collision_shape.shape = shape
    _collision_body.add_child(collision_shape)
    _chunk_collision_shapes[coord] = collision_shape


func _remove_chunk_collision(coord: Vector2i) -> void:
    var collision_shape: CollisionShape3D = _chunk_collision_shapes.get(coord) as CollisionShape3D
    if collision_shape != null and is_instance_valid(collision_shape):
        collision_shape.queue_free()
    _chunk_collision_shapes.erase(coord)


func _rebuild_edited_chunks(pos: Vector3i) -> void:
    for coord: Vector2i in _edited_chunk_coords(pos):
        _rebuild_chunk(coord)


func _edited_chunk_coords(pos: Vector3i) -> Array[Vector2i]:
    var coord: Vector2i = _chunk_of(pos)
    var rebuilds: Array[Vector2i] = [coord]
    var local_x: int = pos.x - coord.x * CHUNK_SIZE
    var local_z: int = pos.z - coord.y * CHUNK_SIZE
    if local_x == 0 and _loaded.has(coord + Vector2i.LEFT):
        rebuilds.append(coord + Vector2i.LEFT)
    elif local_x == CHUNK_SIZE - 1 and _loaded.has(coord + Vector2i.RIGHT):
        rebuilds.append(coord + Vector2i.RIGHT)
    if local_z == 0 and _loaded.has(coord + Vector2i.UP):
        rebuilds.append(coord + Vector2i.UP)
    elif local_z == CHUNK_SIZE - 1 and _loaded.has(coord + Vector2i.DOWN):
        rebuilds.append(coord + Vector2i.DOWN)
    return rebuilds


# ------------------------- public block API -------------------------

func add_block(pos: Vector3i, type: String) -> bool:
    if _block_types.has(pos) or not ALL_BODY_TYPES.has(type):
        return false
    _edits[pos] = type
    var coord: Vector2i = _chunk_of(pos)
    if not _loaded.has(coord):
        return true  # applied when that chunk streams in
    _block_types[pos] = type
    _chunk_blocks.get_or_add(coord, {})[pos] = true
    _rebuild_edited_chunks(pos)
    return true


func remove_block(pos: Vector3i) -> String:
    if not _block_types.has(pos):
        return ""
    var type: String = _block_types[pos]
    _edits[pos] = ""
    _block_types.erase(pos)
    _chunk_blocks.get_or_add(_chunk_of(pos), {}).erase(pos)
    _rebuild_edited_chunks(pos)
    return type


func _neighbors(pos: Vector3i) -> Array:
    return [
        pos + Vector3i.UP, pos + Vector3i.DOWN,
        pos + Vector3i(1, 0, 0), pos + Vector3i(-1, 0, 0),
        pos + Vector3i(0, 0, 1), pos + Vector3i(0, 0, -1),
    ]


func get_block_type(pos: Vector3i) -> String:
    return _block_types.get(pos, "")


func has_block(pos: Vector3i) -> bool:
    return _block_types.has(pos)


func get_spawn_height() -> int:
    return _spawn_height


## Her world: her name is carved on the station lintel, Anas's message is
## written on the signpost beside the path, and the ground around the station is
## scattered with flowers and grass. All of it is built from code, so it exists
## with no relay, no saved world and nobody else online.
func _place_story_markers() -> void:
    var story: Node = get_node_or_null("/root/Story")
    if story == null or world_seed != int(story.get("MALAK_WORLD_SEED")):
        return
    var cache: Dictionary = {}
    var base_y: int = int(_column_info_cached(LANDMARK_X, LANDMARK_Z, cache)[0])
    var toward_walker: float = PI  # the path arrives from -z, so faces turn that way

    # Her name on the lintel, where a station's name belongs.
    var lintel: Label3D = Label3D.new()
    lintel.name = "StationName"
    lintel.text = String(story.get("MALAK_STATION_NAME"))
    lintel.font_size = 84
    lintel.pixel_size = 0.005
    lintel.outline_size = 16
    lintel.rotation.y = toward_walker
    lintel.position = Vector3(float(LANDMARK_X), float(base_y) + 6.0, float(LANDMARK_Z) - 0.56)
    add_child(lintel)

    # The message, written on the signboard by the path.
    _story_message = Label3D.new()
    _story_message.name = "MessageForMalak"
    _story_message.text = String(story.get("MALAK_MESSAGE"))
    _story_message.font_size = 40
    _story_message.pixel_size = 0.0042
    _story_message.width = 440.0
    _story_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _story_message.outline_size = 10
    _story_message.rotation.y = toward_walker
    _story_message.position = Vector3(float(SIGN_X), float(base_y) + 3.6, float(SIGN_Z) - 0.70)
    _story_message.visible = false
    add_child(_story_message)

    _scatter_flowers(base_y, cache)


## Flowers and tufts of grass, so the ground is a meadow and not a flat sheet.
## Two multi-meshes, a few hundred quads, no textures: cheap enough for a phone.
func _scatter_flowers(base_y: int, cache: Dictionary) -> void:
    var rng: RandomNumberGenerator = RandomNumberGenerator.new()
    rng.seed = world_seed
    var flower_spots: Array[Vector3] = []
    var grass_spots: Array[Vector3] = []
    for i in range(320):
        var x: int = LANDMARK_X + rng.randi_range(-11, 11)
        var z: int = LANDMARK_Z + rng.randi_range(-11, 11)
        var on_first_arm: bool = z >= -1 and z <= 1 and x >= -1 and x <= LANDMARK_X + 1
        var on_second_arm: bool = x >= LANDMARK_X - 1 and x <= LANDMARK_X + 1 and z >= -1 and z <= LANDMARK_Z + 1
        if on_first_arm or on_second_arm:
            continue
        var top: int = int(_column_info_cached(x, z, cache)[0])
        if top < SEA_LEVEL:
            continue
        if _block_for_depth(0, top, 0) != TYPE_GRASS:
            continue
        var spot: Vector3 = Vector3(float(x) + rng.randf_range(0.2, 0.8), float(top) + 1.02, float(z) + rng.randf_range(0.2, 0.8))
        if i % 3 == 0:
            flower_spots.append(spot)
        else:
            grass_spots.append(spot)
    _make_quads("Flowers", flower_spots, Vector2(0.20, 0.20), [
        Color(0.98, 0.86, 0.35), Color(0.93, 0.42, 0.55), Color(0.96, 0.96, 0.92), Color(0.62, 0.55, 0.95)])
    _make_quads("GrassTufts", grass_spots, Vector2(0.16, 0.52), [Color(0.36, 0.62, 0.28), Color(0.44, 0.70, 0.32)])


func _make_quads(node_name: String, spots: Array[Vector3], size: Vector2, palette: Array) -> void:
    if spots.is_empty():
        return
    var quad: QuadMesh = QuadMesh.new()
    quad.size = size
    var material: StandardMaterial3D = StandardMaterial3D.new()
    material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
    material.vertex_color_use_as_albedo = true
    material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
    material.cull_mode = BaseMaterial3D.CULL_DISABLED
    quad.material = material
    var multimesh: MultiMesh = MultiMesh.new()
    multimesh.transform_format = MultiMesh.TRANSFORM_3D
    multimesh.use_colors = true
    multimesh.mesh = quad
    multimesh.instance_count = spots.size()
    for i in range(spots.size()):
        var xform: Transform3D = Transform3D(Basis(), spots[i])
        multimesh.set_instance_transform(i, xform)
        multimesh.set_instance_color(i, palette[i % palette.size()] as Color)
    var node: MultiMeshInstance3D = MultiMeshInstance3D.new()
    node.name = node_name
    node.multimesh = multimesh
    add_child(node)


func get_world_seed() -> int:
    return world_seed


## Highest solid block's top surface at (x, z). Scans the full terrain range
## (tallest mountains + trees down to the bottom of the dug-out depth); if the
## column has no loaded blocks the chunk isn't streamed in yet, so fall back to
## the generated terrain height, which is a pure function of position.
func get_surface_y(x: int, z: int) -> int:
    for y in range(64, -48, -1):
        if has_block(Vector3i(x, y, z)):
            return y + 1
    return get_ground_surface_y(x, z)


## Natural terrain surface, intentionally ignoring tree trunks and leaves.
func get_ground_surface_y(x: int, z: int) -> int:
    return _column_info(x, z)[0] + 1


## True when an animal can stand here without intersecting a generated or loaded tree.
## The pure generation check also works before an outer chunk finishes streaming.
func is_safe_animal_spawn(x: int, z: int, horizontal_clearance: int = 1) -> bool:
    var ground_y: int = get_ground_surface_y(x, z)
    for offset_x: int in range(-horizontal_clearance, horizontal_clearance + 1):
        for offset_z: int in range(-horizontal_clearance, horizontal_clearance + 1):
            var check_x: int = x + offset_x
            var check_z: int = z + offset_z
            if _generated_tree_occupies_column(check_x, check_z):
                return false
            for check_y: int in range(ground_y, ground_y + 8):
                var block_type: String = get_block_type(Vector3i(check_x, check_y, check_z))
                if block_type == TYPE_WOOD or block_type == TYPE_LEAVES:
                    return false
    return true


func _generated_tree_occupies_column(x: int, z: int) -> bool:
    var cache: Dictionary = {}
    for root_x: int in range(x - 2, x + 3):
        for root_z: int in range(z - 2, z + 3):
            if not _tree_at(root_x, root_z, cache):
                continue
            var root_surface_y: int = _column_info_cached(root_x, root_z, cache)[0]
            for entry: Array in _tree_blocks(root_x, root_z, root_surface_y):
                var block_pos: Vector3i = entry[0]
                if block_pos.x == x and block_pos.z == z:
                    return true
    return false


## Tries several random points and returns an empty dictionary if none are tree-safe.
func find_safe_animal_spawn(
    min_radius: int, max_radius: int, max_attempts: int = 32
) -> Dictionary:
    for attempt: int in max_attempts:
        var angle: float = randf_range(0.0, TAU)
        var radius: float = randf_range(float(min_radius), float(max_radius))
        var x: int = int(round(cos(angle) * radius))
        var z: int = int(round(sin(angle) * radius))
        if not is_safe_animal_spawn(x, z):
            continue
        var y: int = get_ground_surface_y(x, z)
        return {"position": Vector3(float(x) + 0.5, float(y) + 0.1, float(z) + 0.5)}
    return {}


# ------------------------- multiplayer sync -------------------------

## Terrain is deterministic from world_seed on every peer, so snapshots carry
## only player edits (type "" = removed block). Multiplayer sessions derive the
## same seed from their shared room code before this scene loads.
func get_block_snapshot() -> Array[Dictionary]:
    var snapshot: Array[Dictionary] = []
    snapshot.resize(_edits.size())
    var i: int = 0
    for pos_variant in _edits.keys():
        var pos: Vector3i = pos_variant
        snapshot[i] = {
            "x": pos.x,
            "y": pos.y,
            "z": pos.z,
            "type": String(_edits[pos]),
        }
        i += 1
    return snapshot


func apply_block_snapshot(snapshot: Array) -> void:
    _edits.clear()
    for item_variant in snapshot:
        if typeof(item_variant) != TYPE_DICTIONARY:
            continue
        var item: Dictionary = item_variant
        var pos: Vector3i = Vector3i(
            int(item.get("x", 0)),
            int(item.get("y", 0)),
            int(item.get("z", 0))
        )
        _edits[pos] = String(item.get("type", ""))
    # Rebuild loaded chunks so the received edits take effect everywhere.
    # Include chunks still being merged: they already own blocks but are not in
    # _loaded yet, and clearing their jobs alone would leave those blocks behind.
    var coords: Array = _chunk_blocks.keys()
    for coord_variant in _loaded.keys():
        if not coords.has(coord_variant):
            coords.append(coord_variant)
    for coord_variant in coords:
        _unload_chunk_sync(coord_variant)
    _flush_gen_tasks()  # stale worker results would resurrect old terrain
    _flush_mesh_tasks()
    _job_queue.clear()
    _queued.clear()
    var center: Vector2i = Vector2i.ZERO
    if _player != null and is_instance_valid(_player):
        center = _chunk_of_xz(
            int(floor(_player.global_position.x)),
            int(floor(_player.global_position.z))
        )
    for dx in range(-1, 2):
        for dz in range(-1, 2):
            _generate_chunk_sync(center + Vector2i(dx, dz))
    _last_player_chunk = Vector2i(1000000, 1000000)  # force re-queue of the rest


func apply_block_edit(pos: Vector3i, type: String, add: bool) -> void:
    if add:
        add_block(pos, type)
    else:
        if _block_types.has(pos):
            remove_block(pos)
        else:
            _edits[pos] = ""  # chunk not loaded here; applies on stream-in


func _unload_chunk_sync(coord: Vector2i) -> void:
    var job: Dictionary = {"kind": "unload", "coord": coord, "phase": 0, "idx": 0, "list": []}
    while not _unload_step(job, coord):
        pass


# ------------------------- render resources -------------------------

func _build_resources() -> void:
    _collision_body = StaticBody3D.new()
    _collision_body.name = "WorldCollision"
    add_child(_collision_body)
    for block_type: String in ALL_BODY_TYPES:
        var texture: Texture2D = _texture_for_render_key(block_type)
        if texture == null:
            continue
        var material: StandardMaterial3D = StandardMaterial3D.new()
        material.albedo_texture = texture
        material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
        material.texture_repeat = true
        # Face shading arrives as vertex colour; tint the texture into one muted
        # palette so the six block types read as one place instead of six pastels.
        material.vertex_color_use_as_albedo = true
        material.albedo_color = BLOCK_TINT.get(block_type, Color(1, 1, 1, 1))
        _materials[block_type] = material


func _texture_for_render_key(type: String) -> Texture2D:
    match type:
        TYPE_DIRT:
            return dirt_texture
        TYPE_GRASS:
            return grass_top_texture
        TYPE_COBBLE:
            return cobble_texture
        TYPE_WOOD:
            return wood_texture
        TYPE_LEAVES:
            return leaves_texture
        TYPE_SAND:
            return sand_texture
    return null


func get_collision_shape_count() -> int:
    return _chunk_collision_shapes.size()


func is_collision_ready_at(world_position: Vector3) -> bool:
    var coord: Vector2i = _chunk_of_xz(
        int(floor(world_position.x)), int(floor(world_position.z)))
    return _loaded.has(coord) and _chunk_collision_shapes.has(coord)
