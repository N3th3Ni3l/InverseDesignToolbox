%% CASE_Sizing_Isolator_origDesign  -  CASE_Sizing_Isolator.m for the SMALL frame of the origDesign problem.
%
%  Same method as CASE_Sizing_Isolator.m, with the fixed parts measured from the origDesign CAD files
%  (cad/01FixedFrame.STEP, cad/02DesignFrame.STEP, cad/03AccHolder.STEP, see SIM_HarmonicMotion.m):
%     outer frame   55 mm outside, 40 mm opening (7.5 mm ring), 5 mm thick, NO bosses (the CAD frame is a flat plate)
%     bolt holes    radius 2.5 mm at (+/-22.5, +/-22.5) mm: 45 mm centre to centre (CAD faces 5-8)
%     holder        20.5 x 16 x 5 mm (the two small corner holes of the CAD holder are not modelled)
%  The 40 mm opening leaves room for SHORT arms only (about 7 mm inner, 5 mm outer, see the bounds in step 2). Arm stiffness
%  grows like 1/L^3, so expect much higher resonances than the 100 mm frame. A thinner layer (LayerThick) is the main way
%  to soften the arms without more room. There is no CAD part of this arm layout at this size, so the baseline check is off.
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
%          3b. clearance check (optional: gaps must stay open at BaseAccel)
%          4. baseline check: does the generated part behave like the CAD part?   5. optimize   6. report   7. figures
%          8. optional TET10 check   9. STL file   10. save
%  Supports: the outer frame is clamped at its 4 bolt holes (found by position, idt_sizing_evaluate).
%
%  Runs well in batch mode on a remote machine:  matlab -batch "runsim('CASE_Sizing_Isolator')"  or
%  matlab -batch "CASE_Sizing_Isolator". Either way every file of the run (figures as PNG, STL, results .mat, log) ends up in
%  ONE folder you can download (see OUTPUT FOLDER below).
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

clear; clc; close all;
addpath(genpath(fileparts(mfilename('fullpath'))));
RunName = 'origDesign';               % name in the output files: Sizing_<RunName>.mat, sizing_<RunName>.stl, Sizing_<RunName>_fig*.png
SaveFigures = true;                  % also save every figure as PNG (keeps them in a batch run on a remote machine)

% OUTPUT FOLDER: one folder per run, so runs never overwrite each other and the folder can be downloaded as a whole.
%   started by runsim  -> runsim's run folder (~/projects/results/CASE_Sizing_Isolator_<date>_<time>/, next to its log.txt,
%                         workspace.mat and figure*.png)
%   started otherwise  -> results/Sizing_<RunName>_<date>_<time>/ in the toolbox, with its own log.txt
OutDir = '';
if isappdata(groot, 'runsim')
    rs = getappdata(groot, 'runsim');
    if isstruct(rs) && isfield(rs, 'outDir'), OutDir = char(rs.outDir); end
    clear rs
end
OwnLog = isempty(OutDir);
if OwnLog
    OutDir = fullfile(idt_root(), 'results', ['Sizing_' RunName '_' char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))]);
end
if ~isfolder(OutDir), mkdir(OutDir); end
if OwnLog, diary(fullfile(OutDir, 'log.txt')); end
fprintf('Output folder: %s\n', OutDir);

%% 1. THE PROBLEM  (everything except the geometry; the geometry is generated from the dimensions)
TPU = struct('Name', 'TPU', 'E', 33.23e6, 'nu', 0.45, 'rho', 1201);   % E from CALIBRATE_Stiffness.m (3 g, TET10)

LayerThick = 5e-3;                               % [m] thickness of holder, arms and inner frame (CAD: 5 mm). Vertical arm stiffness
                                                 %     grows like thickness^3: 2.5 mm = 8x softer vertically (the frame stays 5 mm)
% Measured (TET4, zeta 0.17, softest arms allowed: w 2 mm, L1 7.5 mm, L2 5.2 mm), peak T in 80-500 Hz  z | x | y:
%     5.0 mm: f1 57 Hz   2.19 | 2.86 | 2.59        2.5 mm: f1 37 Hz   0.56 | 2.84 | 2.63        1.5 mm: f1 27 Hz   0.24 | 1.88 | 2.62
% A thinner layer isolates VERTICALLY, but the sideways (in-plane) modes of these short arms stay inside the band. With
% S.Isolation.Pairs = [3 3; 1 1; 2 2] the worst direction counts, so the result will NOT isolate in all three directions.
HolderHalf = [10.25e-3 8e-3];                    % [m] half-size of the holder in x and y (03AccHolder.STEP: 20.5 x 16 mm)

