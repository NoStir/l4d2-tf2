"""
Copy the Engineer's buildings (models, materials, sounds) out of a local TF2
install: models and materials into an L4D2 addon folder (packed into a VPK),
sounds into a separate folder of loose files.

    python tools/build_assets.py <TF2 "tf" folder> <output addon folder> <output sounds folder>

Sounds can't go in the VPK: L4D2 only plays a sound file that's in its audio
cache, and that cache is built from loose files, not add-ons. The sounds go to
<sounds folder>/sound/tf2c/, which belongs in left4dead2/ on the server (which
offers them as downloads) and on players' machines.

L4D2 loads TF2's MDL v48 models as they are (it ships v48 models itself), so
no recompiling is needed. Material files are cleaned of TF2-only shader
settings and proxies that L4D2 doesn't have.
"""
import os
import re
import struct
import sys

MODELS = [
    # TF2 uses separate models per stage (see tf_obj_*.h in Valve's source-sdk-2013):
    # *_heavy / dispenser / dispenser_lvlN / teleporter = building or upgrading,
    # sentryN / dispenser*_light / teleporter_light = finished.
    "sentry1", "sentry1_heavy", "sentry1_animations", "sentry2", "sentry2_heavy", "sentry3", "sentry3_heavy",
    "dispenser", "dispenser_light", "dispenser_lvl2", "dispenser_lvl2_light", "dispenser_lvl3", "dispenser_lvl3_light",
    "teleporter", "teleporter_light",
    "sentry3_rockets",   # the level 3 sentry's rocket projectile (tf_obj_sentrygun.h SENTRY_ROCKET_MODEL)
    # Gibs: the building models name these, so the game precaches them when a building spawns.
    "gibs/sentry1_gib1", "gibs/sentry1_gib2", "gibs/sentry1_gib3", "gibs/sentry1_gib4",
    "gibs/sentry2_gib1", "gibs/sentry2_gib2", "gibs/sentry2_gib3", "gibs/sentry2_gib4",
    "gibs/sentry3_gib1",
    "gibs/dispenser_gib1", "gibs/dispenser_gib2", "gibs/dispenser_gib3", "gibs/dispenser_gib4", "gibs/dispenser_gib5",
    "gibs/teleporter_gib1", "gibs/teleporter_gib2", "gibs/teleporter_gib3", "gibs/teleporter_gib4",
]
MODEL_EXTS = [".mdl", ".vvd", ".dx90.vtx", ".dx80.vtx", ".sw.vtx", ".phy"]
MATERIAL_DIRS = ["sentry1", "sentry2", "sentry3", "dispenser", "toolbox", "teleporter"]
# Shared textures those materials point to outside their own folders.
EXTRA_TEXTURES = [
    "models/effects/flat_normal",
    "models/lightwarps/weapon_lightwarp",
    "models/player/pyro/pyro_lightwarp",
    # The dispenser's metal meter (used by models/tf2c/dispenser_screen.mdl)
    "vgui/dispenser_meter_bg_blue",
    "vgui/dispenser_meter_arrow",
]
SOUNDS = [
    "sentry_shoot", "sentry_shoot2", "sentry_shoot3", "sentry_rocket", "sentry_spot",
    "sentry_empty", "sentry_explode", "dispenser_generate_metal", "dispenser_heal",
    "teleporter_send", "teleporter_receive", "teleporter_ready", "teleporter_explode",
    "wrench_hit_build_success1", "wrench_hit_build_success2", "wrench_hit_build_fail",
    "sentry_finish", "sentry_scan", "sentry_scan2", "sentry_scan3",
    "dispenser_idle", "dispenser_explode",
    "teleporter_spin", "teleporter_spin2", "teleporter_spin3",
]

# Material proxies L4D2 has. Anything else is TF2-only (cloak, team glow...) and is dropped.
KNOWN_PROXIES = {
    "texturescroll", "animatedtexture", "sine", "linearramp", "equals", "add",
    "multiply", "subtract", "divide", "uniformnoise", "gaussiannoise", "clamp",
    "texturetransform", "exponential", "abs", "lessorequal", "selectfirstifnonzero",
}
TF2_ONLY_PARAMS = re.compile(r'^\s*"?\$(cloakpassenabled|cloakfactor|cloakcolortint|refractamount)"?\s.*$', re.I | re.M)


