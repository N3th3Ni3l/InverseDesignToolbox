function res = solve_frf(model, X, varargin)
% SOLVE_FRF  STEP 5 - natural frequencies and forced-vibration response of one brick layout.
%
%   res = solve_frf(model)        all bricks present
%   res = solve_frf(model, X)     X: model.NumVars entries, 1 = brick kept, 0 = removed
%   res = solve_frf(model, X, 'Transmissibility', true)   also base-excitation transmissibility
%
% 'Transmissibility' adds res.T (see transmissibility.m): the absolute response at every output
% point (x, y, z) divided by the motion of the clamped base, for base motion along x, y and z.
% It is off by default so optimizer runs pay nothing for it.
%
% Removed bricks are deleted from the mesh. Pieces that are no longer connected to a
% clamped node through shared element FACES are dropped (res.DroppedElems): a piece hanging on by an edge or a
% corner counts as loose, not as attached. The response is computed by modal
% superposition (modal damping Zeta, or per-mode damping from material loss factors, see below) with a static correction for
% truncated modes. If model.Damper exists (three-state design), X = 0 is void, X = 1 the structural grade and X = 2 the soft damper
% grade: damper elements get model.Damper.KScale / RhoScale / Eta. A logical X means void / structure. res.ZetaModes = damping of every mode.
%
% OUTPUT res
%   .Valid           false if the load/output points are cut off from every support
%   .NaturalFreqs    Hz;  .Freq sweep (Hz)
%   .U               complex displacement [nOut x 3 x nFreq]  (x, y, z of each output point)
%   .Amp             abs(U)
%   .Mass, .DroppedElems, .ModalCoverage (highest kept mode / f_end, want > 1.5)
%   .Active          logical, elements present;  .Modes  [Nn x 3 x k] mode shapes (global nodes)
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    t0 = tic;
    po = inputParser;
    addParameter(po, 'Transmissibility', false);
    addParameter(po, 'CheckDirect', false);       % self-test: compare against a direct solve (undamped)
    parse(po, varargin{:});
    opt = po.Results;
    if nargin < 2 || isempty(X), X = true(model.NumVars, 1); end
    Xraw = X(:);  X = Xraw > 0.5;
    assert(numel(X) == model.NumVars, 'X must have %d entries.', model.NumVars);
    fr = model.Freq; bc = model.BC;
    npe = model.Npe; nd = 3 * npe;
    warning('off', 'MATLAB:nearlySingularMatrix');
    warning('off', 'MATLAB:singularMatrix');
    warning('off', 'MATLAB:illConditionedMatrix');
    warning('off', 'MATLAB:eigs:IllConditionedAminusSigmaB');
    warning('off', 'MATLAB:eigs:SigmaNearExact');

    res = struct('Valid', false, 'NaturalFreqs', [], 'Freq', [], 'U', [], 'Amp', [], ...
                 'Mass', NaN, 'DroppedElems', 0, 'ModalCoverage', NaN, 'Active', [], ...
                 'Modes', [], 'SolveTime', 0, 'NumDOFs', 0);

    % ---- active elements; remove floating pieces -----------------------------------
    ev = model.ElemVar;
    twoMat = isfield(model, 'Damper') && ~isempty(model.Damper);     % three-state design: X = 0 void, 1 structure, 2 damper
    act = ev == 0;
    if twoMat
        st = min(max(round(Xraw), 0), 2);
        act(ev > 0) = st(ev(ev > 0)) > 0;
    else
        act(ev > 0) = X(ev(ev > 0));
    end
    nAct = nnz(act);
    cn = model.Elem(act, :);
    fixedAct = model.FixedNodes(ismember(model.FixedNodes, cn(:)));
    if isempty(fixedAct), res.SolveTime = toc(t0); return; end
    % Connectivity by shared element FACES: pieces that touch the rest only along an edge or at a corner (thin slivers
    % left when the bricks around them are removed, checkerboard contacts) are hinges with no real attachment. They are
    % dropped like floating pieces instead of becoming zero-frequency mechanisms (counted in res.DroppedElems).
    compE = face_components(cn);
    isFix = false(model.NumNodes, 1);  isFix(fixedAct) = true;
    keepComp = unique(compE(any(isFix(cn), 2)));
    keepE = ismember(compE, keepComp);
    inKept = false(model.NumNodes, 1);  inKept(cn(keepE, :)) = true;
    if ~all(inKept([model.LoadNodes; model.OutNodes]))
        res.SolveTime = toc(t0); return;
    end
    eid = find(act); eid = eid(keepE);
    res.DroppedElems = nAct - numel(eid);
    res.Active = false(model.NumElems, 1); res.Active(eid) = true;

    % ---- assembly -------------------------------------------------------------------------
    conn = model.Elem(eid, :);
    used = unique(conn(:));
    loc = zeros(model.NumNodes, 1); loc(used) = 1:numel(used);
    n = 3 * numel(used);
    lc = loc(conn);
    ed = reshape(permute(reshape([3*lc-2, 3*lc-1, 3*lc], [], npe, 3), [1 3 2]), [], nd)';   % nd x Ne
    iK = reshape(repmat(ed, nd, 1), [], 1);
    jK = reshape(repelem(ed, nd, 1), [], 1);
    % element scale factors: structural grade 1; damper grade has its own stiffness and density ratio (same Poisson ratio assumed)
    kS = ones(numel(eid), 1);  rS = kS;
    etaE = nan(numel(eid), 1);  if isfield(model, 'Eta'), etaE = model.Eta(eid); end    % loss factor per element, NaN = default 2 x Zeta
    if twoMat
        isDam = false(model.NumElems, 1);  isDam(ev > 0) = st(ev(ev > 0)) == 2;  isDam = isDam(eid);
        kS(isDam) = model.Damper.KScale;  rS(isDam) = model.Damper.RhoScale;  etaE(isDam) = model.Damper.Eta;
    end
    sKe = model.sK(:, eid) .* kS';
    K = sparse(iK, jK, reshape(sKe, [], 1), n, n);
    rv = model.Rho(eid) .* model.Vol(eid) .* rS;
    M = sparse(iK, jK, reshape(model.Mref3(:) * rv', [], 1), n, n);

    mUsed = model.MassNodes(loc(model.MassNodes) > 0);
    extra = 0;
    if ~isempty(mUsed)
        dofs = reshape((3 * (loc(mUsed) - 1) + (1:3))', [], 1);
        M = M + sparse(dofs, dofs, model.ExtraMass / numel(mUsed), n, n);
        extra = model.ExtraMass;
    end
    res.Mass = sum(rv) + extra;

    % ---- constraints, load, outputs ------------------------------------------------------------
    fixedDof = reshape((3 * (loc(fixedAct) - 1) + (1:3))', [], 1);
    isFree = true(n, 1); isFree(fixedDof) = false;
    freeMap = zeros(n, 1); freeMap(isFree) = 1:nnz(isFree);
    Kf = K(isFree, isFree); Mf = M(isFree, isFree);
    nf = size(Kf, 1); res.NumDOFs = nf;

    d = bc.LoadDirection(:) / norm(bc.LoadDirection);
    F = zeros(n, 1);
    share = bc.LoadAmplitude / numel(model.LoadNodes);
    for k = 1:numel(model.LoadNodes)
        F(3 * (loc(model.LoadNodes(k)) - 1) + (1:3)) = F(3 * (loc(model.LoadNodes(k)) - 1) + (1:3)) + share * d;
    end
    Ff = F(isFree);

    nOut = numel(model.OutNodes);
    outDof = reshape((3 * (loc(model.OutNodes) - 1) + (1:3))', [], 1);
    oFree = freeMap(outDof);

    % ---- modal analysis ---------------------------------------------------------------------------------
    nm = min(fr.NModes, nf - 2);
    eigs_opts = struct('tol', 1e-4);
    [Phi, Lam] = eigs(Kf, Mf, nm, 'smallestabs', eigs_opts);
    [lam, ix] = sort(real(diag(Lam))); Phi = Phi(:, ix);
    wn = sqrt(max(lam, 0));
    Phi = Phi ./ sqrt(sum(Phi .* (Mf * Phi), 1));

    % ---- modal damping ratio of every mode ---------------------------------------------------------------
    % Default: the same Zeta for all modes. If materials have loss factors (or a damper grade exists), modal strain energy method:
    %   zeta_n = 1/2 * sum_e eta_e U_e,n / sum_e U_e,n     U_e,n = strain energy of element e in mode n
    % so a mode that bends the lossy material a lot is damped a lot. For one material with eta = 2 Zeta this equals Zeta.
    zv = fr.Zeta * ones(nm, 1);
    if twoMat || any(~isnan(etaE))
        etaE(isnan(etaE)) = 2 * fr.Zeta;
        PhiFull = zeros(n, nm);  PhiFull(isFree, :) = Phi;
        Ke = reshape(sKe, nd, nd, []);
        for k = 1:nm
            pk = reshape(PhiFull(ed(:), k), nd, 1, []);
            Ue = 0.5 * squeeze(sum(pk .* pagemtimes(Ke, pk), 1));
            zv(k) = 0.5 * sum(etaE .* Ue) / max(sum(Ue), realmin);
        end
    end
    res.ZetaModes = zv;

    % ---- harmonic response ---------------------------------------------------------------------------------
    if isfield(fr, 'Step') && ~isempty(fr.Step) && fr.Step > 0
        freq = fr.Start : fr.Step : fr.End;
        if freq(end) < fr.End - 1e-9
            freq = [freq, fr.End];
        end
    else
        freq = linspace(fr.Start, fr.End, fr.N);
    end
    w = 2 * pi * freq;
    q = Phi' * Ff;
    ustat = Kf \ Ff;
    PhiO = zeros(numel(outDof), nm); uO = zeros(numel(outDof), 1);
    has = oFree > 0;
    PhiO(has, :) = Phi(oFree(has), :); uO(has) = ustat(oFree(has));
    resid = uO - PhiO * (q ./ wn.^2);                      % static correction for truncated modes
    U = PhiO * (q ./ (wn.^2 - w.^2 + 2i * zv .* wn .* w)) + resid;
    U = permute(reshape(U, 3, nOut, []), [2 1 3]);

    % ---- base-excitation transmissibility (optional) -----------------------------------------------------------
    % All clamped nodes move together as a rigid base with displacement u_b along direction b.
    % In coordinates relative to the base:  (K - w^2 M) u_rel = w^2 g u_b,   g = M(free,:) * r_b,
    % where r_b is a unit rigid translation along b. Absolute response / base motion:
    %   T = delta_cb + u_rel,c / u_b   (displacement, velocity and acceleration ratios are equal).
    if opt.Transmissibility
        Dn = wn.^2 - w.^2 + 2i * zv .* wn .* w;
        g = zeros(nf, 3);
        for b = 1:3
            rb = zeros(n, 1); rb(b:3:end) = 1;
            g(:, b) = M(isFree, :) * rb;
        end
        Gam = Phi' * g;                                    % modal participation, nm x 3
        us = Kf \ g;                                       % static solutions for the residual correction
        T = zeros(nOut, 3, 3, numel(freq));
        for b = 1:3
            uOb = zeros(numel(outDof), 1); uOb(has) = us(oFree(has), b);
            residb = uOb - PhiO * (Gam(:, b) ./ wn.^2);
            Urel = PhiO * (Gam(:, b) .* w.^2 ./ Dn) + residb .* w.^2;
            Urel = permute(reshape(Urel, 3, nOut, []), [2 1 3]);       % out x comp x freq
            Urel(:, b, :) = Urel(:, b, :) + 1;                         % the base's own motion
            T(:, :, b, :) = Urel;
        end
        res.T = T;                                         % [nOut x 3 (response) x 3 (base direction) x nFreq]
        res.TAmp = abs(T);

        if opt.CheckDirect                                 % undamped modal vs direct solve at 3 frequencies
            fchk = freq(round(linspace(1, numel(freq), 3))); err = 0;
            for fc = fchk
                wc = 2 * pi * fc;
                for b = 1:3
                    u = (Kf - wc^2 * Mf) \ (wc^2 * g(:, b));
                    uo = zeros(numel(outDof), 1); uo(has) = u(oFree(has));
                    Dz = wn.^2 - wc^2;
                    um = PhiO * (Gam(:, b) .* wc^2 ./ Dz) + (uOb_of(us, b, oFree, has, numel(outDof)) - PhiO * (Gam(:, b) ./ wn.^2)) * wc^2;
                    err = max(err, norm(um - uo) / max(norm(uo), eps));
                end
            end
            res.TransmissibilityCheckError = err;
        end
    end

    % ---- mode shapes on global node numbering -----------------------------------------------------------------
    ns = min(model.StoreModes, nm);
    Modes = zeros(model.NumNodes, 3, ns);
    for k = 1:ns
        full = zeros(n, 1); full(isFree) = Phi(:, k);
        Modes(used, :, k) = reshape(full, 3, [])';
    end

    res.Valid = true;
    res.NaturalFreqs = wn / (2 * pi);
    res.Freq = freq; res.U = U; res.Amp = abs(U);
    res.ModalCoverage = res.NaturalFreqs(end) / fr.End;
    res.Modes = Modes;
    res.SolveTime = toc(t0);
end

function uo = uOb_of(us, b, oFree, has, nDof)
% static solution of base direction b at the output dofs
    uo = zeros(nDof, 1); uo(has) = us(oFree(has), b);
end

function comp = face_components(cn)
% connected components of the elements in cn (one row per element; TET4 or TET10, corners in columns 1-4) when two
% elements count as connected only if they share a whole triangular face (3 corner nodes)
    nE = size(cn, 1);
    c = uint64(cn(:, 1:4));
    F = [c(:, [1 2 3]); c(:, [1 2 4]); c(:, [1 3 4]); c(:, [2 3 4])];
    F = sort(F, 2);
    if max(F(:)) < 2^21
        key = bitshift(F(:, 1), 42) + bitshift(F(:, 2), 21) + F(:, 3);   % one exact integer per face
    else
        [~, ~, k] = unique(F, 'rows');  key = uint64(k);                 % very large meshes (2 million nodes or more)
    end
    own = repmat((1:nE)', 4, 1);
    [key, ord] = sort(key);  own = own(ord);
    same = key(1:end-1) == key(2:end);                      % a shared face appears twice in a row
    G = graph(own([same; false]), own([false; same]), [], nE);
    comp = conncomp(G)';
end
