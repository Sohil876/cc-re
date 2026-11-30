class_name ApuOfflineBaker
extends RefCounted

const CPU_HZ: float = 1789773.0
const SAMPLE_RATE: int = 24000
const SAMPLES_PER_FRAME: int = 400  # Exact 24000 / 60 fps (100 per quarter-frame)
const HP_POLE: float = 0.993  # ~28 Hz high-pass to eliminate DC clicks

# 4 duty cycles x 8 steps, stored flat so it is a valid GDScript constant expression
const DUTY_TABLE: PackedByteArray = [
	0,
	1,
	0,
	0,
	0,
	0,
	0,
	0,
	0,
	1,
	1,
	0,
	0,
	0,
	0,
	0,
	0,
	1,
	1,
	1,
	1,
	0,
	0,
	0,
	1,
	0,
	0,
	1,
	1,
	1,
	1,
	1,
]
const TRI_TABLE: PackedByteArray = [
	15,
	14,
	13,
	12,
	11,
	10,
	9,
	8,
	7,
	6,
	5,
	4,
	3,
	2,
	1,
	0,
	0,
	1,
	2,
	3,
	4,
	5,
	6,
	7,
	8,
	9,
	10,
	11,
	12,
	13,
	14,
	15
]
const NOISE_PERIODS: PackedInt32Array = [
	4, 8, 16, 32, 64, 96, 128, 160, 202, 254, 380, 508, 762, 1016, 2034, 4068
]

static var _pulse_mix_lut: PackedFloat32Array = PackedFloat32Array()


static func _ensure_luts() -> void:
	if _pulse_mix_lut.size() == 31:
		return
	_pulse_mix_lut.resize(31)
	_pulse_mix_lut[0] = 0.0
	for i in range(1, 31):
		_pulse_mix_lut[i] = 95.88 / (8128.0 / float(i) + 100.0)