class Vpk:
    """Minimal reader for Source VPK v1/v2 directory files."""

    def __init__(self, dir_path):
        self.path = dir_path
        self.entries = {}
        with open(dir_path, "rb") as f:
            sig, ver, tree = struct.unpack("<III", f.read(12))
            assert sig == 0x55AA1234, f"{dir_path} is not a VPK"
            self.data_base = (12 if ver == 1 else 28) + tree
            if ver == 2:
                f.read(16)
            while ext := self._cstr(f):
                while (folder := self._cstr(f)):
                    while (name := self._cstr(f)):
                        _crc, pre, arc, off, length, _term = struct.unpack("<IHHIIH", f.read(18))
                        preload = f.read(pre)
                        path = (f"{folder}/" if folder != " " else "") + f"{name}.{ext}"
                        self.entries[path.lower()] = (preload, arc, off, length)

    @staticmethod
    def _cstr(f):
        b = bytearray()
        while (c := f.read(1)) not in (b"\0", b""):
            b += c
        return b.decode("latin-1")

    def read(self, path):
        preload, arc, off, length = self.entries[path.lower()]
        if not length:
            return preload
        if arc == 0x7FFF:
            src, base = self.path, self.data_base + off
        else:
            src, base = self.path.replace("_dir.vpk", f"_{arc:03d}.vpk"), off
        with open(src, "rb") as g:
            g.seek(base)
            return preload + g.read(length)


# --- Sentry firing sequences -------------------------------------------------------
# TF2 plays the sentry's "fire" / "fire_empty" animations as gestures layered over its
# aim. L4D2's prop_dynamic can't layer gestures, so each sentry model gets extra
# sequences that are "idle_off" (the aiming pose, with its aim_yaw/aim_pitch layers)
# plus the TF2 fire animation as another automatic layer. They reuse sequence slots
# the plugin never plays (aim_nat, refpose), so no counts or indices change.
SENTRY_FIRE_SEQUENCES = {
    "sentry1": [("aim_nat", "tf2c_fire", "fire")],
    "sentry2": [("aim_nat", "tf2c_fire", "fire"), ("refpose", "tf2c_fire_empty", "fire_empty")],
    "sentry3": [("aim_nat", "tf2c_fire", "fire"), ("refpose", "tf2c_fire_empty", "fire_empty")],
}
SEQDESC_SIZE = 212
# mstudioseqdesc_t (v48) fields stored as offsets relative to the seqdesc itself.
SEQ_REL_FIELDS = (4, 8, 28, 60, 64, 152, 156, 160, 168, 172, 184)


def add_fire_sequences(data, model):
    jobs = SENTRY_FIRE_SEQUENCES.get(model)
    if not jobs:
        return data
    d = bytearray(data)
    rd = lambda o: struct.unpack_from("<i", d, o)[0]
    wr = lambda o, v: struct.pack_into("<i", d, o, v)

    def cstr(o):
        return d[o:d.index(b"\0", o)].decode("latin-1")

    nseq, seqi = rd(188), rd(192)
    index = {cstr(seqi + i * SEQDESC_SIZE + rd(seqi + i * SEQDESC_SIZE + 4)): i for i in range(nseq)}
    src = seqi + index["idle_off"] * SEQDESC_SIZE
    src_layers = [bytes(d[src + rd(src + 152) + k * 24: src + rd(src + 152) + (k + 1) * 24]) for k in range(rd(src + 148))]

    def append(blob):
        while len(d) % 4:
            d.append(0)
        pos = len(d)
        d.extend(blob)
        return pos

    empty = append(b"\0")
    for slot, label, layer_seq in jobs:
        dst = seqi + index[slot] * SEQDESC_SIZE
        desc = bytearray(d[src:src + SEQDESC_SIZE])
        struct.pack_into("<i", desc, 0, -dst)                       # baseptr
        for f in SEQ_REL_FIELDS:
            v = struct.unpack_from("<i", desc, f)[0]
            if v:
                struct.pack_into("<i", desc, f, src + v - dst)
        # idle_off's aim layers, then the fire animation (same flags/timing: full weight, synced)
        fire = bytearray(src_layers[0])
        struct.pack_into("<h", fire, 0, index[layer_seq])
        layers = append(b"".join(src_layers) + bytes(fire))
        name = append(label.encode() + b"\0")
        struct.pack_into("<i", desc, 4, name - dst)                 # szlabelindex
        struct.pack_into("<i", desc, 8, empty - dst)                # no activity name
        struct.pack_into("<i", desc, 16, -1)                        # activity
        struct.pack_into("<i", desc, 20, 0)                         # actweight
        struct.pack_into("<i", desc, 148, len(src_layers) + 1)      # numautolayers
        struct.pack_into("<i", desc, 152, layers - dst)             # autolayerindex
        d[dst:dst + SEQDESC_SIZE] = desc
    wr(76, len(d))                                                  # studiohdr_t.length
    return bytes(d)


