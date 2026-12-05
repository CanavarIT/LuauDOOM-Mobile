#!/usr/bin/env python3
"""Build a Roblox place file (.rbxlx) that runs LuauDOOM with touch controls.

Usage:
    python3 build.py --engine LuauDOOM-main.zip --wad Doom1.wad
    python3 build.py --engine LuauDOOM-main.zip --wad Doom1.wad --sfx-id 123456789

What it does (no third-party dependencies, works in Termux):
  * reads the original LuauDOOM sources (zip archive or extracted folder);
  * converts them for the stock Roblox client: `const` -> `local`,
    string requires -> instance paths;
  * applies two tiny additions the touch host needs (weapon state, text-entry flag);
  * splits Doom/Info.luau (it exceeds the 200k-character script limit);
  * embeds your WAD as base64 chunk modules;
  * writes src/host.lua and src/server.lua into the right services.
"""

import argparse
import base64
import os
import re
import sys
import zipfile
from xml.dom import minidom

HERE = os.path.dirname(os.path.abspath(__file__))
CHUNK = 150000  # base64 characters per module (must stay below 200000 and be a multiple of 4)


# ----------------------------------------------------------------------------
# Engine loading and patching
# ----------------------------------------------------------------------------
def load_engine(path):
    """Return {relative path inside LuauDOOM/: text} for every .luau file."""
    files = {}
    if os.path.isfile(path) and zipfile.is_zipfile(path):
        with zipfile.ZipFile(path) as z:
            for name in z.namelist():
                m = re.match(r"^[^/]+/LuauDOOM/(.+\.luau)$", name)
                if m:
                    files[m.group(1)] = z.read(name).decode("utf-8")
    else:
        base = os.path.join(path, "LuauDOOM")
        if not os.path.isdir(base):
            base = path
        for dirpath, _, filenames in os.walk(base):
            for fn in filenames:
                if fn.endswith(".luau"):
                    full = os.path.join(dirpath, fn)
                    rel = os.path.relpath(full, base).replace(os.sep, "/")
                    with open(full, encoding="utf-8") as f:
                        files[rel] = f.read()
    if "init.luau" not in files:
        sys.exit("error: init.luau not found; --engine must point to the LuauDOOM zip or repo folder")
    return {k: v.replace("\r\n", "\n").replace("\r", "\n") for k, v in files.items()}


def replace_once(text, old, new, what):
    if text.count(old) != 1:
        sys.exit(f"error: patch anchor for '{what}' not found exactly once (unsupported LuauDOOM version?)")
    return text.replace(old, new)


def patch_engine(files):
    """Two small additions used by the touch host."""
    init = files["init.luau"]
    init = replace_once(
        init,
        "return {\n\tinit = Init,",
        """-- Added for the mobile host: read the console player's weapon state.
const function GetWeaponState()
	const player = Setup.GetPlayers()[0]

	if player == nil then
		return nil
	end

	return player.readyweapon, player.pendingweapon, player.weaponowned
end

return {
	init = Init,
	getWeaponState = GetWeaponState,
	isTextEntry = Menu.IsSaveStringEnter,""",
        "init.luau exports",
    )
    files["init.luau"] = init

    menu = files["Interface/Menu.luau"]
    menu = replace_once(
        menu,
        "const function GetSaveStrings()",
        """-- Added for the mobile host: true while the save description is being typed.
const function IsSaveStringEnter(): boolean
	return saveStringEnter
end

const function GetSaveStrings()""",
        "Menu.IsSaveStringEnter",
    )
    menu = replace_once(
        menu,
        "\tGetSaveStrings = GetSaveStrings,\n}",
        "\tGetSaveStrings = GetSaveStrings,\n\tIsSaveStringEnter = IsSaveStringEnter,\n}",
        "Menu exports",
    )
    files["Interface/Menu.luau"] = menu


# ----------------------------------------------------------------------------
# Luau source conversion
# ----------------------------------------------------------------------------
REQ = re.compile(r'require\("([^"]+)"\)')
CONST = re.compile(r"\bconst\b")


def convert(text, dirparts, is_init):
    text = CONST.sub("local", text)
    root = "script" if is_init else "script" + ".Parent" * (len(dirparts) + 1)

    def rep(m):
        p = m.group(1)
        if p.startswith("@self/"):
            target = p[6:].split("/")
        else:
            cur = list(dirparts)
            for seg in p.split("/"):
                if seg == ".":
                    continue
                if seg == "..":
                    cur.pop()
                else:
                    cur.append(seg)
            target = cur
        return "require(" + root + "".join("." + s for s in target) + ")"

    text = REQ.sub(rep, text)
    if "@self" in text or re.search(r'require\("', text):
        sys.exit("error: unconverted require left in a module")
    for ch in text:
        if ord(ch) < 32 and ch not in "\n\t":
            sys.exit("error: control character in a source file")
    return text


# ----------------------------------------------------------------------------
# Instance tree and rbxlx writer
# ----------------------------------------------------------------------------
class Node:
    def __init__(self, cls, name, source=None):
        self.cls, self.name, self.source, self.children = cls, name, source, []

    def add(self, node):
        self.children.append(node)
        return node


_counter = [0]


def _ref():
    _counter[0] += 1
    return f"RBX{_counter[0]}"


def _xesc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def _cdata(s):
    return "<![CDATA[" + s.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def emit(node, out):
    out.append(f'<Item class="{node.cls}" referent="{_ref()}"><Properties><string name="Name">{_xesc(node.name)}</string>')
    if node.source is not None:
        out.append(f'<ProtectedString name="Source">{_cdata(node.source)}</ProtectedString>')
    out.append("</Properties>")
    for child in node.children:
        emit(child, out)
    out.append("</Item>\n")


