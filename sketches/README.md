# Sketches

Each folder is one project: its synth and the grids that play it. Run every
command from the repository root.

```sh
just sketch rotor
just sketch umbel umbel-bells
```

The second name picks a grid. Press `Space` to play. Your edits are saved to
`tmp/`, for example `tmp/umbel-umbel-bells.orca`, and kept for next time. Delete
that file to start again from the original.

| Sketch | Synth | Grids |
| --- | --- | --- |
| [`prism`](prism) | Odin shaders + SuperCollider | `prism` |
| [`rotor`](rotor) | Odin, and a SuperCollider original | `stochastic` (default), `rotor` |
| [`umbel`](umbel) | SuperCollider | `umbel` (default), `umbel-bells`, `umbel-cells` |
| [`grain`](grain) | SuperCollider | `grain` |
| [`dnb`](dnb) | SuperCollider: bass, drums and lead | `dnb` (default), `bass` |

For SuperCollider sketches, the command opens the scripts. Evaluate each block
with `Cmd+Return` before playing. If nothing plays, evaluate `NetAddr.langPort`
and pass that number, as in `just sketch umbel --osc-port=57121`. In `dnb`,
`blackhole.scd` is optional and sends the sound to BlackHole.

For rotor, flags go to the synth, as in `just sketch rotor --bpm=100`.

## rotor: sine waves, stochastic beats and sound as an object

[`rotor`](rotor) is a synthesizer that draws the last beat of its own sound as
a turning figure. Every sound is a sine, including the drums, except for one
sampled voice played as grains. It runs on macOS. `just sketch rotor` starts it
with Mallorca, and quitting Mallorca stops both.

Orca keeps the time and rotor rolls the dice. `=d4` takes a step, density,
chaos and burst, and rolls once for each drum and the voice. With no chaos
every bar is the same. With more, the pattern mutates and drifts back.

| Message | Effect |
| --- | --- |
| `=r5` | A new figure: a note, three harmonics and a shape |
| `=d4` | Rolls the dice for one step |
| `=w3` | Bends and folds the figure, and adds a room |
| `=x2` | Loops the last moment of the output |
| `=v7` | A cloud of grains, which can freeze, stretch and scatter the voice |
| `=m2` | How loud the voice is, and how far the rest dips under it |
| `=h1` | A kick that also spins the figure |
| `=c3` | The camera: turn, zoom and ink |

Run `bin/rotor --help` for each range and the options. `rotor.orca` is a
simpler grid without the dice.

The voice is `samples/149090__creativeheroes__control-vocoder.wav`, which is
not in the repository. Use another file with `--sample=PATH`. Without one, the
rest plays on.

## rotor.scd: the same in SuperCollider

[`rotor.scd`](rotor/rotor.scd) is the original of the Odin program. It takes
the same messages, except `=m2`, and is easier to change while it plays.

1. Open `sketches/rotor/rotor.scd` and evaluate the block with `Cmd+Return`.
2. Run `just run tmp/rotor-stochastic.orca`, then press `Space`. If nothing plays, evaluate
   `NetAddr.langPort` and pass that number with `--osc-port`.

## prism: light through a prism, 4x4 step sequencer

[`prism`](prism) combines an Odin OpenGL shader scene, SuperCollider, and two
sequential 4x4 step sequencers in Mallorca. An abstract overhead light filters
through two stacked floating prisms — a wider seven-band upper prism (Lydian,
an octave higher with longer sustain) above a five-band lower prism — onto a
dark plaster wall against `#07070c`.

`just sketch prism` builds and launches the shader window, opens
`sketches/prism/prism.scd` in SuperCollider, and opens `prism.orca` in Mallorca.
Evaluate `prism.scd` with `Cmd+Return`, then press `Space` in Mallorca. Mallorca
sends OSC to the shader window (port `57130`), which forwards Orca messages to
SuperCollider (port `57120`, or `--sc-port=N`) while SuperCollider streams live
audio levels back to the shader.

| Message | Effect |
| --- | --- |
| `=s4` | Lower prism 4x4 step: `x`, `y`, `band` (`0`-`4`), and `note` (`0` = rest) |
| `=t4` | Upper prism 4x4 step: `x`, `y`, `band` (`0`-`6`), and `note` (`0` = rest) |
| `=l4` | Main light brightness, 180-deg side sweep `aimX`, elevation `aimY`, and `space` |
| `=d1` | Main light master dimmer (`0` = off, `z` = full) |
| `=c3` | 180-deg camera `yaw`, `pitch` (`0` = underneath looking up), and `zoom` |

Edit `sketches/prism/shaders/scene.frag` or `post.frag` while running to
hot-reload shaders live. Both prisms rotate slowly in opposite directions in
place while the camera counter-orbits smoothly using `easeInOutQuad`. Drag to
orbit (180 deg and underneath), `Shift+Drag` to sweep the light across 180 deg
or underneath, `1`-`5` to pulse lower bands, `Shift+1`-`7` to pulse upper
bands, `M` to toggle auto rotation, `H` for the 4x4 step HUD, and `R` to reset.
