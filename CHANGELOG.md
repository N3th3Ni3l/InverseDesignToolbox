# Changelog

Changes made to this copy of the InverseDesignToolbox, with the reason for each and how to use it.
Newest entries at the top. Dates are YYYY-MM-DD.

---

## 2026-12-01 - GA isolator: no hinge / sliver mechanisms, works with any problem input (commit `9e6e70d`)

### Why
A check of `CASE_GA_Isolator.m` on `Design3` (2 design parts, 27 x 27 x 1 bricks of 3.33 mm) found that
**13 of 23** random layouts that passed the printability clean-up were mechanisms (f1 = 0 Hz). The cause was not the
clean-up itself (only 1 of 13 came from its safety revert):
- Grid cells at the outline of a design part that are less than `MinFill` (0.5) design material or overlap another part at
  all (`MaxOverlap` 0) are **not bricks**, and their design material stays solid in every layout (`core/create_bricks.m`).
  For Design3 that was 82 cells, 5,647 elements (about 7 % of the design material).
- When the bricks around such a sliver are removed it touches the rest only along an edge. The solver joined elements that
  share **any node**, so the sliver counted as attached and vibrated as a hinge: f1 = 0, cost 50, half of every population wasted.
- Slivers with a thin neck instead of an edge were not rejected: they add local low modes (the 20 modes of the overnight
  settings reached only 226-437 Hz on random layouts, modal coverage 0.45-0.87) and `met.f1` can be a sliver flapping.

Also, the case overrode the problem file: `Zeta = 0.05` replaced the measured 0.17, and a fixed `NModes` cannot fit every part.

### What changed
- `core/solve_frf.m`: elements count as connected only through a **shared triangular face** (new local function
  `face_components`, TET4 and TET10). Pieces hanging on by an edge or a corner are dropped like floating pieces
  (`res.DroppedElems`) instead of becoming mechanisms. **This is a change to the validated engine** (see `AGENTS.md`): it
  affects every harmonic analysis, not only the GA. `core/solve_static.m` still joins elements by shared nodes.
- `optimizers/genetic/genetic_optimize.m`:
  - a layout that `idt_clean_bricks` had to return uncleaned (`rep.Reverted`) costs 50 like an invalid design;
  - loose material adds `1 + Dropped / NumElems` to the cost (`loose_penalty`), so any layout without loose material beats one
    with it unless the goal differs by more than 1 (a factor 10 in peak T);
  - a warning if even the best layout could not be cleaned.
- `functions/design/idt_polish_bricks.m`: candidates the clean-up returned uncleaned are dropped; a candidate with loose
  material is never accepted. (Polish is also used by SIMP and the neural network.)
- New `functions/analysis/idt_auto_nmodes.m`: analyses a few random cleaned layouts and raises `NModes` until every one reaches
  1.5 x modal coverage (`MaxModes` 150). Layouts, not the full part, because removing bricks lowers every mode.
- `CASE_GA_Isolator.m` no longer contains settings of one problem:
  - brick density / layers, damping and mesh come from the problem file (overrides are commented examples only);
  - `SwitchAllDesignMaterial = true` sets `MinFill = 0.1` and `MaxOverlap = 1`, so (almost) all design material is switchable;
    elements of the other parts inside a brick always stay solid;
  - the sweep follows the goal (from the lowest of `Pass`/`Band` to `Band(2)`), and `FreqStep` is at most `Zeta x f` so a
    resonance cannot hide between two sweep points;
  - `FieldRadius = []` = 2 brick edges (any brick size); `NModes` sized by `idt_auto_nmodes` in a new step 3;
  - `NumWorkers` setting (default 2; the pool is restarted only if its size differs); a clear early error for a problem
    without design bricks; the report says "loose elements" (want 0);
  - run size 40 x 40 generations, stall 10, polish 8 steps.

### Tested (this machine)
Same 30 random layouts of Design3 (seed 3), after the clean-up with `MinWidth`/`CloseGaps` 3:

| | mechanisms (f1 = 0) | layouts with loose material | permanent design elements | s / analysis |
|---|---|---|---|---|
| node-connected solver, `MinFill 0.5`, `MaxOverlap 0` | 13 of 23 | - | 5,647 | ~5 |
| face-connected solver, same bricks | 0 of 22 | 17 of 22 | 5,647 | 5.2 |
| face-connected solver, `MinFill 0.1`, `MaxOverlap 1` | 0 of 20 | 4 of 20 | 108 | 4.8 |

Short runs of the whole case (10 layouts x 2 generations, figures, STL, save; test files deleted afterwards):

| problem | bricks | modes (auto) | result |
|---|---|---|---|
| Design3, polish 1 step | 640 (27 x 27 x 1) | 28 -> 71 | OK, 0 loose elements |
| Design3, `Layers = [0 0 2]` | 1280 (27 x 27 x 2) | 28 -> 75 | OK, 0 loose elements |
| VibrationIsolator (1 part) | 2496 (32 x 32 x 3) | 8 -> 13 | OK, 0 loose elements |
| shapeDesign as a 3-part brick design | 704 | 48 | OK, 0 loose elements |
| shapeDesign as saved (`Type 'none'`) | 0 | - | stopped: "no design bricks" |

The last run was made before the early check in step 3 existed (it stopped in `genetic_optimize` after the mode check);
the new early error message itself was not run. Peak T values from 2 generations mean nothing and are not listed.

### Status
- Not done: a full-length run with these changes; the neural-network and SIMP cases with the new solver.
- `functions/analysis/idt_auto_nmodes.m` has `Author: InverseDesignToolbox` in its header instead of the house style
  `Author: Dr. Osman Sayginer (InverseDesignToolbox)`.

---

## 2026-11-30 - New sizing optimization: arm widths and lengths (`CASE_Sizing_Isolator.m`)

### Why
The brick optimizers decide where material goes but cannot make an arm longer or set its width exactly, and the shape cutters
only remove material. For the two-stage isolator `cad/design2(100mm).STEP` the question is simpler: which widths and lengths
of the 4 arms isolate best? That is a sizing problem with 4 numbers.

### What was added (new files only; no existing file changed)
- `functions/sizing/idt_isolator_geometry.m`: builds holder + 4 arms + inner frame + outer frame from `w1, L1` (inner arms)
  and `w2, L2` (outer arms). Holder and outer frame are fixed; the inner frame becomes a rectangular ring whose size follows
  from L1 and L2, so both lengths are free in the same 120 mm footprint. Built from flat outlines (polyshape) extruded to
  5 mm / 10 mm. Refuses designs whose inner frame comes closer than 2 mm to the holder or the outer frame.
- `functions/sizing/idt_sizing_evaluate.m`: dimensions -> geometry -> mesh -> analysis -> `log10(peak T)` with the same cost as
  `CASE_GA_Isolator.m` (`idt_isolation_cost`). Supports = the 4 bolt holes, found **by position** (`core/define_bc` `FixedFcn`),
  because face numbers change with every geometry. A failed design gets a penalty cost instead of stopping the run.
- `CASE_Sizing_Isolator.m`: TPU E = 33.23 MPa, zeta 0.17, 3 g on the holder, band 80-500 Hz, all three directions;
  baseline check (generated part vs the CAD part), `surrogateopt` with 120 analyses starting from today's dimensions,
  report, figures saved as PNG (for batch runs on the remote machine), optional TET10 check, STL, results file.
- `docs/13_sizing.md`.

Design decisions (agreed 2026-11-30): outer frame and holder fixed, inner frame may change, goal = transmissibility,
clamped at the 4 bolt holes (as mounted in the test), 2 inner + 2 outer arms for now.

### Baseline check (run 2026-11-30, TET4, Hmax 1.5 mm, this machine)
The outer frame of `design2(100mm).STEP` is a **5 mm plate with 15 x 15 mm bolt bosses (10 mm total) in the corners**, not
10 mm all round; the first generator version had that wrong (mass +57 %). After the fix:

| | CAD part | generated | difference |
|---|---|---|---|
| mass (incl. 3 g) | 56.79 g | 56.78 g | -0.01 % |
| f1 ... f6 [Hz] | 28.7 40.5 78.7 82.9 85.0 97.1 | 28.7 40.5 78.5 83.2 85.0 97.1 | within 0.3 % |
| peak T, 80-500 Hz | 4.06 | 4.07 | |

