%% CALIBRATE_Stiffness  -  Young's modulus of a printed material from a measured resonance (FE calibration).
%
%  Run this ONCE per material / print setting, on a specimen that was PRINTED AND TESTED. It is not the design model:
%  the result is a material property that the SIM_*.m and CASE_*.m scripts then use for new, not yet built designs.
%
%  Why not the beam formula? A hand formula such as E = (k/4) L^3 / (12 I) ignores shear and the flexibility where the
%  arms join the pad and the frame. For short, deep arms (length/depth about 6) that error is about 50 %, and it belongs
%  to that one specimen geometry. Here the finite-element model of the specimen accounts for those effects, so
%  only the material is left in the fitted E.
%
%  How it works:
%     1. build the FE model of the TESTED specimen (same CAD, electronics mass and clamping as in the test)
%     2. find its resonance f_FE for base motion along the tested direction, with a trial modulus E_trial
%     3. frequency scales with sqrt(E), so   E_new = E_trial * (f_measured / f_FE)^2   (exact for one material)
%     4. optional: rerun with E_new to verify, and plot it over the measured transmissibility
%     5. save the material struct to results/material_<Name>.mat
%
%  Inputs to take from the test fit (Git Clone/SD1/Matlab_Code/MaterialProperties.m):
%     f_measured = UNDAMPED natural frequency of the fit, sqrt(k/m)/(2 pi)   [Hz]
%     Zeta       = c / (2 sqrt(k m))   (does not change the natural frequency; stored as LossFactor = 2 Zeta)
%
%  What carries over to new designs: the same printer settings (infill, walls, layer height, temperature, print
%  orientation) and loading in the same direction relative to the print layers. Calibrate with the element order
%  (P.Mesh.Order) the design runs use, or check the final design with the same order as here.
%
%  UNITS: meters, kilograms, newtons, seconds, Hz.
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

clear; clc; close all;
addpath(genpath(fileparts(mfilename('fullpath'))));


%% 1. TEST RESULT  (from the transmissibility fit of the tested specimen)
f_measured = 59.1;          % undamped natural frequency of the fit [Hz]  (k = 723.7 N/m, m = 5.24 g)
Zeta       = 0.17;          % damping ratio of the fit, c / (2 sqrt(k m))  (c = 0.660 N s/m)
MeasDir    = 2;             % direction of the base motion in the test: 1 = x, 2 = y, 3 = z (y = through the 5 mm thickness)
MeasFile   = 'C:\Users\natha\SD1\SD1\Data\xFRF_amp_freq.csv';   % measured data to overlay ('' = no overlay)
MeasFreqCol = 'f_IMU1_Hz';  % column with the frequency [Hz]
MeasTCol    = 'Trx';        % column with the measured transmissibility


%% 2. TESTED SPECIMEN  (must match the test, not the design you want to optimize)
Spec.File       = 'cad/centDesign1.825arm.STEP';   % CAD of the specimen that was tested
Spec.Scale      = 1;                               % file units -> meters
Spec.FixedFaces = [2 6 12 8];                      % clamped faces in the test (here the four arm end faces)
Spec.OutPoint   = [0 5e-3 0];                      % where the sensor measured [m] (top of the center pad)

ExtraMass     = 3.0e-3;                            % electronics on the pad [kg] (3 g, set 2026-11-18)
MassConfirmed = true;                              % true = the electronics mass is known (false prints a warning)
ExtraMassBox  = [-10.25e-3 10.25e-3 -0.1e-3 5.1e-3 -8.1e-3 8.1e-3];   % where the electronics sit [xmin xmax ymin ymax zmin zmax]

Mat.Name   = 'TPU';         % name of the calibrated material (also the file name of the result)
Mat.E      = 21.4e6;        % TRIAL modulus [Pa]: any reasonable value, the result does not depend on it
Mat.nu     = 0.45;          % Poisson ratio (assumed; frequency barely depends on it)
Mat.rho    = 1201;          % density [kg/m^3] (measure: specimen mass / CAD volume)


%% 3. MODEL SETTINGS
MeshHmax   = 0.8e-3;        % element size [m]; refine until f_FE stops changing
MeshOrder  = 'quadratic';   % 'quadratic' (TET10, accurate) | 'linear' (TET4, a few % stiffer): match the design runs
Verify     = true;          % rerun with E_new and plot it over the measured data
SaveResult = true;          % save results/material_<Name>.mat

