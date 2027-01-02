# Meadow performance verification — 2027-01-03 JST

Base: main `5de8c0618345f8401556ccbeb88e0a95a5adb528`.
This isolated branch does not replace the player controls, theory, magic model,
save format, experimental scenes, or art direction. The goal is to scale the
existing physical interactions without dropping causes or visible environmental
feedback.

## 1. Adopted in this branch: contact search

The new conservative spatial grid prunes impossible sphere-distance contact
pairs while retaining the original ordered narrow-phase, impulse, heat exchange,
mana exchange and positional correction. It updates the cells after each
contact and re-queries when the outer body crosses a cell. Small, compact,
very dense and unsupported coordinate cases fall back to all pairs. This does
not address an independent limitation of the preexisting sequential solver:
different body-array orders can still produce different results in multi-contact
scenes. It does not change the physical laws or introduce arbitrary sleep rules.

Mac / Apple A18 Pro, Godot 4.8 stable, headless CPU benchmark. Each sparse
scene has identical sizes and positions on both paths; timing only the contact
step, median of 60 repetitions (15 at 1024). The "all pairs" comparator uses
the same extracted contact function and counters, not the prior whole binary.

| Bodies (sparse) | All pairs ms | Grid ms | Narrow checks |
| --- | ---: | ---: | ---: |
| 5 | 0.0070 | 0.0070 | 10 → 10 |
| 32 | 0.3210 | 0.1470 | 496 → 0 |
| 64 | 1.2020 | 0.2860 | 2016 → 0 |
| 256 | 19.9170 | 1.2360 | 32640 → 0 |
| 1024 | 329.2200 | 4.7450 | 523776 → 0 |

Dense, identical initial state for each sample, 15 repetitions:
64: 3.0750 → 3.1510 ms; 256: 35.8830 → 36.5230 ms.
Fallback limits the regression to small setup overhead in these cases; no
claim that dense worlds are accelerated. The sparse 1024 comparison shows
about 69x lower contact CPU time for that synthetic no-contact scenario,
not game FPS and not a prediction for a 1024-body interacting scene.

Exact-state comparison covers 60 seeded different-size/density/velocity/
temperature/mana cases over 6 contact steps, a new contact reached after cell
boundary correction, sparse negative coordinates, and extreme-position fallback.

## 2. Experimental only: spatially divided grass

The same seed produces all 28,280 placed transforms, exact multiset equality
between single and 32 tiled batches, same geometry and shader, shared wind/
pressure/force parameters, and a conservative 0.35m margin for vertex movement.
Original batching remains the default. Use `-- --dev-grass-tiled` during testing.
No LOD geometry reduction, altered magic response, new assets or shader effects.

Native 1280×720, GL Compatibility, Apple A18 Pro, requested VSync off
(engine returned mode 0). Meadow-only camera benchmark, 30 warmup and 120
sample frames per view. ABBA order, original A and tiled B. Timing is wall
frame interval, not GPU-exclusive time. The measured run had time drift,
so cannot establish a consistent center-view FPS improvement.

| View | A median (two runs) | B median (two runs) | A primitives/draws | B primitives/draws |
| --- | --- | --- | --- | --- |
| Center | 12.441 / 21.950 ms | 22.057 / 20.178 ms | 2203640 / 7 | 1916792 / 22 |
| Edge | 18.776 / 18.325 ms | 14.865 / 13.489 ms | 2203536 / 6 | 813846 / 12 |

Edge view: about 63.1% fewer submitted primitives, reduced frame intervals
in both comparisons. Center: about 13.0% fewer primitives but more draw calls
and variable timing. An earlier 8m split had 115 batches and worse tradeoffs.
Do not enable tiled by default until full-scene, sustained Mac tests confirm.

At fixed wind/pressure, ABBA screenshots repeat exactly for A. A-to-B
pixel comparisons (RGB channels): center 0.00676% changed, mean absolute
delta 0.00008/255, max 15; edge 0.00289% changed, mean 0.00003/255, max 3.
A small difference from render ordering exists; no broad pixel regression
was seen in these two static views. This does not prove moving-camera equivalence.

## Reproduction

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/contact_grid_test.gd
godot --headless --path . --script res://tests/contact_grid_bench.gd
godot --headless --path . --script res://tests/grass_chunks_test.gd
godot --path . --resolution 1280x720 --audio-driver Dummy --script res://tests/grass_render_bench.gd -- --bench-out=/absolute/existing/local/dir
godot --headless --path . --script res://tests/grass_compare_images.gd -- --bench-out=/absolute/existing/local/dir
```

Screenshots/logs should stay in a separate local results folder, not in the
repository. The native benchmark creates its own meadow and camera, uses no
normal game save or audio, and does not capture input. The full-game five-minute
test and physical controller/keyboard play are still separate verification tasks.

## Provenance and safety

No downloaded code, third-party packages, new assets, or paid services.
Godot standard MultiMesh/MultiMeshInstance3D and ShaderMaterial APIs are used:
https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html
and https://docs.godotengine.org/en/stable/classes/class_multimesh.html
(Godot engine MIT; documentation CC BY 3.0). Existing Poly Haven CC0 textures and
HDRI and existing Sound-generated breath/heartbeat are not changed.
MapSynth remains the separate provisional candidate in Issue #16; no dependency
is added here. No external code was executed from untrusted README or social
posts; no private configuration, logs, credentials, or generated assets are added.
