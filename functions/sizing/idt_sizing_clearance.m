function cl = idt_sizing_clearance(res, G, outOffset, C)
% IDT_SIZING_CLEARANCE  How far the gaps of the isolator close under a given base acceleration (linear, harmonic).
%
%   cl = idt_sizing_clearance(res, G, outOffset, C)
%
%   res       : analysis result with transmissibility (res.T, complex: [nOut x 3 response x 3 base x nFreq], res.Freq)
%   G         : gap pairs from idt_sizing_gap_points
%   outOffset : output number of the first gap point minus 1 (the gap points follow the normal output points)
%   C         : settings
%       BaseAccel    base acceleration amplitude [m/s^2], the same at every frequency (9.81 = 1 g)
%       Directions   base directions to check, 1 = x, 2 = y, 3 = z; each one alone at BaseAccel (default [1 2 3])
%       Freq         [f_low f_high] Hz to check; [] = the whole sweep (resonances below the isolation band count too)
%
% Method. Base displacement amplitude X = BaseAccel / (2 pi f)^2. T is the absolute motion of a point per unit base motion
% (complex: amplitude and phase), so the motion of point p RELATIVE to point q in direction d is
%       |T(p,d,b) - T(q,d,b)| * X(f)
% The base motion itself cancels in the difference. Its largest value over the frequencies, divided by the gap at rest, is
% how much of the gap is used: 1 = the parts touch. This is a linear estimate (no contact in the model): it is reliable while
% the result is clearly below 1.
%
% OUTPUT cl: .Ratio (largest closure / gap), .Closure [m], .Gap [m], .Freq [Hz], .BaseDir, .Name (the worst pair),
%            .Table (worst value of every pair)
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    C = idt_fill_defaults(C, struct('BaseAccel', 9.81, 'Directions', [1 2 3], 'Freq', []));
    f = res.Freq(:);
    use = true(size(f));
    if ~isempty(C.Freq), use = f >= C.Freq(1) & f <= C.Freq(2); end
    X = C.BaseAccel ./ (2 * pi * f).^2;                       % base displacement amplitude [m]

    n = numel(G);
    clo = zeros(n, 1);  fq = zeros(n, 1);  bd = zeros(n, 1);
    for k = 1:n
        best = -1;
        for b = C.Directions(:)'
            d = abs(squeeze(res.T(outOffset + G(k).p, G(k).Dir, b, :)) - squeeze(res.T(outOffset + G(k).q, G(k).Dir, b, :))) .* X;
            d(~use) = 0;
            [m, i] = max(d);
            if m > best, best = m;  fq(k) = f(i);  bd(k) = b; end
        end
        clo(k) = best;
    end
    gap = [G.Gap]';
    ratio = clo ./ gap;
    [r, w] = max(ratio);
    dn = 'xyz';
    cl = struct('Ratio', r, 'Closure', clo(w), 'Gap', gap(w), 'Freq', fq(w), 'BaseDir', dn(bd(w)), 'Name', G(w).Name, ...
        'Table', table({G.Name}', gap * 1e3, clo * 1e3, ratio, fq, dn(bd)', ...
                       'VariableNames', {'Gap', 'Gap_mm', 'Closure_mm', 'Ratio', 'Freq_Hz', 'BaseDir'}));
end
