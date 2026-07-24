function tvac_data = tvac_import()
%TVAC_IMPORT Import HMI recordings for identification and validation.
%
% Put CSV files in the folders printed by setup_tvac, then run:
%
%   tvac_import
%
% Fit recordings are resampled independently and exposed as individual
% iddata variables plus the multi-experiment objects z_heat_fit_all and
% z_cool_fit_all. Separate physical runs are never joined end-to-end.

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);

fprintf("\nImporting TVAC recordings at %.3g second sample time...\n", ...
    cfg.sample_time_sec);

[heating_fit, heating_variables] = tvac.importFolder( ...
    cfg.dirs.heat_fit, "heating_fit", cfg);
[cooling_fit, cooling_variables] = tvac.importFolder( ...
    cfg.dirs.cool_fit, "cooling_fit", cfg);
[validation, ~] = tvac.importFolder( ...
    cfg.dirs.validation, "validation", cfg);

if isempty(heating_fit) && isempty(cooling_fit) && isempty(validation)
    error("TVAC:NoRecordings", ...
        "No CSV recordings were found. Add recordings beneath one or " + ...
        "more of these folders:%s  %s%s  %s%s  %s", ...
        newline, cfg.dirs.heat_fit, newline, cfg.dirs.cool_fit, ...
        newline, cfg.dirs.validation);
end

[heating_fit, cooling_fit, validation] = appendDuplicateWarnings( ...
    heating_fit, cooling_fit, validation);

z_heat_fit_all = tvac.mergeExperiments( ...
    heating_fit, "z_heat_fit_all", "heating");
z_cool_fit_all = tvac.mergeExperiments( ...
    cooling_fit, "z_cool_fit_all", "cooling");

label = tvac.timestampLabel();
archive_path = fullfile(cfg.dirs.data_artifacts, ...
    "data_" + string(label) + ".mat");
report_path = fullfile(cfg.dirs.import_results, ...
    "import_report_" + string(label) + ".csv");
warning_report_path = fullfile(cfg.dirs.import_results, ...
    "import_warnings_" + string(label) + ".csv");

tvac_data = struct();
tvac_data.schema_version = cfg.schema_version;
tvac_data.created_at = string(datetime("now", ...
    "Format", "yyyy-MM-dd HH:mm:ss Z"));
tvac_data.sample_time_sec = cfg.sample_time_sec;
tvac_data.source_folders = struct( ...
    "heating_fit", tvac.projectRelativePath(cfg.dirs.heat_fit), ...
    "cooling_fit", tvac.projectRelativePath(cfg.dirs.cool_fit), ...
    "validation", tvac.projectRelativePath(cfg.dirs.validation));
tvac_data.heating_fit = heating_fit;
tvac_data.cooling_fit = cooling_fit;
tvac_data.validation = validation;
tvac_data.z_heat_fit_all = z_heat_fit_all;
tvac_data.z_cool_fit_all = z_cool_fit_all;
tvac_data.workspace_variables = struct( ...
    "heating_individual", heating_variables, ...
    "cooling_individual", cooling_variables, ...
    "heating_aggregate", aggregateVariableName(z_heat_fit_all, ...
        "z_heat_fit_all"), ...
    "cooling_aggregate", aggregateVariableName(z_cool_fit_all, ...
        "z_cool_fit_all"));
tvac_data.artifacts = struct( ...
    "current_data", tvac.projectRelativePath(cfg.paths.current_data), ...
    "archive_data", tvac.projectRelativePath(archive_path), ...
    "import_report", tvac.projectRelativePath(report_path), ...
    "warning_report", tvac.projectRelativePath(warning_report_path));

[summary_table, warning_table] = tvac.qualityReportTables( ...
    heating_fit, cooling_fit, validation);
writetable(summary_table, report_path);
writetable(warning_table, warning_report_path);

save(archive_path, "tvac_data", "-v7.3");
save(cfg.paths.current_data, "tvac_data", "-v7.3");

clearPriorWorkspaceVariables();
assignin("base", "tvac_data", tvac_data);
assignFitVariables(heating_fit);
assignFitVariables(cooling_fit);
if ~isempty(z_heat_fit_all)
    assignin("base", "z_heat_fit_all", z_heat_fit_all);
end
if ~isempty(z_cool_fit_all)
    assignin("base", "z_cool_fit_all", z_cool_fit_all);
end

printSummary(tvac_data);
end

function name = aggregateVariableName(value, expected_name)
if isempty(value)
    name = "";
else
    name = string(expected_name);
end
end

function assignFitVariables(records)
for k = 1:numel(records)
    assignin("base", char(records(k).workspace_variable), ...
        records(k).z_iddata);
end
end

