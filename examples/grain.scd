// Granular voice for Mallorca's `=` operator.
//
// Put the cursor inside the outer parentheses and press Cmd+Return, then play
// examples/grain.orca in Mallorca. Cmd+. stops everything; evaluate again after.
//
//   =g8 voice pos pos size density pitch level length
//
//   voice    0-z   one cloud each
//   pos pos        two digits, 00 = start of the sample, zz = end
//   size     0-z   2 ms to 1 s, exponential
//   density  0-z   1 to 400 grains per second, exponential
//   pitch    0-z   semitones, c = original pitch
//   level    0-z   silent to full
//   length   0-z   Orca frames; also the glide time when a live cloud is retriggered

(
// Match the tempo shown in Mallorca's status line. OSC messages don't carry it.
~bpm = 120;

// Any WAV or unencrypted AIFF. If the file is missing, SuperCollider's speech sample
// plays instead. Ableton pack samples are encrypted, so export them from Live first.
~sample = Platform.resourceDir +/+ "sounds/big-step-groove-01-140.wav";

// Position and timing scatter. Zero makes a held position buzz at the density.
~spray = 0.01; // seconds
~jitter = 0.2; // fraction of the grain interval

s.options.memSize = 131072;

s.waitForBoot {

	var path = (~sample ? "").standardizePath;
	if(File.exists(path).not or: { path.isEmpty }) {
		if(path.notEmpty) { "mallorca: no sample at %".format(path).warn };
		path = Platform.resourceDir +/+ "sounds/a11wlk01.wav";
	};
	"mallorca: sample %".format(path).postln;

	SynthDef(\mallorcaCloud, { |out = 0, buf, gate = 1, pos = 0, size = 0.05, density = 20,
		rate = 1, level = 0, glide = 0.1, spray = 0.01, jitter = 0.2|
		var position = VarLag.kr(pos, glide);
		var grainSize = VarLag.kr(size.log, glide).exp;
		var perSecond = VarLag.kr(density.log, glide).exp;
		var trig = Impulse.ar(perSecond * LFNoise1.kr(perSecond).range(1 - jitter, 1 + jitter));
		var scatter = TRand.ar(-1, 1, trig) * spray / BufDur.kr(buf);
		// Overlapping grains add up roughly as uncorrelated noise. The 0.4 leaves
		// headroom for several clouds.
		var amp = 0.4 * VarLag.kr(level, glide) / (grainSize * perSecond).max(1).sqrt;
		var env = EnvGen.kr(Env.asr(0.01, 1, 0.15), gate, doneAction: 2);
		var sig = GrainBuf.ar(2, trig, grainSize, buf, rate, (position + scatter).wrap(0, 1),
			2, TRand.ar(-0.6, 0.6, trig), -1, 512);
		Out.ar(out, Limiter.ar(LeakDC.ar(sig * amp * env), 0.9));
	}).add;

	// GrainBuf needs a mono buffer, so read only the first channel.
	~grainBuffer = Buffer.readChannel(s, path, channels: [0]);
	s.sync;

	~clouds = IdentityDictionary.new;

	OSCdef(\mallorcaGrain, { |msg|
		var voice, posHi, posLo, size, density, pitch, level, length;
		var seconds, params, cloud;
		if(msg.size < 9) {
			"mallorca: /g needs 8 values, as in =g8........".warn;
		} {
			#voice, posHi, posLo, size, density, pitch, level, length = msg[1..8];
			seconds = length.max(1) * 60 / ~bpm / 4;
			params = [
				pos: (posHi * 36 + posLo) / 1295,
				size: 0.002 * (500 ** (size / 35)),
				density: 400 ** (density / 35),
				rate: (pitch - 12).midiratio,
				level: level / 35,
				glide: seconds,
				spray: ~spray,
				jitter: ~jitter
			];
			cloud = ~clouds[voice];
			s.makeBundle(0.05, {
				if(cloud.isNil) {
					// A new cloud starts at its values. Only retriggers glide.
					cloud = (node: Synth(\mallorcaCloud, [buf: ~grainBuffer] ++ params));
					~clouds[voice] = cloud;
				} {
					cloud.node.set(*params);
				};
			});
			// Each trigger replaces the previous end time. The margin keeps a cloud
			// alive when its next trigger arrives slightly late.
			cloud.serial = (cloud.serial ? 0) + 1;
			{ |serial|
				SystemClock.sched(seconds + 0.04, {
					if(cloud.serial == serial) {
						s.makeBundle(0.05, { cloud.node.set(\gate, 0) });
						if(~clouds[voice] === cloud) { ~clouds.removeAt(voice) };
					};
					nil;
				});
			}.value(cloud.serial);
		};
	}, '/g');

	// Cmd+. frees every synth, so forget them too.
	CmdPeriod.doOnce { ~clouds.clear };

	"mallorca: listening for /g on port %".format(NetAddr.langPort).postln;
};
)