### What the analysis of today's design shows
- Mode 1 (28.7 Hz) is the vertical bounce of the holder. **Vertical isolation already works**: worst vertical T in the band 0.72.
- **Lateral isolation does not**: holder sliding modes at 83 and 97 Hz give T = 3.2 (y) and 4.07 (x). The arms are 5 mm thick
  but 5-10 mm wide, so they are stiffer sideways than vertically.
- From 103 Hz the **outer frame itself** vibrates (90-99 % of the motion; a 5 mm TPU plate held at 4 bolts). The holder moves
  little in those modes, but the frame is not designable.
- The soft frame has many modes: 24 modes reached only 285 Hz (coverage 0.57). `NModes` raised to 60 in the case.

### Smoke test
The whole case ran with 6 analyses (serial, 14 s each): report, figures (PNG), STL (watertight, 1 piece) and results file
work. Even these 6 random designs lowered the peak T from 4.07 to 3.12. Test files were deleted afterwards.

### Number of parallel workers and resuming (added the same day)
A run with MATLAB's default pool (one worker per core: 8 here) used over 90 % of this machine's 27.7 GB: every worker holds its
own model, about 2.2 GB each, plus about 2.5 GB for the main session. Step 5 of the case now has:
- `NumWorkers` (default 3): the pool is started with exactly this size (an existing pool of another size is closed first).
  Rule of thumb `floor((RAM_GB - 5) / 2.2)`: 3 for a 16 GB machine, 0 = serial.
- `CheckpointFile`: `results/Sizing_<RunName>_checkpoint.mat` is updated after every analysis. After a crash, Ctrl+C or a
  lost connection, set `Resume = true` and run again to continue where it stopped.
- `MaxFunctionEvaluations` is 90 (changed by the user).

### Clearance check (added the same day)
Mode-shape figures are exaggerated (largest motion = 8 % of the model size, about 14 mm here), so parts looked as if they passed
through each other (modes at 38 and 47 Hz). The analysis is linear and has no contact, so the real question is whether the gaps
close at a realistic vibration level. New files `functions/sizing/idt_sizing_gap_points.m` and
`functions/sizing/idt_sizing_clearance.m`; `idt_sizing_evaluate.m` and the case use them:
- step 3b of the case: `BaseAccel = 1 * 9.81` [m/s^2] (a variable) and `S.Clearance = struct(...)`; **comment out that line to
  switch the check off** (then everything is as before: same cost, checked).
- relative motion across both gaps at 4 corners, x and y, base along x, y, z one at a time, whole sweep:
  `|T(p) - T(q)| * BaseAccel / (2 pi f)^2`. More than `MaxFraction` (0.5) of a gap closed adds `Weight` (10) x the excess to the cost.
- report: worst gap today and for the best design, table of every gap; the FRF figure is drawn without the gap points.
- also fixed: a design exactly at a geometric limit (e.g. L1 = 30 mm = 2.0 mm gap) was refused by rounding; now allowed.

Tested at 1 g: see `docs/13_sizing.md` section 2b (today 0.6 % of a gap; the softest design 92 %, penalized).
The base acceleration in the transmissibility test (run 019, IMU1 = base) was about 3 m/s^2 (0.3 g) above 30 Hz and
12 m/s^2 (1.2 g) at 20 Hz.

### Baseline figures (added the same day)
Step 4 of the case draws, with `PlotBaseline = true`, the figures of `SIM_HarmonicMotion.m` for the design BEFORE optimization
(the CAD part): imported parts, assembly faces, boundary conditions, mesh, design, FRF, mode shapes, transmissibility; the figure
names start with "Before optimization:". 8 figures; with `SaveFigures = true` (set at the top of the case) they are saved as
`results/Sizing_<RunName>_baseline01..08.png`. The generated part is compared with the CAD part in numbers only (mass,
frequencies, peak T). A first version also drew the generated part and a comparison figure; removed at the user's request.
Today's clearance is a third analysis (with the gap points).

