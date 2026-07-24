function result = tvac_validate(options)
%TVAC_VALIDATE Replay held-out recordings through the saved plant models.
%
% This is an offline, open-loop validation. The predicted reference
% temperature is:
%
%   initial temperature + heating response - cooling response
%
% Only recordings imported from recordings/validation are used.

arguments
    options (1, 1) struct = struct()
end

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);
show_plots = true;
if isfield(options, "show_plots")
    show_plots = logical(options.show_plots);
end
if ~isscalar(show_plots)
    error("TVAC:InvalidValidationOption", ...
        "show_plots must be a scalar logical value.");
end
tvac_data = tvac.loadCurrentData(cfg);
plant_models = tvac.loadCurrentModels(cfg);

validation_records = getCollection(tvac_data, ...
    ["validation", "validation_records", "validation_data"]);
if collectionLength(validation_records) == 0
    error("TVAC:NoValidationData", ...
        "No validation recordings are present in the current data artifact. " + ...
        "Put held-out CSV files in '%s' and run tvac_import again.", ...
        cfg.dirs.validation);
end

[heat_tf, cool_tf] = getPairedModels(plant_models);
duplicate_names = findFitValidationDuplicates(tvac_data, validation_records);
if ~isempty(duplicate_names)
    warning("TVAC:DuplicateValidationProvenance", ...
        "The following recording names occur in both model-fit and validation " + ...
        "data: %s. Validation scores may not represent held-out performance.", ...
        strjoin(duplicate_names, ", "));
end

result_dir = uniqueResultDirectory(cfg.dirs.validation_results);
plot_dir = fullfile(result_dir, "plots");
mkdir(result_dir);
mkdir(plot_dir);

record_count = collectionLength(validation_records);
record_results = repmat(emptyRecordResult(), record_count, 1);
for k = 1:record_count
    raw_record = collectionItem(validation_records, k);
    try
        record = normalizeRecord(raw_record, k);
        announceWarnings(record);
        record_results(k) = validateOneRecord( ...
            record, heat_tf, cool_tf, plot_dir, k, show_plots);
        fprintf("  OK: %-32s RMSE %.3f C, max error %.3f C\n", ...
            record_results(k).name, ...
            record_results(k).metrics.rmse_c, ...
            record_results(k).metrics.max_abs_error_c);
    catch ME
        failed = emptyRecordResult();
        failed.name = fallbackRecordName(raw_record, k);
        failed.source_csv = fallbackSourcePath(raw_record);
        failed.status = "error";
        failed.error_message = string(ME.message);
        record_results(k) = failed;
        warning("TVAC:ValidationRecordFailed", ...
            "Validation failed for '%s': %s", failed.name, ME.message);
    end
end

summary = makeSummary(record_results);
summary_csv = fullfile(result_dir, "validation_summary.csv");
summary_mat = fullfile(result_dir, "validation_results.mat");
writetable(summary, summary_csv);

result = struct();
result.schema_version = 1;
result.created_at = string(datetime("now", ...
    "Format", "yyyy-MM-dd'T'HH:mm:ssXXX"));
result.status = overallStatus(record_results);
result.data_artifact = tvac.projectRelativePath(cfg.paths.current_data);
result.model_artifact = tvac.projectRelativePath(cfg.paths.current_models);
result.result_dir = tvac.projectRelativePath(result_dir);
result.show_plots = show_plots;
result.duplicate_fit_validation_names = duplicate_names;
result.recordings = record_results;
result.summary = summary;
result.paths = struct( ...
    "summary_csv", tvac.projectRelativePath(summary_csv), ...
    "summary_mat", tvac.projectRelativePath(summary_mat), ...
    "plots", tvac.projectRelativePath(plot_dir));

validation_result = result;
save(summary_mat, "validation_result", "summary");

ok_count = nnz(string({record_results.status}) == "ok");
fprintf("\nTVAC validation complete: %d of %d recordings succeeded.\n", ...
    ok_count, record_count);
