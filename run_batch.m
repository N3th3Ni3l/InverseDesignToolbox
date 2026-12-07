function report = run_batch(jsonFile)
% RUN_BATCH  Run several SIM_* / CASE_* scripts one after the other, as listed in a JSON file (an overnight queue).
%
%   run_batch('batch/example.json')
%   matlab -batch "run_batch('batch/overnight.json')"          (on the tower, from the toolbox folder)
%
%   jsonFile : JSON file with a list of jobs. Each job runs a script of the toolbox; "set" changes one-line settings of
%              that script for this run only (the script file itself is never edited):
%
%     { "stopOnError": false,
%       "jobs": [
%         { "script": "CASE_Sizing_Isolator_origDesign",
%           "set": [ { "name": "NumWorkers",        "value": 3 },
%                    { "name": "LayerThick",        "value": 0.0025 },
%                    { "name": "S.Isolation.Pairs", "value": "[3 3]" },
%                    { "name": "RunName",           "value": "'orig_thin'" } ] },
%         { "script": "CASE_GA_Isolator", "enabled": false } ] }
%
%   Job fields:
%     script   name of the script (no .m), anywhere on the MATLAB path
%     set      optional list of {name, value}: the FIRST line of the script that reads  name = ... ;  gets the new value.
%              value = a number, true/false or a list ([0.1, 0.2] = a row; [[3,3],[1,1]] = a matrix), or a STRING that is
%              written as MATLAB code: "[3 3; 1 1]", "'origDesign'" (text needs the single quotes), "2.5e-3".
%              Only settings written on ONE line can be changed (not ones continued with ...).
%     enabled  optional, false = skip this job
%     label    optional name for the summary
%   stopOnError  optional, true = stop the queue at the first failed job (default false: go on with the next one)
%
%   Every job is checked BEFORE the first one starts (script found, every "set" name found), so a typo stops the batch at
%   once instead of at 3 am. A job that crashes while running is reported and the next job starts.
%   With runsim on the path (the tower), each job runs through runsim and gets its own run folder; otherwise the script
%   is run directly. A job with "set" runs from a temporary copy <script>_b<N>.m next to the script (deleted afterwards),
%   so runsim's folder is named <script>_b<N>_<date>_<time>.
%
%   report : struct array per job (label, script, status, minutes, folder, message); also printed and written to
%            batch_<json name>_<date>_<time>.txt in the results folder.
%
% Author: Dr. Osman Sayginer (InverseDesignToolbox)

    cfg = jsondecode(fileread(jsonFile));
    assert(isfield(cfg, 'jobs'), 'run_batch:NoJobs', '%s has no "jobs" list.', jsonFile);
    jobs = cfg.jobs;  if isstruct(jobs), jobs = num2cell(jobs); end
    stopOnError = isfield(cfg, 'stopOnError') && logical(cfg.stopOnError);
    useRunsim = exist('runsim', 'file') == 2;

    %% check every job first: script exists, every setting is found
    plan = struct('label', {}, 'script', {}, 'file', {}, 'code', {});
    for k = 1:numel(jobs)
        j = jobs{k};
        assert(isfield(j, 'script'), 'run_batch:NoScript', 'Job %d has no "script".', k);
        if isfield(j, 'enabled') && ~logical(j.enabled), continue; end
        script = erase(char(j.script), '.m');
        file = which(script);
        assert(~isempty(file), 'run_batch:NotFound', 'Job %d: script "%s" is not on the MATLAB path.', k, script);
        code = '';
        if isfield(j, 'set') && ~isempty(j.set)
            sets = j.set;  if isstruct(sets), sets = num2cell(sets); end
            code = fileread(file);
            for s = 1:numel(sets)
                code = apply_setting(code, char(sets{s}.name), sets{s}.value, k, script);
            end
        end
        label = script;  if isfield(j, 'label'), label = char(j.label); end
        plan(end + 1) = struct('label', label, 'script', script, 'file', file, 'code', code); %#ok<AGROW>
    end
    fprintf('run_batch: %d job(s) from %s, %s\n', numel(plan), jsonFile, ternary(useRunsim, 'each through runsim', 'run directly'));

    %% run them one after the other
    report = struct('label', {}, 'script', {}, 'status', {}, 'minutes', {}, 'folder', {}, 'message', {});
    for k = 1:numel(plan)
        p = plan(k);
        name = p.script;  tmp = '';
        if ~isempty(p.code)                                   % settings changed: run a temporary copy
            name = sprintf('%s_b%d', p.script, k);
            tmp = fullfile(fileparts(p.file), [name '.m']);
            fid = fopen(tmp, 'w');  fwrite(fid, p.code);  fclose(fid);
            rehash;
        end
        fprintf('\n==== job %d/%d: %s  (%s)  started %s ====\n', k, numel(plan), p.label, name, char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm')));
        if isappdata(groot, 'runsim'), rmappdata(groot, 'runsim'); end   % no stale run folder from the previous job
        t0 = tic;  status = 'OK';  msg = '';
        try
            if useRunsim, runsim(name); else, run_script(fullfile(fileparts(p.file), [name '.m'])); end
        catch ME
            status = 'FAILED';  msg = ME.message;
        end
        folder = '';
        if isappdata(groot, 'runsim')
            rs = getappdata(groot, 'runsim');
            if isstruct(rs) && isfield(rs, 'outDir'), folder = char(rs.outDir); end
        end
        if ~isempty(tmp) && isfile(tmp), delete(tmp); end
        close all force;
        report(end + 1) = struct('label', p.label, 'script', name, 'status', status, 'minutes', toc(t0) / 60, ...
                                 'folder', folder, 'message', msg); %#ok<AGROW>
        fprintf('==== job %d/%d: %s %s after %.1f min %s====\n', k, numel(plan), p.label, status, toc(t0) / 60, ...
                ternary(isempty(msg), '', ['(' msg ') ']));
        if strcmp(status, 'FAILED') && stopOnError, fprintf('stopOnError: the remaining jobs are skipped.\n'); break; end
    end

    %% summary (printed and saved)
    lines = {sprintf('run_batch summary: %s, finished %s', jsonFile, char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm')))};
    for k = 1:numel(report)
        r = report(k);
        lines{end + 1} = sprintf('  %d. %-35s %-7s %7.1f min  %s', k, r.label, r.status, r.minutes, r.folder); %#ok<AGROW>
        if ~isempty(r.message), lines{end + 1} = ['       error: ' r.message]; end %#ok<AGROW>
    end
    txt = strjoin(lines, newline);
    fprintf('\n%s\n', txt);
    folders = {report.folder};  folders = folders(~cellfun(@isempty, folders));
    if ~isempty(folders), outRoot = fileparts(folders{1}); else, outRoot = fullfile(idt_root(), 'results'); end
    if ~isfolder(outRoot), mkdir(outRoot); end
    [~, jn] = fileparts(jsonFile);
    sumFile = fullfile(outRoot, sprintf('batch_%s_%s.txt', jn, char(datetime('now', 'Format', 'yyyyMMdd_HHmmss'))));
    fid = fopen(sumFile, 'w');  fprintf(fid, '%s\n', txt);  fclose(fid);
    fprintf('Summary saved: %s\n', sumFile);
end

function code = apply_setting(code, name, value, k, script)
% replace the value of the first one-line assignment  name = ... ;  (a trailing % comment is kept)
    if isnumeric(value) || islogical(value)
        if isvector(value) && ~isscalar(value), value = value(:)'; end   % JSON lists arrive as columns: make them rows
        v = mat2str(value, 10);
    else
        v = char(value);                                                  % a string is MATLAB code, written as it is
    end
    pat = ['^[ \t]*' regexptranslate('escape', name) '[ \t]*=[ \t]*(.*?);[ \t\r]*(%[^\n]*)?$'];   % \r: Windows line ends
    tok = regexp(code, pat, 'tokenExtents', 'once', 'lineanchors', 'dotexceptnewline');
    assert(~isempty(tok), 'run_batch:SettingNotFound', ...
        'Job %d (%s): no one-line setting "%s = ...;" found in the script (check the spelling; settings continued with ... cannot be changed).', ...
        k, script, name);
    e = tok(1, :);                                                        % start/end of the old value
    code = [code(1:e(1) - 1) v code(e(2) + 1:end)];
end

function run_script(file)
% run a script in its own workspace: its "clear" cannot wipe run_batch's variables
    run(file);
end

function s = ternary(c, a, b)
    if c, s = a; else, s = b; end
end