P = struct();
P.BC.LoadPoint     = [0 0 LayerThick];           % [m] top of the holder centre (needed by the model; T does not depend on it)
P.BC.LoadDirection = [0 0 1];
P.BC.LoadAmplitude = 1;
P.BC.OutPoints     = [0 0 LayerThick; ...        % output 1: the SENSOR (holder centre, top)  -> the isolation goal
                      9.5e-3 7.5e-3 LayerThick]; % output 2: holder corner (shows rocking / twisting), report only
P.BC.ExtraMass     = 3e-3;                       % [kg] electronics, spread over the holder
P.BC.ExtraMassBox  = [-HolderHalf(1) HolderHalf(1) -HolderHalf(2) HolderHalf(2) 0 LayerThick];
P.Mesh.Hmax        = 1e-3;                       % [m] arms down to 2 mm wide and a 3 mm inner frame: 2-3 elements across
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
% OUTER FIXED FRAME (square ring, clamped at its 4 bolt holes), measured from cad/01FixedFrame.STEP. The CAD frame has rounded
% outside corners; the generated one is square (a little more frame mass; the frame is clamped, so this barely matters).
FrameOuter  = 55e-3;                             % [m] outside edge length of the frame
FrameWidth  = 7.5e-3;                            % [m] width of the frame ring (outside edge -> inside edge): 40 mm opening
HoleSpacing = 45e-3;                             % [m] bolt holes: centre-to-centre distance (square pattern), in the ring corners
HoleR       = 2.5e-3;                            % [m] bolt hole radius
RingWidth   = 3e-3;                              % [m] width of the generated INNER frame (100 mm case: 5 mm). Every mm here is a
                                                 %     mm less arm length: the opening is only 40 mm
MinGap      = 1.5e-3;                            % [m] smallest gap inner frame <-> holder / outer frame (100 mm case: 2 mm)
S.Fixed = struct('FrameHalf', [FrameOuter, FrameOuter - 2 * FrameWidth] / 2, ...   % outside / inside half-size
                 'HoleXY', HoleSpacing / 2, 'HoleR', HoleR, ...
                 'BossThick', 0, ...                                               % the CAD frame has no bolt bosses
                 'Thick', LayerThick, 'FrameThick', 5e-3, 'HolderHalf', HolderHalf, ...
                 'RingWidth', RingWidth, 'MinGap', MinGap);                        % (see idt_isolator_geometry)
% Room for the arms (from idt_isolator_geometry): the inner frame must stay MinGap away from the holder and the outer frame,
%   L1 <= opening/2 - HolderHalf(2) - RingWidth - MinGap      (7.5 mm with the values above)
%   L2 <= opening/2 - RingWidth - HolderHalf(1) - MinGap      (5.2 mm)
% rounded DOWN to the 0.1 mm step of S.Round (rounding 5.25 up to 5.3 mm would close the gap below MinGap)
L1max = floor(((FrameOuter / 2 - FrameWidth) - HolderHalf(2) - RingWidth - MinGap) / 1e-4 + 1e-6) * 1e-4;
L2max = floor(((FrameOuter / 2 - FrameWidth) - RingWidth - HolderHalf(1) - MinGap) / 1e-4 + 1e-6) * 1e-4;
S.Round = 0.1e-3;                                % dimensions in steps of 0.1 mm
S.Penalty = 2;                                   % cost of an impossible design (peak T = 100)

%% 2. DESIGN VARIABLES  (bounds [m]; the generator also refuses an inner frame closer than 2 mm to holder or outer frame)
% There is no CAD part of this layout at this size: the "today" design is a mid-range starting point, used for the comparison.
Baseline = struct('w1', 3e-3, 'L1', 6e-3, 'w2', 4e-3, 'L2', 4e-3);
S.Names = fieldnames(Baseline)';                 % order of the design vector: {'w1','L1','w2','L2'}
x0 = cellfun(@(n) Baseline.(n), S.Names);
%          w1       L1       w2       L2
LB = [  2.0e-3   2.0e-3   2.0e-3   2.0e-3 ];
UB = [  6.0e-3   L1max    8.0e-3   L2max  ];     % widths: w1 <= 2 x (HolderHalf(1) - 4.5 mm), w2 <= inner frame side

%% 3. ISOLATION GOAL  (explained in functions/analysis/idt_isolation_options.m)
S.Isolation = struct();
S.Isolation.Band    = [80 500];                  % [Hz] band that must be blocked
S.Isolation.Output  = 1;                         % the sensor
S.Isolation.Pairs   = [3 3; 1 1; 2 2];           % [response base]: vertical->vertical AND both lateral directions (worst counts);
                                                 % [3 3] = vertical only (sliding / rocking modes in the band are then ignored)
S.Isolation.Pass    = [2 15];                        % optional flat passband, e.g. [2 50]; [] = none