fprintf("  Results: %s\n", result_dir);
fprintf("  Summary: %s\n\n", summary_csv);
end

function [heat_tf, cool_tf] = getPairedModels(plant_models)
if isfield(plant_models, "heat_tf")
    heat_tf = plant_models.heat_tf;
elseif isfield(plant_models, "heat")
    heat_tf = plant_models.heat;
else
    error("TVAC:InvalidModelArtifact", ...
        "The model artifact does not contain heat_tf.");
end

if isfield(plant_models, "cool_tf")
    cool_tf = plant_models.cool_tf;
elseif isfield(plant_models, "cool")
    cool_tf = plant_models.cool;
else
    error("TVAC:InvalidModelArtifact", ...
        "The model artifact does not contain cool_tf.");
end

[heat_tf, ~] = tvac.validatePlantModel(heat_tf, "heat");
[cool_tf, ~] = tvac.validatePlantModel(cool_tf, "cool");
end

function output = validateOneRecord( ...
        record, heat_tf, cool_tf, plot_dir, index, show_plots)
t_sec = record.t_sec;
[heat_for_record, heat_resampled] = modelForTimeGrid(heat_tf, t_sec, "heating");
[cool_for_record, cool_resampled] = modelForTimeGrid(cool_tf, t_sec, "cooling");
y_heat = lsim(heat_for_record, record.u_heat, t_sec);
y_cool = lsim(cool_for_record, record.u_cool, t_sec);
y_heat = vectorizeResponse(y_heat, numel(t_sec), "heating");
y_cool = vectorizeResponse(y_cool, numel(t_sec), "cooling");

predicted = record.initial_temp_c + y_heat - y_cool;
error_c = predicted - record.y_ref;
valid = isfinite(error_c) & isfinite(record.y_ref);
if ~any(valid)
    error("TVAC:InvalidValidationOutput", ...
        "The model produced no finite values for '%s'.", record.name);
end
valid_indices = find(valid);
last_index = valid_indices(end);

metrics = struct();
metrics.rmse_c = sqrt(mean(error_c(valid).^2));
metrics.mean_error_c = mean(error_c(valid));
metrics.max_abs_error_c = max(abs(error_c(valid)));
metrics.endpoint_error_c = error_c(last_index);
metrics.measured_start_c = record.y_ref(valid_indices(1));
metrics.measured_end_c = record.y_ref(last_index);
metrics.measured_peak_c = max(record.y_ref(valid));
metrics.measured_min_c = min(record.y_ref(valid));
metrics.predicted_start_c = predicted(valid_indices(1));
metrics.predicted_end_c = predicted(last_index);
metrics.predicted_peak_c = max(predicted(valid));
metrics.predicted_min_c = min(predicted(valid));

file_stem = sprintf("%03d_%s", index, char(tvac.sanitizeName(record.name)));
comparison_path = fullfile(plot_dir, file_stem + "_comparison.png");
error_path = fullfile(plot_dir, file_stem + "_error.png");
input_path = fullfile(plot_dir, file_stem + "_inputs.png");

saveComparisonPlot(comparison_path, record, predicted, metrics, show_plots);
saveErrorPlot(error_path, record, error_c, metrics);
saveInputPlot(input_path, record);

output = emptyRecordResult();
output.name = record.name;
output.source_csv = record.source_csv;
output.status = "ok";
output.warnings = record.warnings;
output.t_sec = t_sec;
output.measured_ref_c = record.y_ref;
output.predicted_ref_c = predicted;
output.heat_component_c = y_heat;
output.cool_component_c = y_cool;
output.error_c = error_c;
output.initial_temp_c = record.initial_temp_c;
output.u_heat = record.u_heat;
output.u_cool = record.u_cool;
output.metrics = metrics;
output.models_resampled = struct( ...
    "heat", heat_resampled, "cool", cool_resampled);
