// Wandering just-intonation line that follows the notes in examples/h.orca.
//
// Put the cursor inside the outer parentheses and press Cmd+Return, then play
// h.orca in Mallorca. Cmd+. stops everything; evaluate again after.
//
//   =p4 section note octave level
//
//   section  0 = stop, 1 = A (fast), 2 = B (slow), 3 = A and B at random,
//            4 = bass groove, one note per message in Orca's own rhythm
//   note     A-G, the reference pitch that every ratio multiplies. No sharps:
//            OSC values lose their case.
//   octave   same numbering as Mallorca's `:` operator
//   level    0-z
//
// Each message moves the reference pitch. The line picks it up on its next note.
// Only a change of section restarts the pattern.

// Sections 1-3 adapt patterns from "Port Rondo for Marcus" (pal2020):
// https://soundcloud.com/user-998822178/port-rondo-for-marcus-pal2020/comment-1717862575

(
// Stop when no message arrives for this long, such as when Mallorca is paused.
~timeout = 10; // seconds

// Bass controls, read on every message, so you can change them while playing.
~sub = 0.8;     // sine one octave below the line, 0-1
~drive = 2;     // saturation, 1 = clean. Makes the bass audible on small speakers
~bright = 3;    // how far each note opens the filter, 0 = dark

// Section 4 steps through these lists, one entry per message. The reference note holds
// until the riff starts over. Five entries match the
// five hits of `5U8`, so the riff lands the same way in every bar.
~riff = [1, 1, 2, 3/4, 4/3];             // ratios to the reference note
~accents = [1, 0.55, 0.8, 0.65, 0.9];
~lengths = [0.3, 0.14, 0.18, 0.16, 0.26]; // seconds
~slides = [0.01, 0.01, 0.01, 0.07, 0.03]; // seconds to glide into each note

s.waitForBoot {
	var player, section = 0, serial = 0;
	var sections, start, stop, groove, step = 0;
	// One beat per second, so the pattern durations are in seconds.
	var clock = TempoClock(1);
	// Semitones above C for the note letters, which arrive as A = 10 to G = 16.
	var semitones = [9, 11, 0, 2, 4, 5, 7];

	~ref = 220;

	SynthDef(\mallorcaLine, { |out = 0, freq = 220, lagtime = 0.2, dur = 0.5, t_trig = 0,
		level = 0.5, gate = 1, sub = 0.8, drive = 2, bright = 3, hum = 0.15|
		var pitch = Lag.kr(freq.log, lagtime).exp;
		var env = EnvGen.kr(Env.perc(0.01, 1, 1, -3), t_trig, timeScale: dur * 1.5);
		var fade = EnvGen.kr(Env.asr(0.01, 1, 0.5), gate, doneAction: 2);
		var amp = (hum + ((1 - hum) * env)) * Lag.kr(level, 0.02) * fade;
		var tone = LFTri.ar(pitch * [0.998, 1.002]) + (0.4 * Saw.ar(pitch * [1.001, 0.999]));
		var body = RLPF.ar(tone, (pitch * (1.5 + (env * bright))).clip(40, 12000), 0.6);
		// The sub stays centered and skips the reverb, which would blur it.
		var low = SinOsc.ar(pitch * 0.5) * sub;
		var wet;
		body = (body * 0.5 * drive).tanh / drive.max(1).sqrt;
		low = (low * drive).tanh / drive.max(1).sqrt;
		wet = HPF.ar(FreeVerb2.ar(body[0], body[1], 1, 0.6), 200) * 0.2;
		Out.ar(out, Limiter.ar(LeakDC.ar((body * 0.35) + wet + (low * 0.4)) * amp, 0.9));
	}).add;
	s.sync;

	// These build new patterns each time, so they pick up the synth now playing.
	sections = (
		a: { |id|
			Pbind(*[
				type: \set,
				id: id,
				args: #[\freq, \lagtime, \dur, \t_trig],
				freq: Pfunc { topEnvironment[\ref] } * Prand([3/4, 1, 13/12, 4/3, 11/8], inf),
				lagtime: 0.2,
				delta: Prand([0.4, 0.5], inf),
				dur: Pkey(\delta),
				t_trig: 1.0,
			])
		},
		b: { |id|
			Pbind(*[
				type: \set,
				id: id,
				args: #[\freq, \lagtime, \dur, \t_trig],
				freq: Pfunc { topEnvironment[\ref] } * Prand([13/16, 1, 13/12, 9/8, 39/32, 9/7], inf),
				lagtime: Pwhite(0.2, 0.52),
				delta: Pwhite(0.8, 1.15),
				dur: Pkey(\delta),
				t_trig: 1.0,
			])
		}
	);

	stop = {
		player !? { player.stop };
		player = nil;
		~line !? { ~line.set(\gate, 0) };
		~line = nil;
		section = 0;
	};

	groove = { |level|
		if(section != 4) {
			stop.value;
			// No hum, so the gaps between notes are silent.
			~line = Synth(\mallorcaLine, [freq: ~ref, hum: 0]);
			section = 4;
			step = 0;
		};
		// A fixed latency keeps the spacing between messages intact.
		s.makeBundle(0.05, {
			~line.set(
				\freq, ~ref * ~riff.wrapAt(step),
				\lagtime, ~slides.wrapAt(step),
				\dur, ~lengths.wrapAt(step),
				\level, level / 35 * ~accents.wrapAt(step),
				\sub, ~sub, \drive, ~drive, \bright, ~bright,
				\t_trig, 1
			);
		});
		step = step + 1;
	};

	start = { |which|
		var id, pattern;
		stop.value;
		~line = Synth(\mallorcaLine, [freq: ~ref]);
		id = ~line.nodeID;
		pattern = switch(which,
			1, { sections[\a].value(id) },
			2, { sections[\b].value(id) },
			{
				Prand([
					sections[\a].value(id).finDur(30),
					sections[\b].value(id).finDur(40),
				], inf).finDur(90)
			}
		);
		player = pattern.play(clock);
		section = which;
	};

	// Evaluating the block again stops the previous player and cancels its timeouts, which
	// would otherwise silence the new synth.
	~lineStop !? { ~lineStop.value };
	~lineStop = { serial = serial + 1; stop.value };

	OSCdef(\mallorcaLine, { |msg|
		var which, note, octave, level;
		if(msg.size < 5) {
			"mallorca: /p needs 4 values, as in =p43A4r".warn;
		} {
			#which, note, octave, level = msg[1..4];
			// An empty or unknown note keeps the last reference. The groove takes a new
			// one only when the riff starts over, so each pass stays in one key.
			if(note.inclusivelyBetween(10, 16) and: {
				(which < 4) or: { section != 4 } or: { step % ~riff.size == 0 }
			}) {
				~ref = (octave * 12 + semitones[note - 10]).midicps;
			};
			which = which.clip(0, 4);
			case
			{ which == 0 } { stop.value }
			{ which == 4 } { groove.value(level) }
			// The random section ends after 90 seconds. The next message starts it again.
			{ (which != section) or: { player.isNil } or: { player.isPlaying.not } } {
				start.value(which)
			};
			if(which != 4) { ~line !? { ~line.set(\level, level / 35, \sub, ~sub, \drive, ~drive, \bright, ~bright) } };

			serial = serial + 1;
			{ |mine|
				SystemClock.sched(~timeout, { if(mine == serial) { stop.value }; nil });
			}.value(serial);
		};
	}, '/p');

	// Cmd+. frees the synth and the player, so forget them too.
	CmdPeriod.doOnce { player = nil; ~line = nil; section = 0 };

	"mallorca: listening for /p on port %".format(NetAddr.langPort).postln;
};
)
