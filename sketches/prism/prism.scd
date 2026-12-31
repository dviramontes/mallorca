(
~bpm = 120;
~prismOut = 0;
~prismShaderPort = 57130;
~prismRoot = 50;
~prismScale = [0, 2, 4, 7, 9, 11, 14];
~prismTopRoot = 62;
~prismTopScale = [0, 2, 4, 6, 7, 9, 11, 14, 18];
~prismTimeout = 1.2;

s.waitForBoot {
	var shaderAddr = NetAddr("127.0.0.1", ~prismShaderPort);
	var bus, bed, master, watchdog, stop, stopped = false;
	var lamp = 1.0, dim = 1.0, aimX = 0.0, aimY = 0.0, space = 0.32;
	var lastMsg = -100.0, bedOn = false;
	var bandPans = [-0.68, -0.34, 0.0, 0.34, 0.68];
	var bandRatios = [1.0, 1.5, 2.0, 2.756, 3.98];
	var bandDecays = [1.5, 1.25, 1.1, 0.95, 0.85];
	var topPans = [-0.82, -0.55, -0.27, 0.0, 0.27, 0.55, 0.82];
	var topRatios = [1.5, 2.0, 2.5, 3.0, 3.5, 4.02, 5.04];
	var topDecays = [3.8, 3.5, 3.3, 3.1, 2.9, 2.7, 2.5];
	var touch = {
		lastMsg = Main.elapsedTime;
		if(bedOn.not) {
			bedOn = true;
			bed.set(\active, 1);
		};
	};
	var noteFreq = { |root, scale, n|
		var idx = (n - 1).max(0);
		var deg = scale.wrapAt(idx);
		var oct = (idx div: scale.size).min(3);
		(root + deg + (oct * 12)).midicps
	};

	~prismStop !? { ~prismStop.value };

	SynthDef(\mallorcaPrismBed, { |out = 0, gate = 1, active = 0, root = 146.83, lamp = 1, aimX = 0, aimY = 0|
		var env = EnvGen.kr(Env.asr(0.25, 1, 0.8), gate, doneAction: 2);
		var alive = LagUD.kr(active, 0.25, 0.9);
		var ratios = [0.5, 1.0, 1.5, 2.0, 2.5];
		var pans = [-0.65, -0.32, 0.0, 0.32, 0.65];
		var pos = Lag.kr(aimX, 0.2);
		var tilt = Lag.kr(aimY, 0.2);
		var tones = ratios.collect { |r, i|
			var bandPos = i.linlin(0, 4, -1, 1);
			var focus = (1 - ((bandPos - pos).abs * 0.55)).clip(0.25, 1);
			var drift = LFNoise1.kr(0.18 + (i * 0.05)).range(0.997, 1.003);
			var amp = focus * (0.14 / (r.sqrt));
			Pan2.ar(SinOsc.ar(root * r * drift), pans[i], amp)
		}.sum;
		var cutoff = tilt.linexp(-1, 1, 650, 3800);
		var sig = LPF.ar(tones, cutoff) * Lag.kr(lamp, 0.15) * alive * 0.22;
		Out.ar(out, sig * env);
	}).add;

	SynthDef(\mallorcaPrismStep, { |out = 0, freq = 293.66, ratio = 2.0, pan = 0, decay = 1.1, amp = 0.28|
		var env = EnvGen.ar(Env.perc(0.004, decay, 1, -5), doneAction: 2);
		var hiEnv = EnvGen.ar(Env.perc(0.002, decay * 0.45, 1, -6));
		var body = SinOsc.ar(freq) + (SinOsc.ar(freq * 2.002) * 0.24 * hiEnv);
		var glass = SinOsc.ar((freq * ratio).clip(40, 14000)) * 0.22 * hiEnv;
		var click = BPF.ar(WhiteNoise.ar, (freq * 4).clip(700, 8000), 0.35)
			* EnvGen.ar(Env.perc(0.0008, 0.015)) * 0.35;
		var sig = (body + glass + click) * env;
		OffsetOut.ar(out, Pan2.ar(sig, pan, amp));
	}).add;

	SynthDef(\mallorcaPrismTopStep, { |out = 0, freq = 587.33, ratio = 2.5, pan = 0, sustain = 3.2, amp = 0.18|
		var env = EnvGen.ar(Env.new([0, 1, 0.65, 0], [0.028, sustain * 0.35, sustain * 0.65], [2, -2, -4]), doneAction: 2);
		var shimmer = SinOsc.kr(LFNoise1.kr(0.4).range(2.2, 4.8)).range(0.88, 1.0);
		var drift = LFNoise1.kr(0.35 ! 2).range(0.9985, 1.0015);
		var core = SinOsc.ar(freq * drift).sum * 0.55;
		var glass = SinOsc.ar((freq * ratio).clip(60, 15000)) * 0.18 * EnvGen.ar(Env.perc(0.018, sustain * 0.6, 1, -4));
		var air = SinOsc.ar((freq * 2.001).clip(60, 15000)) * 0.22 * shimmer;
		var sig = (core + air + glass) * env;
		OffsetOut.ar(out, Pan2.ar(sig, pan, amp));
	}).add;

	SynthDef(\mallorcaPrismMaster, { |out = 0, inBus = 0, space = 0.32, gate = 1|
		var dry = In.ar(inBus, 2);
		var sp = Lag.kr(space, 0.2);
		var wet = FreeVerb2.ar(HPF.ar(dry[0], 140), HPF.ar(dry[1], 140), 1.0, 0.65 + (sp * 0.30), 0.26);
		var sig = dry + (wet * (0.20 + (sp * 0.55)));
		var mono = sig.sum * 0.5;
		var rms = Amplitude.kr(mono, 0.01, 0.14);
		var low = Amplitude.kr(LPF.ar(mono, 260), 0.01, 0.14);
		var mid = Amplitude.kr(BPF.ar(mono, 900, 0.9), 0.01, 0.14);
		var hi = Amplitude.kr(HPF.ar(mono, 2200), 0.01, 0.10);
		SendReply.kr(Impulse.kr(60), '/mallorcaPrismAudio', [rms, low, mid, hi]);
		sig = Limiter.ar(LeakDC.ar(sig), 0.88) * EnvGen.kr(Env.asr(0.02, 1, 0.35), gate, doneAction: 2);
		Out.ar(out, sig);
	}).add;

	bus = Bus.audio(s, 2);
	s.sync;

	master = Synth(\mallorcaPrismMaster, [out: ~prismOut, inBus: bus, space: space], s, \addToTail);
	bed = Synth(\mallorcaPrismBed, [out: bus, active: 0, root: ~prismRoot.midicps, lamp: lamp, aimX: aimX, aimY: aimY], master, \addBefore);

	watchdog = Routine {
		loop {
			if(bedOn and: { Main.elapsedTime - lastMsg > ~prismTimeout }) {
				bedOn = false;
				bed.set(\active, 0);
			};
			0.2.wait;
		}
	}.play(SystemClock);

	OSCdef(\mallorcaPrismStepOsc, { |msg|
		var x, y, band, note, freq;
		if(msg.size >= 5) {
			touch.value;
			x = msg[1].asInteger % 4;
			y = msg[2].asInteger % 4;
			band = msg[3].asInteger % 5;
			note = msg[4].asInteger;
			if(note > 0) {
				freq = noteFreq.(~prismRoot, ~prismScale, note);
				s.makeBundle(0.04, {
					Synth(\mallorcaPrismStep, [
						out: bus,
						freq: freq,
						ratio: bandRatios[band],
						pan: bandPans[band],
						decay: bandDecays[band] * (0.7 + (space * 0.8)),
						amp: 0.24 * ((320 / freq) ** 0.25).clip(0.5, 1.2)
					], master, \addBefore);
				});
			};
		};
	}, '/s');

	OSCdef(\mallorcaPrismTopStepOsc, { |msg|
		var x, y, band, note, freq;
		if(msg.size >= 5) {
			touch.value;
			x = msg[1].asInteger % 4;
			y = msg[2].asInteger % 4;
			band = msg[3].asInteger % 7;
			note = msg[4].asInteger;
			if(note > 0) {
				freq = noteFreq.(~prismTopRoot, ~prismTopScale, note);
				s.makeBundle(0.04, {
					Synth(\mallorcaPrismTopStep, [
						out: bus,
						freq: freq,
						ratio: topRatios[band],
						pan: topPans[band],
						sustain: topDecays[band] * (0.85 + (space * 0.85)),
						amp: 0.14 * ((600 / freq) ** 0.30).clip(0.45, 1.1)
					], master, \addBefore);
				});
			};
		};
	}, '/t');

	OSCdef(\mallorcaPrismLightOsc, { |msg|
		if(msg.size >= 5) {
			touch.value;
			lamp = msg[1] / 35;
			aimX = (msg[2] - 18) / 17;
			aimY = (msg[3] - 18) / 17;
			space = msg[4] / 35;
			bed.set(\lamp, lamp * dim, \aimX, aimX, \aimY, aimY);
			master.set(\space, space);
		};
	}, '/l');

	OSCdef(\mallorcaPrismDimOsc, { |msg|
		if(msg.size >= 2) {
			touch.value;
			dim = msg[1] / 35;
			bed.set(\lamp, lamp * dim);
		};
	}, '/d');

	OSCdef(\mallorcaPrismAudioOut, { |msg|
		shaderAddr.sendMsg('/a', msg[3] * 2.4, msg[4] * 2.4, msg[5] * 2.8, msg[6] * 3.2);
	}, '/mallorcaPrismAudio', s.addr);

	stop = {
		if(stopped.not) {
			stopped = true;
			CmdPeriod.remove(stop);
			watchdog.stop;
			[\mallorcaPrismStepOsc, \mallorcaPrismTopStepOsc, \mallorcaPrismLightOsc, \mallorcaPrismDimOsc, \mallorcaPrismAudioOut].do { |k| OSCdef(k).free };
			bed.set(\gate, 0);
			master.set(\gate, 0);
			~prismStop = nil;
			SystemClock.sched(0.6, { bus.free; nil });
		};
	};
	~prismStop = stop;
	CmdPeriod.add(stop);

	"mallorca: prism listening for /s /t /l and /d on port %, sending /a to %".format(NetAddr.langPort, ~prismShaderPort).postln;
};
)
