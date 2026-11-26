class_name SynthBank
extends RefCounted
## SynthBank —— V19 程序化合成音库（零外部素材，零授权风险）。
##
## 所有音效均在运行时用 GDScript 生成 16-bit PCM 并打包为 AudioStreamWAV，
## 不加载任何外部 wav/ogg/mp3，因此不存在第三方授权问题。
##
## 设计方向：「夜里的山河档案室」——低照度、旧木桌、纸墨气息；
## 声音克制、远、暖，不喧宾夺主。

const SR: int = 22050
const PI: float = 3.141592653589793

# ---------------------------------------------------------------- 基础工具

static func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in range(samples.size()):
		var v: float = clampf(samples[i], -1.0, 1.0)
		var s16: int = int(v * 32767.0)
		bytes[i * 2] = s16 & 0xFF
		bytes[i * 2 + 1] = (s16 >> 8) & 0xFF
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = SR
	w.stereo = false
	w.data = bytes
	w.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return w


static func _white(count: int, seed: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var a := PackedFloat32Array()
	a.resize(count)
	for i: int in range(count):
		a[i] = rng.randf_range(-1.0, 1.0)
	return a


static func _brown(count: int, seed: int) -> PackedFloat32Array:
	var white := _white(count, seed)
	var out := PackedFloat32Array()
	out.resize(count)
	var last: float = 0.0
	for i: int in range(count):
		last = (last + 0.02 * white[i]) / 1.02
		out[i] = last * 3.5
	return out


static func _lowpass(samples: PackedFloat32Array, alpha: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(samples.size())
	var y: float = 0.0
	for i: int in range(samples.size()):
		y = y + alpha * (samples[i] - y)
		out[i] = y
	return out

# ---------------------------------------------------------------- 具体音效

static func room_ambience() -> AudioStreamWAV:
	## 研究室底噪：低通棕噪（夜风穿窗）+ 极弱 55Hz 木房低频嗡鸣。8 秒循环。
	var dur: float = 8.0
	var n: int = int(dur * SR)
	var noise := _brown(n, 20261126)
	noise = _lowpass(noise, 0.08)
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SR)
		var hum: float = 0.012 * sin(2.0 * PI * 55.0 * t)
		var breath: float = 0.5 + 0.5 * sin(2.0 * PI * 0.13 * t)
		out[i] = noise[i] * 0.09 * breath + hum
	var w := _make_wav(out)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_begin = 0
	w.loop_end = n
	return w


static func ui_click() -> AudioStreamWAV:
	## 纸张轻翻 / 木扣按下：60ms 方波 660Hz
	var dur: float = 0.06
	var n: int = int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SR)
		var carrier: float = sign(sin(2.0 * PI * 660.0 * t))
		var decay: float = exp(-float(i) / (0.012 * float(SR)))
		out[i] = carrier * 0.18 * decay
	return _make_wav(out)


static func task_done() -> AudioStreamWAV:
	## 任务完成：C5+E5+G5 三音错落，钟音衰减 1.4s
	var dur: float = 1.4
	var n: int = int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_tone(out, 523.25, 0.0, 0.12, 0.9)
	_add_tone(out, 659.25, 0.09, 0.12, 0.9)
	_add_tone(out, 783.99, 0.18, 0.12, 0.9)
	return _make_wav(out)


static func _add_tone(out: PackedFloat32Array, freq: float, delay: float, amp: float, tau: float) -> void:
	var d_n: int = int(delay * SR)
	for i: int in range(d_n, out.size()):
		var t: float = float(i - d_n) / float(SR)
		var body: float = sin(2.0 * PI * freq * t) + 0.4 * sin(2.0 * PI * freq * 2.76 * t)
		var decay: float = exp(-t / tau)
		out[i] += body * amp * decay


static func map_grow() -> AudioStreamWAV:
	## 桌 A 纸图飞向桌 B 并隆起：0.9s 噪声扫频 + 低频涌起
	var dur: float = 0.9
	var n: int = int(dur * SR)
	var noise := _white(n, 4242)
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in range(n):
		var t: float = float(i) / float(SR)
		var p: float = t / dur
		var sweep: float = sin(2.0 * PI * (200.0 + 1800.0 * p) * t)
		var swell: float = sin(PI * p)
		var low_rise: float = sin(2.0 * PI * (40.0 + 60.0 * p) * t) * p
		out[i] = (noise[i] * 0.10 * sweep * swell) + (low_rise * 0.15)
	return _make_wav(out)


