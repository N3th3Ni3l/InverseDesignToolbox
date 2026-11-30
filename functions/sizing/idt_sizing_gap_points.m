function [pts, G] = idt_sizing_gap_points(info)
% IDT_SIZING_GAP_POINTS  Points on both sides of every gap of the isolator, for the clearance check.
%
%   [pts, G] = idt_sizing_gap_points(info)        info: second output of idt_isolator_geometry
%
% The isolator has two gaps: holder <-> inner frame and inner frame <-> outer frame. Each is checked at the 4 corners and in
% both in-plane directions (x and y), because a twisting or sliding mode closes the gap first at a corner:
%   holder corner (+-hx, +-hy)          ->  inner frame, inner edge   at the same y (x-gap) or the same x (y-gap)
%   inner frame outer corner            ->  outer frame, inner edge   at the same y (x-gap) or the same x (y-gap)
% Vertical (z) motion is not checked: the parts lie side by side, so moving up and down does not close a gap.
%
% OUTPUT
%   pts : n x 3 points [m] on the top surface, to be appended to P.BC.OutPoints
%   G   : struct array, one entry per checked pair: .p .q (rows of pts), .Dir (1 = x, 2 = y), .Gap [m] (at rest), .Name
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    f  = info.Fixed;
    hx = f.HolderHalf(1);  hy = f.HolderHalf(2);  z = f.Thick;     % top surface of holder, arms and inner frame
    aIn = info.InnerFrameHalfX(1);  aOut = info.InnerFrameHalfX(2);
    bIn = info.InnerFrameHalfY(1);  bOut = info.InnerFrameHalfY(2);
    Fi  = f.FrameHalf(2);
    zf  = f.FrameThick;                                            % top of the outer frame plate

    pts = zeros(0, 3);
    G = struct('p', {}, 'q', {}, 'Dir', {}, 'Gap', {}, 'Name', {});
    sgn = [1 1; -1 1; -1 -1; 1 -1];
    cn = {'+x+y', '-x+y', '-x-y', '+x-y'};
    for k = 1:4
        sx = sgn(k, 1);  sy = sgn(k, 2);
        % holder <-> inner frame
        add([sx*hx, sy*hy, z], [sx*aIn, sy*hy, z], 1, aIn - hx, ['holder-inner frame, x, corner ' cn{k}]);
        add([sx*hx, sy*hy, z], [sx*hx, sy*bIn, z], 2, bIn - hy, ['holder-inner frame, y, corner ' cn{k}]);
        % inner frame <-> outer frame
        add([sx*aOut, sy*bOut, z], [sx*Fi, sy*bOut, zf], 1, Fi - aOut, ['inner frame-outer frame, x, corner ' cn{k}]);
        add([sx*aOut, sy*bOut, z], [sx*aOut, sy*Fi, zf], 2, Fi - bOut, ['inner frame-outer frame, y, corner ' cn{k}]);
    end

    function add(a, b, dir, gap, name)
        ia = row(a);  ib = row(b);
        G(end + 1) = struct('p', ia, 'q', ib, 'Dir', dir, 'Gap', gap, 'Name', name);
    end
    function i = row(x)
        i = find(all(abs(pts - x) < 1e-9, 2), 1);                  % reuse a point that is already in the list
        if isempty(i), pts(end + 1, :) = x;  i = size(pts, 1); end
    end
end
