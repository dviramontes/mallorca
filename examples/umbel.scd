// A flower that is also the synth. Mallorca grows it, and the drawing and the sound
// both read the same model, so nothing is synchronized after the fact.
//
// Put the cursor inside the outer parentheses and press Cmd+Return, then play
// umbel.orca, umbel-bells.orca or umbel-cells.orca in Mallorca. Cmd+. or closing the
// window stops everything; evaluate again after.
//
// Drag in the window to turn the flower, and let go while moving to keep it spinning.
// Double-click to level it again. Strikes pan to where their umbel has been turned to.
//
//   =u6 goal glide fold dust pitch level      steers the whole flower
//
//   goal     0-z   how far it grows: 0 = nothing, z = every floret
//   glide    0-z   Orca frames it takes to get there
//   fold     0-z   0 = umbels open, z = curled into nests; also closes the filter
//   dust     0-z   particles in the picture, crackle in the sound
//   pitch    0-z   semitones, c = the root below
//   level    0-z   silent to full
//
//   =k2 umbel level                           strikes one umbel
//
//   umbel    0-n   24 of them. Each owns one note of the tuning, low to high, and
//                  pans to where it is on screen. Ungrown umbels only click.
//   level    0-z   0 = rest
//
// What the model feeds the sound:
//   growth               how many notes of the drone are audible
//   segments per second  the noise burst while it grows or collapses
//   an umbel sprouting   a tick at that umbel's pitch