static func bell_chime() -> AudioStreamWAV:
	## 阶段切换：远处铜铃，2.6s 长尾
	var dur: float = 2.6
	var n: int = int(dur * SR)
	var out := PackedFloat32Array()
	out.resize(n)
	_add_partial(out, 493.88, 1.0)
	_add_partial(out, 987.77, 0.35)
	_add_partial(out, 1480.0, 0.12)
	return _make_wav(out)


static func _add_partial(out: PackedFloat32Array, freq: float, amp: float) -> void:
	for i: int in range(out.size()):
		var t: float = float(i) / float(SR)
		var decay: float = exp(-t / 1.3)
		out[i] += sin(2.0 * PI * freq * t) * amp * decay * 0.10

# ---------------------------------------------------------------- 导出

static func export_sample_wav(path: String) -> void:
	## 把 ambience + click + map_grow + task_done 串成一段 12 秒样本 wav 落盘。
	var amb := room_ambience()
	var click := ui_click()
	var grow := map_grow()
	var done := task_done()

	var mix := PackedFloat32Array()
	mix.resize(12 * SR)
	for i: int in range(mix.size()):
		mix[i] = 0.0

	var amb_f := _pcm_to_float(amb.data)
	var click_f := _pcm_to_float(click.data)
	var grow_f := _pcm_to_float(grow.data)
	var done_f := _pcm_to_float(done.data)

	for i: int in range(mix.size()):
		mix[i] = mix[i] + amb_f[i % amb_f.size()]

	_blend_into(mix, click_f, int(1.0 * SR), 0.9)
	_blend_into(mix, grow_f, int(3.0 * SR), 1.0)
	_blend_into(mix, click_f, int(5.0 * SR), 0.9)
	_blend_into(mix, done_f, int(6.5 * SR), 1.0)
	_blend_into(mix, click_f, int(9.0 * SR), 0.9)

	var wav := _write_wav_bytes(mix)
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(wav)
	f.close()


static func _pcm_to_float(data: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var n2: int = data.size() / 2
	out.resize(n2)
	for i: int in range(n2):
		var lo: int = data[i * 2]
		var hi: int = data[i * 2 + 1]
		var s16: int = (hi << 8) | lo
		if s16 >= 32768:
			s16 -= 65536
		out[i] = float(s16) / 32767.0
	return out


static func _blend_into(dst: PackedFloat32Array, src: PackedFloat32Array, offset: int, gain: float) -> void:
	for i: int in range(src.size()):
		var j: int = offset + i
		if j >= 0 and j < dst.size():
			dst[j] += src[i] * gain


static func _write_wav_bytes(samples: PackedFloat32Array) -> PackedByteArray:
	var byte_rate: int = SR * 1 * 2
	var data_bytes: int = samples.size() * 2
	var b := PackedByteArray()
	b.resize(44 + data_bytes)
	b[0] = 0x52; b[1] = 0x49; b[2] = 0x46; b[3] = 0x46
	var chunk_size: int = 36 + data_bytes
	b.encode_u32(4, chunk_size)
	b[8] = 0x57; b[9] = 0x41; b[10] = 0x56; b[11] = 0x45
	b[12] = 0x66; b[13] = 0x6D; b[14] = 0x74; b[15] = 0x20
	b.encode_u32(16, 16)
	b.encode_u16(20, 1)
	b.encode_u16(22, 1)
	b.encode_u32(24, SR)
	b.encode_u32(28, byte_rate)
	b.encode_u16(32, 2)
	b.encode_u16(34, 16)
	b[36] = 0x64; b[37] = 0x61; b[38] = 0x74; b[39] = 0x61
	b.encode_u32(40, data_bytes)
	for i: int in range(samples.size()):
		var v: float = clampf(samples[i], -1.0, 1.0)
		var s16: int = int(v * 32767.0)
		b[44 + i * 2] = s16 & 0xFF
		b[44 + i * 2 + 1] = (s16 >> 8) & 0xFF
	return b