def max_source(node):
    m = len(node.source) if node.source else 0
    for c in node.children:
        m = max(m, max_source(c))
    return m


# ----------------------------------------------------------------------------
# Main
# ----------------------------------------------------------------------------
def build_engine_tree(files):
    root = Node("ModuleScript", "LuauDOOM", convert(files["init.luau"], [], True))
    folders = {}
    for rel in sorted(files):
        if rel == "init.luau":
            continue
        parts = rel[:-5].split("/")
        if len(parts) != 2:
            sys.exit(f"error: unexpected engine layout: {rel}")
        folder, name = parts
        if folder not in folders:
            folders[folder] = root.add(Node("Folder", folder))
        text = files[rel]

        if folder == "Doom" and name == "Info":
            lines = text.split("\n")

            def block(prefix):
                start = next(i for i, l in enumerate(lines) if l.startswith(prefix))
                end = next(i for i in range(start + 1, len(lines)) if lines[i] == "}")
                return start, end

            ss, se = block("Info.states = {")
            ms, me = block("Info.mobjinfo = {")
            if not se < ms:
                sys.exit("error: unexpected Info.luau layout")
            body = lambda a, b: "\n".join(lines[a + 1:b])
            head = "--!native\n--!optimize 2\nreturn {\n"
            states_src = head + body(ss, se) + "\n}\n"
            mobj_src = head + body(ms, me) + "\n}\n"
            if re.search(r"\bInfo\.", states_src + mobj_src):
                sys.exit("error: Info tables reference Info; cannot split")
            main = lines[:ss] + ["Info.states = require(script.States)"] + lines[se + 1:ms] + ["Info.mobjinfo = require(script.Mobj)"] + lines[me + 1:]
            node = folders[folder].add(Node("ModuleScript", "Info", convert("\n".join(main), [folder], False)))
            node.add(Node("ModuleScript", "States", convert(states_src, [folder], False)))
            node.add(Node("ModuleScript", "Mobj", convert(mobj_src, [folder], False)))
        else:
            folders[folder].add(Node("ModuleScript", name, convert(text, [folder], False)))
    return root


def build_wad_folder(wad_path):
    folder = Node("Folder", "DoomWad")
    data = open(wad_path, "rb").read()
    if data[:4] not in (b"IWAD", b"PWAD"):
        sys.exit("error: this does not look like a WAD file")
    padded = data + b"\0" * ((-len(data)) % 3)
    b64 = base64.b64encode(padded).decode()
    chunks = [b64[i:i + CHUNK] for i in range(0, len(b64), CHUNK)]
    assert base64.b64decode("".join(chunks))[:len(data)] == data
    for i, c in enumerate(chunks, 1):
        folder.add(Node("ModuleScript", f"P{i:03d}", "return [==[" + c + "]==]"))
    folder.add(Node("ModuleScript", "Meta", f"return {{ size = {len(data)}, chunks = {len(chunks)} }}"))
    return folder, len(chunks)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--engine", required=True, help="LuauDOOM zip archive or repository folder")
    ap.add_argument("--wad", required=True, help="your Doom1.wad (not included in this repo)")
    ap.add_argument("--sfx-id", type=int, default=0, help="Roblox asset id of the uploaded sound atlas (optional)")
    ap.add_argument("--sfx-table", default=os.path.join("dist", "sfx_table.lua"), help="table made by tools/sfx_atlas.py")
    ap.add_argument("--out", default=os.path.join("dist", "LuauDOOM-Mobile.rbxlx"))
    args = ap.parse_args()

    files = load_engine(args.engine)
    patch_engine(files)
    engine = build_engine_tree(files)
    wad_folder, nchunks = build_wad_folder(args.wad)

    sfx_body = ""
    if args.sfx_id:
        if not os.path.isfile(args.sfx_table):
            sys.exit(f"error: {args.sfx_table} not found; run tools/sfx_atlas.py first")
        sfx_body = open(args.sfx_table, encoding="utf-8").read()
    sfx_module = f"return {{\n\tid = {args.sfx_id},\n\tById = {{\n{sfx_body}\t}},\n}}\n"

    rs = Node("ReplicatedStorage", "ReplicatedStorage")
    rs.add(engine)
    rs.add(wad_folder)
    rs.add(Node("ModuleScript", "SfxAtlas", sfx_module))

    sss = Node("ServerScriptService", "ServerScriptService")
    sss.add(Node("Script", "NoCharacter", open(os.path.join(HERE, "src", "server.lua"), encoding="utf-8").read()))

    sp = Node("StarterPlayer", "StarterPlayer")
    sps = sp.add(Node("StarterPlayerScripts", "StarterPlayerScripts"))
    sps.add(Node("LocalScript", "DoomClient", open(os.path.join(HERE, "src", "host.lua"), encoding="utf-8").read()))

    out = ['<roblox version="4">\n<Meta name="ExplicitAutoJoints">true</Meta>\n']
    for n in (Node("Workspace", "Workspace"), rs, sss, sp):
        emit(n, out)
    out.append("</roblox>")
    xml = "".join(out)

    biggest = max(max_source(n) for n in (rs, sss, sp))
    if biggest >= 200000:
        sys.exit(f"error: a script has {biggest} characters (limit is 200000)")
    minidom.parseString(xml.encode("utf-8"))  # well-formedness check

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8", newline="\n") as f:
        f.write(xml)
    print(f"modules ok, largest script: {biggest} chars")
    print(f"WAD chunks: {nchunks}, sound atlas id: {args.sfx_id or 'none'}")
    print(f"written {args.out} ({len(xml.encode()) / 1e6:.2f} MB)")


if __name__ == "__main__":
    main()