# --- Sentry rocket pod recoil ------------------------------------------------------
# TF2 plays "fire_rocket" (91 frames, 3 s) as a gesture each time the level 3 sentry
# launches a rocket, on top of the aim and whatever the guns are doing. Players' games
# run prop animations themselves (client-side animation), so the server can't change
# sequence mid-recoil without restarting it. Instead sentry3 gets:
#   tf2c_guns         helper: an identity delta ("a_yaw_forward" is a zero rotation)
#                     with "fire" / "fire_empty" layers switched by a new pose
#                     parameter "tf2c_guns" (0 idle, 1 firing, 2 empty).
#   tf2c_fire_rocket  idle_off + its aim layers + fire_rocket over the whole cycle +
#                     tf2c_guns three times, in thirds of the cycle.
# The plugin plays tf2c_fire_rocket at a rate that makes one cycle 3 s, so the pod
# recoil runs at TF2's speed and the guns' 1 s fire loop plays three times at its own
# speed, and it switches the guns by pose parameter during the recoil.
# Valve's bone_setup.cpp (AddSequenceLayers) is what makes this work: layers are
# timed by the parent's cycle (remapped by start/end) or gated by a pose parameter
# (STUDIO_AL_POSE), and a layer's own layers are applied too.
STUDIO_AL_POSE = 0x4000
GUNS_POSE = "tf2c_guns"


def add_rocket_sequence(data, model):
    if model != "sentry3":
        return data
    d = bytearray(data)
    rd = lambda o: struct.unpack_from("<i", d, o)[0]
    wr = lambda o, v: struct.pack_into("<i", d, o, v)

    def cstr(o):
        return d[o:d.index(b"\0", o)].decode("latin-1")

    def append(blob):
        while len(d) % 4:
            d.append(0)
        pos = len(d)
        d.extend(blob)
        return pos

    # New pose parameter, after the existing ones (the array is moved to the end).
    npp, ppi = rd(300), rd(304)
    new_ppi = append(bytes(20 * (npp + 1)))
    for k in range(npp):
        src, dst = ppi + k * 20, new_ppi + k * 20
        d[dst:dst + 20] = d[src:src + 20]
        wr(dst, src + rd(src) - dst)
    dst = new_ppi + npp * 20
    name = append(GUNS_POSE.encode() + b"\0")
    struct.pack_into("<iifff", d, dst, name - dst, 0, 0.0, 2.0, 0.0)
    wr(300, npp + 1)
    wr(304, new_ppi)
    guns_pose = npp

    # Two new sequences: move the sequence array to the end with room for them.
    nseq, seqi = rd(188), rd(192)
    index = {cstr(seqi + i * SEQDESC_SIZE + rd(seqi + i * SEQDESC_SIZE + 4)): i for i in range(nseq)}
    nanim, animi = rd(180), rd(184)
    anim_index = {cstr(animi + a * 100 + rd(animi + a * 100 + 4)): a for a in range(nanim)}
    new_seqi = append(bytes(SEQDESC_SIZE * (nseq + 2)))

    def copied(src, dst):
        desc = bytearray(d[src:src + SEQDESC_SIZE])
        struct.pack_into("<i", desc, 0, -dst)                   # baseptr
        for f in SEQ_REL_FIELDS:
            v = struct.unpack_from("<i", desc, f)[0]
            if v:
                struct.pack_into("<i", desc, f, src + v - dst)
        return desc

    for i in range(nseq):
        dst = new_seqi + i * SEQDESC_SIZE
        d[dst:dst + SEQDESC_SIZE] = copied(seqi + i * SEQDESC_SIZE, dst)

    def layer(seq, flags=0, pose=0, start=0.0, peak=0.0, tail=0.0, end=0.0):
        return struct.pack("<hhiffff", seq, pose, flags, start, peak, tail, end)

    empty = append(b"\0")

    def finish(desc, dst, label, layers, nlayers):
        struct.pack_into("<i", desc, 4, append(label.encode() + b"\0") - dst)
        struct.pack_into("<i", desc, 8, empty - dst)            # no activity name
        struct.pack_into("<i", desc, 16, -1)                    # activity
        struct.pack_into("<i", desc, 20, 0)                     # actweight
        struct.pack_into("<i", desc, 24, 0)                     # numevents
        struct.pack_into("<i", desc, 148, nlayers)              # numautolayers
        struct.pack_into("<i", desc, 152, layers - dst)         # autolayerindex
        d[dst:dst + SEQDESC_SIZE] = desc

    # tf2c_guns: "fire"'s settings (looping delta), identity animation, gated gun layers.
    guns = nseq
    dst = new_seqi + guns * SEQDESC_SIZE
    desc = copied(seqi + index["fire"] * SEQDESC_SIZE, dst)
    anims = append(struct.pack("<h", anim_index["a_yaw_forward"]))
    struct.pack_into("<i", desc, 56, 1)                         # numblends
    struct.pack_into("<i", desc, 60, anims - dst)               # animindexindex
    struct.pack_into("<ii", desc, 68, 1, 1)                     # groupsize
    struct.pack_into("<ii", desc, 76, -1, -1)                   # paramindex
    struct.pack_into("<i", desc, 64, 0)                         # movementindex
    layers = append(layer(index["fire"], STUDIO_AL_POSE, guns_pose, 0.5, 0.5, 1.5, 1.5) +
                    layer(index["fire_empty"], STUDIO_AL_POSE, guns_pose, 1.5, 1.5, 2.5, 2.5))
    finish(desc, dst, "tf2c_guns", layers, 2)

    # tf2c_fire_rocket: idle_off and its aim layers, the pod recoil, the guns in thirds.
    rocket = nseq + 1
    src = seqi + index["idle_off"] * SEQDESC_SIZE
    src_layers = [bytes(d[src + rd(src + 152) + k * 24: src + rd(src + 152) + (k + 1) * 24])
                  for k in range(rd(src + 148))]
    dst = new_seqi + rocket * SEQDESC_SIZE
    desc = copied(src, dst)
    thirds = [layer(guns, 0, 0, k / 3, k / 3, (k + 1) / 3, (k + 1) / 3) for k in range(3)]
    layers = append(b"".join(src_layers) + layer(index["fire_rocket"]) + b"".join(thirds))
    finish(desc, dst, "tf2c_fire_rocket", layers, len(src_layers) + 4)

    wr(188, nseq + 2)
    wr(192, new_seqi)
    wr(76, len(d))                                              # studiohdr_t.length
    return bytes(d)


