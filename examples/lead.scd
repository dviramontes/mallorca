// Lead for Mallorca with two modes, made to run over examples/bass.scd and drums.scd.
//
// Put the cursor inside the outer parentheses and press Cmd+Return. All three sketches
// can run at once. Cmd+. stops everything; evaluate them again after.
//
//   =l6 mode note octave position length level
//
//   mode      0 = stop, 1 = a sampled voice made to sing, 2 = synth without a sample
//   note      A-G, or empty to let the sketch wander through ~scale. No sharps:
//             OSC values lose their case.
//   octave    same numbering as Mallorca's `:` operator
//   position  0-z   mode 1: where in the sample. Mode 2: dark to bright
//   length    0-z   0.05 to 4 seconds. A note that overlaps the next one slides into it
//   level     0-z
//
// Mode 1 plays short grains of the sample at the frequency of the note, so any sound,
// even speech, takes on that pitch and keeps its own vowels.
//
// Sample: "Race Robot - navigator" by Ionicsmusic, CC BY-NC 3.0 (credit, noncommercial)
// https://freesound.org/people/Ionicsmusic/sounds/196906/

(
// The first of these that exists is used. Freesound needs a login to download, so the
// sample isn't included. Without it, SuperCollider's own speech sample plays.
~leadSamples = [
	Platform.resourceDir +/+ "sounds/196906__ionicsmusic__race-robot-navigator.wav",
	Platform.resourceDir +/+ "sounds/a11wlk01.wav"
];

// Read on every message, so you can change these while playing.
~glide = 0.06;     // seconds to slide between notes
~vibrato = 0.25;   // semitones
~formant = 1;      // mode 1: size of the voice, 0.7 = giant, 1.5 = tiny
~breath = 0.1;     // mode 1: 0 = pure and robotic, 1 = noisy
~echo = 0.25;      // echo and reverb. Set to 0 to use Live's effects instead

// The melody it wanders through when the note cell is empty. A minor pentatonic goes
// with the natural notes in the grid. The phrase repeats, and each note has this
// chance of changing every time it comes around.
~scale = [9, 12, 14, 16, 19, 21, 24]; // semitones above C
~drift = 0.15;
~rests = 0.15;

// First output channel, counted from 0, so 4 means outputs 5/6. If the server has fewer
// than six outputs, the lead uses 1/2.
~leadOut = 4;

s.waitForBoot {
	var semitones = [9, 11, 0, 2, 4, 5, 7];
	var path = ~leadSamples.detect { |file| File.exists(file) };
	var frames, window, loud, spots, samples, out = ~leadOut;
	var degree = 2, phrase, step = 0, serial = 0, roll, release;

	"mallorca: lead sample %".format(path).postln;

	// A step up or down the scale from the last note, or a rest.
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
		// Moves through the sound so that held notes stay alive. It moves in steps
		// because grains from a sliding position would drift off the pitch.
		var place = Latch.ar(K2A.ar(pos + (LFNoise2.kr(0.7) * 0.015 / BufDur.kr(buf))),
			Impulse.ar(5) + Changed.ar(K2A.ar(pos)));
		var sig = GrainBuf.ar(1, trig, (2 / pitch).max(0.022), buf, formant,
			(place + scatter).clip(0, 1), 2, 0, -1, 256);
		// Rings at the note, which holds the pitch steady when the position jumps.
		sig = CombC.ar(LeakDC.ar(sig), 0.05, 1 / pitch, 0.2);
		// Some vowels hold little energy at a given pitch, so even out the level.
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

	// Evaluating the block again replaces the previous voices.
	~leadVoices !? { ~leadVoices.do(_.free) };
	~leadVoices = nil;
	~leadBuffer !? { ~leadBuffer.free };
	// GrainBuf needs a mono buffer. Twenty seconds is plenty to choose from.
	~leadBuffer = Buffer.readChannel(s, path, 0, 20 * 44100, channels: [0]);
	s.sync;
	~leadBuffer.normalize(0.9);
	s.sync;

	// Silence in the sample would mute a note, so positions only cover the louder parts.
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
			// As late as the notes, or a note still in the queue would start after the stop.
			{ mode == 0 } { serial = serial + 1; s.makeBundle(0.05, { release.value }) }
			// A rest lets the previous note finish.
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

	// Cmd+. frees the voices, so forget them too.
	CmdPeriod.doOnce { ~leadVoices = nil };

	"mallorca: listening for /l on port %".format(NetAddr.langPort).postln;
};
)