output.plot_paths = struct( ...
    "comparison", tvac.projectRelativePath(comparison_path), ...
    "error", tvac.projectRelativePath(error_path), ...
    "inputs", tvac.projectRelativePath(input_path));
end

function record = normalizeRecord(raw_record, index)
if ~isstruct(raw_record) || ~isscalar(raw_record)
    error("TVAC:InvalidValidationRecord", ...
        "Validation record %d is not a scalar structure.", index);
end

record = struct();
record.name = string(readField(raw_record, ...
    ["name", "recording_name", "run_name"], "validation_" + index));
record.source_csv = string(readField(raw_record, ...
    ["source_csv", "source_path", "csv_path"], ""));
record.t_sec = numericVector(readField(raw_record, ...
    ["t_sec", "time_sec", "time", "t"], []), "t_sec", true);
record.y_ref = numericVector(readField(raw_record, ...
    ["y_ref", "y_ref_temp", "reference_temp", "measured_ref"], []), ...
    "y_ref", true);

n = numel(record.t_sec);
record.u_heat = optionalInput(raw_record, ...
    ["u_heat", "heater_input", "heater_duty", "heater_duty_pct"], n);
record.u_cool = optionalInput(raw_record, ...
    ["u_cool", "cooler_input", "solenoid_duty", ...
    "solenoid_duty_pct", "solenoid_output"], n);

initial_value = readField(raw_record, ...
    ["initial_temp_c", "initial_ref_temp", "initial_ref_temp_c"], ...
    record.y_ref(1));
record.initial_temp_c = double(initial_value);
record.warnings = warningStrings(readField(raw_record, ...
    ["warnings", "quality_warnings"], strings(0, 1)));

if numel(record.y_ref) ~= n || numel(record.u_heat) ~= n || ...
        numel(record.u_cool) ~= n
    error("TVAC:InvalidValidationRecord", ...
        "Time, temperature, heating duty, and cooling duty lengths differ for '%s'.", ...
        record.name);
end
if n < 2 || any(~isfinite(record.t_sec)) || ...
        record.t_sec(1) < 0 || any(diff(record.t_sec) <= 0)
    error("TVAC:InvalidValidationTime", ...
        "Record '%s' requires at least two finite, strictly increasing time samples.", ...
        record.name);
end
sample_intervals = diff(record.t_sec);
nominal_interval = median(sample_intervals);
uniform_tolerance = max(1e-9, 1e-6 * nominal_interval);
if any(abs(sample_intervals - nominal_interval) > uniform_tolerance)
    error("TVAC:NonuniformValidationTime", ...
        "Record '%s' does not have a uniform time grid. Run tvac_import " + ...
        "again so the recording is resampled before validation.", record.name);
end
if any(~isfinite(record.y_ref)) || any(~isfinite(record.u_heat)) || ...
        any(~isfinite(record.u_cool)) || ...
        ~isscalar(record.initial_temp_c) || ~isfinite(record.initial_temp_c)
    error("TVAC:InvalidValidationValues", ...
        "Record '%s' contains non-finite or invalid values.", record.name);
end
if any(record.u_heat < 0 | record.u_heat > 1) || ...
        any(record.u_cool < 0 | record.u_cool > 1)
    error("TVAC:InvalidValidationDuty", ...
        "Record '%s' has actuator duty outside the normalized range 0 to 1.", ...
        record.name);
end

record.t_sec = record.t_sec - record.t_sec(1);
end

function values = optionalInput(record, candidates, count)
raw = readField(record, candidates, []);
if isempty(raw)
    values = zeros(count, 1);
    return;
end
values = numericVector(raw, candidates(1), false);
finite_values = abs(values(isfinite(values)));
if ~isempty(finite_values) && max(finite_values) > 1.5
    if max(finite_values) <= 100
        values = values / 100;
    end
end
end