### Status
Ready for the full run on the remote machine. Untested: the pool-size and resume code. The first full run (2:08 PM,
`results/Sizing_design2.*`) was made before the clearance check; use a new `RunName` to keep it.

---

## 2026-11-18 - New script `CALIBRATE_Stiffness.m`: Young's modulus from a measured resonance

### Why
The beam formula in `MaterialProperties.m` gives an E that includes errors specific to the tested arm geometry
(shear and joint flexibility; see the entry below). Using that E for new designs would carry those errors into
every design. The FE model of the tested specimen accounts for those effects, so the fitted E holds only the
material and can be used for designs that are not yet built.

**This is not the design model.** Run it once per material / print setting, on the specimen that was printed and tested.
Its output is a material struct that `SIM_*.m` (and through the saved parameters, `CASE_*.m`) use for new designs.

### What it does
1. Builds the FE model of the **tested specimen**: the same CAD, electronics mass and clamped faces as in the test, no design domain.
2. Runs a base-excitation sweep around the measured frequency with a trial E, and takes the natural frequency of the
   mode that dominates base motion along the tested direction (`MeasDir`, the mode closest to the transmissibility peak).
3. `E_new = E_trial x (f_measured / f_FE)^2`. This is exact for one material, because frequency scales with sqrt(E).
4. `Verify = true`: reruns with `E_new`, prints the check frequency and plots the FE transmissibility over the measured
   points (`MeasFile`).
5. `SaveResult = true`: saves `results/material_<Name>.mat` with
   - `Material` (Name, E, nu, rho, `LossFactor = 2 Zeta`), and
   - `Cal` (date, specimen, mass, whether the mass is confirmed, direction, f_measured, Zeta, trial E and f_FE, mesh).
   It also prints the line to paste into step 1 of a SIM script.

It warns while `MassConfirmed = false`. The electronics mass is still unconfirmed: 1.85 g gives about 26 MPa, 3 g about 33 MPa.

### Inputs (top of the script)
| Input | Value now | From |
|---|---|---|
| `f_measured` | 59.1 Hz | undamped natural frequency of the fit, sqrt(k/m)/(2 pi) |
| `Zeta` | 0.17 | c / (2 sqrt(k m)); stored as `LossFactor` 0.34 |
| `MeasDir` | 2 (y, through the 5 mm thickness) | test direction: **to confirm** (IMU x = through the thickness?) |
| `Spec.File`, `Spec.FixedFaces` | `cad/centDesign1.825arm.STEP`, `[2 6 12 8]` (arm end faces) | the tested specimen and how it was clamped |
| `ExtraMass`, `MassConfirmed` | 1.85 g, `false` | **weigh the electronics** |
| `Mat.E` (trial), `nu`, `rho` | 21.4 MPa, 0.45, 1201 kg/m^3 | the trial E does not affect the result |
| `MeshOrder`, `MeshHmax` | quadratic (TET10), 0.8 mm | match the design runs, or check the final design with TET10 |

### Tested
Run from a temporary copy with `SaveResult = false` (nothing was written to `results/`):
- f_FE = 53.49 Hz with E_trial = 21.4 MPa, which gives **E = 26.13 MPa** (1.85 g electronics). Modal coverage 3.0x.
- Check run with E = 26.13 MPa: f_FE = 59.10 Hz, equal to the measured 59.10 Hz.
- The mass warning shows; the calibration figure is drawn.

### Files
| File | Change |
|---|---|
| `CALIBRATE_Stiffness.m` | **new** |

No other file was changed. The scripts that will use the result (`SIM_HarmonicMotion.m` step 1 and `CASE_GA_Isolator.m`, which sets
`Zeta = 0.05` itself) still use the old values. They will be updated only after the mass is confirmed and the change is approved.

### Update (same day): electronics mass set to 3 g
In `CALIBRATE_Stiffness.m`: `ExtraMass = 3.0e-3`, `MassConfirmed = true` (the mass warning no longer shows).
Rerun from a temporary copy with `SaveResult = false`:
- f_FE = 47.43 Hz with E_trial = 21.4 MPa, which gives **E = 33.23 MPa**.
- Check run with E = 33.23 MPa: f_FE = 59.10 Hz (measured 59.10 Hz).