def clean_vmt(text):
    text = TF2_ONLY_PARAMS.sub("", text)
    match = re.search(r'"?Proxies"?\s*\{', text, re.I)
    if not match:
        return text
    # Walk the Proxies block and keep only proxies L4D2 knows.
    i, depth = match.end(), 1
    body_start = i
    while depth and i < len(text):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        i += 1
    body = text[body_start:i - 1]
    kept = []
    for m in re.finditer(r'"?([\w]+)"?\s*\{([^{}]*)\}', body):
        if m.group(1).lower() in KNOWN_PROXIES:
            kept.append(f'\t\t"{m.group(1)}"\n\t\t{{{m.group(2)}}}\n')
    block = "" if not kept else '"Proxies"\n\t{\n' + "".join(kept) + "\t}"
    return text[:match.start()] + block + text[i:]


def main():
    tf_dir, out_dir, sound_dir = sys.argv[1], sys.argv[2], sys.argv[3]
    vpks = [Vpk(os.path.join(tf_dir, f"tf2_{n}_dir.vpk")) for n in ("misc", "textures", "sound_misc")]

    def find(path):
        for v in vpks:
            if path.lower() in v.entries:
                return v.read(path)
        return None

    def write(path, data, base=None):
        dest = os.path.join(base or out_dir, *path.split("/"))
        os.makedirs(os.path.dirname(dest), exist_ok=True)
        with open(dest, "wb") as f:
            f.write(data)

    count = 0
    for model in MODELS:
        for ext in MODEL_EXTS:
            path = f"models/buildables/{model}{ext}"
            data = find(path)
            if data is not None:
                if ext == ".mdl":
                    data = add_fire_sequences(data, model)
                    data = add_rocket_sequence(data, model)
                write(path, data)
                count += 1
            elif ext == ".mdl":
                sys.exit(f"missing {path}")

    prefixes = tuple(f"materials/models/buildables/{d}/" for d in MATERIAL_DIRS)
    for v in vpks:
        for path in v.entries:
            if not path.startswith(prefixes):
                continue
            data = v.read(path)
            if path.endswith(".vmt"):
                data = clean_vmt(data.decode("latin-1")).encode("latin-1")
            write(path, data)
            count += 1

    for tex in EXTRA_TEXTURES:
        path = f"materials/{tex}.vtf"
        data = find(path)
        if data is None:
            sys.exit(f"missing {path}")
        write(path, data)
        count += 1

    for name in SOUNDS:
        path = f"sound/weapons/{name}.wav"
        data = find(path)
        if data is None:
            sys.exit(f"missing {path}")
        write(f"sound/tf2c/{name}.wav", data, sound_dir)
        count += 1

    write("addoninfo.txt", (
        '"AddonInfo"\n{\n'
        '\t"addonSteamAppID"\t"550"\n'
        '\t"addontitle"\t"TF2 Classes: Engineer Buildings"\n'
        '\t"addonversion"\t"1.0"\n'
        '\t"addonauthor"\t"TF2 Classes mod team"\n'
        '\t"addonDescription"\t"TF2 sentry, dispenser and teleporter models for the TF2 Classes SourceMod plugins."\n'
        '\t"addonContent_Prop"\t"1"\n'
        '}\n').encode())
    print(f"wrote {count} files to {out_dir}")


main()