class ApuChannel:
	extends RefCounted
	var ch_id: int
	var prg: PackedByteArray
	var cpu_base: int
	var pitch_off: int
	var dur_off: int
	var seq_base: int

	var enabled: bool = false
	var done: bool = false
	var looped: bool = false
	var ch_type: int
	var double_len: bool
	var reg4000: int
	var reg4001: int
	var idx: int = 2
	var timer_frames: int = 0
	var rep_cnt: int = 0xFF

	var period: int = 0
	var phase: float = 0.0
	var duty_step: int = 0
	var tri_step: int = 0
	var lfsr: int = 1
	var env_start: bool = false
	var env_div: int = 0
	var env_decay: int = 15
	var sweep_reload: bool = true
	var sweep_div: int = 0

	func _init(
		p_ch_id: int,
		p_prg: PackedByteArray,
		p_cpu_base: int,
		p_pitch_addr: int,
		p_dur_addr: int,
		p_start_addr: int
	) -> void:
		ch_id = p_ch_id
		prg = p_prg
		cpu_base = p_cpu_base
		pitch_off = p_pitch_addr - cpu_base
		dur_off = p_dur_addr - cpu_base
		seq_base = p_start_addr - cpu_base

		var h0: int = prg[seq_base]
		var h1: int = prg[seq_base + 1]
		var h2: int = prg[seq_base + 2]
		var h3: int = prg[seq_base + 3]
		ch_type = h0 & 0x30
		double_len = (h0 & 1) != 0
		var r13: int = h1 if ch_type == 0x20 else ((h1 & 3) << 6)
		reg4000 = h2 | r13
		reg4001 = h3

	func _decode_dur(arg: int) -> int:
		var dur: int
		if arg >= 0xF0:
			dur = prg[dur_off + (arg - 0xF0)]
		else:
			dur = arg & 0x0F
			if dur == 0:
				dur = 1
		if double_len:
			dur = (dur * 2) & 0xFF
		return dur

	func step_frame() -> void:
		if done:
			return
		if timer_frames > 0:
			timer_frames -= 1
		if timer_frames > 0:
			return

		for _guard in range(32):
			var p: int = seq_base + idx * 2
			var cmd: int = prg[p]
			var arg: int = prg[p + 1]
			if cmd >= 0xA0 and cmd < 0xB0:
				var mask: int = 0x80 if ch_type == 0x20 else 0xE0
				reg4000 = (reg4000 & mask) | arg
				idx += 1
				continue
			if cmd >= 0xB0 and cmd < 0xC0:
				var low: int = cmd & 0x0F
				if low == 0x0F:
					looped = true
					idx = 2
					continue
				if rep_cnt == 0:
					rep_cnt = 0xFF
					idx += 1
				elif rep_cnt >= 0x0F:
					rep_cnt = (low - 1) & 0xFF
					idx = arg
				else:
					rep_cnt -= 1
					idx = arg
				continue
			break

		var np: int = seq_base + idx * 2
		var ncmd: int = prg[np]
		var narg: int = prg[np + 1]
		if ncmd == 0xFF:
			done = true
			enabled = false
			return

		timer_frames = _decode_dur(narg)
		idx += 1

		if ch_type == 0x30:
			if ncmd < 0x10:
				period = NOISE_PERIODS[ncmd]
				enabled = true
				env_start = true
			else:
				enabled = false
		else:
			var note: int = ncmd & 0x0F
			if note >= 12 or (ncmd & 0xF0) >= 0xA0:
				enabled = false
			else:
				var hi: int = prg[pitch_off + note * 2]
				var lo: int = prg[pitch_off + note * 2 + 1]
				var octv: int = (ncmd >> 4) & 0x0F
				period = (((hi << 8) | lo) >> (octv + 1)) & 0x7FF
				enabled = true
				env_start = true
				sweep_reload = true
				duty_step = 0

	func render_frame(out: PackedInt32Array) -> void:
		out.fill(0)
		var cps: float = CPU_HZ / float(SAMPLE_RATE)
		for q in range(4):
			# Quarter-frame envelope
			var v: int = reg4000 & 0x0F
			var env_loop: bool = (reg4000 & 0x20) != 0
			if env_start:
				env_start = false
				env_decay = 15
				env_div = v
			elif env_div == 0:
				env_div = v
				if env_decay > 0:
					env_decay -= 1
				elif env_loop:
					env_decay = 15
			else:
				env_div -= 1

			# Half-frame sweep (q == 1 or 3)
			if (q == 1 or q == 3) and (ch_type == 0x00 or ch_type == 0x10):
				var sw_en: bool = (reg4001 & 0x80) != 0
				var sw_per: int = (reg4001 >> 4) & 7
				var sw_neg: bool = (reg4001 & 0x08) != 0
				var sw_sh: int = reg4001 & 7
				if sweep_div == 0 and sw_en and sw_sh > 0 and period >= 8:
					var delta: int = period >> sw_sh
					var target: int = (
						(period - delta - (1 if ch_id == 0 else 0)) if sw_neg else (period + delta)
					)
					if target >= 8 and target <= 0x7FF:
						period = target
					else:
						enabled = false
				if sweep_div == 0 or sweep_reload:
					sweep_div = sw_per
					sweep_reload = false
				else:
					sweep_div -= 1

			var vol: int = 0
			if enabled:
				if ch_type == 0x20:
					vol = 15 if (reg4000 & 0x7F) > 0 else 0
				elif (reg4000 & 0x10) != 0:
					vol = reg4000 & 0x0F
				else:
					vol = env_decay
			if vol == 0:
				continue

			var a: int = q * 100
			var b: int = a + 100
			if ch_type == 0x00 or ch_type == 0x10:
				if period < 8:
					continue
				var duty_base: int = ((reg4000 >> 6) & 3) * 8
				var sc: float = float(period + 1) * 2.0
				for i in range(a, b):
					phase += cps
					if phase >= sc:
						var st: int = int(phase / sc)
						phase -= float(st) * sc
						duty_step = (duty_step + st) & 7
					if DUTY_TABLE[duty_base + duty_step] != 0:
						out[i] = vol
			elif ch_type == 0x20:
				if period < 2:
					continue
				var sc_t: float = float(period + 1)
				for i in range(a, b):
					phase += cps
					if phase >= sc_t:
						var st_t: int = int(phase / sc_t)
						phase -= float(st_t) * sc_t
						tri_step = (tri_step + st_t) & 31
					out[i] = TRI_TABLE[tri_step]
			elif ch_type == 0x30:
				var sc_n: float = float(period)
				for i in range(a, b):
					phase += cps
					while phase >= sc_n:
						phase -= sc_n
						var fb: int = (lfsr & 1) ^ ((lfsr >> 1) & 1)
						lfsr = (lfsr >> 1) | (fb << 14)
					if (lfsr & 1) == 0:
						out[i] = vol


