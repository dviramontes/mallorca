(
~bpm = 120;
~prismOut = 0;
~prismShaderPort = 57130;
~prismRoot = 50;
~prismScale = [0, 2, 4, 7, 9, 11, 14];

s.waitForBoot {
	var shaderAddr = NetAddr("127.0.0.1", ~prismShaderPort);
	var bus, bed, master, stop, stopped = false;
	var lamp = 1.0, aimX = 0.0, aimY = 0.0, space = 0.32;
	var bandPans = [-0.68, -0.34, 0.0, 0.34, 0.68];
	var bandRatios = [1.0, 1.5, 2.0, 2.756, 3.98];
	var bandDecays = [1.5, 1.25, 1.1, 0.95, 0.85];
	var noteFreq = { |n|
		var idx = (n - 1).max(0);
		var deg = ~prismScale.wrapAt(idx);
		var oct = (idx div: ~prismScale.size).min(3);
		(~prismRoot + deg + (oct * 12)).midicps
	};

	~prismStop !? { ~prismStop.value };

	SynthDef(\mallorcaPrismBed, { |out = 0, gate = 1, root = 146.83, lamp = 1, aimX = 0, aimY = 0|
		var env = EnvGen.kr(Env.asr(0.25, 1, 0.8), gate, doneAction: 2);
		var ratios = [0.5, 1.0, 1.5, 2.0, 2.5];
		var pans = [-0.65, -0.32, 0.0, 0.32, 0.65];
		var pos = Lag.kr(aimX, 0.2);
		var tilt = Lag.kr(aimY, 0.2);
		var tones = ratios.collect { |r, i|
			var bandPos = i.linlin(0, 4, -1, 1);
			var focus = (1 - ((bandPos - pos).abs * 0.55)).clip(0.25, 1);
			var drift = LFNoise1.kr(0.18 + (i * 0.05)).range(0.997, 1.003);
			var amp = focus * (0.16 / (r.sqrt));
			Pan2.ar(SinOsc.ar(root * r * drift), pans[i], amp)
		}.sum;
		var cutoff = tilt.linexp(-1, 1, 650, 3800);
		var sig = LPF.ar(tones, cutoff) * Lag.kr(lamp, 0.15) * 0.35;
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

	SynthDef(\mallorcaPrismMaster, { |out = 0, inBus = 0, space = 0.32, gate = 1|
		var dry = In.ar(inBus, 2);
		var sp = Lag.kr(space, 0.2);
		var wet = FreeVerb2.ar(HPF.ar(dry[0], 140), HPF.ar(dry[1], 140), 1.0, 0.6 + (sp * 0.32), 0.28);
		var sig = dry + (wet * (0.18 + (sp * 0.55)));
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
	bed = Synth(\mallorcaPrismBed, [out: bus, root: ~prismRoot.midicps, lamp: lamp, aimX: aimX, aimY: aimY], master, \addBefore);

	OSCdef(\mallorcaPrismStepOsc, { |msg|
		var x, y, band, note, freq;
		if(msg.size >= 5) {
			x = msg[1].asInteger % 4;
			y = msg[2].asInteger % 4;
			band = msg[3].asInteger % 5;
			note = msg[4].asInteger;
			if(note > 0) {
				freq = noteFreq.(note);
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

	OSCdef(\mallorcaPrismLightOsc, { |msg|
		if(msg.size >= 5) {
			lamp = msg[1] / 35;
			aimX = (msg[2] - 18) / 17;
			aimY = (msg[3] - 18) / 17;
			space = msg[4] / 35;
			bed.set(\lamp, lamp, \aimX, aimX, \aimY, aimY);
			master.set(\space, space);
		};
	}, '/l');

	OSCdef(\mallorcaPrismAudioOut, { |msg|
		shaderAddr.sendMsg('/a', msg[3] * 2.4, msg[4] * 2.4, msg[5] * 2.8, msg[6] * 3.2);
	}, '/mallorcaPrismAudio', s.addr);

	stop = {
		if(stopped.not) {
			stopped = true;
			CmdPeriod.remove(stop);
			[\mallorcaPrismStepOsc, \mallorcaPrismLightOsc, \mallorcaPrismAudioOut].do { |k| OSCdef(k).free };
			bed.set(\gate, 0);
			master.set(\gate, 0);
			~prismStop = nil;
			SystemClock.sched(0.6, { bus.free; nil });
		};
	};
	~prismStop = stop;
	CmdPeriod.add(stop);

	"mallorca: prism listening for /s and /l on port %, sending /a to %".format(NetAddr.langPort, ~prismShaderPort).postln;
};
)
