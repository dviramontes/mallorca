(
~leadSamples = [
	Platform.resourceDir +/+ "sounds/196906__ionicsmusic__race-robot-navigator.wav",
	Platform.resourceDir +/+ "sounds/a11wlk01.wav"
];

~glide = 0.06;
~vibrato = 0.25;
~formant = 1;
~breath = 0.1;
~echo = 0.25;

~scale = [9, 12, 14, 16, 19, 21, 24];
~drift = 0.15;
~rests = 0.15;

~leadOut = 4;

s.waitForBoot {
	var semitones = [9, 11, 0, 2, 4, 5, 7];
	var path = ~leadSamples.detect { |file| File.exists(file) };
	var frames, window, loud, spots, samples, out = ~leadOut;
	var degree = 2, phrase, step = 0, serial = 0, roll, release;

	"mallorca: lead sample %".format(path).postln;

	roll = {
		if(~rests.coin) { nil } {
			degree = (degree + [-2, -1, -1, 1, 1, 2].choose).fold(0, ~scale.size - 1);
			degree;
		};
	};
	phrase = { roll.value } ! 8;

	SynthDef(\mallorcaLeadVoice, { |out = 0, buf, freq = 440, gate = 0, level = 0.5, pos = 0,
		glide = 0.06, vibrato = 0.25, formant = 1, breath = 0.1, echo = 0.25|
		var env = EnvGen.kr(Env.asr(0.02, 1, 0.12), gate);
		var pitch = Lag.kr(freq.log, glide).exp
			* (SinOsc.kr(5.3) * vibrato * Lag.kr(gate, 0.6)).midiratio;
		var trig = Impulse.ar(pitch);
		var scatter = TRand.ar(-1, 1, trig) * breath * 0.001 / BufDur.kr(buf);
		var place = Latch.ar(K2A.ar(pos + (LFNoise2.kr(0.7) * 0.015 / BufDur.kr(buf))),
			Impulse.ar(5) + Changed.ar(K2A.ar(pos)));
		var sig = GrainBuf.ar(1, trig, (2 / pitch).max(0.022), buf, formant,
			(place + scatter).clip(0, 1), 2, 0, -1, 256);
		sig = CombC.ar(LeakDC.ar(sig), 0.05, 1 / pitch, 0.2);
		sig = sig * (0.25 / Amplitude.kr(sig, 0.01, 0.2).max(0.02));
		sig = HPF.ar(sig.tanh, 180) * env * Lag.kr(level, 0.03);
		sig = sig + (CombC.ar(sig, 0.5, [0.31, 0.43], 2.2) * echo);
		sig = FreeVerb2.ar(sig[0], sig[1], echo.clip(0, 1) * 0.8, 0.8, 0.4);
		Out.ar(out, Limiter.ar(sig * 0.7, 0.8));
	}).add;

	SynthDef(\mallorcaLeadSynth, { |out = 0, freq = 440, gate = 0, level = 0.5, pos = 0.5,
		glide = 0.06, vibrato = 0.25, echo = 0.25|
		var env = EnvGen.kr(Env.adsr(0.015, 0.25, 0.7, 0.18), gate);
		var pitch = Lag.kr(freq.log, glide).exp
			* (SinOsc.kr(5.3) * vibrato * Lag.kr(gate, 0.6)).midiratio;
		var saws = Saw.ar(pitch * [-0.11, -0.05, 0, 0.06, 0.1].midiratio) * 0.2;
		var sig = [saws[[0, 2, 3]].sum, saws[[1, 2, 4]].sum]
			+ (Pulse.ar(pitch * 0.5, SinOsc.kr(0.3).range(0.3, 0.5)) * 0.12);
		sig = RLPF.ar(sig, (pitch * (1.5 + (Lag.kr(pos, 0.1) * 9)) * (0.6 + env)).clip(80, 14000), 0.35);
		sig = HPF.ar((sig * 1.4).tanh, 180) * env * Lag.kr(level, 0.03);
		sig = sig + (CombC.ar(sig, 0.5, [0.31, 0.43], 2.2) * echo);
		sig = FreeVerb2.ar(sig[0], sig[1], echo.clip(0, 1) * 0.8, 0.8, 0.4);
		Out.ar(out, Limiter.ar(sig * 0.7, 0.8));
	}).add;

	if(out + 2 > s.options.numOutputBusChannels) {
		"mallorca: only % outputs, so the lead plays on 1/2".format(
			s.options.numOutputBusChannels).postln;
		out = 0;
	};

	~leadVoices !? { ~leadVoices.do(_.free) };
	~leadVoices = nil;
	~leadBuffer !? { ~leadBuffer.free };
	~leadBuffer = Buffer.readChannel(s, path, 0, 20 * 44100, channels: [0]);
	s.sync;
	~leadBuffer.normalize(0.9);
	s.sync;

	~leadBuffer.loadToFloatArray(action: { |array| samples = array });
	while { samples.isNil } { 0.05.wait };
	window = (~leadBuffer.sampleRate * 0.03).asInteger;
	frames = (0, window .. samples.size - window - 1);
	loud = frames.collect { |at| (samples[at .. at + window - 1].squared.mean).sqrt };
	spots = frames.select { |at, i| loud[i] > (loud.maxItem * 0.25) };
	spots = spots.collect { |at| at + (window / 2) / samples.size };

	~leadVoices = [
		Synth(\mallorcaLeadVoice, [out: out, buf: ~leadBuffer]),
		Synth(\mallorcaLeadSynth, [out: out])
	];

	release = { ~leadVoices !? { ~leadVoices.do(_.set(\gate, 0)) } };

	OSCdef(\mallorcaLead, { |msg|
		var mode, note, octave, position, length, level, semitone, index;
		if(msg.size < 7) {
			"mallorca: /l needs 6 values, as in =l61.5ikr".warn;
		} {
			#mode, note, octave, position, length, level = msg[1..6];
			if(note.inclusivelyBetween(10, 16)) {
				semitone = semitones[note - 10];
			} {
				index = step % phrase.size;
				if(~drift.coin) { phrase[index] = roll.value };
				phrase[index] !? { semitone = ~scale.clipAt(phrase[index]) };
				step = step + 1;
			};
			case
			{ mode == 0 } { serial = serial + 1; s.makeBundle(0.05, { release.value }) }
			{ semitone.notNil and: { ~leadVoices.notNil } } {
				mode = mode.clip(1, 2);
				serial = serial + 1;
				s.makeBundle(0.05, {
					~leadVoices[2 - mode].set(\gate, 0);
					~leadVoices[mode - 1].set(
						\freq, (octave * 12 + semitone).midicps,
						\pos, if(mode == 1) {
							spots[(position / 35 * (spots.size - 1)).round.asInteger]
						} { position / 35 },
						\level, level / 35, \glide, ~glide, \vibrato, ~vibrato,
						\formant, ~formant, \breath, ~breath, \echo, ~echo,
						\gate, 1
					);
				});
				{ |mine|
					SystemClock.sched(0.05 * (80 ** (length / 35)), {
						if(mine == serial) { s.makeBundle(0.05, { release.value }) };
						nil;
					});
				}.value(serial);
			};
		};
	}, '/l');

	CmdPeriod.doOnce { ~leadVoices = nil };

	"mallorca: listening for /l on port %".format(NetAddr.langPort).postln;
};
)
