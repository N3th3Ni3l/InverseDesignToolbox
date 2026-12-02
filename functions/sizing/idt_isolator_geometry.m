function [geom, info] = idt_isolator_geometry(d, mat, fix)
% IDT_ISOLATOR_GEOMETRY  Build the two-stage isolator from a few dimensions (no CAD file needed).
%
%   [geom, info] = idt_isolator_geometry(d, mat)
%   [geom, info] = idt_isolator_geometry(d, mat, fix)
%
%   d   : struct of the DESIGN dimensions [m]
%           w1  inner arm width   (holder -> inner frame, the arms run along y)
%           L1  inner arm length
%           w2  outer arm width   (inner frame -> outer frame, the arms run along x)
%           L2  outer arm length
%   mat : material of everything (struct or library name), or a cell {layer, frame}
%   fix : FIXED dimensions [m]; defaults = cad/design2(100mm).STEP rotated with z up (see below). Give only what changes.
%
% Layout (top view, z up). The holder and the outer frame never change. The inner frame is a rectangular ring whose size
% follows from the arm lengths, so both lengths are free in the same footprint:
%     inner frame inner half-height (y) = HolderHalf(2) + L1        inner arms: holder edge -> inner frame
%     inner frame outer half-width  (x) = FrameHalf(2) - L2         outer arms: inner frame -> outer frame
% Arms come in pairs turned by 180 degrees, like the CAD part: the inner arms sit at x = -/+ InnerArmX, the outer arms at
% y = +/- OuterArmY x (inner frame outer half-height).
%
% Fixed dimensions (fix fields, defaults in brackets):
%   Thick       [5 mm]           thickness of holder, arms and inner frame (they sit on z = 0)
%   HolderHalf  [10.5 8] mm      half-size of the holder in x and y
%   RingWidth   [5 mm]           width of the inner frame
%   FrameHalf   [60 45] mm       outer and inner half-size of the outer frame
%   FrameThick  [5 mm]           thickness of the outer frame plate
%   BossSize    [15 mm]          square bolt bosses in the 4 frame corners (edge length, from the outer corner)
%   BossThick   [5 mm]           height of the bosses ON TOP of the frame plate (5 + 5 = 10 mm at the bolts); 0 = no bosses
%   HoleXY      [52.5 mm]        bolt holes at (+/-HoleXY, +/-HoleXY): centre-to-centre spacing 2 x HoleXY (105 mm)
%   HoleR       [2.5 mm]         bolt hole radius (a 48-sided polygon)
%   InnerArmX   [4.5 mm]         x of the inner-arm centre lines
%   OuterArmY   [0.5]            y of the outer-arm centre lines as a fraction of the inner frame's outer half-height
%   MinGap      [2 mm]           smallest gap between inner frame and holder / outer frame
%
% How it is built: holder + arms + inner frame are ONE flat outline (exact polygon union, polyshape) extruded to Thick;
% the outer frame is a second outline with its bolt holes, extruded to FrameThick, with the corner bosses on top. The parts
% touch at the outer-arm ends and on the boss faces and are fused like imported parts.
%
% OUTPUT
%   geom : same fields as idt_import_geometry (Parts: 'Layer' (holder, arms, inner frame), 'Frame', 'Bosses'; Assembly; BBox),
%          so idt_make_bricks / idt_make_mesh / idt_assemble_model use it unchanged
%   info : the derived dimensions (inner frame half-sizes, arm positions), the bolt-hole centres, the outlines
%
% An impossible combination (the inner frame would hit the holder or the outer frame) stops with an error that says which
% limit was crossed; idt_sizing_evaluate turns that into a penalty.
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    if nargin < 3, fix = struct(); end
    fix = idt_fill_defaults(fix, struct('Thick', 5e-3, 'HolderHalf', [10.5e-3 8e-3], 'RingWidth', 5e-3, ...
        'FrameHalf', [60e-3 45e-3], 'FrameThick', 5e-3, 'BossSize', 15e-3, 'BossThick', 5e-3, ...
        'HoleXY', 52.5e-3, 'HoleR', 2.5e-3, ...
        'InnerArmX', 4.5e-3, 'OuterArmY', 0.5, 'MinGap', 2e-3));
    if ~iscell(mat), mat = {mat, mat}; end
    mat{3} = mat{2};                                       % bosses: same material as the frame

    hx = fix.HolderHalf(1);  hy = fix.HolderHalf(2);  rw = fix.RingWidth;
    Fo = fix.FrameHalf(1);   Fi = fix.FrameHalf(2);

    %% derived dimensions and feasibility
    bIn  = hy + d.L1;            bOut = bIn + rw;          % inner frame half-height (y): inner / outer edge
    aOut = Fi - d.L2;            aIn  = aOut - rw;         % inner frame half-width  (x): outer / inner edge
    yArm = fix.OuterArmY * bOut;                           % outer-arm centre lines at y = +/- yArm
    xArm = fix.InnerArmX;                                  % inner-arm centre lines at x = -/+ xArm
    tl = 1e-9;                                             % [m] rounding tolerance: a limit reached exactly is allowed
    chk = { d.w1 > 0 && d.w2 > 0 && d.L1 > 0 && d.L2 > 0,  'all widths and lengths must be positive'; ...
            Fo > Fi && Fi > 0,                            sprintf('outer frame needs outside half-size > inside half-size > 0 (FrameHalf [%.1f %.1f] mm)', Fo * 1e3, Fi * 1e3); ...
            fix.BossThick == 0 || fix.BossSize <= Fo - Fi + tl, ...
                sprintf('bolt bosses (%.1f mm) wider than the outer frame ring (%.1f mm): they would hang over the opening', fix.BossSize * 1e3, (Fo - Fi) * 1e3); ...
            aIn - hx >= fix.MinGap - tl,                  sprintf('inner frame too close to the holder in x (L2 too long: gap %.1f mm)', (aIn - hx) * 1e3); ...
            Fi - bOut >= fix.MinGap - tl,                 sprintf('inner frame too close to the outer frame in y (L1 too long: gap %.1f mm)', (Fi - bOut) * 1e3); ...
            xArm + d.w1 / 2 <= hx + tl,                   'inner arm wider than the holder can carry (w1 too large)'; ...
            xArm + d.w1 / 2 < aIn,                        'inner arm runs into the side of the inner frame'; ...
            abs(yArm) + d.w2 / 2 <= bOut + tl,            'outer arm wider than the inner frame side (w2 too large)'; ...
            fix.HoleXY > Fi && sqrt(2) * (fix.HoleXY - Fi) > fix.HoleR && fix.HoleXY + fix.HoleR < Fo, ...
                sprintf(['bolt holes (HoleXY %.2f mm, radius %.2f mm) do not fit in the corners of the outer frame ' ...
                         '(opening corner at %.1f mm, outside edge at %.1f mm)'], fix.HoleXY * 1e3, fix.HoleR * 1e3, Fi * 1e3, Fo * 1e3)};
            % the holes sit in the solid corner squares of the ring: each must stay inside the outside edge and clear the
            % nearest corner of the opening (distance from (HoleXY, HoleXY) to (Fi, Fi) larger than the radius)
    bad = find(~[chk{:, 1}], 1);
    if ~isempty(bad), error('idt_isolator_geometry:Infeasible', 'Impossible isolator: %s.', chk{bad, 2}); end

    %% part 1: holder + 4 arms + inner frame, one outline (the arms overlap the holder / inner frame: exact union)
    ov = rw / 2;
    pieces = [ rect(-hx, hx, -hy, hy), ...                                          % holder (fixed)
               rect(-aOut, aOut, -bOut, bOut), ...                                  % inner frame (outer edge)
               rect(-xArm - d.w1/2, -xArm + d.w1/2,  hy - ov,  bIn + ov), ...       % inner arm, +y side
               rect( xArm - d.w1/2,  xArm + d.w1/2, -bIn - ov, -hy + ov), ...       % inner arm, -y side
               rect(-Fi, -aOut + ov,  yArm - d.w2/2,  yArm + d.w2/2), ...           % outer arm, -x side (ends at the frame)
               rect( aOut - ov, Fi,  -yArm - d.w2/2, -yArm + d.w2/2) ];             % outer arm, +x side
    layer = union(pieces);
    layer = subtract(layer, rect(-aIn, aIn, -bIn, bIn));                            % opening of the inner frame
    layer = union([layer, pieces([1 3 4])]);                                        % holder and inner arms inside the opening

    %% part 2: outer frame plate with 4 bolt holes (fixed); part 3: the bolt bosses on top of its corners (fixed)
    holes = fix.HoleXY * [-1 -1; 1 -1; 1 1; -1 1];
    hole = @(k) nsidedpoly(48, 'Center', holes(k, :), 'Radius', fix.HoleR);
    frame = subtract(rect(-Fo, Fo, -Fo, Fo), rect(-Fi, Fi, -Fi, Fi));
    for k = 1:4, frame = subtract(frame, hole(k)); end
    gms = {extrude_outline(layer, fix.Thick), extrude_outline(frame, fix.FrameThick)};
    names = {'Layer', 'Frame'};
    if fix.BossThick > 0
        bs = fix.BossSize;  sq = sign(holes);
        boss = polyshape();
        for k = 1:4
            c = sq(k, :) * Fo;                                                      % outer corner
            b = rect(min(c(1), c(1) - sq(k,1) * bs), max(c(1), c(1) - sq(k,1) * bs), ...
                     min(c(2), c(2) - sq(k,2) * bs), max(c(2), c(2) - sq(k,2) * bs));
            boss = union(boss, subtract(b, hole(k)));
        end
        gms{3} = translate(extrude_outline(boss, fix.BossThick), [0 0 fix.FrameThick]);
        names{3} = 'Bosses';
    end

    %% same structure as idt_import_geometry
    parts = struct('Name', {}, 'File', {}, 'Material', {}, 'Geometry', {}, 'BBox', {}, 'Nodes', {}, 'Tets', {});
    for i = 1:numel(gms)
        % helper mesh for inside tests only (which part owns an element); flat-sided parts, so a coarse mesh is exact
        m = generateMesh(femodel(AnalysisType="structuralStatic", Geometry=gms{i}), Hmax=3e-3, GeometricOrder="linear");
        nd = m.Mesh.Nodes';
        parts(i) = struct('Name', names{i}, 'File', '(generated)', 'Material', mat{i}, 'Geometry', gms{i}, ...
            'BBox', [min(nd(:,1)) max(nd(:,1)) min(nd(:,2)) max(nd(:,2)) min(nd(:,3)) max(nd(:,3))], ...
            'Nodes', nd, 'Tets', m.Mesh.Elements');
    end
    asm = gms{1};
    for i = 2:numel(gms), asm = union(asm, gms{i}); end
    bb = cat(1, parts.BBox);
    geom = struct('Parts', parts, 'Assembly', asm, ...
        'BBox', [min(bb(:,1)) max(bb(:,2)) min(bb(:,3)) max(bb(:,4)) min(bb(:,5)) max(bb(:,6))]);

    info = struct('InnerFrameHalfX', [aIn aOut], 'InnerFrameHalfY', [bIn bOut], 'InnerArmX', xArm, ...
        'OuterArmY', yArm, 'Holes', holes, 'HoleR', fix.HoleR, 'Fixed', fix, 'Outline', layer, 'FrameOutline', frame);
end

function p = rect(x0, x1, y0, y1)
% axis-aligned rectangle as a polyshape [m]
    p = polyshape([x0 x1 x1 x0], [y0 y0 y1 y1]);
end

function g = extrude_outline(p, h)
% flat outline (polyshape, may have holes) -> solid of height h on z = 0
    g = extrude(fegeometry(triangulation(p)), h);
end