function values = numericVector(raw, label, required)
if isempty(raw)
    if required
        error("TVAC:MissingValidationField", ...
            "A validation record is missing required field '%s'.", label);
    end
    values = [];
    return;
end
if isa(raw, "timeseries")
    raw = raw.Data;
end
if ~isnumeric(raw) && ~islogical(raw)
    error("TVAC:InvalidValidationField", ...
        "Validation field '%s' must be numeric.", label);
end
values = double(raw(:));
end

function value = readField(record, candidates, default_value)
value = default_value;
names = string(fieldnames(record));
for k = 1:numel(candidates)
    match = find(strcmpi(names, candidates(k)), 1, "first");
    if ~isempty(match)
        value = record.(names(match));
        return;
    end
end
end

function values = warningStrings(raw)
if isempty(raw)
    values = strings(0, 1);
elseif isstring(raw)
    values = raw(:);
elseif ischar(raw)
    values = string({raw});
elseif iscell(raw)
    values = string(raw(:));
else
    values = string(raw(:));
end
values = values(strlength(values) > 0);
end

function announceWarnings(record)
if isempty(record.warnings)
    return;
end
warning("TVAC:ValidationDataQuality", ...
    "Imported quality warnings for '%s': %s", ...
    record.name, strjoin(record.warnings, " | "));
end

function values = vectorizeResponse(raw, expected_count, label)
values = squeeze(raw);
if ~isvector(values) || numel(values) ~= expected_count
    error("TVAC:InvalidValidationOutput", ...
        "The %s model returned an unexpected response size.", label);
end
values = double(values(:));
end

function [model_out, was_resampled] = modelForTimeGrid(model_in, t_sec, label)
model_out = model_in;
was_resampled = false;
record_sample_time = median(diff(t_sec));
model_sample_time = model_in.Ts;
tolerance = max(1e-9, 1e-6 * record_sample_time);

if model_sample_time == 0
    try
        model_out = c2d(model_in, record_sample_time, "zoh");
        was_resampled = true;
    catch ME
        error("TVAC:ModelSampleTimeMismatch", ...
            "The continuous-time %s model could not be discretized at " + ...
            "the recording interval %.9g s with zero-order hold: %s", ...
            label, record_sample_time, ME.message);
    end
    return;
end
if model_sample_time == -1
    try
        model_out.Ts = record_sample_time;
        was_resampled = true;
        warning("TVAC:UnspecifiedModelSampleTime", ...
            "The %s model had an unspecified discrete sample time. " + ...
            "Validation assigned the recording interval %.9g s.", ...
            label, record_sample_time);
    catch ME
        error("TVAC:ModelSampleTimeMismatch", ...
            "The %s model has an unspecified discrete sample time and could " + ...
            "not be assigned the recording interval %.9g s: %s", ...
            label, record_sample_time, ME.message);
    end
    return;
end
if abs(model_sample_time - record_sample_time) <= tolerance
    return;
end

try
    model_out = d2d(model_in, record_sample_time, "zoh");
    was_resampled = true;
    warning("TVAC:ModelResampledForValidation", ...
        "The %s model sample time (%.9g s) differed from the recording " + ...
        "interval (%.9g s); validation converted it with d2d/ZOH.", ...
        label, model_sample_time, record_sample_time);
catch ME
    error("TVAC:ModelSampleTimeMismatch", ...
        "The %s model sample time is %.9g s, but the recording interval is " + ...
        "%.9g s. Automatic d2d conversion failed: %s", ...
        label, model_sample_time, record_sample_time, ME.message);
end
end

function saveComparisonPlot( ...
        path_value, record, predicted, metrics, show_plot)
visibility = "off";
if show_plot
    visibility = "on";
end
fig = figure("Visible", visibility, "Color", "w", ...
    "Position", [100, 100, 1100, 620]);
if ~show_plot
    cleanup = onCleanup(@() close(fig));
