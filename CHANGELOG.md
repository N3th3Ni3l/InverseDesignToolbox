# Changelog

Changes made to this copy of the InverseDesignToolbox, with the reason for each and how to use it.
Newest entries at the top. Dates are YYYY-MM-DD.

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
