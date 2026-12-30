// rotor in SuperCollider: sine waves and stochastic beats, after Richard Devine.
//
// Every sound here is a sine, except one sampled voice. Drums are sines that fall, bend each other or feed back into
// noise. Left is the cosine and right the sine, so the sound draws itself as it plays: a
// tone is a circle, a decay is a cone, and time is depth.
//
// Put the cursor inside the outer parentheses and press Cmd+Return, then play
// stochastic.orca in Mallorca. rotor.orca works too, without the dice. Cmd+. or closing the
// window stops everything; evaluate again after. Drag in the window to turn the figure.
//
//   =r5 note a b c shape     a new figure, as in the Odin rotor
//
//   note     0-z   semitones above C1
//   a b c    0-z   harmonics, 0 = off. b turns against the others.
//   shape    0-6   hold swell waist beads gate decay silence
//
//   =d4 step density chaos burst     rolls the dice for one step
//
//   step     0-f   place in the bar of 16
//   density  0-z   how unlikely a hit may be and still play
//   chaos    0-z   0 = the same bar every time, z = nearly free. Also mutates the pattern
//                  and detunes every drum.
//   burst    0-z   chance that a hit splits into a ratchet, or starts a roll
//
//   =w3 heat fold space      bends the figure's sines, folds them, adds a room
//   =x2 slice length         loops the last moment of the output. slice counts 64ths of a
//                            beat, 0 = nothing. Short slices become a pitch. length counts
//                            Orca frames.
//   =v7 slice length pitch speed grain scatter level     a cloud of grains from the voice
//
//   slice    0-f   where to start, in 16ths of the sample
//   length   0-z   Orca frames
//   pitch    0-z   semitones, c = as recorded
//   speed    0-z   how fast to move through the sample, 0 = frozen, c = as recorded
//   grain    0-z   4 to 200 ms. Short grains buzz, long ones smear.
//   scatter  0-z   how far grains stray in place, pitch and time
//   level    0-z   silent to full
//
//   =h1 force                a kick that also spins the rotors
//   =c3 turn zoom ink        the camera. turn i faces the figure. Odd ink is a light page.

