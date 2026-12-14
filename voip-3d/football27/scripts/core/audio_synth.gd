class_name AudioSynth
extends RefCounted
## Original procedural sound design (no samples, no external audio): crowd
## "ooh", applause, chant loop, excited crowd layer, footsteps, tackle thud,
## PA chime and the menu music loop. Pure functions returning mono samples
## at RATE; AudioBank turns them into streams (in a worker thread).

const RATE := 22050


## Two-pole resonator (band-pass) state step.
static func _reso(x: float, st: PackedFloat32Array, freq: float, r: float) -> float:
	var y := x + 2.0 * r * cos(TAU * freq / RATE) * st[0] - r * r * st[1]
	st[1] = st[0]
	st[0] = y
	return y * (1.0 - r)


## Crowd "ooooh" on a near miss: voiced noise through two vowel formants with
## a rise-and-fall envelope.
static func ooh(rng: RandomNumberGenerator, dur := 1.8) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var s1 := PackedFloat32Array([0.0, 0.0])
	var s2 := PackedFloat32Array([0.0, 0.0])
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var u := t / dur
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.3
		var shift := 1.0 + 0.18 * sin(PI * minf(u * 1.4, 1.0))
		var v := _reso(lp, s1, 380.0 * shift, 0.985) * 1.0 + _reso(lp, s2, 820.0 * shift, 0.98) * 0.6
		var env := minf(t / 0.18, 1.0) * pow(clampf(1.0 - u, 0.0, 1.0), 1.4)
		out[i] = v * env
	return _normalize(out, 0.8)


## Applause: hundreds of short random claps.
static func applause(rng: RandomNumberGenerator, dur := 3.4) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var claps := int(dur * 140.0)
	for c in claps:
		var start := rng.randi_range(0, n - 400)
		var t0 := float(start) / RATE
		var env_g := minf(t0 / 0.3, 1.0) * clampf((dur - t0) / 1.4, 0.0, 1.0)
		var amp := rng.randf_range(0.15, 0.4) * env_g
		var decay := rng.randf_range(120.0, 260.0)
		var prev := 0.0
		for k in 300:
			var w := rng.randf_range(-1.0, 1.0)
			var hp := w - prev * 0.6
			prev = w
			out[start + k] += hp * amp * exp(-float(k) / RATE * decay)
	return out


## Rhythmic supporters' chant loop (clap pattern + a hummed three-note figure).
static func chant(rng: RandomNumberGenerator, dur := 4.0) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var beat := dur / 8.0
	var notes := [220.0, 220.0, 247.0, 196.0, 220.0, 220.0, 262.0, 247.0]
	var s1 := PackedFloat32Array([0.0, 0.0])
	var ph := 0.0
	for i in n:
		var t := float(i) / RATE
		var b := int(t / beat) % 8
		var tb := fmod(t, beat)
		var f: float = notes[b]
		ph += TAU * f / RATE
		var voiced := (sin(ph) + 0.5 * sin(ph * 2.0) + 0.25 * sin(ph * 3.0)) * 0.5
		var noise := rng.randf_range(-1.0, 1.0)
		var crowd := _reso(noise, s1, f * 2.0, 0.97) * 3.0
		var env := minf(tb / 0.04, 1.0) * exp(-tb * 2.2)
		var clap := 0.0
		if b % 2 == 1 and tb < 0.03:
			clap = noise * exp(-tb * 160.0) * 0.8
		out[i] = (voiced * 0.35 + crowd) * env * 0.6 + clap
	return _normalize(_loop_fade(out, int(0.05 * RATE)), 0.7)


## Brighter, busier crowd layer mixed in as play gets dangerous.
static func crowd_hot(rng: RandomNumberGenerator, dur := 5.0) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp1 := 0.0
	var lp2 := 0.0
	var s1 := PackedFloat32Array([0.0, 0.0])
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp1 += (w - lp1) * 0.28
		lp2 += (lp1 - lp2) * 0.28
		var mod := 0.7 + 0.2 * sin(TAU * 1.1 * t + 0.4) + 0.1 * sin(TAU * 3.7 * t)
		out[i] = ((lp1 - lp2 * 0.4) * 1.2 + _reso(w, s1, 520.0, 0.96) * 2.0) * mod
	return _normalize(_loop_fade(out, int(0.4 * RATE)), 0.6)


## Studs on grass: a soft low thump with a little high crunch.
static func step(rng: RandomNumberGenerator, pitch := 1.0) -> PackedFloat32Array:
	var dur := 0.07
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.08 * pitch
		out[i] = (lp * 4.0 * exp(-t * 70.0) + w * 0.12 * exp(-t * 220.0)) * 0.8
	return out


