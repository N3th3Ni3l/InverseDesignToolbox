%% CASE_GA_Isolator  -  vibration isolator: find the brick layout that blocks a frequency band.
%
%  Case study = saved simulation parameters + the genetic-algorithm optimizer + figures. The GOAL is isolation: the clamped
%  base moves, and the protected output point (the sensor on the holder) must move as little as possible inside a frequency
%  band. The measure is the transmissibility T = |response of the output / motion of the base|. T < 1 means the vibration is
%  reduced, T > 1 means it is amplified. The optimizer minimizes the LARGEST T inside the band, so every resonance in the band
%  counts (not only the first one). Details: docs/09_isolator.md.
%
%  Optional FLAT PASSBAND (H.Isolation.Pass): below the stop band the response should follow the base (T = 1, no resonance peak),
%  within +-PassTol dB. Flat below a corner AND isolating above it is a low-pass behaviour: it needs strong damping (P.Analysis.Zeta)
%  and several modes working together; a single resonance cannot do it (docs/09_isolator.md).
%
%  A frequency target on f1 alone does NOT make an isolator: a second mode inside the band puts a peak above 1 there.
%
%  Steps:  1. load the problem   2. isolation goal and options   3. build the model (modes sized automatically)
%          4. optimize   5. report   6. figures
%          7. manufacturable shape: preview + STL file   8. save
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

clear; clc; close all;
addpath(genpath(fileparts(mfilename('fullpath'))));

%% 1. LOAD THE PROBLEM  (the parameters saved by SIM_HarmonicMotion.m: any parts, any number of design parts, any brick grid)
ProblemName = 'origDesign';
RunTag      = '';                    % added to the result file names, e.g. '_3layer', so queued runs of one problem do not overwrite each other
P = idt_load_params(ProblemName);
P = idt_fill_defaults(P, idt_default_params());     % older problem files may miss newer fields