(
// Match the tempo shown in Mallorca's status line. OSC messages don't carry it.
~bpm = 120;
~rotorOut = 0;      // first output channel, counted from 0
~rotorLevel = 0.8;

// The voice, and the seconds of it to use. The dice cut that part into 16 slices, one per
// step, so with no chaos and a high density a bar plays it in order. Without the file, the
// sketch runs without a voice.
~rotorSample = (thisProcess.nowExecutingPath ? "").dirname
	+/+ "../../samples/149090__creativeheroes__control-vocoder.wav";
~rotorSampleSpan = [0, 1.25];

// How likely each drum is on each of the 16 steps. A step plays when its number, plus some
// chaos, is more than 1 - density.
~rotorOdds = (
	kick: [1, 0.1, 0.2, 0.55, 0.15, 0.1, 0.7, 0.2, 0.3, 0.6, 0.85, 0.1, 0.25, 0.5, 0.2, 0.4],
	snap: [0, 0.2, 0.1, 0.3, 1, 0.1, 0.2, 0.6, 0.1, 0.45, 0.1, 0.3, 0.9, 0.2, 0.4, 0.65],
	hiss: [0.4, 0.6, 0.9, 0.5, 0.4, 0.7, 0.9, 0.6, 0.4, 0.6, 0.9, 0.7, 0.4, 0.8, 0.9, 0.6],
	ping: [0.3, 0.5, 0.1, 0.8, 0.2, 0.4, 0.6, 0.1, 0.7, 0.2, 0.3, 0.8, 0.1, 0.5, 0.6, 0.2],
	zap:  [0.1, 0.2, 0.4, 0.1, 0.3, 0.6, 0.2, 0.5, 0.2, 0.3, 0.5, 0.1, 0.4, 0.2, 0.7, 0.5],
	voice: [0.6, 0.2, 0.5, 0.3, 0.1, 0.7, 0.3, 0.5, 0.65, 0.1, 0.4, 0.7, 0.2, 0.5, 0.3, 0.75]
);

// One SynthDef plays all five drums. freq is in Hz, or a multiple of a note from the figure when
// `tuned` is true. The sweep starts that many octaves above freq. A modulator at `ratio`
// bends the carrier by `index`, and `feedback` above 1 turns the modulator into noise.
~rotorDrums = (
	kick: (tuned: false, freq: 48, sweep: 3.4, time: 0.09, ratio: 0.5, index: 0.4, feedback: 0, decay: 0.42, amp: 0.8),
	snap: (tuned: false, freq: 185, sweep: 1.2, time: 0.03, ratio: 1.47, index: 5, feedback: 1.7, decay: 0.16, amp: 0.55),
	hiss: (tuned: false, freq: 7400, sweep: 0.2, time: 0.01, ratio: 1.31, index: 4, feedback: 2, decay: 0.04, amp: 0.36),
	ping: (tuned: true, freq: 8, sweep: 0, time: 0.01, ratio: 1.414, index: 1.6, feedback: 0, decay: 0.3, amp: 0.24),
	zap:  (tuned: true, freq: 5, sweep: 4.5, time: 0.07, ratio: 2.01, index: 2, feedback: 0.4, decay: 0.12, amp: 0.28)
);
~rotorVoiceAmp = 0.5;

s.waitForBoot {
	var names = [\kick, \snap, \hiss, \ping, \zap, \voice];
	var shapeNames = ["hold", "swell", "waist", "beads", "gate", "decay", "silence"];
	var scopeRate = 3200, scopeSize = 16384, fps = 30;
	var beat = 60 / ~bpm, frame = beat / 4, late = 0.06, base = late, tick = 0;
	var length = (scopeRate * beat).asInteger;
	var odds = ~rotorOdds.collect(_.copy), fired = (), notes = [55];
	var root = 55, harmonics = [1, 2, 0], shape = 6;
	var step = 0, density = 0, chaos = 0, burst = 0, rollUntil = 0, wire = [0, 0, 0];
	var xs = Signal.newClear(length), ys = Signal.newClear(length), scopeAt = 0;
	var turn = 0, turnGoal = 0, drag = 0, zoom = 1, zoomGoal = 1, ink = false, mouse = 0, drawing = false, drawAfter = 0;
	var bodyBus, beatBus, spinBus, loopBuf, scopeBuf, voiceBuf, sources, spinner, master, body;
	var steady, hit, speak, roll, dice, gauss, append, draw, window, view, stop, stopped = false;

	~rotorStop !? { ~rotorStop.value };

	SynthDef(\mallorcaRotorBody, { |out = 0, spinBus = 0, gate = 1, root = 55, shape = 0, bps = 2,
		heat = 0, fold = 0|
		var k = \k.kr([1, -2, 0]), level = \level.kr([0.5, 0.5, 0]);
		var b = Sweep.ar(DC.ar(0), bps);
		var env = Select.ar(shape, [
			DC.ar(1),
			0.12 + (0.88 * sin(pi * b / 2).squared),
			(0.02 + (3.9 * (b.wrap(0, 1) - 0.5).squared)).sqrt,
			0.08 + (0.92 * (sin(pi * 4 * b).abs ** 0.7)),
			Lag.ar(((b * 4).wrap(0, 1) < 0.62) * 0.94 + 0.06, 0.004),
			exp(-1.1 * b),
			DC.ar(0)
		]);
		var spin = In.kr(spinBus, 3);
		var hot = Lag.kr(heat, 0.1) * LFDNoise3.kr([1.3, 0.9, 2.1]).range(0.3, 1);
		// Each rotor bends the next one.
		var bend = SinOsc.ar(root * k.rotate(1).abs.max(0.5) * [1, 1.003, 0.998]) * hot * 4;
		// The cosine is a sine a quarter turn ahead. A negative harmonic turns backward.
		var turns = 3.collect { |i|
			var freq = (root * k[i]) + spin[i];
			SinOsc.ar(freq, bend[i] + [pi / 2, 0]) * level[i]
		}.sum;
		var amount = Lag.kr(fold, 0.1);
		var folded = sin(turns * pi * (0.5 + (amount * 3)));
		var sig = XFade2.ar(turns, folded, (amount * 4).min(1) * 2 - 1);
		sig = sig * env * (9 - b).clip(0, 1) * EnvGen.kr(Env.asr(0.004, 1, 0.004, 0), gate, doneAction: 2);
		FreeSelf.kr(A2K.kr(b) > 9);
		Out.ar(out, sig);
	}).add;

	SynthDef(\mallorcaRotorDrum, { |out = 0, freq = 100, sweep = 0, time = 0.05, ratio = 1,
		index = 0, feedback = 0, decay = 0.2, amp = 0.3, pan = 0|
		var env = EnvGen.ar(Env.perc(0.0008, decay, 1, -5), doneAction: 2);
		var f = (freq * (2 ** (sweep * EnvGen.ar(Env.perc(0, time, 1, -5))))).clip(20, 16000);
		var bend = SinOscFB.ar((f * ratio).clip(1, 18000), feedback) * index * env.sqrt;
		var sig = SinOsc.ar(f, bend + [pi / 2, 0]) * env;
		OffsetOut.ar(out, Balance2.ar(sig[0], sig[1], pan, amp));
	}).add;

	// Four grains sound at once, so the shorter they are the faster they come. The Hilbert
	// transform turns the cloud into a cosine and sine pair, so it draws a figure like the
	// rest. Turning that pair shifts every frequency in it by `shift` Hz.
	SynthDef(\mallorcaRotorVoice, { |out = 0, buf = 0, start = 0, rate = 1, speed = 1, grain = 0.03,
		scatter = 0, length = 0.1, shift = 0, amp = 0.3, pan = 0|
		var perSecond = 4 / grain;
		var trig = Impulse.ar(perSecond * LFNoise1.kr(perSecond).range(1 - (scatter * 0.8), 1));
		var stray = { TRand.ar(-1, 1, trig) * scatter };
		var place = start + Sweep.ar(DC.ar(0), speed) + (stray.value * 0.3);
		var cloud = GrainBuf.ar(1, trig, grain, buf, rate * (2 ** (stray.value * 0.7)),
			(place / BufDur.kr(buf)).wrap(0, 1), 2, 0, -1, 256);
		var pair = Hilbert.ar(cloud * 0.6), c = SinOsc.ar(shift, pi / 2), d = SinOsc.ar(shift);
		var sig = [(pair[0] * c) - (pair[1] * d), (pair[0] * d) + (pair[1] * c)];
		sig = sig * EnvGen.ar(Env.linen(0.002, (length - 0.012).max(0.005), 0.01), doneAction: 2);
		OffsetOut.ar(out, Balance2.ar(sig[0], sig[1], pan, amp));
	}).add;

	// A train of pulses that speeds up until it is a tone, or slows down until it is a rhythm.
	SynthDef(\mallorcaRotorRoll, { |out = 0, freq = 400, from = 8, to = 120, bend = 2, length = 0.5,
		amp = 0.2, pan = 0|
		var rate = XLine.ar(from, to, length);
		var pulse = Impulse.ar(rate);
		var env = Decay2.ar(pulse, 0.0006, (1.8 / rate).clip(0.006, 0.12)).clip(0, 1);
		var f = (freq * XLine.ar(1, bend, length) * Select.ar(TIRand.ar(0, 3, pulse), DC.ar([1, 1, 1.5, 2]))).clip(20, 14000);
		var sig = SinOsc.ar(f, (SinOsc.ar(f * 1.41) * env * 2) + [pi / 2, 0]) * env;
		sig = sig * EnvGen.ar(Env.linen(0.002, length - 0.012, 0.01), doneAction: 2);
		OffsetOut.ar(out, Balance2.ar(sig[0], sig[1], pan + LFNoise1.kr(6, 0.5), amp));
	}).add;

	SynthDef(\mallorcaRotorSpin, { |out = 0, t_force = 0|
		// In Hz. A hit of 35 adds about 3 turns a second, gone after 3 seconds.
		Out.kr(out, Decay.kr(t_force, 2.8) * 0.08 * [1, -1.7, 2.6]);
	}).add;

	SynthDef(\mallorcaRotorMaster, { |out = 0, bodyBus = 0, beatBus = 0, loopBuf = 0, scopeBuf = 0,
		t_loop = 0, slice = 0.05, hold = 0.2, space = 0, level = 0.8, gate = 1|
		var beats = In.ar(beatBus, 2);
		// The drums push the figure out of the way.
		var duck = 1 - (Amplitude.kr(beats.sum, 0.002, 0.12) * 1.4).clip(0, 0.75);
		var dry = (In.ar(bodyBus, 2) * 0.27 * duck) + beats;
		var frames = BufFrames.kr(loopBuf);
		var head = Phasor.ar(0, 1, 0, frames);
		var trig = T2A.ar(t_loop);
		var size = (Latch.kr(slice, t_loop) * SampleRate.ir).max(32);
		var held = Trig.ar(trig, Latch.kr(hold, t_loop));
		var at = Sweep.ar(trig, SampleRate.ir).wrap(0, size);
		var edge = (min(at, size - at) / 24).clip(0, 1);
		var looped, sig, wet, pos;
		BufWr.ar(dry, loopBuf, head);
		looped = BufRd.ar(2, loopBuf, (Latch.ar(head, trig) - size + at).wrap(0, frames), 1, 2) * edge;
		sig = XFade2.ar(dry, looped, Lag.ar(held, 0.001) * 2 - 1);
		sig = LeakDC.ar(sig * 1.2).tanh;
		// The picture is this signal, a few thousand times a second. Without the filter, noise
		// and high notes would scribble over the figure.
		pos = Phasor.ar(0, scopeRate / SampleRate.ir, 0, scopeSize);
		BufWr.ar(LPF.ar(sig, 650), scopeBuf, pos.floor);
		SendReply.kr(Impulse.kr(fps), '/mallorcaRotorScope', A2K.kr(pos));
		wet = FreeVerb2.ar(HPF.ar(sig[0], 180), HPF.ar(sig[1], 180), 1, 0.8, 0.2);
		sig = sig + (wet * Lag.kr(space, 0.2));
		Out.ar(out, Limiter.ar(sig * level, 0.9) * EnvGen.kr(Env.asr(0.01, 1, 0.3), gate, doneAction: 2));
	}).add;

	// Drawing can hold up a message by some milliseconds. This follows Orca's clock and gives the
	// delay that puts a sound on it. A jump of over a third of a frame counts as a new start.
	steady = {
		var now = thisThread.seconds;
		var due = tick + (((now - tick) / frame).round * frame);
		if((now - due).abs > (frame / 3)) { tick = now } {
			// Messages of one frame share its time.
			if(due - tick > (frame / 2)) { tick = due + ((now - due) * 0.1) };
		};
		base = (late + tick - now).max(0);
	};

	gauss = { |spread| 0.gauss(spread).clip(spread * -2.5, spread * 2.5) };

	hit = { |name, amp, delay, bend = 1, pan = 0|
		var d = ~rotorDrums[name];
		// Every parameter wanders by up to about an octave at full chaos.
		var loose = { |x, much = 1| x * (2 ** gauss.(chaos * 0.4 * much)) };
		var freq = if(d[\tuned]) { notes.choose * d[\freq] } { d[\freq] };
		s.makeBundle(base + delay, {
			Synth(\mallorcaRotorDrum, [
				out: beatBus, freq: loose.(freq * bend, if(name == \kick or: { d[\tuned] }) { 0.15 } { 1 }),
				sweep: loose.(d[\sweep]), time: loose.(d[\time]), ratio: loose.(d[\ratio], 0.6),
				index: loose.(d[\index]).min(12), feedback: d[\feedback],
				decay: loose.(d[\decay], 1.2).clip(0.01, 0.8), amp: d[\amp] * amp, pan: pan
			], sources);
		});
	};

	speak = { |slice, length, amp, delay = 0, rate = 1, speed = 1, grain = 0.03, scatter = 0,
		pan = 0, shift = 0|
		var from = ~rotorSampleSpan[0], to = ~rotorSampleSpan[1];
		s.makeBundle(base + delay, {
			Synth(\mallorcaRotorVoice, [
				out: beatBus, buf: voiceBuf, start: from + ((to - from) * slice / 16), rate: rate,
				speed: speed, grain: grain, scatter: scatter,
				length: length, shift: shift, amp: amp * ~rotorVoiceAmp, pan: pan
			], sources);
		});
	};

	roll = {
		var steps = [2, 3, 4, 6].choose, up = 0.6.coin;
		var slow = exprand(5, 14), fast = exprand(50, 260);
		var bend = 2 ** 1.5.rand2;
		s.makeBundle(base, {
			Synth(\mallorcaRotorRoll, [
				out: beatBus, freq: notes.choose * [2, 4, 8].choose, bend: bend,
				from: if(up) { slow } { fast }, to: if(up) { fast } { slow },
				length: steps * frame, amp: 0.26, pan: 0.6.rand2
			], sources);
		});
		rollUntil = Main.elapsedTime + (steps * frame);
	};

	dice = {
		names.do { |name|
			var chance = odds[name][step];
			var over = chance + gauss.(chaos * 0.35) - (1 - density);
			if(density > 0 and: { over >= 0 }) {
				var amp = (0.55 + over).min(1), pan = if(name == \kick) { 0 } { 0.7.rand2 };
				// A little late, never early.
				var drag = gauss.(chaos * 0.006).abs;
				var count = if((burst * if(name == \kick) { 0.2 } { 0.6 }).coin) {
					[2, 3, 4, 5, 6, 8].wchoose([4, 5, 5, 2, 3, 2].normalizeSum)
				} { 1 };
				// Each gap is a multiple of the last, so a ratchet speeds up or slows down.
				var ratio = [1, 0.8, 0.65, 1.3].choose;
				var gaps = count.collect { |i| ratio ** i }.normalizeSum * frame * [1, 1, 2].choose;
				var rising = 2 ** (0.3.rand2), at = 0;
				// Chaos jumps around in the sample. A ratchet repeats its slice.
				var slice = if((chaos * 0.8).coin) { 16.rand } { step };
				var shift = gauss.(chaos * 150);
				var speed = if(chaos.coin) { [0, 0.25, 0.5, -1, 2].choose } { 1 };
				var grain = 0.02 * (2 ** gauss.(chaos * 1.5));
				// A slow or frozen cloud may ring past its step.
				var hold = if(speed.abs < 1) { [1, 2, 4].choose } { 1 };
				count.do { |i|
					var loud = amp * if(count > 1) { i.linlin(0, count - 1, 0.5, 0.9) } { 1 };
					var place = (pan + (i * 0.12)).fold(-0.8, 0.8);
					if(name == \voice) {
						speak.(slice, gaps[i].max(0.02) * hold, loud, drag + at, rising ** i,
							speed, grain, chaos * 0.5, place, shift);
					} {
						hit.(name, loud, drag + at, rising ** i, place);
					};
					at = at + gaps[i];
				};
				fired[name] = [step, Main.elapsedTime];
			};
			// The pattern drifts, and is slowly pulled back to where it began.
			if((chaos * 0.12).coin) { odds[name][step] = chance.blend(1.0.rand, 0.5) };
			odds[name][step] = odds[name][step].blend(~rotorOdds[name][step], 0.03);
		};
		if(Main.elapsedTime > rollUntil and: { (burst * 0.12).coin }) { roll.value };
	};

	append = { |data|
		var new = data.clump(2).flop;
		xs = (xs ++ Signal.newFrom(new[0])).keep(length.neg);
		ys = (ys ++ Signal.newFrom(new[1])).keep(length.neg);
	};

	draw = { |w, h|
		var paper = if(ink) { Color.new255(232, 230, 224) } { Color.new255(7, 7, 12) };
		var fg = if(ink) { Color.gray(0.1) } { Color.gray(0.9) };
		var newer = if(ink) { Color.new255(170, 50, 20) } { Color.new255(255, 112, 72) };
		var older = if(ink) { Color.new255(30, 70, 140) } { Color.new255(86, 150, 235) };
		var font = Font.monospace(11);
		var a = (turn + drag).degrad, tilt = 0.3 * sin(a);
		// Depth runs from the newest sample, in front, to one beat ago.
		var depth = (Signal.series(length, 1, -1 / length) - 0.4) * 2.3;
		var px = (xs * cos(a)) + (depth * sin(a));
		var d = (depth * cos(a)) - (xs * sin(a));
		var py = (ys * cos(tilt)) - (d * sin(tilt));
		var scale = ((d * cos(tilt)) + (ys * sin(tilt)) + 3.4).max(0.4).reciprocal * 3.4 * zoom * w * 0.5;
		var sx = (px * scale) + (w / 2), sy = (py * scale.neg) + (h * 0.42);
		var period = (scopeRate / root).round.asInteger.clip(2, length - 1);
		var bands = 32, now = Main.elapsedTime, rows, cell;
		Pen.fillColor = paper;
		Pen.fillRect(Rect(0, 0, w, h));
		Pen.width = 0.5; // much faster than 1
		bands.do { |i|
			var from = (length * i / bands).asInteger, to = (length * (i + 1) / bands).asInteger.min(length - 1);
			var age = 1 - ((i + 1) / bands);
			var color = newer.blend(older, age ** 0.7), fade = (1 - age) ** 0.8 * 0.9 + 0.1;
			// Ribs from each sample to the one a period before it make the surface.
			Pen.strokeColor = color.copy.alpha_(fade * 0.5);
			// In small batches: one long path that crosses itself takes far longer to stroke.
			(from, from + 6 .. to - 1).do { |j|
				if(j >= period) { Pen.line(sx[j] @ sy[j], sx[j - period] @ sy[j - period]); Pen.stroke };
			};
			Pen.strokeColor = color.copy.alpha_(fade);
			(from, from + 4 .. to - 1).do { |j|
				(j .. min(j + 3, to - 1)).do { |m| Pen.line(sx[m] @ sy[m], sx[m + 1] @ sy[m + 1]) };
				Pen.stroke;
			};
		};
		// The dice: a bar is as tall as its odds, and the line is what a hit has to reach.
		cell = (w - 130) / 16;
		names.do { |name, r|
			var y = h - 160 + (r * 26);
			Pen.stringAtPoint(name.asString, 24 @ (y - 13), font, fg);
			16.do { |i|
				var tall = odds[name][i] * 18;
				var lit = fired[name].notNil and: { fired[name][0] == i and: { now - fired[name][1] < 0.15 } };
				Pen.fillColor = if(lit) { newer } { fg.copy.alpha_(if(i == step) { 0.6 } { 0.22 }) };
				Pen.fillRect(Rect(80 + (i * cell), y - tall, cell - 3, tall.max(1)));
			};
			Pen.fillColor = newer.copy.alpha_(0.6);
			Pen.fillRect(Rect(80, y - ((1 - density) * 18), cell * 16 - 3, 1));
		};
		rows = [
			"z = %   % Hz   %".format(
				harmonics.collect { |k, i| if(k > 0) { "e(%)".format(if(i == 1) { k.neg } { k }) } }
				.reject(_.isNil).join(" + "), root.round(0.1), shapeNames[shape]),
			"density %  chaos %  burst %".format(*[density, chaos, burst].round(0.01)),
			"heat %  fold %  space %".format(*wire.round(0.01))
		];
		rows.do { |line, i| Pen.stringAtPoint(line, 24 @ (20 + (i * 16)), font, fg) };
	};

	bodyBus = Bus.audio(s, 2);
	beatBus = Bus.audio(s, 2);
	spinBus = Bus.control(s, 3);
	loopBuf = Buffer.alloc(s, (s.sampleRate * 8).asInteger, 2);
	scopeBuf = Buffer.alloc(s, scopeSize, 2);
	if(File.exists(~rotorSample)) {
		voiceBuf = Buffer.readChannel(s, ~rotorSample, channels: [0]);
	} {
		names.remove(\voice);
		"mallorca: no voice, because there is no file at %".format(~rotorSample).warn;
	};
	s.sync;
	sources = Group(s);
	spinner = Synth(\mallorcaRotorSpin, [out: spinBus], sources, \addBefore);
	master = Synth(\mallorcaRotorMaster, [out: ~rotorOut, bodyBus: bodyBus, beatBus: beatBus,
		loopBuf: loopBuf, scopeBuf: scopeBuf, level: ~rotorLevel], sources, \addAfter);

	[sources, spinner].do { |node| NodeWatcher.register(node, true) };

	OSCdef(\mallorcaRotorFigure, { |msg|
		var k, on;
		if(msg.size < 6) {
			"mallorca: /r needs 5 values, as in =r5c1240".warn;
		} {
			steady.value;
			root = 440 * (2 ** ((msg[1] - 45) / 12));
			harmonics = msg[2..4];
			shape = msg[5] % 7;
			notes = harmonics.select(_ > 0) * root;
			if(notes.isEmpty) { notes = [root] };
			k = harmonics * [1, -1, 1];
			on = [1, 0.9, 0.4] * harmonics.collect { |x| (x > 0).binaryValue };
			s.makeBundle(base, {
				body !? { if(body.isPlaying) { body.set(\gate, 0) } };
				body = Synth(\mallorcaRotorBody, [out: bodyBus, spinBus: spinBus, root: root,
					k: k, level: on / on.sum.max(1), shape: shape, bps: ~bpm / 60,
					heat: wire[0], fold: wire[1]], sources);
				NodeWatcher.register(body, true);
			});
		};
	}, '/r');

	OSCdef(\mallorcaRotorDice, { |msg|
		if(msg.size < 5) {
			"mallorca: /d needs 4 values, as in =d40ic8".warn;
		} {
			steady.value;
			step = msg[1] % 16;
			#density, chaos, burst = msg[2..4] / 35;
			dice.value;
		};
	}, '/d');

	OSCdef(\mallorcaRotorWire, { |msg|
		if(msg.size < 4) {
			"mallorca: /w needs 3 values, as in =w3808".warn;
		} {
			steady.value;
			wire = msg[1..3] / 35;
			s.makeBundle(base + 0.001, {
				body !? { if(body.isPlaying) { body.set(\heat, wire[0], \fold, wire[1]) } };
				master.set(\space, wire[2]);
			});
		};
	}, '/w');

	OSCdef(\mallorcaRotorLoop, { |msg|
		if(msg.size < 3) {
			"mallorca: /x needs 2 values, as in =x284".warn;
		} {
			if(msg[1] > 0 and: { msg[2] > 0 }) {
				steady.value;
				s.makeBundle(base, {
					master.set(\slice, msg[1] * beat / 64, \hold, (msg[2] * frame).min(6), \t_loop, 1);
				});
			};
		};
	}, '/x');

	OSCdef(\mallorcaRotorVoice, { |msg|
		if(msg.size < 8) {
			"mallorca: /v needs 7 values, as in =v70gc6k3r".warn;
		} {
			if(voiceBuf.notNil and: { msg[2] > 0 and: { msg[7] > 0 } }) {
				steady.value;
				speak.(msg[1] % 16, msg[2] * frame, msg[7] / 35, 0, (msg[3] - 12).midiratio,
					msg[4] / 12, 0.004 * (50 ** (msg[5] / 35)), msg[6] / 35);
			};
		};
	}, '/v');

	OSCdef(\mallorcaRotorHit, { |msg|
		if(msg.size < 2) {
			"mallorca: /h needs 1 value, as in =h1c".warn;
		} {
			if(msg[1] > 0) {
				steady.value;
				hit.(\kick, (msg[1] / 20).min(1.2), 0);
				s.makeBundle(base, { spinner.set(\t_force, msg[1]) });
			};
		};
	}, '/h');

	OSCdef(\mallorcaRotorCamera, { |msg|
		if(msg.size < 4) {
			"mallorca: /c needs 3 values, as in =c3sc0".warn;
		} {
			turnGoal = (msg[1] - 18) * 5;
			zoomGoal = msg[2].linlin(0, 35, 0.4, 1.8);
			ink = msg[3].asInteger.odd;
		};
	}, '/c');

	// The server says how far it has written, and the picture fetches what is new.
	OSCdef(\mallorcaRotorScope, { |msg|
		var pos = msg[3].asInteger, new = (pos - scopeAt).wrap(0, scopeSize - 1);
		var from = scopeAt, ease = 1 - exp(-1 / fps / 0.4);
		if(msg[1] == master.nodeID and: { new > 0 }) {
			if(new > 700) { new = 700; from = (pos - new).wrap(0, scopeSize - 1) };
			new = min(new, scopeSize - from);
			scopeBuf.getn(from * 2, new * 2, append);
			scopeAt = (from + new) % scopeSize;
			turn = turn + ((turnGoal - turn) * ease);
			zoom = zoom + ((zoomGoal - zoom) * ease);
			if(drawing.not and: { Main.elapsedTime > drawAfter }) {
				drawing = true;
				{ if(stopped.not and: { view.notNil }) { view.refresh } { drawing = false } }.defer;
			};
		};
	}, '/mallorcaRotorScope', s.addr);

	stop = {
		if(stopped.not) {
			stopped = true;
			CmdPeriod.remove(stop);
			[\mallorcaRotorFigure, \mallorcaRotorDice, \mallorcaRotorWire, \mallorcaRotorLoop, \mallorcaRotorVoice,
				\mallorcaRotorHit, \mallorcaRotorCamera, \mallorcaRotorScope].do { |name| OSCdef(name).free };
			master.set(\gate, 0);
			~rotorStop = nil;
			{ if(window.notNil and: { window.isClosed.not }) { window.close } }.defer;
			// After the master has faded.
			SystemClock.sched(0.5, {
				[sources, spinner].do { |node| if(node.isPlaying) { node.free } };
				[bodyBus, beatBus, spinBus, loopBuf, scopeBuf, voiceBuf].do(_.free);
				nil
			});
		};
	};
	~rotorStop = stop;
	CmdPeriod.add(stop);

	{
		window = Window("rotor", Rect(160, 80, 700, 860));
		~rotorWindow = window;
		view = UserView(window, window.view.bounds).resize_(5);
		// Drawing blocks OSC, so it rests for longer than it worked.
		view.drawFunc = { |v|
			var start = Main.elapsedTime;
			draw.(v.bounds.width, v.bounds.height);
			drawAfter = Main.elapsedTime + ((Main.elapsedTime - start) * 1.4);
			drawing = false;
		};
		view.mouseDownAction = { |v, x| mouse = x };
		view.mouseMoveAction = { |v, x| drag = drag + ((x - mouse) * 0.4); mouse = x };
		window.onClose = stop;
		window.front;
		"mallorca: listening for /r /d /w /x /v /h and /c on port %".format(NetAddr.langPort).postln;
	}.defer;
};
)

// NetAddr.localAddr.sendMsg('/v', 0, 10, 12, 12, 20, 0, 35);