(
~bpm = 120;

~sample = Platform.resourceDir +/+ "sounds/big-step-groove-01-140.wav";

~spray = 0.01;
~jitter = 0.2;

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
		var amp = 0.4 * VarLag.kr(level, glide) / (grainSize * perSecond).max(1).sqrt;
		var env = EnvGen.kr(Env.asr(0.01, 1, 0.15), gate, doneAction: 2);
		var sig = GrainBuf.ar(2, trig, grainSize, buf, rate, (position + scatter).wrap(0, 1),
			2, TRand.ar(-0.6, 0.6, trig), -1, 512);
		Out.ar(out, Limiter.ar(LeakDC.ar(sig * amp * env), 0.9));
	}).add;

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
					cloud = (node: Synth(\mallorcaCloud, [buf: ~grainBuffer] ++ params));
					~clouds[voice] = cloud;
				} {
					cloud.node.set(*params);
				};
			});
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

	CmdPeriod.doOnce { ~clouds.clear };

	"mallorca: listening for /g on port %".format(NetAddr.langPort).postln;
};
)