```matlab
TPU = struct('Name', 'TPU', 'E', 3.323e+07, 'nu', 0.45, 'rho', 1201, 'LossFactor', 0.340);
```

Not done yet: run the script itself to write `results/material_TPU.mat`. `SIM_HarmonicMotion.m` still has
`P.BC.ExtraMass = 1.85e-3` and the old E; it will be changed only with approval.

---

## 2026-11-18 - TPU stiffness (E) and damping (Zeta) from the transmissibility test (no code changed)

### Why
The scripts used assumed values (E = 46.8 MPa, Zeta = 0.05 in `CASE_GA_Isolator.m`, 0.1465 in `SIM_HarmonicMotion.m`).
The test data `Data/xFRF_amp_freq.csv` (fit in `Git Clone/SD1/Matlab_Code/MaterialProperties.m`) gives measured values.

### Damping: Zeta = 0.17
Single-mass fit of the measured transmissibility: k = 723.7 N/m, c = 0.660 N s/m, m = 5.24 g.

    Zeta = c / (2 sqrt(k m)) = 0.17      undamped natural frequency f_n = 59.1 Hz

The fitted model gives a peak T of 3.12, the same as the largest measured value (3.12 at 56 Hz).
Zeta and f_n do not depend on the mass used in the fit: a different m changes k and c in proportion.
- Measured at one resonance on one arm design. Higher modes (200 - 500 Hz) may be damped differently.
- It includes the fixture, the electronics and the air.
- With Zeta = 0.05 the model predicts peaks about 3x higher than the part really has.
- The same damping as a material loss factor: `'LossFactor', 0.34` (eta = 2 Zeta) in the material struct.

### Stiffness: E = 26 MPa (1.85 g electronics) or 33 MPa (3 g): sensor mass NOT yet confirmed
`MaterialProperties.m` gives E = 21.4 MPa from the beam formula `E = (k/4) L^3 / (12 Iz)`.
- The formula is right for its assumption: four arms, each fixed at the frame and guided at the pad (12 EI/L^3).
  It bends through the 5 mm thickness (y in the CAD, the direction the simulation loads). The 13/35 mass factor
  matches that arm shape.
- The arm direction checks out: bending across the 1.825 mm width instead would need E of about 170 MPa,
  which is implausible for TPU. To do: confirm that the IMU x axis (`TrX`) points through the part's thickness.
- The value is too low for the finite-element model. The arms are short and deep (L/h = 29.5/5, about 6), so beam
  theory leaves out shear (about 10 %) and the flexing where the arms join the pad and the frame. The FE model includes both.

FE check: `centDesign1.825arm.STEP`, TET10, Hmax 0.8 mm, E = 21.4 MPa, Zeta = 0.17, the four arm end faces
(2 6 12 8) clamped, extra mass on the center pad:

| Electronics mass | FE resonance (through thickness) | E the FE needs to reach 59.1 Hz |
|---|---|---|
| 3 g (as in `MaterialProperties.m`) | 47.4 Hz | 21.4 x (59.1/47.4)^2 = **33 MPa** |
| 1.85 g (as in `SIM_HarmonicMotion.m`) | 53.5 Hz | 21.4 x (59.1/53.5)^2 = **26 MPa** |

Frequency scales with sqrt(E), so these values are exact for the FE model. TET4 gave 49.7 Hz instead of 47.4 Hz
(3 g), about 5 % stiffer.

### Inputs in `MaterialProperties.m` that differ from the CAD
| Variable | Script | CAD | Effect on E |
|---|---|---|---|
| `m_electronics` | 3 g | the sim uses 1.85 g | about 25 %: **weigh the sensor and board** |
| `spring_volume` (per arm) | 180 mm^3 | 269 mm^3 (29.5 x 1.825 x 5) | about +3 % |
| `length` | 30 mm | 29.5 mm (pad edge to arm end) | about -5 % |
| `body_vol` | 1600 mm^3 | 1680 mm^3 | about +1 % |

