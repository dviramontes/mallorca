(
~timeout = 10;

~sub = 0.8;
~drive = 2;
~bright = 3;

~riff = [1, 1, 2, 3/4, 4/3];
~accents = [1, 0.55, 0.8, 0.65, 0.9];
~lengths = [0.3, 0.14, 0.18, 0.16, 0.26];
~slides = [0.01, 0.01, 0.01, 0.07, 0.03];

s.waitForBoot {
	var player, section = 0, serial = 0;
	var sections, start, stop, groove, step = 0;
	var clock = TempoClock(1);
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
		var low = SinOsc.ar(pitch * 0.5) * sub;
		var wet;
		body = (body * 0.5 * drive).tanh / drive.max(1).sqrt;
		low = (low * drive).tanh / drive.max(1).sqrt;
		wet = HPF.ar(FreeVerb2.ar(body[0], body[1], 1, 0.6), 200) * 0.2;
		Out.ar(out, Limiter.ar(LeakDC.ar((body * 0.35) + wet + (low * 0.4)) * amp, 0.9));
	}).add;
	s.sync;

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
			~line = Synth(\mallorcaLine, [freq: ~ref, hum: 0]);
			section = 4;
			step = 0;
		};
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

	~lineStop !? { ~lineStop.value };
	~lineStop = { serial = serial + 1; stop.value };

	OSCdef(\mallorcaLine, { |msg|
		var which, note, octave, level;
		if(msg.size < 5) {
			"mallorca: /p needs 4 values, as in =p43A4r".warn;
		} {
			#which, note, octave, level = msg[1..4];
			if(note.inclusivelyBetween(10, 16) and: {
				(which < 4) or: { section != 4 } or: { step % ~riff.size == 0 }
			}) {
				~ref = (octave * 12 + semitones[note - 10]).midicps;
			};
			which = which.clip(0, 4);
			case
			{ which == 0 } { stop.value }
			{ which == 4 } { groove.value(level) }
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

	CmdPeriod.doOnce { player = nil; ~line = nil; section = 0 };

	"mallorca: listening for /p on port %".format(NetAddr.langPort).postln;
};
)
