(
~kickOdds  = [1, 0, 0.2, 0,  0.1, 0.5, 0, 0.35,  0.8, 0, 0.3, 0,  0, 0.4, 0, 0.2];
~snareOdds = [0, 0, 0, 0.06,  1, 0, 0, 0.2,  0, 0.2, 0, 0,  1, 0, 0.1, 0.25];
~hatOdds   = [0.9, 0.35, 0.8, 0.4,  0.9, 0.35, 0.8, 0.5,  0.9, 0.35, 0.8, 0.4,  0.9, 0.5, 0.8, 0.6];

~swing = 0.14;
~rolls = 0.35;
~openHats = 0.3;
~kickPitch = 46;

~drumOut = 2;

s.waitForBoot {
	var names = [\hat, \snare, \kick];
	var dice = IdentityDictionary.new;
	var lastTime, interval = 0.125;
	var hit;

	names.do { |name| dice[name] = { 1.0.rand } ! 16 };

	SynthDef(\mallorcaKick, { |out = 0, amp = 0.5, freq = 46|
		var env = EnvGen.ar(Env.perc(0.002, 0.28, 1, -5), doneAction: 2);
		var sweep = EnvGen.ar(Env([freq * 5, freq * 1.6, freq], [0.02, 0.09], \exp));
		var click = HPF.ar(WhiteNoise.ar, 2000) * EnvGen.ar(Env.perc(0.0005, 0.006)) * 0.3;
		Out.ar(out, (((SinOsc.ar(sweep) * 2).tanh * env) + click) * amp ! 2);
	}).add;

	SynthDef(\mallorcaSnare, { |out = 0, amp = 0.5|
		var env = EnvGen.ar(Env.perc(0.001, 0.17, 1, -5), doneAction: 2);
		var body = SinOsc.ar([184, 331] * EnvGen.ar(Env([1.5, 1], [0.02], \exp))).sum
			* EnvGen.ar(Env.perc(0.001, 0.08)) * 0.4;
		var noise = BPF.ar(WhiteNoise.ar ! 2, 3400, 0.9) + (HPF.ar(WhiteNoise.ar ! 2, 6000) * 0.3);
		Out.ar(out, (body + (noise * env)) * amp);
	}).add;

	SynthDef(\mallorcaHat, { |out = 0, amp = 0.3, decay = 0.04, pan = 0.15|
		var env = EnvGen.ar(Env.perc(0.001, decay, 1, -5), doneAction: 2);
		var metal = Pulse.ar([317, 465, 541, 822, 1047] * 1.9, 0.5).sum * 0.2;
		var sig = HPF.ar(metal + (WhiteNoise.ar * 0.6), 7500) * env;
		Out.ar(out, Pan2.ar(sig, pan, amp));
	}).add;

	SynthDef(\mallorcaDrumBus, { |in = 0, out = 0, level = 0.7|
		var sig = In.ar(in, 2);
		sig = Compander.ar(sig, sig.sum, 0.3, 1, 0.4, 0.004, 0.09) * 1.3;
		Out.ar(out, Limiter.ar(sig * Lag.kr(level, 0.05), 0.8));
	}).add;

	~drumMaster !? { ~drumMaster.free };
	~drumBus = ~drumBus ?? { Bus.audio(s, 2) };
	s.sync;
	if(~drumOut + 2 > s.options.numOutputBusChannels) {
		"mallorca: only % outputs, so the drums play on 1/2".format(
			s.options.numOutputBusChannels).postln;
		~drumOut = 0;
	};
	~drumMaster = Synth(\mallorcaDrumBus, [in: ~drumBus, out: ~drumOut], s, \addToTail);

	hit = { |name, delay, accent = 1, open = false|
		var amp = accent * rrand(0.8, 1.0);
		s.makeBundle(0.05 + delay, {
			switch(name,
				\kick, { Synth(\mallorcaKick, [out: ~drumBus, amp: amp * 0.8, freq: ~kickPitch]) },
				\snare, { Synth(\mallorcaSnare, [out: ~drumBus, amp: amp * 0.6]) },
				\hat, { Synth(\mallorcaHat, [out: ~drumBus, amp: amp * 0.3,
					decay: if(open) { 0.24 } { rrand(0.025, 0.06) }]) }
			);
		});
	};

	OSCdef(\mallorcaDrums, { |msg, time|
		var step, densities, chaos, level, odds, late, strong;
		if(msg.size < 7) {
			"mallorca: /d needs 6 values, as in =d60iii4r".warn;
		} {
			step = msg[1] % 16;
			densities = (hat: msg[2], snare: msg[3], kick: msg[4]);
			chaos = msg[5] / 35;
			level = msg[6];
			~drumMaster.set(\level, level / 35);

			lastTime !? {
				if((time - lastTime).inclusivelyBetween(0.02, 0.5)) {
					interval = interval.blend(time - lastTime, 0.2);
				};
			};
			lastTime = time;

			odds = (hat: ~hatOdds, snare: ~snareOdds, kick: ~kickOdds);
			names.do { |name|
				var chance = odds[name].wrapAt(step);
				if(chaos.coin) { dice[name][step] = 1.0.rand };
				if((densities[name] > 0) and: {
					dice[name][step] < (chance ** (2 ** ((18 - densities[name]) / 9)))
				}) {
					strong = chance > 0.75;
					switch(name,
						\kick, { hit.value(name, 0, if(strong) { 1 } { 0.8 }) },
						\snare, { hit.value(name, 0, if(strong) { 1 } { 0.35 }) },
						\hat, {
							late = if(step.odd) { ~swing * interval } { 0 };
							hit.value(name, late, if(strong) { 1 } { 0.6 },
								(step % 4 == 2) and: { ~openHats.coin });
							if((chaos * ~rolls).coin) {
								[1/3, 2/3].do { |part, i|
									hit.value(name, late + (part * interval), 0.6 - (i * 0.15));
								};
							};
						}
					);
				};
			};
		};
	}, '/d');

	CmdPeriod.doOnce { ~drumMaster = nil };

	"mallorca: listening for /d on port %".format(NetAddr.langPort).postln;
};
)