% Geometry, materials, damping (P.Analysis.Zeta or material loss factors), mesh and brick grid come from the problem file.
% Override them here only on purpose ([] = keep the problem file's value; one line each, so a run_batch queue can set them):
Density = [];                                % brick size: 0 = coarse ... 100 = finest (P.Design.Density); bigger bricks = fewer variables
Layers  = [];                                % hard brick counts per axis [nx ny nz], 0 = follow Density, e.g. [0 0 2] (P.Design.Layers)
Hmax    = [];                                % [m] mesh element size (P.Mesh.Hmax). Smaller bricks need a finer mesh: keep it <= ~0.7 x
                                             %     the smallest brick edge (step 3 prints the check)
Zeta    = [];                                % modal damping ratio (P.Analysis.Zeta): use the MEASURED value of your material. Resonance
                                             %     peaks are about 1/(2 Zeta) high: 0.05 -> 10x, 0.17 -> 3x (see docs/09_isolator.md)
if ~isempty(Density), P.Design.Density = Density; end
if ~isempty(Layers),  P.Design.Layers  = Layers;  end
if ~isempty(Hmax),    P.Mesh.Hmax      = Hmax;    end
if ~isempty(Zeta),    P.Analysis.Zeta  = Zeta;    end
P.Analysis.Transmissibility = true;          % REQUIRED for this goal (also switched on automatically)

% Make ALL design material switchable. Grid cells at the outline of a design part that are mostly empty (MinFill) or that
% overlap another part (MaxOverlap) are otherwise not bricks, and their design material stays in EVERY layout as permanent
% slivers. Once the bricks around such a sliver are removed it hangs on by an edge: a zero-frequency mechanism or loose
% material. Elements of the other parts inside a brick always stay solid (only design material is ever removed).
SwitchAllDesignMaterial = true;
if SwitchAllDesignMaterial && strcmpi(P.Design.Type, 'bricks')
    P.Design.MinFill    = min(P.Design.MinFill, 0.1);
    P.Design.MaxOverlap = 1;
end

%% 2. ISOLATION GOAL AND OPTIONS  (explained in functions/analysis/idt_isolation_options.m and optimizers/genetic/genetic_options.m)
H = struct();
H.Objective = 'MinTransmissibility';         % ISOLATOR: the smallest peak transmissibility inside the band
H.Isolation.Band    = [80 500];             % [f_low f_high] Hz that must be blocked
H.Isolation.Output  = 1;                     % protected output point(s): 1 = holder centre, 2 = second point, 'all' = worst of all
H.Isolation.Pairs   = [3 3; 1 1; 2 2];       % [response base] directions, 1 x, 2 y, 3 z: [3 3] = vertical base motion -> vertical response
                                             % [3 3; 1 1; 2 2] = block vertical AND both lateral directions (the worst one counts)
H.Isolation.Pass    = [2 30];               % FLAT PASSBAND [f_low f_high] Hz: T should stay near 1 here (no resonance peak); [] = no passband rule
H.Isolation.PassTol = 3;                    % allowed deviation of 20*log10(T) in the passband [dB] (3 dB = T between 0.71 and 1.41)
                                             % between Pass(2) and Band(1) the response is free (the transition from passing to blocking)
H.Isolation.TargetT = [];                    % stop as soon as the peak T in the band is below this (0.1 = -20 dB); [] = never stop early
H.VolMax      = [];                          % optional: largest volume fraction of the design domain, 0..1
H.PopSize     = 60;                          % individuals per generation (each one is a real analysis)
H.Generations = 40;                          % maximum number of generations
H.StallGenerations = 10;                     % stop when the best cost has not improved for this many generations
H.EliteCount  = 3;                           % best individuals copied unchanged into the next generation
H.CrossoverFraction = 0.8;                   % fraction of children made by two-point crossover
H.MutationRate = 0.01;                      % probability that a brick flips
H.VolFracRange = [0.05 0.45];                % volume fraction of the random starting layouts
H.FieldRadius  = [];                         % smoothness of the random starting layouts [m]; [] = 2 brick edges (any brick size)
H.UseParallel  = true;                       % evaluate the population in parallel (Parallel Computing Toolbox)
H.Seed         = 1;                          % random seed of the starting population
% PRINTABILITY: every individual is cleaned (no checkerboards / islands / thin features) and the answer is polished.
H.Clean  = struct('MinWidth', 2, 'CloseGaps', 3, 'Overhang', true, 'KeepOnly', 'loadpath');
H.Polish = struct('MaxSteps', 20, 'Tol', 0.5);       % brick-by-brick fine tuning of the peak T with the real analysis; [] = off
                                             % (every step analyses each boundary brick toggled: often 100+ analyses per step)

% The sweep follows the goal: it must contain the passband and the band; nothing above the band is needed (a higher
% FreqEnd only asks for more modes).
fLow = H.Isolation.Band(1);  if ~isempty(H.Isolation.Pass), fLow = min(fLow, H.Isolation.Pass(1)); end
P.Analysis.FreqStart = fLow;
P.Analysis.FreqEnd   = H.Isolation.Band(2);
% Resolution: a resonance peak is about 2 x Zeta x f wide. With a coarser step a peak can fall between two sweep points and
% look much lower than it is, and the GA learns to hide resonances there.
fRes = H.Isolation.Band(1);  if ~isempty(H.Isolation.Pass), fRes = min(fRes, H.Isolation.Pass(2)); end
P.Analysis.FreqStep = min(P.Analysis.FreqStep, max(P.Analysis.Zeta * fRes, 0.25));

%% 3. BUILD THE MODEL
model = idt_build_model(P);
assert(model.NumVars > 0, 'CASE_GA_Isolator:NoBricks', ['Problem "%s" has no switchable design bricks ' ...
    '(P.Design.Type = ''%s''). Use P.Design.Type = ''bricks'' and P.Design.Part = the part(s) to design.'], ProblemName, P.Design.Type);
g = model.Bricks.Grid;
if isempty(H.FieldRadius), H.FieldRadius = 2 * min(g.Size(g.N > 1 | all(g.N == 1))); end
% Enough modes for the soft layouts the GA tries (not just the full part): the highest kept mode must be above
% 1.5 x FreqEnd, or the transmissibility at the top of the band is not reliable.
model = idt_auto_nmodes(model, struct('Coverage', 1.5, 'VolFracRange', H.VolFracRange, ...
                                      'FieldRadius', H.FieldRadius, 'Clean', H.Clean, 'Seed', H.Seed));

%% 4. OPTIMIZE  (evolve the layouts; every individual is cleaned and analysed with transmissibility)
% Parallel workers: each one holds its own copy of the model, so RAM sets the limit (about 2 GB each for a 100k-element
% model, plus about 2.5 GB for this session): 16 GB -> 2, at most 3.  0 = serial. genetic_optimize and the polish step
% reuse this pool instead of opening the default (one worker per core) one.
NumWorkers = 4;
if NumWorkers > 0 && H.UseParallel && license('test', 'Distrib_Computing_Toolbox') && ~isempty(ver('parallel'))
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= NumWorkers
        delete(pool);  parpool('Processes', NumWorkers, 'IdleTimeout', Inf);
    end
else
    H.UseParallel = false;
end
out = genetic_optimize(model, H);
met = out.met;  res = out.res;  I = out.H.Isolation;

%% 5. REPORT
fprintf('\n---------------- ISOLATOR RESULT ----------------\n');
fprintf('  real FEA analyses used : %d  (%d generations), total time %.0f s\n', out.NumEvaluations, out.Generations, out.TotalTime);
fprintf('  design bricks kept     : %d of %d\n', nnz(out.X), model.NumVars);
fprintf('  band to block          : %g - %g Hz\n', I.Band);
if ~isempty(I.Pass)
    fprintf('  PASSBAND %g - %g Hz     : largest deviation from T = 1 is %.1f dB (allowed %.1f dB)   [%s]\n', I.Pass, out.PassDev, I.PassTol, ...
        ternary(out.PassDev <= I.PassTol, 'flat: OK', 'NOT flat'));
end
fprintf('  PEAK T IN THE BAND     : %.3g  (%.1f dB)  at %.0f Hz   [%s]\n', out.PeakT, 20 * log10(out.PeakT), out.Isolation.Worst.PeakFreq, ...
    ternary(out.PeakT < 1, 'isolates: the whole band is reduced', 'NOT isolating: T > 1 somewhere in the band'));
disp(out.Isolation.Table);
fprintf('  f1 / f2                : %.2f / %.2f Hz\n', met.f1, met.f2);
fprintf('  mass                   : %.2f g\n', met.Mass * 1e3);
fprintf('  loose elements         : %d   (floating, or hanging on by an edge / corner: want 0)\n', met.Dropped);
fprintf('  modal coverage         : %.1fx   (want > 1.5; below that the T at the top of the band is not reliable)\n', res.ModalCoverage);
fprintf('-------------------------------------------------\n');

%% 6. FIGURES
genetic_plot_history(out);                                       % best and mean cost per generation
idt_plot_brick_selection(model.Geom, model.Bricks, out.M);       % the layout as clean bricks
idt_plot_isolation(res, I, sprintf('zeta %.2f, ', P.Analysis.Zeta));                                      % transmissibility with the band marked
idt_plot_analysis(model, out.X, res, 'Design', false, 'Transmissibility', false);   % force response, modes

%% 7. MANUFACTURABLE SHAPE: preview and STL file  (the part you print; checked for a closed surface)
stl = idt_export_stl(model, out.X, ['isolator_design_' ProblemName RunTag]);    % results/isolator_design_<ProblemName>.stl, in mm

%% 8. SAVE
if ~isfolder(fullfile(idt_root(), 'results')), mkdir(fullfile(idt_root(), 'results')); end
save(fullfile(idt_root(), 'results', ['ISO_' ProblemName RunTag '.mat']), 'out', 'H', 'P');
fprintf('Saved results/ISO_%s.mat\n', [ProblemName RunTag]);

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end