## Body-on-body tackle: dull thud plus scuff.
static func tackle(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var dur := 0.28
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var ph := 0.0
	var lp := 0.0
	for i in n:
		var t := float(i) / RATE
		ph += TAU * lerpf(90.0, 45.0, t / dur) / RATE
		var w := rng.randf_range(-1.0, 1.0)
		lp += (w - lp) * 0.15
		out[i] = sin(ph) * exp(-t * 18.0) * 0.8 + lp * 2.0 * exp(-t * 9.0) * 0.5
	return out


## Stadium PA chime: three bell tones with a short hall echo.
static func pa_chime() -> PackedFloat32Array:
	var dur := 2.4
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var tones := [[0.0, 659.25], [0.32, 523.25], [0.64, 783.99]]
	for tn: Array in tones:
		var t0: float = tn[0]
		var f: float = tn[1]
		var start := int(t0 * RATE)
		for i in range(start, n):
			var t := float(i - start) / RATE
			out[i] += (sin(TAU * f * t) + 0.3 * sin(TAU * f * 2.01 * t) + 0.12 * sin(TAU * f * 3.0 * t)) * exp(-t * 2.6) * 0.22
	var echo := int(0.11 * RATE)
	for i in range(echo, n):
		out[i] += out[i - echo] * 0.32
	return out


## Original menu loop, 110 bpm, A minor (Am–F–C–G), 4 bars: pad, bass, plucked
## arpeggio and a light drum groove.
static func music(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 110.0
	var beat := 60.0 / bpm
	var bars := 4
	var n := int(beat * 4.0 * bars * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var chords := [[57, 60, 64], [53, 57, 60], [48, 52, 55], [55, 59, 62]]   # MIDI
	var pad_lp := 0.0
	var hat_prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var bt := t / beat
		var bar := int(bt / 4.0) % bars
		var ch: Array = chords[bar]
		var tbar := fmod(bt, 4.0) * beat
		# pad
		var pad := 0.0
		for m: int in ch:
			var f := 440.0 * pow(2.0, (m - 69) / 12.0)
			pad += sin(TAU * f * t) + 0.35 * sin(TAU * f * 2.0 * t + 0.3)
		pad *= 0.07 * minf(tbar / 0.6, 1.0)
		pad_lp += (pad - pad_lp) * 0.2
		# bass on eighths
		var e := fmod(bt * 2.0, 1.0) * beat * 0.5
		var root := 440.0 * pow(2.0, (int(ch[0]) - 12 - 69) / 12.0)
		var bass := (sin(TAU * root * t) + 0.25 * sin(TAU * root * 2.0 * t)) * exp(-e * 6.0) * 0.22
		# arpeggio on sixteenths, an octave up
		var s16 := int(bt * 4.0)
		var note: int = ch[s16 % 3] + 12
		var ts := fmod(bt * 4.0, 1.0) * beat * 0.25
		var fa := 440.0 * pow(2.0, (note - 69) / 12.0)
		var arp := sin(TAU * fa * ts) * exp(-ts * 14.0) * 0.09 * (1.0 if s16 % 2 == 0 else 0.6)
		# drums
		var tb := fmod(bt, 1.0) * beat
		var bi := int(bt) % 4
		var kick := 0.0
		if bi == 0 or bi == 2:
			kick = sin(TAU * (50.0 + 90.0 * exp(-tb * 30.0)) * tb) * exp(-tb * 9.0) * 0.4
		var w := rng.randf_range(-1.0, 1.0)
		var snare := w * exp(-tb * 22.0) * 0.18 if (bi == 1 or bi == 3) else 0.0
		var te := fmod(bt * 2.0, 1.0) * beat * 0.5
		var hp := w - hat_prev
		hat_prev = w
		var hat := hp * exp(-te * 60.0) * 0.05
		out[i] = pad_lp + bass + arp + kick + snare + hat
	return _loop_fade(out, int(0.01 * RATE))


## Scales to a peak level (prevents clipping of dense layers).
static func _normalize(out: PackedFloat32Array, peak: float) -> PackedFloat32Array:
	var m := 0.0
	for v in out:
		m = maxf(m, absf(v))
	if m > 1e-6:
		var k := peak / m
		for i in out.size():
			out[i] *= k
	return out


## Seamless loop: crossfades the tail into the head and drops the tail.
static func _loop_fade(out: PackedFloat32Array, xf: int) -> PackedFloat32Array:
	var n := out.size()
	if xf <= 0 or xf * 2 >= n:
		return out
	for i in xf:
		var a := float(i) / xf
		out[i] = out[i] * a + out[n - xf + i] * (1.0 - a)
	return out.slice(0, n - xf)
