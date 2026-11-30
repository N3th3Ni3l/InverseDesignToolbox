# 13 - Sizing optimization: arm widths and lengths of the isolator

The topology modules (bricks: SIMP, GA, neural network) decide **where** material is; the shape module cuts holes. The
**sizing** module keeps the layout fixed and optimizes a few **dimensions**: here the widths and lengths of the four arms of the
two-stage isolator `cad/design2(100mm).STEP`. Every candidate is built from its dimensions, meshed and analysed with the real
FEA, so the answer is an exact, smooth part.

Files: `functions/sizing/idt_isolator_geometry.m` (dimensions -> geometry), `functions/sizing/idt_sizing_evaluate.m`
(dimensions -> peak transmissibility), `CASE_Sizing_Isolator.m` (the optimization).

## 1. The parametrized part

Top view, z up, from the centre out: **holder** (sensor) -> 2 **inner arms** along y (one up at x = -4.5 mm, one down at
x = +4.5 mm) -> **inner frame** (rectangular ring) -> 2 **outer arms** along x (one left at +y, one right at -y) -> **outer
frame**, clamped at its 4 bolt holes. Each pair is turned by 180 degrees, like the CAD part.

| Variable | Meaning | design2(100mm) |
|---|---|---|
| `w1`, `L1` | inner arms (2): holder -> inner frame, along y | 5 mm, 17 mm |
| `w2`, `L2` | outer arms (2): inner frame -> outer frame, along x | 10 mm, 15 mm |

The holder (21 x 16 mm) and the outer frame (120 mm, 15 mm wide, 5 mm plate with 10 mm bolt bosses in the corners) never
change. The inner frame is a rectangular
ring (5 mm wide) whose half-height is `8 mm + L1` and whose half-width is `45 mm - L2`, so both lengths are free inside the same
footprint. Impossible combinations (inner frame closer than 2 mm to the holder or to the outer frame) are refused with a
message; the optimizer sees them as a high cost. All fixed dimensions can be changed through `S.Fixed`
(see the header of `idt_isolator_geometry.m`).

**Built from outlines:** holder + arms + inner frame are one flat outline (exact polygon union) extruded to 5 mm; the outer
frame with its holes is a second outline extruded to 5 mm, and the 15 x 15 mm corner bosses add 5 mm on top. No face numbers are needed: the supports are the nodes on the
bolt-hole walls, found by position.

## 2. The goal

Identical to `CASE_GA_Isolator.m` (`idt_isolation_cost`): the largest transmissibility T at the sensor (output 1) inside
the band, `log10(peak T)` is minimized. With `Pairs = [3 3; 1 1; 2 2]` the worst of vertical and both lateral directions
counts, so sliding and rocking modes inside the band are penalized as well.

## 2b. Clearance check (optional, step 3b of the case)

The analysis is linear and has no contact, and mode-shape figures are drawn exaggerated (largest motion = 8 % of the model
size), so parts may *look* as if they pass through each other. The clearance check estimates the real relative motion across
the two gaps (holder <-> inner frame, inner frame <-> outer frame) at their 4 corners in x and y, for a base acceleration
`BaseAccel` applied along x, y and z one at a time at every frequency of the sweep:

    closure(f) = |T(p) - T(q)| * BaseAccel / (2 pi f)^2          (p, q: points on the two sides of the gap)

(`idt_sizing_gap_points`, `idt_sizing_clearance`). A design whose worst closure exceeds `MaxFraction` of the gap gets the
penalty `Weight * (closure/gap - MaxFraction)` on its cost. Switch it off by commenting out the `S.Clearance = ...` line.
The gap points are extra output points after the normal ones (output 1 stays the sensor).

Measured 2026-11-30 at 1 g (TET4): today's design closes its worst gap by 0.09 of 14.5 mm (0.6 %); the softest design allowed
(w1 2, L1 30, w2 2, L2 27 mm; f1 11.5 Hz, peak T 0.29) closes the 2 mm gap to the outer frame by 1.85 mm (92 %) at 20 Hz and
is penalized; w1 2, L1 24, w2 3, L2 20 mm (f1 17.2 Hz, peak T 0.55) closes 7 % and passes.

## 3. The optimizer: `surrogateopt`

Few variables and an expensive analysis (a new mesh every time) is the case `surrogateopt` (Global Optimization Toolbox) is
made for: it fits a cheap model of the cost through the designs analysed so far and analyses next where it expects an
improvement. About 25-30 analyses per variable, so 120 for the 4 variables. A GA would need many more.

## 4. Checks

1. **Baseline (step 4 of the case):** the generated part with today's dimensions is compared with the CAD part (mass and
   first frequencies). Want agreement within about 1 %; otherwise the generator does not describe your part.
2. **Bounds:** the report says if a variable ends at a bound; then the optimum may lie outside the allowed range.
3. **Mesh:** the search uses TET4. Step 8 (`CheckTET10 = true`) analyses the answer once with TET10 (more RAM).
4. **Modal coverage** above 1.5, `idt_sanity_checks` lines.

## 5. Running it on a remote machine

`matlab -batch "CASE_Sizing_Isolator"` (inside `tmux` / `screen` so it survives a lost connection). The figures are saved as
`results/Sizing_<RunName>_fig*.png`, the result as `results/Sizing_<RunName>.mat`, the part as `results/sizing_<RunName>.stl`.
Every parallel worker holds its own model, so the number of workers is limited by RAM.

## 6. Limits and next steps

* The layout is fixed: 2 inner + 2 outer arms, straight, at fixed positions. The **number of arms** is not a variable yet.
  Topology results (`CASE_GA_Isolator.m` on bricks) show how many load paths an optimizer keeps; the generator can be extended
  with an arm count per stage (an integer variable, which `surrogateopt` supports).
* Thickness and inner-frame width are fixed; they can be added as variables in the same way.

---
*InverseDesignToolbox - author: Dr. Osman Sayginer.*
