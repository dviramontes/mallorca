# Sketches

Each sketch pairs a synth with one or more Orca grids.

| Sketch | Engine | Grids (default first) |
| --- | --- | --- |
| [prism](#prism) | Odin + SuperCollider | `prism` |
| [rotor](#rotor) | Odin or SuperCollider | `stochastic`, `rotor` |
| [umbel](umbel) | SuperCollider | `umbel`, `umbel-bells`, `umbel-cells` |
| [grain](grain) | SuperCollider | `grain` |
| [dnb](dnb) | SuperCollider (bass, drums, lead) | `dnb`, `bass` |

## Play a sketch

From the repository root, run `just sketch NAME [GRID]`. Omit `GRID` to use
the default, or pick one explicitly: `just sketch umbel umbel-bells`.

If the sketch uses SuperCollider, evaluate its synth blocks with `Cmd+Return`
in the scripts the launcher opens. For `dnb`, evaluate `blackhole.scd` only if
you want to route audio to BlackHole. Then press `Space` in Mallorca.

Mallorca edits a persistent copy at `tmp/NAME-GRID.orca`. Delete that copy to
start over from the original grid.

### OSC troubleshooting

If a SuperCollider synth is silent, evaluate `NetAddr.langPort` there to find
its OSC port. Pass that port to Mallorca for SuperCollider-only sketches
(for example, `just sketch umbel --osc-port=57121`). For Prism, pass it to the
shader instead: `just sketch prism --sc-port=57121`.

## rotor

[Rotor](rotor) draws the last beat of its own sound as a turning figure. All
voices, including the drums, use sines except for one sampled voice played as
grains.

Orca keeps time; Rotor rolls for each drum and the sampled voice. With no
chaos, every bar is the same. With more, the pattern mutates and drifts back.
Use the `rotor` grid to play without the dice.

### Native synth

`just sketch rotor` starts the macOS synth alongside Mallorca. Quitting
Mallorca stops both. Flags go to the synth: `just sketch rotor --bpm=100`.
Run `bin/rotor --help` for message ranges and options.

The default voice file, `samples/149090__creativeheroes__control-vocoder.wav`,
is not included. Pass `--sample=PATH` to supply your own. Without a sample,
the other voices still play.

### OSC messages

| Message | Effect |
| --- | --- |
| `=r5` | Draw a new figure from a note, three harmonics and a shape |
| `=d4` | Roll the dice for one step: step, density, chaos and burst |
| `=w3` | Bend and fold the figure and add a room |
| `=x2` | Loop the last moment of the output |
| `=v7` | Freeze, stretch or scatter the sampled voice as grains |
| `=m2` | Set voice level and how far the other sounds duck under it |
| `=h1` | Trigger a kick and spin the figure |
| `=c3` | Set camera turn, zoom and ink |

### SuperCollider original

[rotor.scd](rotor/rotor.scd) accepts the same messages except `=m2`. Use this
version to change the synth while it plays.

Open `rotor.scd` in SuperCollider and evaluate its block. To play without
launching the native synth, run `just run tmp/rotor-stochastic.orca` and press
`Space`. If that copy doesn't exist yet, create it first:

```sh
mkdir -p tmp
cp -i sketches/rotor/stochastic.orca tmp/rotor-stochastic.orca
```

If needed, append `--osc-port=PORT` to `just run` using SuperCollider's
language port.

## prism

[Prism](prism) casts overhead light through two stacked prisms onto a dark
plaster wall against a `#07070c` background. The upper prism is wider.

Each prism has its own 4×4 sequencer. The lower prism has five bands; the
upper has seven and plays in Lydian, an octave higher with longer sustain.

### Launch and routing

`just sketch prism` also starts the shader window. In SuperCollider, evaluate
[prism.scd](prism/prism.scd) for sound. The optional
[routing script](prism/routing.scd) selects a specific audio output device.

Mallorca sends OSC to the shader on port `57130`. The shader forwards messages
to SuperCollider on port `57120` by default. SuperCollider sends live audio
levels back to the shader.

### OSC messages

| Message | Arguments |
| --- | --- |
| `=s4` | Lower step: `x`, `y`, `band` (`0`–`4`), `note` (`0` = rest) |
| `=t4` | Upper step: `x`, `y`, `band` (`0`–`6`), `note` (`0` = rest) |
| `=l4` | Light: `lamp` brightness, `aimX` side sweep, `aimY` elevation, `space` for bloom and reverb |
| `=d1` | Master dimmer: `0` = off, `z` = full |
| `=c4` | Camera: `yaw` (180° sweep), `pitch` (`0` = underneath), `zoom` (`i` = default, `z` = deep zoom), `erratic` (`0` = smooth, `z` = chaotic) |

In `prism.orca`, an `R` operator drives `erratic`.

### Shader window controls

| Control | Action |
| --- | --- |
| Drag | Orbit the camera, including underneath |
| Shift+drag | Sweep the light side to side or aim it above or below |
| Scroll | Zoom |
| `1`–`5` | Pulse lower bands |
| `Shift+1`–`Shift+7` | Pulse upper bands |
| `M` | Toggle auto rotation |
| `H` | Toggle the 4×4 step HUD |
| `R` | Reset the camera and spotlight |

During auto rotation, the two prisms slowly turn in opposite directions as
the camera counter-orbits with quadratic easing.

Edit [scene.frag](prism/shaders/scene.frag) or [post.frag](prism/shaders/post.frag)
while the window is open to hot-reload the shaders.
