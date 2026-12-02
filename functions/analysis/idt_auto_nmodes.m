function [model, info] = idt_auto_nmodes(model, opt)
% IDT_AUTO_NMODES  Keep enough modes that the modal response is reliable for the layouts an optimizer will try.
%
%   [model, info] = idt_auto_nmodes(model)
%   [model, info] = idt_auto_nmodes(model, opt)
%
% The harmonic response (and the transmissibility) is a sum over the kept modes. It is reliable up to the sweep end only
% if the highest kept mode is above about 1.5 x FreqEnd ("modal coverage", res.ModalCoverage). Removing bricks makes a part
% softer, so a layout from an optimizer has many more modes below FreqEnd than the full part: an NModes that is enough for
% the full part can cover only half of the sweep for the layouts that are actually analysed.
%
% This analyses a few random cleaned layouts (like an optimizer's starting population) and raises NModes until every one
% of them reaches opt.Coverage. Works for any model with design bricks; with no design bricks the full part is checked.
%
% opt fields (defaults)
%   Coverage     1.5            wanted highest kept mode / FreqEnd
%   NumLayouts   4              random layouts checked
%   MaxModes     150            upper limit (each mode costs time and memory per analysis)
%   VolFracRange [0.05 0.45]    volume fraction of the random layouts (use the optimizer's)
%   FieldRadius  []             smoothness of the random layouts [m]; [] = 2 brick edges
%   Clean        struct()       idt_clean_bricks options applied to the layouts ([] = no cleaning)
%   Seed         1              random seed
%   Verbose      true
%
% OUTPUT model: model.Freq.NModes and model.Params.Analysis.NModes updated (never lowered)
%        info : .NModes, .Coverage (worst coverage reached), .Tries (NModes, worst coverage per try)
%
% Author: InverseDesignToolbox

    if nargin < 2, opt = struct(); end
    opt = idt_fill_defaults(opt, struct('Coverage', 1.5, 'NumLayouts', 4, 'MaxModes', 150, ...
        'VolFracRange', [0.05 0.45], 'FieldRadius', [], 'Clean', struct(), 'Seed', 1, 'Verbose', true));

    m0 = model;                                            % checks run without transmissibility (not needed, faster)
    m0.Params.Analysis.Transmissibility = false;

    if model.NumVars > 0
        g = model.Bricks.Grid;
        rad = opt.FieldRadius;  if isempty(rad), rad = 2 * min(g.Size(g.N > 1 | all(g.N == 1))); end
        rs = RandStream('twister', 'Seed', opt.Seed);
        X = idt_random_layouts(model, 3 * opt.NumLayouts, opt.VolFracRange, rad, rs);
        if ~isempty(opt.Clean), X = idt_clean_bricks(idt_clean_setup(model), X, opt.Clean); end
        X = X(any(X, 2), :);
        X = X(1:min(opt.NumLayouts, size(X, 1)), :);
    else
        X = zeros(0, 0);
    end
    if isempty(X), X = true(1, model.NumVars); end       % no usable random layout: check the full part

    nm = model.Freq.NModes;
    tries = zeros(0, 2);
    while true
        m0.Freq.NModes = nm;  m0.Params.Analysis.NModes = nm;
        cov = inf;
        for i = 1:size(X, 1)
            res = idt_analyze(m0, X(i, :)');
            if res.Valid && isfinite(res.ModalCoverage), cov = min(cov, res.ModalCoverage); end
        end
        if ~isfinite(cov), cov = NaN; end
        tries(end + 1, :) = [nm cov]; %#ok<AGROW>
        if opt.Verbose, fprintf('  modal coverage check: %d modes -> worst coverage %.2f (want %.2f)\n', nm, cov, opt.Coverage); end
        if isnan(cov) || cov >= opt.Coverage || nm >= opt.MaxModes, break; end
        nm = min(opt.MaxModes, ceil(nm * 1.15 * opt.Coverage / max(cov, 0.1)));   % modes grow about linearly with frequency
    end
    if ~isnan(cov) && cov < opt.Coverage
        warning('idt_auto_nmodes:Limit', 'Only %.2f modal coverage with %d modes (MaxModes). The response near FreqEnd is not reliable.', cov, nm);
    end
    model.Freq.NModes = nm;  model.Params.Analysis.NModes = nm;
    info = struct('NModes', nm, 'Coverage', cov, 'Tries', tries);
end
