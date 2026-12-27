# compiles strandhair4.hlsl and packs it into the .vcs files gmod loads
# needs fxc from the windows sdk in your PATH, run it from the addon folder: python src/build.py
import lzma, os, struct, subprocess, zlib

SHADERS = {
	"vs30": ["/T", "vs_3_0", "/D", "VERTEX=1"],
	"ps30": ["/T", "ps_3_0"],
	"vs64": ["/T", "vs_5_1", "/D", "VERTEX=1", "/D", "DX12=1"], # shaderapidx12
	"ps64": ["/T", "ps_5_0", "/D", "DX12=1"],
}

# vcs version 6 with a single combo
def pack(code):
	raw = struct.pack("<2I", 0, len(code)) + code
	data = lzma.compress(raw, lzma.FORMAT_RAW, filters=[{"id": lzma.FILTER_LZMA1, "dict_size": 1 << 16, "lc": 3, "lp": 0, "pb": 2}])
	block = b"LZMA" + struct.pack("<2I", len(raw), len(data)) + bytes([93]) + struct.pack("<I", 1 << 16) + data
	body = struct.pack("<I", 0x40000000 | len(block)) + block + b"\xff" * 4
	head = struct.pack("<7I", 6, 1, 1, 0, 0, 2, zlib.crc32(code))
	return head + struct.pack("<4I", 0, 48, 0xffffffff, 48 + len(body)) + struct.pack("<I", 0) + body

for name, args in SHADERS.items():
	subprocess.run(["fxc", "/nologo", *args, "/E", "main", "/O3", "/Fo", "out.bin", "src/strandhair4.hlsl"], check=True)
	with open("out.bin", "rb") as f: code = f.read()
	os.remove("out.bin")
	with open("shaders/fxc/strandhair4_" + name + ".vcs", "wb") as f: f.write(pack(code))