The FE clamps only the arm end faces. If the test fixture grips part of each arm, the free length is shorter and
the matching E is lower: measure the free length on the rig.

### What to use (after the mass is confirmed)
```matlab
TPU = struct('Name', 'TPU', 'E', 26e6, 'nu', 0.45, 'rho', 1201);   % 33e6 if the electronics weigh 3 g
P.Analysis.Zeta = 0.17;
```
Calibration rule for later tests: `E_new = E_old x (f_measured / f_FE)^2`, with f_FE from the same geometry,
mass and clamping as the test.

### Still to do
- Weigh the electronics and choose 26 or 33 MPa (or rerun the FE check with the real mass).
- Confirm the test direction (IMU x = through the thickness).
- Measure the free arm length in the fixture.
- Update the materials and `Zeta` in `SIM_HarmonicMotion.m` and `CASE_GA_Isolator.m`, and the extra mass in both.

---

## 2026-11-17 - Printability clean-up follows the load path through solid parts (several design parts)

### Why
Every optimizer (GA, SIMP, neural network, static) cleans each layout with `idt_clean_bricks`, by default with
`KeepOnly = 'loadpath'`: a group of face-connected bricks is kept only if **that one group** touches both the
supports and the load. With two design regions separated by a solid part (outer frame | outer design frame |
**fixed frame** | inner design frame | holder) no single group touches both ends:
- inner design frame touches the holder (load) and the fixed frame,
- outer design frame touches the fixed frame and the outer frame (supports).

So the clean-up deleted **both design frames**, and its safety revert did not trigger because the original layout
"failed" the same test. Confirmed on a hand-built case: the old rule kept 0 of 3 groups.

### What it does now
For models with several design parts the clean-up builds a small graph of brick groups and solid pieces
(holder, fixed frame, outer frame, locked bricks):
- `'loadpath'`: a group is kept if it touches two different solid pieces, one of which reaches the supports and the
  other the load through the other groups. A group hanging off a single piece (a dead end) is still removed.
- `'attached'`: a group is kept if it is connected (through pieces and groups) to the supports or the load.
- `'all'`: unchanged.

**Models with one design part use exactly the old rule** (switched by `C.Multi`, set in `idt_clean_setup`).

### Files changed
| File | Change |
|---|---|
| `functions/design/idt_clean_setup.m` | adds `Multi`, `touchPiece` (brick x solid piece), `fixedPiece`, `needPiece` to the setup struct |
| `functions/design/idt_clean_bricks.m` | new local functions `keep_groups_multi` and `reach`; `keep_groups` calls them when `C.Multi` |

### Tested
- Hand-built case (support | g1 | middle | g2 | load, plus a dead-end group g3 on the middle piece):
  old rule kept `[0 0 0]`; new rule keeps `[1 1 0]` with a load path; with g2 removed nothing is kept (no path);
  `'attached'` keeps `[1 1 1]`.
- Three-part assembly with `P.Design.Part = [2 3]` (5 solid pieces): a random layout cleans to a valid design.
- Short GA run (`PopSize` 10, 2 generations): valid result, f1 = 141.7 Hz.
- Short SIMP run + `simp_postprocess` (target 250 Hz): valid result, f1 = 268.1 Hz, 386 of 736 bricks.
- Single-part model: `Multi = 0`, old rule used.

### Check of the other optimizer parts (no change needed)
- Finite-element solves, GA, SIMP, neural-network data and the connectivity test (`nn_validity_setup`) only use
  `model.ElemVar` / `model.VarBricks` and follow paths through solid pieces already.
- Not run: the neural-network optimizer (`CASE_NN_*`), the static optimizers and `idt_polish_bricks`. They use the
  same clean-up and model fields, so they should work.
- SIMP density filter: bricks of the two design frames that lie closer than the filter radius
  (auto: 1.3 x MinWidth x brick edge, about 6.5 mm at 2.5 mm bricks) are smoothed together across the solid frame
  between them. Harmless if the middle frame is wider than that; otherwise set a smaller `H.FilterRadius`.

---

## 2026-11-17 - Several design parts at once (`P.Design.Part = [2 4]`)