static func bake_track_to_wav(
	prg: PackedByteArray,
	cpu_base: int,
	pitch_addr: int,
	dur_addr: int,
	channels_spec: Array,
	out_path: String,
	max_frames: int = 4000
) -> Dictionary:
	_ensure_luts()
	var chs: Array[ApuChannel] = []
	for spec in channels_spec:
		chs.append(ApuChannel.new(int(spec[0]), prg, cpu_base, pitch_addr, dur_addr, int(spec[1])))

	var p1_buf := PackedInt32Array()
	p1_buf.resize(SAMPLES_PER_FRAME)
	var p2_buf := PackedInt32Array()
	p2_buf.resize(SAMPLES_PER_FRAME)
	var tri_buf := PackedInt32Array()
	tri_buf.resize(SAMPLES_PER_FRAME)
	var noi_buf := PackedInt32Array()
	noi_buf.resize(SAMPLES_PER_FRAME)

	var frame_chunks: Array[PackedByteArray] = []
	var frames: int = 0
	var is_loop: bool = false
	var prev_x: float = 0.0
	var prev_y: float = 0.0

	while frames < max_frames:
		var all_done: bool = true
		for ch in chs:
			ch.step_frame()
			if not ch.done:
				all_done = false
		if all_done:
			break
		if chs[0].looped and frames > 0:
			is_loop = true
			break

		var has_p1 := false
		var has_p2 := false
		var has_tri := false
		var has_noi := false
		for ch in chs:
			if ch.ch_type == 0x00:
				ch.render_frame(p1_buf)
				has_p1 = true
			elif ch.ch_type == 0x10:
				ch.render_frame(p2_buf)
				has_p2 = true
			elif ch.ch_type == 0x20:
				ch.render_frame(tri_buf)
				has_tri = true
			elif ch.ch_type == 0x30:
				ch.render_frame(noi_buf)
				has_noi = true

		var chunk := PackedByteArray()
		chunk.resize(SAMPLES_PER_FRAME * 2)
		for i in range(SAMPLES_PER_FRAME):
			var ps: int = (p1_buf[i] if has_p1 else 0) + (p2_buf[i] if has_p2 else 0)
			var po: float = _pulse_mix_lut[ps]
			var ts: float = (
				(float(tri_buf[i]) / 8227.0 if has_tri else 0.0)
				+ (float(noi_buf[i]) / 12241.0 if has_noi else 0.0)
			)
			var to: float = (159.79 / (1.0 / ts + 100.0)) if ts > 0.0 else 0.0
			var x: float = (po + to) * 1.55
			var y: float = x - prev_x + HP_POLE * prev_y
			prev_x = x
			prev_y = y
			var sample_i16: int = clampi(int(y * 32000.0), -32768, 32767)
			chunk.encode_s16(i * 2, sample_i16)
		frame_chunks.append(chunk)
		frames += 1

	var total_samples: int = frames * SAMPLES_PER_FRAME
	var pcm := PackedByteArray()
	pcm.resize(total_samples * 2)
	var write_pos: int = 0
	for chunk in frame_chunks:
		var clen: int = chunk.size()
		for j in range(clen):
			pcm[write_pos + j] = chunk[j]
		write_pos += clen

	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm
	var err: Error = wav.save_to_wav(out_path)

	return {
		"ok": err == OK,
		"error": err,
		"frames": frames,
		"samples": total_samples,
		"loop": is_loop,
		"sample_rate": SAMPLE_RATE,
	}