if ~MassConfirmed
    warning('CALIBRATE:Mass', ['ExtraMass = %.2f g is NOT confirmed. E scales with the mass on the pad ' ...
        '(1.85 g -> about 26 MPa, 3 g -> about 33 MPa): weigh the electronics.'], ExtraMass * 1e3);
end


%% 4. FE MODEL OF THE SPECIMEN WITH THE TRIAL MODULUS
P = specimen_params(Spec, Mat, ExtraMass, ExtraMassBox, MeshHmax, MeshOrder, f_measured, Zeta);
geom = idt_import_geometry(P);
idt_validate_params(P, geom);
bricks = idt_make_bricks(P, geom);
bc   = idt_make_bc(P);
mesh = idt_make_mesh(P, geom);
model = idt_assemble_model(P, geom, bricks, bc, mesh);
[res, met] = idt_analyze(model, []);
assert(met.Valid, 'The specimen model is not valid (check FixedFaces / OutPoint).');

% resonance for base motion along MeasDir: the natural frequency closest to the transmissibility peak
[f_FE, Tpk, fpk] = resonance(res, met, MeasDir);
E_new = Mat.E * (f_measured / f_FE)^2;


%% 5. RESULT
dirName = 'xyz';
fprintf('\n---------------- STIFFNESS CALIBRATION ----------------\n');
fprintf('  specimen               : %s, %s, Hmax %.2f mm\n', Spec.File, upper(MeshOrder), MeshHmax * 1e3);
fprintf('  electronics mass       : %.2f g %s\n', ExtraMass * 1e3, ternary(MassConfirmed, '(confirmed)', '(NOT CONFIRMED)'));
fprintf('  base motion            : %s\n', dirName(MeasDir));
fprintf('  FE with E_trial        : %.2f MPa -> f_FE = %.2f Hz  (T peak %.2f at %.2f Hz)\n', Mat.E / 1e6, f_FE, Tpk, fpk);
fprintf('  measured               : f_n = %.2f Hz\n', f_measured);
fprintf('  CALIBRATED E           : %.2f MPa   = %.2f x (%.2f / %.2f)^2\n', E_new / 1e6, Mat.E / 1e6, f_measured, f_FE);
fprintf('  loss factor            : %.3f  (= 2 x Zeta)\n', 2 * Zeta);
fprintf('  modal coverage         : %.1fx\n', res.ModalCoverage);
fprintf('-------------------------------------------------------\n');
fprintf('Use in SIM_*.m step 1:\n');
fprintf('  %s = struct(''Name'', ''%s'', ''E'', %.4g, ''nu'', %.2f, ''rho'', %g, ''LossFactor'', %.3f);\n', ...
        Mat.Name, Mat.Name, E_new, Mat.nu, Mat.rho, 2 * Zeta);


%% 6. VERIFY  (rerun with E_new; plot over the measured transmissibility)
if Verify
    Mat2 = Mat;  Mat2.E = E_new;
    P2 = specimen_params(Spec, Mat2, ExtraMass, ExtraMassBox, MeshHmax, MeshOrder, f_measured, Zeta);
    geom2  = idt_import_geometry(P2);
    model2 = idt_assemble_model(P2, geom2, idt_make_bricks(P2, geom2), idt_make_bc(P2), mesh);
    [res2, met2] = idt_analyze(model2, []);
    f_check = resonance(res2, met2, MeasDir);
    fprintf('Check with E_new: f_FE = %.2f Hz (measured %.2f Hz)\n', f_check, f_measured);

    figure('Name', 'Stiffness calibration', 'Color', 'w');
    T2 = squeeze(res2.TAmp(1, MeasDir, MeasDir, :));
    semilogy(res2.Freq, T2, 'b-', 'LineWidth', 1.5, 'DisplayName', sprintf('FE, E = %.1f MPa, \\zeta = %.2f', E_new / 1e6, Zeta));
    hold on;
    if ~isempty(MeasFile) && isfile(MeasFile)
        D = readtable(MeasFile, 'VariableNamingRule', 'preserve');
        ok = ~isnan(D.(MeasFreqCol)) & ~isnan(D.(MeasTCol));
        semilogy(D.(MeasFreqCol)(ok), D.(MeasTCol)(ok), 'ko', 'MarkerFaceColor', 'k', 'DisplayName', 'measured');
    end
    xline(f_measured, 'k:', 'DisplayName', 'measured f_n');
    yline(1, 'k--', 'HandleVisibility', 'off');
    grid on; xlabel('frequency [Hz]'); ylabel(sprintf('T_{%s%s}', dirName(MeasDir), dirName(MeasDir)));
    title(sprintf('%s: calibrated E = %.1f MPa (electronics %.2f g)', Mat.Name, E_new / 1e6, ExtraMass * 1e3), 'Interpreter', 'none');
    legend('Location', 'best');