function clearPriorWorkspaceVariables()
names = ["z_heat_fit_all", "z_cool_fit_all"];
if evalin("base", "exist('tvac_data', 'var')") == 1
    previous = evalin("base", "tvac_data");
    if isstruct(previous) && isfield(previous, "workspace_variables")
        fields = ["heating_individual", "cooling_individual"];
        for k = 1:numel(fields)
            field_name = fields(k);
            if isfield(previous.workspace_variables, field_name)
                names = [names; ...
                    string(previous.workspace_variables.(field_name)(:))]; %#ok<AGROW>
            end
        end
    end
end
names = unique(names(strlength(names) > 0));
for k = 1:numel(names)
    if isvarname(char(names(k)))
        evalin("base", "clear " + names(k));
    end
end
end

function [heating, cooling, validation] = appendDuplicateWarnings( ...
        heating, cooling, validation)
collections = {heating, cooling, validation};
all_names = strings(0, 1);
all_roles = strings(0, 1);
all_paths = strings(0, 1);

for c = 1:numel(collections)
    records = collections{c};
    for k = 1:numel(records)
        all_names(end + 1, 1) = lower(records(k).source_name); %#ok<AGROW>
        all_roles(end + 1, 1) = records(k).role; %#ok<AGROW>
        all_paths(end + 1, 1) = lower(records(k).source_csv); %#ok<AGROW>
    end
end

if isempty(all_names)
    return;
end

duplicate_names = strings(0, 1);
candidate_names = unique(all_names);
for k = 1:numel(candidate_names)
    matching_paths = unique(all_paths(all_names == candidate_names(k)));
    if numel(matching_paths) > 1
        duplicate_names(end + 1, 1) = candidate_names(k); %#ok<AGROW>
    end
end

warned_paths = strings(0, 1);
for c = 1:numel(collections)
    records = collections{c};
    for k = 1:numel(records)
        source_key = lower(records(k).source_name);
        path_key = lower(records(k).source_csv);
        if any(duplicate_names == source_key) && ...
                ~any(warned_paths == path_key)
            matching_roles = unique(all_roles(all_names == source_key));
            message = "A recording with this filename appears more than " + ...
                "once across the import folders (roles: " + ...
                strjoin(matching_roles, ", ") + "). Confirm that it was " + ...
                "not accidentally reused for fitting and validation.";
            records(k).warnings(end + 1, 1) = message;
            warning("TVAC:DuplicateRecording", "%s: %s", ...
                records(k).source_name, message);
            warned_paths(end + 1, 1) = path_key; %#ok<AGROW>
        end
    end
    collections{c} = records;
end

heating = collections{1};
cooling = collections{2};
validation = collections{3};
end

function printSummary(tvac_data)
fprintf("\nTVAC import complete.\n");
fprintf("  Heating fit experiments: %d from %d source CSV(s)\n", ...
    numel(tvac_data.heating_fit), sourceFileCount(tvac_data.heating_fit));
fprintf("  Cooling fit experiments: %d from %d source CSV(s)\n", ...
    numel(tvac_data.cooling_fit), sourceFileCount(tvac_data.cooling_fit));
fprintf("  Validation experiments:  %d from %d source CSV(s)\n", ...
    numel(tvac_data.validation), sourceFileCount(tvac_data.validation));
fprintf("  Unique quality warnings: %d\n", ...
    uniqueWarningCount(tvac_data));
fprintf("\nSaved current data:\n  %s\n", ...
    tvac_data.artifacts.current_data);
fprintf("Saved timestamped archive:\n  %s\n", ...
    tvac_data.artifacts.archive_data);
fprintf("Saved import report:\n  %s\n", ...
    tvac_data.artifacts.import_report);

if ~isempty(tvac_data.z_heat_fit_all)
    fprintf("\nSystem Identification heating input:\n");
    fprintf("  z_heat_fit_all  (%d separate experiment(s))\n", ...
        numel(tvac_data.heating_fit));
end
if ~isempty(tvac_data.z_cool_fit_all)
    fprintf("System Identification cooling input:\n");
    fprintf("  z_cool_fit_all  (%d separate experiment(s))\n", ...
        numel(tvac_data.cooling_fit));
end
if ~isempty(tvac_data.z_heat_fit_all) || ...
        ~isempty(tvac_data.z_cool_fit_all)
    fprintf("\nOpen the app with: systemIdentification\n");
    fprintf("After exporting models, save them with:\n");
    fprintf("  tvac_save_models(tf_heat, tf_cool)\n\n");
end
end

function count = sourceFileCount(records)
if isempty(records)
    count = 0;
else
    count = numel(unique(string({records.source_csv})));
end
end

function count = uniqueWarningCount(tvac_data)
collections = {tvac_data.heating_fit, tvac_data.cooling_fit, ...
    tvac_data.validation};
keys = strings(0, 1);
for c = 1:numel(collections)
    records = collections{c};
    for k = 1:numel(records)
        for j = 1:numel(records(k).warnings)
            keys(end + 1, 1) = records(k).source_csv + "|" + ...
                records(k).warnings(j); %#ok<AGROW>
        end
    end
end
count = numel(unique(keys));
end
