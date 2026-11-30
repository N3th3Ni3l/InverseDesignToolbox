%% CASE_Sizing_Isolator  -  vibration isolator: find the arm WIDTHS and LENGTHS that block a frequency band.
%
%  Sizing optimization: the shape is fixed (holder, 4 arms, inner frame, outer frame, like cad/design2(100mm).STEP) and a few
%  dimensions are the unknowns. Every candidate is BUILT from its dimensions (idt_isolator_geometry), meshed and analysed with
%  the real FEA, so the result is an exact, smooth part (no bricks). The goal is the same as in CASE_GA_Isolator.m: the
%  smallest peak transmissibility T at the sensor inside a frequency band. Details: docs/13_sizing.md.
%
%     design variables   w1, L1   inner arms (holder -> inner frame)       the holder and the outer frame never change;
%                        w2, L2   outer arms (inner frame -> outer frame)   the inner frame follows from L1 and L2
%     optimizer          surrogateopt (Global Optimization Toolbox): fits a cheap model of the cost through the designs analysed
%                        so far and picks the next one where it expects improvement. Few variables + an expensive analysis is
%                        exactly what it is made for (about 100 analyses for 4 variables).
%
%  Steps:  1. the problem (material, load, outputs, mesh, analysis)   2. design variables   3. isolation goal
%          4. baseline check: does the generated part behave like the CAD part?   5. optimize   6. report   7. figures
%          8. optional TET10 check   9. STL file   10. save
%  Supports: the outer frame is clamped at its 4 bolt holes (found by position, idt_sizing_evaluate).
%
%  Runs well in batch mode on a remote machine:  matlab -batch "CASE_Sizing_Isolator"  (figures are saved as PNG, step 7).
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

clear; clc; close all;
addpath(genpath(fileparts(mfilename('fullpath'))));
RunName = 'design2';                 % results/Sizing_<RunName>.mat, .stl, figures

%% 1. THE PROBLEM  (everything except the geometry; the geometry is generated from the dimensions)
TPU = struct('Name', 'TPU', 'E', 33.23e6, 'nu', 0.45, 'rho', 1201);   % E from CALIBRATE_Stiffness.m (3 g, TET10)

P = struct();
P.BC.LoadPoint     = [0 0 5e-3];                 % [m] top of the holder centre (needed by the model; T does not depend on it)
P.BC.LoadDirection = [0 0 1];
P.BC.LoadAmplitude = 1;
P.BC.OutPoints     = [0 0 5e-3; ...              % output 1: the SENSOR (holder centre, top)  -> the isolation goal
                      10e-3 7.5e-3 5e-3];        % output 2: holder corner (shows rocking / twisting), report only
P.BC.ExtraMass     = 3e-3;                       % [kg] electronics, spread over the holder
P.BC.ExtraMassBox  = [-10.5e-3 10.5e-3 -8e-3 8e-3 0 5e-3];
P.Mesh.Hmax        = 1.5e-3;                     % [m] arms are at least 2 mm wide: keep about 2 elements across
P.Mesh.Order       = 'linear';                   % TET4 for the search (fast); step 8 can check the answer with TET10
P.Analysis.Type      = 'ModalHarmonic';
P.Analysis.FreqStart = 2;
P.Analysis.FreqEnd   = 500;                      % [Hz] the band (step 4) must lie inside the sweep
P.Analysis.FreqStep  = 3;
P.Analysis.Zeta      = 0.17;                     % measured (transmissibility test of the TPU specimen)
P.Analysis.NModes    = 60;                       % the soft frame has many modes: 60 reach about 1.5 x 500 Hz (check "modal coverage")
P.Analysis.Transmissibility = true;

S = struct();
S.P     = P;
S.Mat   = TPU;                                   % one material for everything, or {layer, frame}
S.Fixed = [];                                    % fixed dimensions: [] = cad/design2(100mm).STEP (see idt_isolator_geometry)
S.Round = 0.1e-3;                                % dimensions in steps of 0.1 mm
S.Penalty = 2;                                   % cost of an impossible design (peak T = 100)

%% 2. DESIGN VARIABLES  (bounds [m]; the generator also refuses an inner frame closer than 2 mm to holder or outer frame)
Baseline = struct('w1', 5e-3, 'L1', 17e-3, 'w2', 10e-3, 'L2', 15e-3);   % today's dimensions (cad/design2(100mm).STEP)
S.Names = fieldnames(Baseline)';                 % order of the design vector: {'w1','L1','w2','L2'}
x0 = cellfun(@(n) Baseline.(n), S.Names);
%          w1       L1       w2       L2
LB = [  2.0e-3   8.0e-3   2.0e-3   3.0e-3 ];
UB = [  8.0e-3  30.0e-3  12.0e-3  27.0e-3 ];

