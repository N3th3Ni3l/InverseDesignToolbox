function [J, out] = idt_sizing_evaluate(p, S, geom)
% IDT_SIZING_EVALUATE  Cost of one isolator sizing: dimensions -> geometry -> mesh -> analysis -> peak transmissibility.
%
%   [J, out] = idt_sizing_evaluate(p, S)          p: dimension vector [m], in the order of S.Names
%   [J, out] = idt_sizing_evaluate([], S, geom)   analyse a given geometry instead (e.g. the imported CAD part, for the
%                                                 baseline check), with exactly the same settings
%
%   S : settings (see CASE_Sizing_Isolator.m)
%       Names      {'w1','L1','w2','L2'}  order of the entries of p (fields of idt_isolator_geometry)
%       P          parameter struct for mesh, analysis, load, outputs and extra mass (P.Geometry / P.Design are not used)
%       Mat        material (struct or library name), or {layer, frame}
%       Fixed      fixed dimensions for idt_isolator_geometry ([] = the defaults of cad/design2(100mm).STEP)
%       Isolation  the isolation goal (idt_isolation_options: Band, Output, Pairs, ...)
%       Round      dimensions are rounded to this step [m] (0.1 mm: printable and reproducible); 0 = no rounding
%       Penalty    cost of a design that cannot be built or analysed (2 = a peak T of 100)
%       KeepModel  true = also return the model and the full result in out (for the final design; large)
%       Quiet      true = suppress the printing of the model stages
%       Clearance  [] = off (default). A struct switches on the CLEARANCE CHECK: how far the gaps holder <-> inner frame and
%                  inner frame <-> outer frame close under a base acceleration (idt_sizing_gap_points, idt_sizing_clearance):
%                    BaseAccel    [m/s^2] base acceleration amplitude, every frequency (9.81 = 1 g)
%                    MaxFraction  allowed closure as a fraction of the gap at rest (0.5 = half the gap)
%                    Weight       cost added per unit of excess:  J = log10(peak T) + Weight * max(0, closure/gap - MaxFraction)
%                    Directions   base directions [1 2 3], each alone;  Freq  [f_low f_high] or [] = whole sweep
%                  Only for generated geometries (not the CAD baseline). The gap points are added to the output points
%                  AFTER the normal ones, so output 1 stays the sensor.
%
%   J   : log10(peak T in the band) (idt_isolation_cost) + clearance penalty; lower is better. S.Penalty if impossible.
%   out : .d (dimensions), .J, .JIsolation (without clearance penalty), .PeakT, .PeakFreq, .Table (peak T per direction
%         pair), .Freqs (first natural frequencies [Hz]), .Mass [kg], .Valid, .Coverage, .Clearance ([] or the result of
%         idt_sizing_clearance), .Time [s], .Error (message if it failed), and with KeepModel: .geom, .info, .model, .res, .met, .I
%
% Supports: the outer frame is clamped at its 4 bolt holes. They are found by POSITION (nodes on the hole walls), not by
% face number, because the face numbers change with every new geometry.
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    t0 = tic;
    S = idt_fill_defaults(S, struct('Fixed', [], 'Round', 1e-4, 'Penalty', 2, 'KeepModel', false, 'Quiet', true, 'Clearance', []));
    J = S.Penalty;
    out = struct('d', [], 'J', J, 'JIsolation', NaN, 'PeakT', NaN, 'PeakFreq', NaN, 'Table', table(), 'Freqs', [], 'Mass', NaN, ...
                 'Valid', false, 'Coverage', NaN, 'Clearance', [], 'Time', 0, 'Error', '');
    try
        %% geometry
        info = [];
        if nargin < 3 || isempty(geom)
            if S.Round > 0, p = round(p / S.Round) * S.Round; end
            d = cell2struct(num2cell(p(:)), S.Names(:), 1);
            out.d = d;
            fix = S.Fixed;  if isempty(fix), fix = struct(); end
            [geom, info] = idt_isolator_geometry(d, S.Mat, fix);
            holes = info.Holes;  hr = info.HoleR;
        else
            fix = idt_fill_defaults(struct(), struct('HoleXY', 52.5e-3, 'HoleR', 2.5e-3));
            if ~isempty(S.Fixed), fix = idt_fill_defaults(S.Fixed, fix); end
            holes = fix.HoleXY * [-1 -1; 1 -1; 1 1; -1 1];  hr = fix.HoleR;
        end

        %% model: no design domain, supports at the bolt holes by position
        P = S.P;
        P.Design.Type = 'none';
        P.BC.FixedFaces = [];
        P.Analysis.Transmissibility = true;
        P = idt_prepare_params(P);
        doCl = ~isempty(S.Clearance) && ~isempty(info);          % clearance check: generated geometries only
        if doCl
            Cc = idt_fill_defaults(S.Clearance, struct('BaseAccel', 9.81, 'MaxFraction', 0.5, 'Weight', 10, ...
                                                       'Directions', [1 2 3], 'Freq', []));
            [gp, G] = idt_sizing_gap_points(info);
            n0 = size(P.BC.OutPoints, 1);                         % gap points come after the normal outputs
            P.BC.OutPoints = [P.BC.OutPoints; gp];
        end
        C = P.BC;  bx = C.ExtraMassBox;
        tol = 0.05 * hr + 1e-5;                                  % the 48-sided hole polygon lies within 0.3 % of the radius
        onHole = @(x, y, z) any(abs(hypot(x(:) - holes(:, 1)', y(:) - holes(:, 2)') - hr) <= tol, 2);
        region = @(x, y, z) x >= bx(1) & x <= bx(2) & y >= bx(3) & y <= bx(4) & z >= bx(5) & z <= bx(6);
        if S.Quiet
            evalc('model = build(P, geom, C, onHole, region);');
        else
            model = build(P, geom, C, onHole, region);
        end

        %% analysis and cost
        [res, met] = idt_analyze(model);
        I = idt_isolation_options(S.Isolation, model);
        [Jc, iso] = idt_isolation_cost(res, I);
        out.Valid = met.Valid && isfinite(Jc);
        out.Freqs = met.NaturalFreqs(1:min(8, end));
        out.Mass = met.Mass;
        out.Coverage = res.ModalCoverage;
        if out.Valid
            J = Jc;
            out.JIsolation = Jc;
            out.PeakT = iso.PeakT;
            out.Table = iso.Table;                                % peak T and its frequency per direction pair
            if istable(iso.Worst) && height(iso.Worst) > 0, out.PeakFreq = iso.Worst.PeakFreq(1); end
            if doCl
                cl = idt_sizing_clearance(res, G, n0, Cc);
                cl.MaxFraction = Cc.MaxFraction;  cl.BaseAccel = Cc.BaseAccel;
                out.Clearance = cl;
                J = J + Cc.Weight * max(0, cl.Ratio - Cc.MaxFraction);
            end
        else
            out.Error = 'not valid: the holder is cut off from the supports, or no transmissibility';
        end
        if S.KeepModel
            out.geom = geom;  out.info = info;  out.model = model;  out.res = res;  out.met = met;  out.I = I;  out.Iso = iso;
        end
    catch ME
        out.Error = ME.message;
    end
    out.J = J;
    out.Time = toc(t0);
end

function model = build(P, geom, C, onHole, region)
% model stages B-E of idt_build_model, with the supports given by position (core/define_bc 'FixedFcn')
    bricks = idt_make_bricks(P, geom);
    bc = define_bc('FixedFaces', [], 'FixedFcn', onHole, 'LoadFaces', C.LoadFaces, 'LoadPoint', C.LoadPoint, ...
                   'LoadDirection', C.LoadDirection, 'LoadAmplitude', C.LoadAmplitude, ...
                   'OutPoints', C.OutPoints, 'ExtraMass', C.ExtraMass, 'ExtraMassRegion', region);
    mesh = idt_make_mesh(P, geom);
    model = idt_assemble_model(P, geom, bricks, bc, mesh);
end
