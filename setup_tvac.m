function setup_tvac()
%SETUP_TVAC Prepare MATLAB for the self-contained TVAC workflow.

root_dir = fileparts(mfilename("fullpath"));
addpath(root_dir);

missing = strings(0, 1);
if exist("iddata", "file") == 0
    missing(end + 1, 1) = "System Identification Toolbox (iddata)";
end
if exist("tf", "file") == 0 || exist("ss", "file") == 0
    missing(end + 1, 1) = "Control System Toolbox (tf/ss)";
end
if ~isempty(missing)
    error("TVAC:MissingToolbox", ...
        "Required MATLAB capability is unavailable:%s%s", newline, ...
        strjoin("  - " + missing, newline));
end

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);

fprintf("\nTVAC Control Workflow is ready.\n");
fprintf("Root: %s\n\n", root_dir);
fprintf("Next steps:\n");
fprintf("  1. Put heating fit CSVs in: %s\n", cfg.dirs.heat_fit);
fprintf("  2. Put cooling fit CSVs in: %s\n", cfg.dirs.cool_fit);
fprintf("  3. Put held-out CSVs in:    %s\n", cfg.dirs.validation);
fprintf("  4. Run: tvac_import\n\n");
fprintf("This workflow uses System Identification and Control System Toolboxes.\n");
fprintf("Simulink is not required.\n\n");
end