end
plot(record.t_sec / 60, record.y_ref, "LineWidth", 1.5);
hold on;
plot(record.t_sec / 60, predicted, "LineWidth", 1.5);
grid on;
xlabel("Time (min)");
ylabel("Reference temperature (deg C)");
title(sprintf("%s: measured vs predicted (RMSE %.3f deg C)", ...
    record.name, metrics.rmse_c), "Interpreter", "none");
legend("Measured", "Predicted", "Location", "best");
writeFigure(fig, path_value);
end

function saveErrorPlot(path_value, record, error_c, metrics)
fig = figure("Visible", "off", "Color", "w", ...
    "Position", [100, 100, 1100, 520]);
    cleanup = onCleanup(@() close(fig));
plot(record.t_sec / 60, error_c, "LineWidth", 1.4);
hold on;
yline(0, "k:");
grid on;
xlabel("Time (min)");
ylabel("Predicted - measured (deg C)");
title(sprintf("%s: error (max abs %.3f, endpoint %.3f deg C)", ...
    record.name, metrics.max_abs_error_c, metrics.endpoint_error_c), ...
    "Interpreter", "none");
writeFigure(fig, path_value);
end

function saveInputPlot(path_value, record)
fig = figure("Visible", "off", "Color", "w", ...
    "Position", [100, 100, 1100, 520]);
    cleanup = onCleanup(@() close(fig));
plot(record.t_sec / 60, 100 * record.u_heat, "LineWidth", 1.4);
hold on;
plot(record.t_sec / 60, 100 * record.u_cool, "LineWidth", 1.4);
grid on;
xlabel("Time (min)");
ylabel("Actuator duty (%)");
ylim([0, max(100, 105 * max([record.u_heat; record.u_cool]))]);
title(record.name + ": recorded validation inputs", "Interpreter", "none");
legend("Heater", "Cooling solenoid", "Location", "best");
writeFigure(fig, path_value);
end

function writeFigure(fig, path_value)
try
    exportgraphics(fig, path_value, "Resolution", 150);
catch
    saveas(fig, path_value);
end
end

function summary = makeSummary(records)
row_template = emptySummaryRow();
rows = repmat(row_template, numel(records), 1);
for k = 1:numel(records)
    record = records(k);
    row = row_template;
    row.recording_name = record.name;
    row.source_csv = record.source_csv;
    row.status = record.status;
    row.error_message = record.error_message;
    row.warning_count = numel(record.warnings);
    if record.status == "ok"
        row.row_count = numel(record.t_sec);
        row.duration_sec = record.t_sec(end);
        row.initial_temp_c = record.initial_temp_c;
        row.heater_min = min(record.u_heat);
        row.heater_max = max(record.u_heat);
        row.cooler_min = min(record.u_cool);
        row.cooler_max = max(record.u_cool);
        row.rmse_c = record.metrics.rmse_c;
        row.mean_error_c = record.metrics.mean_error_c;
        row.max_abs_error_c = record.metrics.max_abs_error_c;
        row.endpoint_error_c = record.metrics.endpoint_error_c;
        row.measured_end_c = record.metrics.measured_end_c;
        row.predicted_end_c = record.metrics.predicted_end_c;
        row.comparison_plot = record.plot_paths.comparison;
        row.error_plot = record.plot_paths.error;
        row.input_plot = record.plot_paths.inputs;
    end
    rows(k) = row;
end
summary = struct2table(rows);
end

function value = overallStatus(records)
statuses = string({records.status});
if all(statuses == "ok")
    value = "ok";
elseif any(statuses == "ok")
    value = "partial";
else
    value = "error";
end
end

function output = emptyRecordResult()
output = struct( ...
    "name", "", ...
    "source_csv", "", ...
    "status", "", ...
    "error_message", "", ...
    "warnings", strings(0, 1), ...
    "t_sec", [], ...
    "measured_ref_c", [], ...
    "predicted_ref_c", [], ...
    "heat_component_c", [], ...
    "cool_component_c", [], ...
    "error_c", [], ...
    "initial_temp_c", NaN, ...
    "u_heat", [], ...
    "u_cool", [], ...
    "metrics", struct(), ...
    "models_resampled", struct("heat", false, "cool", false), ...
    "plot_paths", struct("comparison", "", "error", "", "inputs", ""));
