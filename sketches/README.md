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