%% 3b. CLEARANCE CHECK  (do the gaps holder <-> inner frame and inner frame <-> outer frame stay open while vibrating?)
% Linear estimate (functions/sizing/idt_sizing_clearance.m): relative motion across each gap, at its 4 corners in x and y, for a
% base acceleration of BaseAccel at every frequency of the sweep, base along x, y and z one at a time. A design whose gap closes
% by more than MaxFraction of its width gets a penalty in the cost. COMMENT OUT the S.Clearance line to switch the check off.
BaseAccel = 1 * 9.81;                            % [m/s^2] base acceleration amplitude: 1 g (the test measured about 0.3 g above 30 Hz)
S.Clearance = struct('BaseAccel', BaseAccel, ...
                     'MaxFraction', 0.6, ...     % allowed closure: half of the gap at rest
                     'Weight', 10);              % penalty per unit of excess (0.1 too much = cost of a 1.6x higher peak T)
useCl = isfield(S, 'Clearance') && ~isempty(S.Clearance);

%% 4. BASELINE CHECK  (the generated part with today's dimensions must behave like the CAD part)
% If these two disagree, the generator does not describe your part and nothing after this step can be trusted.
CheckCAD     = false;                            % OFF: the CAD part it compares with (design2(100mm).STEP) is the 100 mm frame,
                                                 % and the origDesign CAD has a solid design block, not this arm layout
PlotBaseline = true;                             % figures of the design BEFORE optimization (the CAD part), like SIM_HarmonicMotion.m:
                                                 % parts, assembly faces, supports / load / outputs, mesh, design, FRF, mode shapes,
                                                 % transmissibility. The generated part is only compared in numbers (below).
if CheckCAD
    fprintf('--- Baseline check ---\n');
    Pc = P;  Pc.Geometry.Files = {'cad/design2(100mm).STEP'};  Pc.Geometry.Names = {'CAD'};
    Pc.Geometry.Materials = {TPU};  Pc.Geometry.Scale = 1;  Pc.Geometry.Rotate = [90 1 0 0];
    S0 = S;  S0.Clearance = [];                  % same outputs in both models (no gap points)
    S0.Fixed = struct();                         % compare like with like: the CAD part's own frame and bolt holes, in both models
    S0.KeepModel = PlotBaseline;                 % the CAD model is kept for the figures
    [~, cadOut] = idt_sizing_evaluate([], S0, idt_import_geometry(Pc));
    S0.KeepModel = false;
    [~, genOut] = idt_sizing_evaluate(x0, S0);
    if useCl, [~, genCl] = idt_sizing_evaluate(x0, S); else, genCl = genOut; end   % today's clearance
    fprintf('                 CAD part      generated     difference\n');
    fprintf('  mass [g]       %8.2f      %8.2f      %+6.2f %%\n', cadOut.Mass * 1e3, genOut.Mass * 1e3, 100 * (genOut.Mass / cadOut.Mass - 1));
    for k = 1:min([6, numel(cadOut.Freqs), numel(genOut.Freqs)])
        fprintf('  f%d [Hz]        %8.1f      %8.1f      %+6.2f %%\n', k, cadOut.Freqs(k), genOut.Freqs(k), 100 * (genOut.Freqs(k) / cadOut.Freqs(k) - 1));
    end
    fprintf('  peak T in band %8.3g      %8.3g\n', cadOut.PeakT, genOut.PeakT);
    if ~isempty(cadOut.Error) || ~isempty(genOut.Error), fprintf('  errors: CAD "%s" | generated "%s"\n', cadOut.Error, genOut.Error); end
    fprintf('  (want: frequencies and mass within about 1 %%)\n');
    if useCl && ~isempty(genCl.Clearance)
        c = genCl.Clearance;
        fprintf('  clearance today (%.2g g): worst gap %s closes %.3f of %.1f mm (%.0f %%) at %.0f Hz, base along %s\n', ...
            BaseAccel / 9.81, c.Name, c.Closure * 1e3, c.Gap * 1e3, 100 * c.Ratio, c.Freq, c.BaseDir);
    end
    fprintf('\n');

    if PlotBaseline && isfield(cadOut, 'model')
        try                                      % figures are optional: a plotting problem must not stop the optimization
            bfigs = baseline_figures(cadOut, 'Before optimization');
            if SaveFigures
                for k = 1:numel(bfigs)
                    if ~isgraphics(bfigs(k), 'figure'), continue; end   % closed or replaced meanwhile: skip it
                    exportgraphics(bfigs(k), fullfile(OutDir, sprintf('Sizing_%s_baseline%02d.png', RunName, k)), 'Resolution', 120);
                end
            end
        catch ME
            warning('CASE_Sizing_Isolator:BaselinePlots', 'Baseline figures incomplete (%s); the run continues.', ME.message);
        end
    end
    clear cadOut genOut genCl                    % the CAD model is large
end

%% 5. OPTIMIZE  (surrogateopt; every evaluation builds, meshes and analyses one design)
% RAM: every parallel worker holds its own model, about 2.2 GB each (TET4, Hmax 1.5 mm, 60 modes), plus about 2.5 GB for this
% MATLAB session. Rule of thumb: NumWorkers = floor((RAM_GB - 5) / 2.2)  ->  16 GB: 4 at most, 3 to be safe;  32 GB: 8 at most.
NumWorkers = 4;                                  % 0 = no pool (serial, about 14 s per analysis)
MaxEvals   = 90;                                 % total analyses of the search (about 25-30 per variable is typical)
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
    'MaxFunctionEvaluations', MaxEvals, ...      % total analyses (set above)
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
if useCl && ~isempty(best.Clearance)
    cb = best.Clearance;  c0 = base.Clearance;
    fprintf('  CLEARANCE at %.2g g base acceleration (allowed: %.0f %% of a gap closed)\n', BaseAccel / 9.81, 100 * cb.MaxFraction);
    fprintf('    today: worst %s closes %.3f of %.1f mm (%.0f %%)\n', c0.Name, c0.Closure * 1e3, c0.Gap * 1e3, 100 * c0.Ratio);
    fprintf('    best : worst %s closes %.3f of %.1f mm (%.0f %%) at %.0f Hz, base along %s   [%s]\n', cb.Name, ...
        cb.Closure * 1e3, cb.Gap * 1e3, 100 * cb.Ratio, cb.Freq, cb.BaseDir, ternary(cb.Ratio <= cb.MaxFraction, 'OK', 'TOO CLOSE'));
    disp(cb.Table);
end
fprintf('-----------------------------------------------\n');
idt_sanity_checks(best.model, best.res, best.met);

%% 7. FIGURES  (saved as PNG too, so a batch run on a remote machine keeps them)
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
xlabel('analysis'); ylabel('10^{cost} = peak T (x clearance penalty)'); legend('each design', 'best so far');
idt_plot_isolation(best.res, best.I, sprintf('best sizing, zeta %.2f, ', P.Analysis.Zeta));
figs(end + 1) = gcf;
if useCl                                         % the gap points are output points too: redo without them for a readable FRF figure
    Sp = S;  Sp.Clearance = [];  [~, bestPlot] = idt_sizing_evaluate(xBest, Sp);
else
    bestPlot = best;
end
idt_plot_analysis(bestPlot.model, [], bestPlot.res, 'Design', false, 'Transmissibility', false);
figs(end + 1) = gcf;
clear bestPlot
if SaveFigures
    for k = 1:numel(figs)
        if ~isgraphics(figs(k), 'figure'), continue; end         % closed or replaced meanwhile: skip it
        try
            exportgraphics(figs(k), fullfile(OutDir, sprintf('Sizing_%s_fig%d.png', RunName, k)), 'Resolution', 150);
        catch ME
            warning('CASE_Sizing_Isolator:SaveFigure', 'Figure %d not saved (%s).', k, ME.message);
        end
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
stl = idt_cutters_export_stl(best.geom, fullfile(OutDir, ['sizing_' RunName]), struct('Preview', usejava('desktop')));

%% 10. SAVE  (trials = every analysed design: trials.X dimensions, trials.Fval cost)
best = rmfield(best, {'model', 'res'});          % large; rebuild with idt_sizing_evaluate(xBest, S) if needed
base = rmfield(base, {'model', 'res'});
save(fullfile(OutDir, ['Sizing_' RunName '.mat']), 'xBest', 'Jbest', 'best', 'base', 'trials', 'S', 'LB', 'UB');
if isfile(checkpoint), copyfile(checkpoint, OutDir); end   % the checkpoint itself stays in results/ so Resume finds it
fprintf('Saved in %s\n', OutDir);
if OwnLog, diary off; end

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end

function figs = baseline_figures(o, label)
% the figures of SIM_HarmonicMotion.m for one analysed part; the figure names start with label
    nums = @(h) arrayfun(@(x) x.Number, h);     % figure numbers (works for an empty list)
    before = nums(findall(groot, 'Type', 'figure'));
    m = o.model;
    plot_geometry(m.Geom);                      % each part | the fused assembly with face numbers
    plot_bc(m.Geom, m.BC);                      % supports (red, here the bolt holes), load (magenta), outputs (green)
    plot_mesh(m.Mesh);                          % surface + cut-away
    idt_plot_analysis(m, [], o.res);            % design, FRF, mode shapes, transmissibility
    figs = findall(groot, 'Type', 'figure');
    [~, order] = sort(nums(figs));
    figs = figs(order);
    figs = figs(~ismember(nums(figs), before));
    figs = figs(isgraphics(figs, 'figure'));    % only figures that still exist
    for f = figs(:)', f.Name = [label ': ' f.Name]; end
    figs = figs(:)';
end