### Why
We want to analyse and redesign an assembly with two separate design regions:
outer frame, outer design frame, fixed frame, inner design frame, center holder.
Before this change `P.Design.Part` had to be ONE part number, so only one frame could be cut into bricks.

### What it does now
`P.Design.Part` can be a list of part numbers. All listed parts are cut into bricks on **one shared grid**;
every other part stays solid. A single number works exactly as before.

```matlab
P.Geometry.Files = {'cad/holder.STEP', 'cad/innerDesign.STEP', 'cad/fixedFrame.STEP', ...
                    'cad/outerDesign.STEP', 'cad/outerFrame.STEP'};
P.Design.Type = 'bricks';
P.Design.Part = [2 4];          % inner AND outer design frame; parts 1, 3, 5 stay solid
```

Step 3 then selects bricks in both frames with one rule (brick-center coordinates, meters), e.g. a square ring
with four bridges in each frame:

```matlab
r    = @(x,y) max(abs(x), abs(y));                                   % "square radius" from the center
ring = @(x,y,a1,a2,w) r(x,y) > a1 & r(x,y) < a2 & abs(x) > w & abs(y) > w;
M = idt_select_bricks(bricks, 'RemoveFcn', @(x,y,z) ring(x,y, 12.5e-3, 17.5e-3, 2.5e-3) ...   % inner design frame
                                                  | ring(x,y, 30e-3,   35e-3,   2.5e-3));     % outer design frame
```

The radii above are examples; use the real frame dimensions. A rule that also covers a non-design part
(e.g. the fixed frame between the two design frames) does nothing there, because that part has no bricks.

### How it works
- The grid covers the bounding box of all design parts together (one brick size everywhere).
- A grid cell becomes a brick if at least `MinFill` of it is design-part material and at most `MaxOverlap`
  of it is material of another part (default 0).
- The bricks are handed to the engine in its existing **box mode** (`core/build_model.m`): mesh elements whose
  centroid lies in a brick become switchable.
- Box mode also caught a few elements of non-design parts at part boundaries (59 holder elements in the test).
  These are now forced solid after the model is built, so only the design parts can change.

### Files changed (nothing in `core/`)
| File | Change |
|---|---|
| `functions/model/idt_make_bricks_multi.m` | **new**: builds the shared brick grid for several parts |
| `functions/model/idt_make_bricks.m` | calls `idt_make_bricks_multi` when `P.Design.Part` has more than one entry |
| `functions/model/idt_validate_params.m` | accepts a list of different, valid part numbers |
| `functions/model/idt_assemble_model.m` | keeps elements of non-design parts solid; damper option uses the first design part's material |
| `docs/01_model_setup.md` | documents the list form of `Part` |

### Tested
On the shipped three-part assembly (`03AccHolder` / `02DesignFrame` / `01FixedFrame`), with
`P.Design.Part = [2 3]` (design frame + fixed frame), `Density = 20`:

- Shared grid: 22 x 22 x 2 bricks of 2.5 mm, 800 bricks; parameter check passes.
- Switchable elements: holder 0, design frame 5872, fixed frame 5461.
- A ring cut in each frame: valid design, no floating elements, f1 = 222 Hz (all bricks present: 302 Hz),
  mass 19.9 g (all present: 23.8 g).
- `plot_design` and `idt_plot_brick_selection` work.
- Single-part mode (`P.Design.Part = 2`) gives the same bricks as before (384).

### Limits / not yet tested
- Only the SIM workflow was run here. (Update, same day: the optimizers' clean-up deleted multi-region designs;
  fixed and GA / SIMP tested, see the entry above.)
- The shape-cutter optimizers (`CASE_GA_Shape_*`, `SIM_ShapeCutters.m`) still take one design part only.
- `export_geometry(..., 'Content', 'design')` uses a single design part and stops with an error for a list;
  `'structure'` and `'bricks'` exports are unaffected.
- Bricks touching supports, the load or output points stay locked solid, as with one design part.
- File order matters: where parts overlap the FIRST part owns the overlap, and face numbers depend on the order.
  Read `P.BC.FixedFaces` again from the step-1 figure for a new assembly.