end

function row = emptySummaryRow()
row = struct( ...
    "recording_name", "", ...
    "source_csv", "", ...
    "status", "", ...
    "error_message", "", ...
    "warning_count", 0, ...
    "row_count", NaN, ...
    "duration_sec", NaN, ...
    "initial_temp_c", NaN, ...
    "heater_min", NaN, ...
    "heater_max", NaN, ...
    "cooler_min", NaN, ...
    "cooler_max", NaN, ...
    "rmse_c", NaN, ...
    "mean_error_c", NaN, ...
    "max_abs_error_c", NaN, ...
    "endpoint_error_c", NaN, ...
    "measured_end_c", NaN, ...
    "predicted_end_c", NaN, ...
    "comparison_plot", "", ...
    "error_plot", "", ...
    "input_plot", "");
end

function duplicates = findFitValidationDuplicates(tvac_data, validation)
fit_collections = {
    getCollection(tvac_data, ["heating_fit", "heat_fit", "heating_records"]), ...
    getCollection(tvac_data, ["cooling_fit", "cool_fit", "cooling_records"])
    };

fit_keys = strings(0, 1);
for collection_index = 1:numel(fit_collections)
    collection = fit_collections{collection_index};
    for k = 1:collectionLength(collection)
        fit_keys(end + 1, 1) = provenanceKey( ...
            collectionItem(collection, k), k); %#ok<AGROW>
    end
end

duplicates = strings(0, 1);
for k = 1:collectionLength(validation)
    item = collectionItem(validation, k);
    key = provenanceKey(item, k);
    if strlength(key) > 0 && any(strcmpi(fit_keys, key))
        duplicates(end + 1, 1) = fallbackRecordName(item, k); %#ok<AGROW>
    end
end
duplicates = unique(duplicates, "stable");
end

function key = provenanceKey(record, index)
source = fallbackSourcePath(record);
if strlength(source) > 0
    [~, stem, extension] = fileparts(char(source));
    key = lower(string(stem) + string(extension));
else
    key = lower(fallbackRecordName(record, index));
end
end

function name = fallbackRecordName(record, index)
if isstruct(record) && isscalar(record)
    name = string(readField(record, ...
        ["name", "recording_name", "run_name"], "validation_" + index));
else
    name = "validation_" + index;
end
end

function path_value = fallbackSourcePath(record)
if isstruct(record) && isscalar(record)
    path_value = string(readField(record, ...
        ["source_csv", "source_path", "csv_path"], ""));
else
    path_value = "";
end
end

function collection = getCollection(parent, candidates)
collection = struct([]);
if ~isstruct(parent) || ~isscalar(parent)
    return;
end
names = string(fieldnames(parent));
for k = 1:numel(candidates)
    match = find(strcmpi(names, candidates(k)), 1, "first");
    if ~isempty(match)
        collection = parent.(names(match));
        return;
    end
end
end

function count = collectionLength(collection)
if isempty(collection)
    count = 0;
elseif iscell(collection)
    count = numel(collection);
elseif isstruct(collection)
    count = numel(collection);
else
    error("TVAC:InvalidDataArtifact", ...
        "A recording collection must be a structure array or cell array.");
end
end

function item = collectionItem(collection, index)
if iscell(collection)
    item = collection{index};
else
    item = collection(index);
end
end

function path_value = uniqueResultDirectory(parent)
stamp = string(tvac.timestampLabel());
base = "validation_" + stamp;
path_value = fullfile(parent, base);
counter = 2;
while isfolder(path_value)
    path_value = fullfile(parent, base + "_" + counter);
    counter = counter + 1;
end
end
