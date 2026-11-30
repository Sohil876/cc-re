class_name RomVerifier
extends RefCounted

const PROFILE_PATHS: Array[String] = [
	"res://src/rom/profiles/usa_nes.json",
]


static func parse_hex(val: Variant) -> int:
	if val is String:
		var s: String = val.strip_edges()
		if s.begins_with("0x") or s.begins_with("0X"):
			return s.hex_to_int()
		return s.to_int()
	return int(val)


static func load_all_profiles() -> Array[Dictionary]:
	var profiles: Array[Dictionary] = []
	for path in PROFILE_PATHS:
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(text)
		if parsed is Dictionary:
			profiles.append(parsed)
	return profiles


static func verify_file(file_path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(file_path)
	if bytes.is_empty():
		return {
			"ok": false,
			"error": "Could not read ROM file (error %d)." % FileAccess.get_open_error(),
		}
	return verify_bytes(bytes)


static func verify_bytes(data: PackedByteArray) -> Dictionary:
	if data.size() < 16:
		return {"ok": false, "error": "File is too small to be a valid NES ROM."}

	# Check iNES magic: "NES\x1A"
	if data[0] != 0x4E or data[1] != 0x45 or data[2] != 0x53 or data[3] != 0x1A:
		return {"ok": false, "error": "Invalid iNES header (expected NES\\x1A)."}

	var prg_banks: int = data[4]
	var chr_banks: int = data[5]
	var flags6: int = data[6]
	var has_trainer: bool = (flags6 & 0x04) != 0

	var header_offset: int = 16 + (512 if has_trainer else 0)
	var prg_size: int = prg_banks * 16384
	var chr_size: int = chr_banks * 8192

	if data.size() < header_offset + prg_size + chr_size:
		return {"ok": false, "error": "ROM file is truncated or incomplete."}

	var prg := data.slice(header_offset, header_offset + prg_size)
	var chr := data.slice(header_offset + prg_size, header_offset + prg_size + chr_size)
	var raw_combined := data.slice(header_offset, header_offset + prg_size + chr_size)

	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(raw_combined)
	var sha256_hex: String = ctx.finish().hex_encode().to_lower()

	for profile in load_all_profiles():
		var expected_sha: String = String(profile.get("rom_sha256", "")).to_lower()
		if sha256_hex == expected_sha:
			if (
				prg_size != int(profile.get("prg_size", 0))
				or chr_size != int(profile.get("chr_size", 0))
			):
				return {"ok": false, "error": "ROM bank sizes do not match profile."}
			return {
				"ok": true,
				"profile": profile,
				"prg": prg,
				"chr": chr,
				"sha256": sha256_hex,
				"raw_ines": data,
			}

	return {
		"ok": false,
		"error":
		(
			"Unrecognized ROM (SHA-256: %s...). Currently supported: City Connection (USA NES)."
			% sha256_hex.substr(0, 12)
		),
		"sha256": sha256_hex,
	}