(
// Match the tempo shown in Mallorca's status line. OSC messages don't carry it.
~bpm = 150;

// Green light, 530 nm, lowered by 43 octaves.
~umbelRoot = 299792458 / 530e-9 / (2 ** 43); // about 64.3 Hz

// Which of the tunings below to use. Evaluate the block again after a change.
~umbelTuning = \cells;

// Ratios to the root.
//   umbels   one per umbel, low to high
//   drone    fade in one after another as the flower grows
//   dust     pitches of the crackle
//   ring     how long strikes and their glow last, 1 = short
~umbelTunings = (
	// After Arvo Part's tintinnabuli: a natural minor scale in pure ratios, seven umbels
	// to the octave, so neighboring umbels are scale steps. Umbels 0 2 4 7 9 b e g i l n
	// are the tonic triad, for the bell voice. The drone is open fifths and octaves until
	// the minor third arrives, late in the bloom.
	bells: (
		umbels: 24.collect { |i| [1, 9/8, 6/5, 4/3, 3/2, 8/5, 9/5].wrapAt(i) * (2 ** (1 + (i div: 7))) },
		drone: [1, 3/2, 2, 3, 4, 6, 8, 12, 16, 96/5, 24, 32],
		dust: [32, 192/5, 48, 64],
		ring: 2.6
	),
	// After Philip Glass: the scale of `bells` with short notes, for running arpeggios. An
	// umbel plus 0 2 4 7 is a chord. The chords on 0, 2, 3, 4 and 5 are pure, but the one on
	// 6 has a sour fifth. The drone has no third, so it holds under all of them.
	cells: (
		umbels: 24.collect { |i| [1, 9/8, 6/5, 4/3, 3/2, 8/5, 9/5].wrapAt(i) * (2 ** (1 + (i div: 7))) },
		drone: [1, 3/2, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48],
		dust: [32, 48, 64, 96],
		ring: 0.6
	),
	// The harmonic series, bright and major.
	light: (
		umbels: [2, 3, 4, 5, 6, 8, 9, 10, 12, 15, 16, 18, 20, 24, 25, 27, 30, 32, 36, 40, 45, 48, 54, 60],
		drone: [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 24],
		dust: [32, 40, 48, 60],
		ring: 1
	)
);

~umbelSpin = 0.12;    // radians per second
~umbelTimeout = 6;    // seconds without a message before it collapses
~umbelFps = 40;
~umbelOut = 0;        // first output channel, counted from 0

s.waitForBoot {
	var count = 24, dustCount = 260;
	var stemSegs = 8, rays = 14, raySegs = 4, florets = 6;
	var golden = pi * (3 - 5.sqrt);
	var umbels, dust, total;
	// The model. OSC writes the goals, `step` moves everything else.
	var goal = 0, settle = 2, fold = 0, foldGoal = 0, dustGoal = 0, dustNow = 0;
	var pitch = 12, level = 0.5;
	var growth = 0, speed = 0, lit = 0, rate = 0, yaw = 0, lastMessage = 0;
	var struck = "";
	// Mouse rotation. `turn` holds the drag not yet applied, `spin` the speed after letting
	// go, both as [yaw, tilt].
	var restTilt = 0.38, tilt = restTilt, held = false, mouse, turn = [0, 0], spin = [0, 0];
	var step, draw, project, strike, bed, window, view, loop, stop, stopped = false;
	var toSeconds = { |frames| frames.max(1) * 60 / ~bpm / 4 };
	var tuning = ~umbelTunings[~umbelTuning];
	var freqOf = { |i| ~umbelRoot * tuning[\umbels].wrapAt(i) * (pitch - 12).midiratio };

	~umbelStop !? { ~umbelStop.value };

	SynthDef(\mallorcaUmbelBed, { |out = 0, gate = 1, root = 64, growth = 0, rate = 0,
		fold = 0, dust = 0, level = 0.5|
		var env = EnvGen.kr(Env.asr(0.05, 1, 0.8), gate, doneAction: 2);
		var g = Lag.kr(growth, 0.05);
		var pitch = Lag.kr(root, 0.3);
		var ratios = tuning[\drone];
		// Ratio n fades in as growth passes n/12.
		var tones = ratios.collect { |ratio, i|
			var amp = ((g * ratios.size) - i).clip(0, 1) / (ratio ** 0.5) * if(i == 0) { 0.45 } { 0.7 };
			var drift = LFNoise1.kr(0.3).range(0.4, 1);
			Pan2.ar(
				SinOsc.ar(pitch * ratio * LFNoise1.kr(0.2).range(0.998, 1.002)),
				LFNoise1.kr(0.15) * (i / ratios.size),
				amp * drift
			);
		}.sum;
		var drone = RLPF.ar(tones.tanh, Lag.kr(fold, 0.1).linexp(0, 1, 7000, 260), 0.7);
		// Segments appearing or vanishing. The band climbs with growth.
		var burst = BPF.ar(WhiteNoise.ar ! 2, g.linexp(0, 1, 300, 6000), 0.7)
			* LagUD.kr(rate, 0.02, 0.15);
		var crackle = Ringz.ar(
			Dust2.ar(Lag.kr(dust, 0.2) * 45 ! 2),
			pitch * TChoose.kr(Dust.kr(8 ! 2), tuning[\dust]), 0.03
		) * 0.12;
		var sig = (drone * 0.22) + (burst * 0.6) + crackle;
		sig = sig + (FreeVerb2.ar(sig[0], sig[1], 1, 0.85, 0.3) * 0.35);
		Out.ar(out, Limiter.ar(LeakDC.ar(sig * env * Lag.kr(level, 0.05)), 0.8));
	}).add;

	SynthDef(\mallorcaUmbelStrike, { |out = 0, freq = 440, amp = 0.3, pan = 0, decay = 1.5|
		var env = EnvGen.ar(Env.perc(0.002, decay, 1, -5), doneAction: 2);
		var sig = SinOsc.ar(freq * [1, 2.01, 3.98], 0, [1, 0.3, 0.12]).sum * env;
		var click = BPF.ar(WhiteNoise.ar, (freq * 4).clip(800, 9000), 0.5)
			* EnvGen.ar(Env.perc(0.0005, 0.012)) * 0.6;
		Out.ar(out, Pan2.ar(sig + click, pan, amp));
	}).add;

	// Every endpoint is `base + (delta * open)`, so folding is one multiply-add.
	// Signal does that arithmetic in C, which keeps thousands of segments cheap.
	umbels = count.collect { |i|
		var segs = List.new;
		// Directions spread evenly over a sphere, visited in a scattered order.
		var k = (i * 7) % count;
		var ny = 1 - (2 * (k + 0.5) / count);
		var ring = (1 - ny.squared).sqrt;
		var n = [ring * cos(k * golden), ny, ring * sin(k * golden)];
		var u, v, stem = rrand(0.9, 1.1), size = rrand(0.42, 0.55);
		var tangent, tip, columns;
		// Two directions at right angles to the stem.
		u = [n[2], 0, n[0].neg] / ring;
		v = [
			(n[1] * u[2]) - (n[2] * u[1]),
			(n[2] * u[0]) - (n[0] * u[2]),
			(n[0] * u[1]) - (n[1] * u[0])
		];
		tangent = { |angle| (u * cos(angle)) + (v * sin(angle)) };

		stemSegs.do { |j|
			// Gaps make the stems dashed.
			segs.add([j / stemSegs * 0.35,
				n * (stem * (j + 0.1) / stemSegs), [0, 0, 0],
				n * (stem * (j + 0.7) / stemSegs), [0, 0, 0]]);
		};
		rays.do { |r|
			var spread = ((r + 0.5) / rays).sqrt * 0.95;
			var out = tangent.(r * golden);
			// Open, a ray is straight. Folded, it bulges and curls back to the axis.
			var point = { |along|
				var open = size * spread * along;
				var closed = size * spread * 0.5 * sin(along * pi * 0.87);
				[
					(n * (stem + (size * along * (1 - (0.18 * spread.squared))))) + (out * closed),
					out * (open - closed)
				]
			};
			raySegs.do { |j|
				segs.add([0.35 + (0.35 * j / raySegs)]
					++ point.(j / raySegs) ++ point.((j + 1) / raySegs));
			};
			tip = point.(1);
			florets.do { |f|
				var petal = tangent.((f / florets * 2pi) + r) * rrand(0.05, 0.085);
				segs.add([rrand(0.7, 1.0),
					tip[0], tip[1],
					tip[0] + (n * 0.035) + (petal * 0.35), tip[1] + (petal * 0.65)]);
			};
		};
		// In order of birth, so the lit segments are always the first `lit`.
		segs = segs.asArray.sort { |a, b| a[0] < b[0] };
		columns = (1..4).collect { |c| 3.collect { |axis| Signal.newFrom(segs.collect { |g| g[c][axis] }) } };
		(
			births: segs.collect(_.first), columns: columns,
			head: n * (stem + (size * 0.6)), order: i / count,
			lit: 0, grown: 0, glow: 0, sprouted: false,
			// Low notes are warm, high ones cool.
			color: Color.new255(255, 112, 74).blend(Color.new255(120, 190, 255), i / (count - 1))
		)
	};
	total = umbels.sum { |m| m[\births].size };

	dust = dustCount.collect { |i|
		var y = 1.0.rand2, angle = 2pi.rand, r = (1 - y.squared).sqrt;
		(pos: [r * cos(angle), y, r * sin(angle)] * rrand(1.1, 2.1),
			size: exprand(0.6, 2.6), phase: 2pi.rand)
	};

	// Rotates and projects to screen units. Works on numbers and on Signals.
	project = { |x, y, z|
		var c = cos(yaw), d = sin(yaw), ct = cos(tilt), st = sin(tilt);
		var x1 = (x * c) + (z * d);
		var z1 = (z * c) - (x * d);
		var y1 = (y * ct) - (z1 * st);
		var z2 = (y * st) + (z1 * ct);
		var away = (z2 * -0.24) + 1;
		[x1 / away, y1 / away, z2]
	};

	strike = { |i, amp, decay = 1|
		var m = umbels[i], freq = freqOf.(i);
		var place = project.(*m[\head]);
		s.makeBundle(0.05, {
			Synth(\mallorcaUmbelStrike, [
				out: ~umbelOut, freq: freq,
				// Quieter as the pitch climbs, and with an ungrown umbel.
				amp: amp * level * ((200 / freq) ** 0.35),
				pan: (place[0] * 0.6).clip(-0.9, 0.9),
				decay: decay * tuning[\ring] * (600 / freq).sqrt.clip(0.3, 1.6)
			]);
		});
	};

	step = { |dt|
		var before = lit, w = 5 / settle;
		// Terms of the spring solution below.
		var offset, drift, decay = exp(w.neg * dt);
		if(Main.elapsedTime - lastMessage > ~umbelTimeout) { goal = 0 };
		// A critically damped spring: eases in and out, and a repeated goal changes nothing.
		// This is its exact solution, so a slow frame or a fast tempo can't destabilize it.
		offset = growth - goal;
		drift = speed + (w * offset);
		growth = goal + ((offset + (drift * dt)) * decay);
		speed = (speed - (w * drift * dt)) * decay;
		if(growth.inclusivelyBetween(0, 1).not) { growth = growth.clip(0, 1); speed = 0 };
		// Without this the last segment would stay lit long after a collapse.
		if((growth - goal).abs < 0.0005 and: { speed.abs < 0.001 }) { growth = goal; speed = 0 };
		fold = fold + ((foldGoal - fold) * (1 - exp(dt * -3)));
		dustNow = dustNow + ((dustGoal * growth - dustNow) * (1 - exp(dt * -4)));
		if(held) {
			// Averaged over a few frames, so holding still before letting go stops it.
			spin = spin.blend(turn / dt, 1 - exp(dt * -20));
		} {
			turn = turn + (spin * dt);
			spin = spin * exp(dt * -1.5);
			yaw = yaw + (~umbelSpin * dt * (1 + (speed.abs * 2)));
		};
		yaw = yaw + turn[0];
		// Stops short of the poles, where dragging sideways would feel reversed.
		tilt = (tilt + turn[1]).clip(-1.5, 1.5);
		turn = [0, 0];
		lit = 0;
		umbels.do { |m, i|
			var births = m[\births], n = m[\lit];
			// Umbels start one after another and finish together at growth 1.
			var grown = ((growth - (m[\order] * 0.3)) / (1 - (m[\order] * 0.3))).clip(0, 1);
			while { n < births.size and: { births[n] < grown } } { n = n + 1 };
			while { n > 0 and: { births[n - 1] >= grown } } { n = n - 1 };
			m[\lit] = n;
			m[\grown] = grown;
			m[\glow] = m[\glow] * exp(dt * -3.5 / tuning[\ring]);
			lit = lit + n;
			// The head starts to open once the stem is done.
			if(m[\sprouted].not and: { grown > 0.35 }) {
				m[\sprouted] = true;
				m[\glow] = m[\glow].max(0.5);
				strike.(i, 0.12, 0.25);
			};
			if(grown < 0.3) { m[\sprouted] = false };
		};
		rate = (lit - before) / total / dt;
		bed.set(\growth, growth, \rate, (rate.abs * 0.5).min(1), \fold, fold, \dust, dustNow,
			\root, ~umbelRoot * (pitch - 12).midiratio, \level, level);
	};

	draw = { |w, h|
		var scale = min(w, h) * 0.235, cx = w / 2, cy = h * 0.47;
		var font = Font.monospace(11);
		// Dimmed by depth, then mixed toward white.
		var tint = { |color, dim, white, alpha|
			var w = white.min(1) * dim.max(white.min(1));
			Color.new(*([color.red, color.green, color.blue] * dim * (1 - white.min(1)) + w)
				.clip(0, 1) ++ [alpha])
		};
		var sorted = umbels.collect { |m| [project.(*m[\head])[2], m] }.sort { |a, b| a[0] < b[0] };
		Pen.capStyle = 1;
		sorted.do { |pair|
			var depth = pair[0].linlin(-1.4, 1.4, 0.22, 1), m = pair[1], n = m[\lit];
			var firstFloret = stemSegs + (rays * raySegs);
			var open, ends, xa, ya, xb, yb, lines, glow = m[\glow];
			if(n > 0) {
				// A struck umbel flinches open.
				open = (1 - fold + (glow * 0.35)).min(1.15);
				ends = [0, 2].collect { |c|
					project.(*3.collect { |axis|
						(m[\columns][c + 1][axis] * open) + m[\columns][c][axis] })
				};
				xa = (ends[0][0] * scale) + cx; ya = (ends[0][1] * scale.neg) + cy;
				xb = (ends[1][0] * scale) + cx; yb = (ends[1][1] * scale.neg) + cy;
				// Small batches: one long path that crosses itself takes far longer to stroke.
				lines = { |from, to|
					var j = from;
					while { j < to } {
						min(4, to - j).do { |b| Pen.line(xa[j + b] @ ya[j + b], xb[j + b] @ yb[j + b]) };
						Pen.stroke;
						j = j + 4;
					};
				};
				Pen.width = if(glow > 0.04) { 1 + (glow * 0.6) } { 1 };
				Pen.strokeColor = tint.(m[\color], depth * 0.75, glow * 0.4, 0.8);
				lines.(0, min(n, firstFloret));
				if(n > firstFloret) {
					// Wide and faint underneath, while the umbel rings.
					if(glow > 0.04) {
						Pen.width = 5 + (glow * 8);
						Pen.strokeColor = tint.(m[\color], 1, 0, glow * 0.14);
						lines.(firstFloret, n);
					};
					// Lines up to 1 wide draw much faster.
					Pen.width = if(glow > 0.04) { 1 + glow } { 1 };
					Pen.strokeColor = tint.(m[\color], depth, 0.35 + (glow * 0.5), 0.9);
					lines.(firstFloret, n);
				};
			};
		};
		(dustNow * dustCount).asInteger.do { |i|
			var d = dust[i], size = d[\size];
			var p = project.(*(d[\pos] * (0.35 + (growth * 0.65))));
			Pen.fillColor = Color.gray(0.95, 0.35 + (0.35 * sin((Main.elapsedTime * 3) + d[\phase])));
			Pen.fillOval(Rect(p[0] * scale + cx, p[1] * scale.neg + cy, size, size));
		};
		[
			"goal    %   fold  %".format(goal.round(0.01), fold.round(0.01)),
			"growth  %   d/dt  %".format(growth.round(0.001), speed.round(0.01)),
			"lit     % / %   per second  %".format(lit, total, (rate * total).round.asInteger),
			"struck  %".format(struck)
		].do { |line, i|
			Pen.stringAtPoint(line, 24 @ (h - 88 + (i * 16)), font, Color.gray(0.75));
		};
	};

	s.sync;
	bed = Synth(\mallorcaUmbelBed, [out: ~umbelOut, root: ~umbelRoot], s, \addToTail);

	OSCdef(\mallorcaUmbel, { |msg|
		if(msg.size < 7) {
			"mallorca: /u needs 6 values, as in =u6zg0ccr".warn;
		} {
			goal = msg[1] / 35;
			settle = toSeconds.(msg[2]);
			foldGoal = msg[3] / 35;
			dustGoal = msg[4] / 35;
			pitch = msg[5];
			level = msg[6] / 35;
			lastMessage = Main.elapsedTime;
		};
	}, '/u');

	OSCdef(\mallorcaUmbelStrike, { |msg|
		var i, m, amp;
		if(msg.size < 3) {
			"mallorca: /k needs 2 values, as in =k25r".warn;
		} {
			i = msg[1] % count;
			m = umbels[i];
			amp = msg[2] / 35;
			lastMessage = Main.elapsedTime;
			case
			{ amp == 0 } {}
			{ m[\grown] > 0.35 } {
				m[\glow] = m[\glow].max(amp);
				strike.(i, amp * 0.5 * m[\grown]);
				struck = "umbel %   % Hz".format(i, freqOf.(i).round(0.1));
			}
			{
				strike.(i, amp * 0.08, 0.03);
			};
		};
	}, '/k');

	stop = {
		if(stopped.not) {
			stopped = true;
			CmdPeriod.remove(stop);
			loop.stop;
			OSCdef(\mallorcaUmbel).free;
			OSCdef(\mallorcaUmbelStrike).free;
			bed.set(\gate, 0);
			~umbelStop = nil;
			{ if(window.isClosed.not) { window.close } }.defer;
		};
	};
	~umbelStop = stop;
	CmdPeriod.add(stop);

	{
		window = Window("umbel", Rect(120, 120, 760, 820)).background_(Color.new255(7, 7, 12));
		~umbelWindow = window;
		view = UserView(window, window.view.bounds).resize_(5).background_(Color.new255(7, 7, 12));
		view.drawFunc = { |v| draw.(v.bounds.width, v.bounds.height) };
		view.mouseDownAction = { |v, x, y, modifiers, button, clicks|
			held = true;
			mouse = [x, y];
			spin = [0, 0];
			if(clicks == 2) { tilt = restTilt };
		};
		view.mouseMoveAction = { |v, x, y|
			if(held) {
				// The front of the flower stays under the pointer.
				turn = turn + (([x, y] - mouse) / (min(v.bounds.width, v.bounds.height) * 0.33));
				mouse = [x, y];
			};
		};
		view.mouseUpAction = { held = false };
		window.onClose = stop;
		window.front;
		loop = Routine {
			var last = Main.elapsedTime;
			loop {
				var now = Main.elapsedTime;
				step.((now - last).clip(0.001, 0.1));
				last = now;
				view.refresh;
				(1 / ~umbelFps).wait;
			}
		}.play(AppClock);
		"mallorca: listening for /u and /k on port %, % segments".format(NetAddr.langPort, total).postln;
	}.defer;
};
)