%% 3. ISOLATION GOAL  (explained in functions/analysis/idt_isolation_options.m)
S.Isolation = struct();
S.Isolation.Band    = [80 500];                  % [Hz] band that must be blocked
S.Isolation.Output  = 1;                         % the sensor
S.Isolation.Pairs   = [3 3; 1 1; 2 2];           % [response base]: vertical->vertical AND both lateral directions (worst counts);
                                                 % [3 3] = vertical only (sliding / rocking modes in the band are then ignored)
S.Isolation.Pass    = [];                        % optional flat passband, e.g. [2 50]; [] = none

%% 4. BASELINE CHECK  (the generated part with today's dimensions must behave like the CAD part)
% If these two disagree, the generator does not describe your part and nothing after this step can be trusted.
CheckCAD = true;                                 % false = skip (saves two analyses)
if CheckCAD
    fprintf('--- Baseline check ---\n');
    Pc = P;  Pc.Geometry.Files = {'cad/design2(100mm).STEP'};  Pc.Geometry.Names = {'CAD'};
    Pc.Geometry.Materials = {TPU};  Pc.Geometry.Scale = 1;  Pc.Geometry.Rotate = [90 1 0 0];
    [~, cadOut] = idt_sizing_evaluate([], S, idt_import_geometry(Pc));
    [~, genOut] = idt_sizing_evaluate(x0, S);
    fprintf('                 CAD part      generated     difference\n');
    fprintf('  mass [g]       %8.2f      %8.2f      %+6.2f %%\n', cadOut.Mass * 1e3, genOut.Mass * 1e3, 100 * (genOut.Mass / cadOut.Mass - 1));
    for k = 1:min([6, numel(cadOut.Freqs), numel(genOut.Freqs)])
        fprintf('  f%d [Hz]        %8.1f      %8.1f      %+6.2f %%\n', k, cadOut.Freqs(k), genOut.Freqs(k), 100 * (genOut.Freqs(k) / cadOut.Freqs(k) - 1));
    end
    fprintf('  peak T in band %8.3g      %8.3g\n', cadOut.PeakT, genOut.PeakT);
    if ~isempty(cadOut.Error) || ~isempty(genOut.Error), fprintf('  errors: CAD "%s" | generated "%s"\n', cadOut.Error, genOut.Error); end
    fprintf('  (want: frequencies and mass within about 1 %%)\n\n');
end

%% 5. OPTIMIZE  (surrogateopt; every evaluation builds, meshes and analyses one design)
% RAM: every parallel worker holds its own model, about 2.2 GB each (TET4, Hmax 1.5 mm, 60 modes), plus about 2.5 GB for this
% MATLAB session. Rule of thumb: NumWorkers = floor((RAM_GB - 5) / 2.2)  ->  16 GB: 4 at most, 3 to be safe;  32 GB: 8 at most.
NumWorkers = 3;                                  % 0 = no pool (serial, about 14 s per analysis)
Resume     = false;                              % true = continue the run saved in the checkpoint file (after a crash or Ctrl+C)
checkpoint = fullfile(idt_root(), 'results', ['Sizing_' RunName '_checkpoint.mat']);

useP = NumWorkers > 0 && license('test', 'Distrib_Computing_Toolbox') && ~isempty(ver('parallel'));
if useP
    pool = gcp('nocreate');
    if isempty(pool) || pool.NumWorkers ~= NumWorkers   % a running pool cannot be resized: close it, start the right size
        delete(pool);
        parpool('Processes', NumWorkers);
    end
end
opts = optimoptions('surrogateopt', ...
    'MaxFunctionEvaluations', 90, ...            % total analyses (about 25-30 per variable is typical)
    'InitialPoints', x0, ...                     % start from today's design
    'UseParallel', useP, ...                     % one design per worker
    'CheckpointFile', checkpoint, ...            % progress is saved after every analysis
    'Display', 'iter', 'PlotFcn', []);
if ~isfolder(fileparts(checkpoint)), mkdir(fileparts(checkpoint)); end
tic;
if Resume && isfile(checkpoint)
    fprintf('Resuming from %s\n', checkpoint);
    [xBest, Jbest, exitflag, optOut, trials] = surrogateopt(checkpoint);   % continues with the saved settings
else
    [xBest, Jbest, exitflag, optOut, trials] = surrogateopt(@(x) idt_sizing_evaluate(x, S), LB, UB, opts);
end
tOpt = toc;

S.KeepModel = true;  S.Quiet = false;
[~, best] = idt_sizing_evaluate(xBest, S);      % the answer, analysed again with everything kept
[~, base] = idt_sizing_evaluate(x0, S);         % today's design, for the comparison

%% 6. REPORT
mm = @(o) cellfun(@(n) o.d.(n), S.Names) * 1e3;
fprintf('\n---------------- SIZING RESULT ----------------\n');
fprintf('  analyses: %d in %.0f s (exit flag %d)\n', optOut.funccount, tOpt, exitflag);
fprintf('                     %s\n', sprintf('%8s', S.Names{:}));
fprintf('  today  [mm]        %s\n', sprintf('%8.1f', mm(base)));
fprintf('  best   [mm]        %s\n', sprintf('%8.1f', mm(best)));
fprintf('  bounds [mm]  low   %s\n', sprintf('%8.1f', LB * 1e3));
fprintf('               high  %s\n', sprintf('%8.1f', UB * 1e3));
atB = abs(xBest - LB) < 1e-4 | abs(xBest - UB) < 1e-4;
if any(atB), fprintf('  NOTE: %s at a bound: the optimum may lie outside the range you allowed\n', strjoin(S.Names(atB), ', ')); end
fprintf('  peak T in %g-%g Hz : today %.3g (%.1f dB)  ->  best %.3g (%.1f dB) at %.0f Hz\n', S.Isolation.Band, ...
    base.PeakT, 20 * log10(base.PeakT), best.PeakT, 20 * log10(best.PeakT), best.PeakFreq);
fprintf('  peak T per direction pair (1 x, 2 y, 3 z): today | best\n');
disp(base.Table);  disp(best.Table);
fprintf('  first frequencies  : today %s Hz\n', sprintf('%.1f ', base.Freqs(1:min(6, end))));
fprintf('                       best  %s Hz\n', sprintf('%.1f ', best.Freqs(1:min(6, end))));
fprintf('  mass               : today %.2f g  ->  best %.2f g\n', base.Mass * 1e3, best.Mass * 1e3);
fprintf('  inner frame        : %.1f x %.1f mm (outer size)\n', 2e3 * best.info.InnerFrameHalfX(2), 2e3 * best.info.InnerFrameHalfY(2));
fprintf('  modal coverage     : %.1fx   (want > 1.5)\n', best.Coverage);
fprintf('-----------------------------------------------\n');
idt_sanity_checks(best.model, best.res, best.met);

%% 7. FIGURES  (saved as PNG too, so a batch run on a remote machine keeps them)
SaveFigures = true;
figs = gobjects(0);
figs(end + 1) = figure('Name', 'Sizing: outlines');
plot(base.info.Outline, 'FaceColor', [0.7 0.7 0.7], 'FaceAlpha', 0.4); hold on;
plot(best.info.Outline, 'FaceColor', [0.2 0.5 0.9], 'FaceAlpha', 0.6);
plot(best.info.FrameOutline, 'FaceColor', [0.4 0.4 0.4], 'FaceAlpha', 0.6);
axis equal; grid on; xlabel('x [m]'); ylabel('y [m]'); legend('today', 'best', 'outer frame (fixed)');
title(sprintf('peak T %.3g -> %.3g in %g-%g Hz', base.PeakT, best.PeakT, S.Isolation.Band));
figs(end + 1) = figure('Name', 'Sizing: search');
ok = trials.Fval < S.Penalty;
plot(find(ok), 10 .^ trials.Fval(ok), '.', 'MarkerSize', 12); hold on;
plot(cummin(10 .^ trials.Fval), 'LineWidth', 1.5); set(gca, 'YScale', 'log'); grid on;
xlabel('analysis'); ylabel('peak T in the band'); legend('each design', 'best so far');
idt_plot_isolation(best.res, best.I, sprintf('best sizing, zeta %.2f, ', P.Analysis.Zeta));
figs(end + 1) = gcf;
idt_plot_analysis(best.model, [], best.res, 'Design', false, 'Transmissibility', false);
figs(end + 1) = gcf;
if SaveFigures
    rdir = fullfile(idt_root(), 'results');  if ~isfolder(rdir), mkdir(rdir); end
    for k = 1:numel(figs)
        if isvalid(figs(k)), exportgraphics(figs(k), fullfile(rdir, sprintf('Sizing_%s_fig%d.png', RunName, k)), 'Resolution', 150); end
    end
end

%% 8. OPTIONAL: CHECK THE ANSWER WITH TET10  (one analysis; needs several times the RAM of TET4)
CheckTET10 = false;
if CheckTET10
    S10 = S;  S10.P.Mesh.Order = 'quadratic';  S10.KeepModel = false;
    [~, q] = idt_sizing_evaluate(xBest, S10);
    fprintf('TET10 check: peak T %.3g (TET4 %.3g), f1 %.1f Hz (TET4 %.1f Hz)\n', q.PeakT, best.PeakT, q.Freqs(1), best.Freqs(1));
end

%% 9. STL FILE  (the generated part, exact, in mm)
stl = idt_cutters_export_stl(best.geom, ['sizing_' RunName], struct('Preview', usejava('desktop')));

%% 10. SAVE  (trials = every analysed design: trials.X dimensions, trials.Fval cost)
best = rmfield(best, {'model', 'res'});          % large; rebuild with idt_sizing_evaluate(xBest, S) if needed
base = rmfield(base, {'model', 'res'});
save(fullfile(idt_root(), 'results', ['Sizing_' RunName '.mat']), 'xBest', 'Jbest', 'best', 'base', 'trials', 'S', 'LB', 'UB');
fprintf('Saved results/Sizing_%s.mat\n', RunName);
