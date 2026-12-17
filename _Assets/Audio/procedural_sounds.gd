class_name ProceduralSounds
extends RefCounted
## Sounds built from math instead of recordings.

## A short band-limited noise burst with a soft attack: the "pfft" of gas leaving a suppressor.
## No sharp transient, so it adds air and character instead of crack.
static func noise_puff(
	length: float = 0.14,
	decay: float = 0.035,
	lowpass_hz: float = 2600.0,
	highpass_hz: float = 300.0,
	rng_seed: int = 1
) -> AudioStreamWAV:
	var rate: int = 44100
	var count: int = int(length * rate)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = rng_seed

	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var lp_coeff: float = 1.0 - exp(-TAU * lowpass_hz / rate)
	var hp_coeff: float = 1.0 - exp(-TAU * highpass_hz / rate)
	var attack_samples: int = maxi(int(0.004 * rate), 1)
	var low: float = 0.0
	var slow: float = 0.0

	for i: int in count:
		var noise: float = rng.randf_range(-1.0, 1.0)
		low += lp_coeff * (noise - low)  # removes the harsh top end
		slow += hp_coeff * (low - slow)  # tracks the rumble ...
		var band: float = low - slow     # ... so subtracting it removes the boom
		var envelope: float = exp(-(float(i) / rate) / decay)
		if i < attack_samples:
			envelope *= float(i) / attack_samples
		var sample: float = clampf(band * envelope * 2.0, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32767.0))

	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav