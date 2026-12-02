# Tower Remote Workflow: Command Reference

Running MATLAB and InverseDesignToolbox on the Linux tower (Dell Precision T1700, Lubuntu/LXQt, MATLAB R2026a) from the Windows PC.

**Where each command runs**
- **Windows**: PowerShell on your PC
- **Tower**: the tower's terminal (over `ssh tower-me` or in the VS Code terminal)
- **Tower (admin)**: needs `sudo`; run as `wsmb`

---

## 1. Quick reference

| Task | Where | Command |
|---|---|---|
| Connect to the tower | Windows | `ssh tower-me` |
| Update the toolbox code | Tower | `cd ~/projects/InverseDesignToolbox && git pull` |
| Start a session that survives disconnecting | Tower | `tmux new -s opt` |
| Run a script | Tower | `matlab -batch "runsim('CASE_GA_Isolator')" 2>&1 \| tee ~/projects/results/opt.log` |
| Detach from tmux | Tower | **Ctrl+B**, then **D** |
| Reattach to tmux | Tower | `tmux attach -t opt` |
| List tmux sessions | Tower | `tmux ls` |
| End a tmux session (stops its run) | Tower | `exit` inside it, or `tmux kill-session -t opt` |
| Check the end of the log | Tower | `tail -n 30 ~/projects/results/opt.log` |
| Is MATLAB still running? | Tower | `pgrep -a matlab` |
| Upload a parameter file | Windows | `scp "<file>.mat" tower-me:projects/InverseDesignToolbox/results/` |
| Download a results folder | Windows | `scp -r tower-me:projects/results/<folder> "$env:USERPROFILE\Downloads\"` |
| Disconnect | Tower | `exit` |

---

## 2. Connection details

| Item | Value |
|---|---|
| Tower IP | `129.32.61.162` (Temple network; update the config if it changes) |
| Your account | `nathan_m`, SSH nickname **`tower-me`** |
| Shared/admin account | `wsmb`, SSH nickname **`tower`** |
| SSH config file | `C:\Users\natha\.ssh\config` |
| SSH key (Windows) | `C:\Users\natha\.ssh\id_ed25519` (private) and `.pub` (public) |

`C:\Users\natha\.ssh\config`:

```
Host tower
    HostName 129.32.61.162
    User wsmb

Host tower-me
    HostName 129.32.61.162
    User nathan_m
```

Open the config file:

```powershell
notepad "$env:USERPROFILE\.ssh\config"
```

Find the tower's current IP (tower):

```bash
hostname -I
```

Off campus, you may need Temple's VPN before connecting.

---

## 3. VS Code (Remote-SSH)

1. **F1** → **Remote-SSH: Connect to Host** → `tower-me`. Or use **File → Open Recent → `~/projects [SSH: tower-me]`**.
2. **File → Open Folder** → `/home/nathan_m/projects`. Open `projects`, not a subfolder, or **Ctrl+Shift+B** won't find the task.
3. Open a terminal with **Ctrl+`**.

| Shortcut | Action |
|---|---|
| **Ctrl+Shift+B** | Run the open `.m` file through `runsim`. **Stops if VS Code closes**, so use tmux for long runs. |
| **Ctrl+S** | Save the file to the tower |
| **Ctrl+Shift+G** | Source Control: commit, then Sync |
| **Ctrl+Shift+F** | Search all files (for example, for `C:\Users` paths) |
| Right-click → **Download...** | Copy a file or folder to the PC |
| Drag from File Explorer into the VS Code Explorer | Upload to the tower |

---

## 4. Running simulations

### Short run (VS Code)

Open the script, then press **Ctrl+Shift+B**.

### Long run (tmux, keeps running after you disconnect)

```bash
tmux new -s opt
```

```bash
cd ~/projects/InverseDesignToolbox && matlab -batch "runsim('CASE_GA_Isolator')" 2>&1 | tee ~/projects/results/opt.log
```

Then press **Ctrl+B**, then **D**, to detach. You can now close VS Code or shut down the PC.

For SD1 scripts:

```bash
cd ~/projects/SD1/Matlab_Code && matlab -batch "runsim('damperResponseV2')" 2>&1 | tee ~/projects/results/latest.log
```

### Check on a run

```bash
tmux attach -t opt
```

```bash
tail -n 30 ~/projects/results/opt.log
```

```bash
pgrep -a matlab
```

### Stop a run

Attach to it and press **Ctrl+C**. If it's stuck:

```bash
pkill -f "matlab -batch"
```

### End a tmux session

Ending a session also stops anything still running in it, so make sure the run has finished first ("runsim: finished" and a shell prompt).

From inside the session (attached), close it:

```bash
exit
```

From outside (not attached), end it by name:

```bash
tmux kill-session -t opt
```

End every tmux session you have:

```bash
tmux kill-server
```

Check that it's gone:

```bash
tmux ls
```

`duplicate session: opt` when running `tmux new -s opt` means that session still exists. Reattach with `tmux attach -t opt`, start one under another name (`tmux new -s opt2`), or end the old one first.

### Watch CPU and RAM

```bash
htop
```

```bash
free -h
```

### Where results go

Every run gets **one self-contained folder** that you can download as a whole:

```
~/projects/results/<script>_<yyyyMMdd_HHmmss>/
    log.txt            everything the run printed (kept even if the run fails)
    figureN.png        each figure as an image
    figureN.fig        each figure, opens interactively in MATLAB on Windows
    workspace.mat      the script's variables
    outputs/           files the run wrote, e.g. the toolbox's STL design and ISO_/GA_/SIMP_ result .mat
```

The toolbox's own copies also stay in `~/projects/InverseDesignToolbox/results/`.

### Download the newest run to Windows

```powershell
$r = ssh tower-me "ls -td ~/projects/results/*/ | head -1"; scp -r "tower-me:$r" "$env:USERPROFILE\Downloads\"
```

---

## 5. InverseDesignToolbox workflow

Step through the `SIM_*` scripts on **Windows**, then run the long `CASE_*` optimizations on the **tower**.

1. **Windows MATLAB:** run `SIM_HarmonicMotion.m` with **Ctrl+Enter**, every section in order through step 10. Before saving, set `P.Design.Type = 'bricks'` if you plan to optimize.

2. **Windows MATLAB:** check that the parameter file has data. It should list `Geometry`, `Design`, `BC` and so on:

   ```matlab
   s = load("results/Design3.mat"); fieldnames(s.P)
   ```

3. **Windows:** upload the parameter file. `results/*.mat` is ignored by git, so it has to be copied by hand:

   ```powershell
   scp "C:\Users\natha\SD1\SD1\Optimization Git Clone\InverseDesignToolbox\results\Design3.mat" tower-me:projects/InverseDesignToolbox/results/
   ```

   Upload all parameter files at once:

   ```powershell
   scp "C:\Users\natha\SD1\SD1\Optimization Git Clone\InverseDesignToolbox\results\*.mat" tower-me:projects/InverseDesignToolbox/results/
   ```

4. **Tower:** get the latest code:

   ```bash
   cd ~/projects/InverseDesignToolbox && git pull
   ```

5. **Tower:** in the `CASE_*` script, set `ProblemName = 'Design3';`.

6. **Tower:** run it in tmux (section 4).

7. **Windows:** download the results, then open the figures in Windows MATLAB:

   ```matlab
   folder = "C:\Users\natha\Downloads\CASE_GA_Isolator_20261118_150000";
   f = dir(fullfile(folder, "*.fig"));
   for i = 1:numel(f), openfig(fullfile(folder, f(i).name), "visible"); end
   ```

`cad\...` paths written on Windows work on the tower, because `idt_import_geometry.m` converts them.

---

## 6. Git

```bash
cd ~/projects/InverseDesignToolbox && git pull
```

```bash
git status
```

```bash
git add -A && git commit -m "Describe change" && git push
```

Clone the repos (first time only):

```bash
cd ~/projects && git clone -b test git@github.com:N3th3Ni3l/SD1.git
```

```bash
cd ~/projects && git clone git@github.com:N3th3Ni3l/InverseDesignToolbox.git
```

Test GitHub SSH access. It should say "Hi N3th3Ni3l!":

```bash
ssh -T git@github.com
```

Commit and push on one machine, then `git pull` on the other before working there.

---

## 7. File transfer (Windows)

Upload a single file:

```powershell
scp "C:\path\to\file.mat" tower-me:projects/InverseDesignToolbox/results/
```

Upload a folder's contents:

```powershell
scp -r "C:\Users\natha\SD1\SD1\Data\*" tower-me:projects/SD1-data/
```

List result folders on the tower:

```powershell
ssh tower-me "ls ~/projects/results"
```

Download a results folder:

```powershell
scp -r tower-me:projects/results/<folder> "$env:USERPROFILE\Downloads\"
```

---

## 8. Full desktop with live figures (xrdp)

**Windows:** press **Win+R**, run `mstsc`, connect to `129.32.61.162`, choose session **Xorg**, and log in as `nathan_m`.

- `nathan_m` must be **logged out** at the tower's screen first.
- When finished, use the LXQt menu → **Leave → Log Out**. Closing the window leaves the session running, which blocks logging in at the tower's screen.

**Tower (inside the remote desktop):**

```bash
cd ~/projects/InverseDesignToolbox && matlab &
```

### One-time xrdp setup

Tower (admin):

```bash
sudo apt install -y xrdp
```

```bash
sudo adduser xrdp ssl-cert
```

```bash
sudo systemctl enable --now xrdp
```

```bash
sudo ufw allow 3389/tcp
```

Tower (as `nathan_m`):

```bash
echo "startlxqt" > ~/.xsession
```

---

## 9. One-time setup reference

### SSH key (Windows)

Create a key, pressing Enter at every prompt and typing nothing:

```powershell
ssh-keygen -t ed25519
```

Copy it to your tower account (enter the password once):

```powershell
type $env:USERPROFILE\.ssh\id_ed25519.pub | ssh tower-me "mkdir -p ~/.ssh && cat >> ~/.ssh/authorized_keys"
```

### Tower admin (run as `wsmb`)

Install packages:

```bash
sudo apt update && sudo apt install -y openssh-server git tmux htop xauth
```

Start SSH and allow it through the firewall:

```bash
sudo systemctl enable --now ssh
```

```bash
sudo ufw allow 22/tcp
```

Keep the tower from sleeping:

```bash
sudo systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
```

Create the `matlab` command:

```bash
sudo ln -s /usr/local/MATLAB/R2026a/bin/matlab /usr/local/bin/matlab
```

Create your account and give it admin rights:

```bash
sudo adduser nathan_m
```

```bash
sudo usermod -aG sudo nathan_m
```

Turn off SSH password login for `nathan_m` only. Do this **after** key login works:

```bash
sudo tee /etc/ssh/sshd_config.d/99-no-passwords.conf <<'EOF'
Match User nathan_m
    PasswordAuthentication no
EOF
```

```bash
sudo systemctl restart ssh
```

### Your account (run as `nathan_m`)

Test MATLAB:

```bash
matlab -batch "disp(version)"
```

If you get a license error, activate MATLAB at the tower's screen:

```bash
/usr/local/MATLAB/R2026a/bin/activate_matlab.sh
```

Set your git identity:

```bash
git config --global user.name "Your Name"
```

```bash
git config --global user.email "you@example.com"
```

Create a GitHub key (press Enter at each prompt), then print the public key and add it on GitHub:

```bash
ssh-keygen -t ed25519
```

```bash
cat ~/.ssh/id_ed25519.pub
```

Create the folders:

```bash
mkdir -p ~/projects/results ~/projects/SD1-data ~/Documents/MATLAB
```

### `~/Documents/MATLAB/startup.m`

```bash
cat > ~/Documents/MATLAB/startup.m <<'EOF'
addpath(genpath(fullfile(getenv("HOME"), "projects", "InverseDesignToolbox")));
EOF
```

### `~/Documents/MATLAB/runsim.m`

Installed on the tower on 2026-11-18. The previous version is saved as `runsim.m.bak`.

```bash
cat > ~/Documents/MATLAB/runsim.m <<'EOF'
function runsim(scriptName)
% RUNSIM  Run a MATLAB script without a display and collect everything from the run in ONE folder:
%
%   ~/projects/results/<script>_<yyyyMMdd_HHmmss>/
%       log.txt            everything the run printed (kept on errors too)
%       figureN.png/.fig   every figure left open (.fig opens interactively in MATLAB on Windows)
%       workspace.mat      the script's data variables (graphics handles left out)
%       outputs/           files the run created or changed in the script's folder (moved)
%                          and in its results/ subfolder (copied), e.g. InverseDesignToolbox STL and .mat files
%
%   Usage (from the script's folder):  matlab -batch "runsim('CASE_GA_Isolator')"

R = struct();
R.name   = string(scriptName);
R.outDir = fullfile(getenv("HOME"), "projects", "results", ...
           R.name + "_" + string(datetime("now", "Format", "yyyyMMdd_HHmmss")));
R.srcDir = string(pwd);
R.start  = now - 2/86400;
R.t0     = tic;
mkdir(R.outDir);
setappdata(groot, "runsim", R);          % survives a 'clear' inside the script
diary(char(fullfile(R.outDir, "log.txt")));
fprintf("runsim: %s  ->  %s\n\n", R.name, R.outDir);
clear R

try
    run(scriptName);
    runsimErr = [];
catch runsimErr
end

% Workspace: data variables only (graphics handles make huge, fragile files)
runsimVars = whos;
runsimKeep = {};
for runsimI = 1:numel(runsimVars)
    runsimV = runsimVars(runsimI);
    if ~startsWith(runsimV.name, "runsim") && ~strcmp(runsimV.name, "scriptName") && ...
            ~startsWith(runsimV.class, ["matlab.graphics", "matlab.ui"])
        runsimKeep{end+1} = runsimV.name; %#ok<AGROW>
    end
end
runsimR = getappdata(groot, "runsim");
if ~isempty(runsimKeep)
    save(fullfile(runsimR.outDir, "workspace.mat"), runsimKeep{:}, "-v7.3");
end

runsim_collect(runsimR);

if isempty(runsimErr), runsimStatus = "finished"; else, runsimStatus = "FAILED: " + string(runsimErr.message); end
fprintf("\nrunsim: %s %s (%.1f min)\n", runsimR.name, runsimStatus, toc(runsimR.t0) / 60);
fprintf("runsim: everything saved to %s\n", runsimR.outDir);
diary off
if ~isempty(runsimErr), rethrow(runsimErr); end
end


function runsim_collect(R)
% Figures -> PNG + FIG (oldest figure = figure1)
figs = flipud(findall(groot, "Type", "figure"));
for k = 1:numel(figs)
    try
        exportgraphics(figs(k), fullfile(R.outDir, sprintf("figure%d.png", k)));
        savefig(figs(k), fullfile(R.outDir, sprintf("figure%d.fig", k)));
    catch e
        fprintf(2, "runsim: figure %d not saved: %s\n", k, e.message);
    end
end

% Files written during the run -> outputs/
out = fullfile(R.outDir, "outputs");
grab(R.srcDir, true);                          % script folder: MOVE (keeps git repos clean)
grab(fullfile(R.srcDir, "results"), false);    % results/ subfolder: COPY (the toolbox may reuse them)

    function grab(folder, moveIt)
        if ~isfolder(folder), return; end
        f = dir(folder);
        f = f(~[f.isdir] & [f.datenum] >= R.start);
        for i = 1:numel(f)
            if endsWith(f(i).name, [".m", ".asv"]), continue; end
            if ~isfolder(out), mkdir(out); end
            src = fullfile(f(i).folder, f(i).name);
            if moveIt, movefile(src, out); else, copyfile(src, out); end
        end
    end
end
EOF
```

Check that MATLAB finds both:

```bash
matlab -batch "which runsim, which idt_import_geometry"
```

### `~/projects/.vscode/tasks.json` (the Ctrl+Shift+B task)

```json
{
  "version": "2.0.0",
  "tasks": [
    {
      "label": "runsim: current file",
      "type": "shell",
      "command": "matlab -batch \"runsim('${fileBasenameNoExtension}')\" 2>&1 | tee ~/projects/results/latest.log",
      "options": { "cwd": "${fileDirname}" },
      "group": { "kind": "build", "isDefault": true },
      "presentation": { "reveal": "always", "panel": "dedicated", "clear": true },
      "problemMatcher": []
    }
  ]
}
```

---

## 10. System info (tower)

| What | Command |
|---|---|
| CPU | `lscpu` (Xeon E3-1240 v3: 4 cores, 8 threads) |
| RAM | `free -h` |
| GPU | `lspci \| grep -iE 'vga\|3d\|display'` (Quadro K2000) |
| Disks | `lsblk` and `df -h` |
| OS | `grep PRETTY_NAME /etc/os-release` |
| Desktop / session | `echo $XDG_CURRENT_DESKTOP $XDG_SESSION_TYPE` (LXQt, x11) |
| Everything | `sudo apt install -y inxi && inxi -Fxz` |

---

## 11. Troubleshooting

| Problem | Fix |
|---|---|
| `ssh` times out | Off campus: connect the VPN. Check that the tower is on. Check the IP with `hostname -I` and update `HostName` in the config. |
| SSH asks for a password | The key isn't on the account. Rerun the `type ... \| ssh tower-me ...` command (section 9). |
| `matlab: command not found` | `sudo ln -s /usr/local/MATLAB/R2026a/bin/matlab /usr/local/bin/matlab` (with a space between the two paths) |
| `Could not get lock /var/lib/dpkg/lock-frontend` | Automatic updates are running. Wait, and watch progress with `tail -f /var/log/unattended-upgrades/unattended-upgrades-dpkg.log`. Never delete the lock. If stuck for over 30 minutes: reboot, then `sudo dpkg --configure -a`. |
| `idt_load_params:NoFile` | The parameter `.mat` isn't on the tower. Upload it (section 5, step 3). |
| Parameter file loads but has no fields | `SIM_*` wasn't run in order before step 10. Rerun every section in order on Windows. |
| `File not found` in an SD1 script | The script has a `C:\Users\...` data path. Change it to `fullfile(getenv("HOME"), "projects", "SD1-data")`. |
| Ctrl+Shift+B does nothing | Open the `/home/nathan_m/projects` folder, not a subfolder. |
| Can't log in at the tower's screen after using xrdp | An xrdp session is still open. Reconnect with `mstsc` and choose **Leave → Log Out**. Check sessions with `loginctl list-sessions`. |
| Login loops at the tower's screen | Check disk space with `df -h /home`, and check that `ls -l ~/.Xauthority` isn't owned by root. |
| MATLAB license error under a new account | Run `/usr/local/MATLAB/R2026a/bin/activate_matlab.sh` at the tower's screen. |
| `Unable to locate a personal folder` warning | `mkdir -p ~/Documents/MATLAB` |
| Answered a prompt with a pasted command | Press **Ctrl+C** and rerun. Answer `ssh-keygen` prompts with Enter only, and paste the next command only after the prompt returns. |
