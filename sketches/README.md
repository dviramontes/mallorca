# Sketches

Run every command from the repository root.

## rotor: sound as an object

[`rotor`](rotor) is its own synthesizer and needs no SuperCollider. It draws
the last beat of its sound as a turning figure. It runs on macOS. Use two
terminals:

1. Run `mkdir -p bin && odin build sketches/rotor -o:speed -out:bin/rotor && bin/rotor`
2. Run a copy of the grid with `cp -i sketches/rotor/rotor.orca figure.orca`
   and `just run figure.orca --osc-port=57130`, then press `Space`.

`=r5` takes a note, three harmonics and a shape, `=h1` a force, and `=c3`
a turn, zoom and ink. Run `bin/rotor --help` for each range and the options.

## rotor in SuperCollider: sine waves and stochastic beats

[`rotor.scd`](rotor/rotor.scd) takes the same idea into
[SuperCollider](https://supercollider.github.io/), after Richard Devine. Every
sound but the voice is a sine, including the drums, and the last beat of the output draws
itself.

1. Open `sketches/rotor/rotor.scd` and evaluate the block with `Cmd+Return`.
2. Run a copy of the grid with `cp -i sketches/rotor/stochastic.orca dice.orca`
   and `just run dice.orca`, then press `Space`.

Orca keeps the time and SuperCollider rolls the dice. `=d4` takes a step,
density, chaos and burst, and rolls once for each of five drums and a sampled
voice. With no chaos
every bar is the same. With more, the pattern mutates and drifts back. `=w3`
bends and folds the figure's sines, and `=x2` loops the last moment of the
output. `=v7` plays a cloud of grains from the voice, which can
freeze, stretch and scatter it. `=r5`, `=h1` and `=c3` work as above, so `rotor.orca` plays here too.
The script documents each range, and sets the tempo, which OSC does not carry.

The voice is `samples/149090__creativeheroes__control-vocoder.wav`, which git
ignores. Set `~rotorSample` to use another file. Without one, the rest plays on.