end


%% 7. SAVE
if SaveResult
    Material = struct('Name', Mat.Name, 'E', E_new, 'nu', Mat.nu, 'rho', Mat.rho, 'LossFactor', 2 * Zeta);
    Cal = struct('Date', char(datetime('today', 'Format', 'yyyy-MM-dd')), 'Specimen', Spec, ...
                 'ExtraMass', ExtraMass, 'MassConfirmed', MassConfirmed, 'MeasDir', MeasDir, ...
                 'f_measured', f_measured, 'Zeta', Zeta, 'E_trial', Mat.E, 'f_FE_trial', f_FE, ...
                 'MeshOrder', MeshOrder, 'MeshHmax', MeshHmax);
    folder = fullfile(idt_root(), 'results');
    if ~isfolder(folder), mkdir(folder); end
    file = fullfile(folder, ['material_' Mat.Name '.mat']);
    save(file, 'Material', 'Cal');
    fprintf('Saved results/material_%s.mat  (load it with: S = load(''%s''); S.Material)\n', Mat.Name, file);
end


%% ------------------------------------------------------------------------------------------------------------
function P = specimen_params(Spec, Mat, ExtraMass, ExtraMassBox, Hmax, Order, f_measured, Zeta)
% parameter struct of the TESTED specimen: no design domain, base excitation sweep around the measured resonance
    P = struct();
    P.Geometry.Files     = {Spec.File};
    P.Geometry.Names     = {'Specimen'};
    P.Geometry.Scale     = Spec.Scale;
    P.Geometry.Materials = {struct('Name', Mat.Name, 'E', Mat.E, 'nu', Mat.nu, 'rho', Mat.rho)};

    P.Design.Type = 'none';  P.Design.Part = 1;  P.Design.MinPrintSize = 1e-3;  P.Design.Density = 20;
    P.Design.Layers = [0 0 0];  P.Design.MinFill = 0.5;  P.Design.MaxOverlap = 0;

    P.BC.FixedFaces    = Spec.FixedFaces;
    P.BC.LoadFaces     = [];
    P.BC.LoadPoint     = Spec.OutPoint;     % the force response is not used; base excitation drives the calibration
    P.BC.LoadDirection = [0 1 0];
    P.BC.LoadAmplitude = 1;
    P.BC.OutPoints     = Spec.OutPoint;
    P.BC.ExtraMass     = ExtraMass;
    P.BC.ExtraMassBox  = ExtraMassBox;

    P.Mesh.Hmax = Hmax;  P.Mesh.Order = Order;  P.Mesh.Refine = {};

    P.Analysis.Type             = 'ModalHarmonic';
    P.Analysis.FreqStart        = max(1, 0.25 * f_measured);
    P.Analysis.FreqEnd          = 3 * f_measured;
    P.Analysis.FreqStep         = f_measured / 400;
    P.Analysis.Zeta             = Zeta;
    P.Analysis.NModes           = 12;
    P.Analysis.Transmissibility = true;
end

function [fn, Tpk, fpk] = resonance(res, met, dir)
% undamped natural frequency of the mode that dominates base motion along dir (closest to the transmissibility peak)
    T = squeeze(res.TAmp(1, dir, dir, :));
    [Tpk, i] = max(T);
    fpk = res.Freq(i);
    [~, k] = min(abs(met.NaturalFreqs - fpk));
    fn = met.NaturalFreqs(k);
end

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end
