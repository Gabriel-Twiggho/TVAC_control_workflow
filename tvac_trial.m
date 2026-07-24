function trial_result = tvac_trial(options)
%TVAC_TRIAL Run and plot an offline trial with the latest tuned controller.
%
% Interactive:
%   result = tvac_trial
%
% Repeatable/non-interactive:
%   result = tvac_trial(struct( ...
%       "initial_temp_c", 25, ...
%       "setpoint_c", 85, ...
%       "total_hours", 6, ...
%       "allow_nonpassing", true));
%
% This function never connects to or commands chamber hardware.

arguments
    options (1, 1) struct = struct()
end

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);
interactive = isempty(fieldnames(options));

if isfield(options, "controller_artifact")
    controller_artifact = options.controller_artifact;
else
    controller_artifact = tvac.loadCurrentController(cfg);
end
if isfield(options, "plant_models")
    plant_models = options.plant_models;
else
    plant_models = tvac.loadCurrentModels(cfg);
end
params = selectControllerParams(controller_artifact);

if interactive
    initial_temp_c = input("Initial reference temperature (C): ");
    setpoint_c = input("Setpoint (C): ");
    total_hours = input("Total offline trial duration (hours): ");
    quiet = false;
    save_outputs = true;
    show_plot = true;
    allow_nonpassing = false;
else
    initial_temp_c = requiredOption(options, "initial_temp_c");
    setpoint_c = requiredOption(options, "setpoint_c");
    total_hours = getAliasedOption(options, ...
        ["total_hours", "duration_hours"], []);
    if isempty(total_hours)
        error("TVAC:MissingTrialOption", ...
            "Provide total_hours (or duration_hours).");
    end
    quiet = logical(getAliasedOption(options, "quiet", false));
    save_outputs = logical(getAliasedOption(options, "save_outputs", true));
    show_plot = logical(getAliasedOption(options, "show_plot", ~quiet));
    allow_nonpassing = logical(getAliasedOption( ...
        options, "allow_nonpassing", false));
end

validateattributes(initial_temp_c, {'numeric'}, ...
    {'scalar', 'real', 'finite'}, mfilename, "initial_temp_c");
validateattributes(setpoint_c, {'numeric'}, ...
    {'scalar', 'real', 'finite'}, mfilename, "setpoint_c");
validateattributes(total_hours, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, "total_hours");
temperature_bounds = cfg.firmware_bounds.temperature_c;
if initial_temp_c < temperature_bounds(1) ...
        || initial_temp_c > temperature_bounds(2) ...
        || setpoint_c < temperature_bounds(1) ...
        || setpoint_c > temperature_bounds(2)
    error("TVAC:TemperatureOutsideFirmwareRange", ...
        "Initial temperature and setpoint must be within the firmware " + ...
        "range [%.3g, %.3g] C.", ...
        temperature_bounds(1), temperature_bounds(2));
end

requirements_pass = isfield(controller_artifact, "requirements_pass") ...
    && logical(controller_artifact.requirements_pass);
if ~requirements_pass
    warning("TVAC:NonpassingController", ...
        "The latest controller did not pass every tuning requirement. " + ...
        "It is the closest model-based candidate, not an approved controller.");
    if interactive
        response = lower(strtrim(input( ...
            "Continue with the offline trial? [y/N]: ", "s")));
        allow_nonpassing = any(response == ["y", "yes"]);
    end
    if ~allow_nonpassing
        error("TVAC:NonpassingControllerRejected", ...
            "Offline trial cancelled. Pass allow_nonpassing=true only " + ...
            "when you intentionally want to inspect this candidate.");
    end
end

if ~quiet
    fprintf("\nTVAC OFFLINE SIMULATION ONLY\n");
    fprintf("----------------------------\n");
    fprintf("No chamber, HMI, serial port, heater, or solenoid is being controlled.\n");
    fprintf("Initial / setpoint: %.3f C -> %.3f C\n", ...
        initial_temp_c, setpoint_c);
    fprintf("Duration: %.3f hours\n\n", total_hours);
end

simulation = tvac.simulateTrial(plant_models, params, struct( ...
    "initial_temp_c", initial_temp_c, ...
    "setpoint_c", setpoint_c, ...
    "duration_hours", total_hours));
criteria = selectCriteria(controller_artifact, cfg, params);
metrics = tvac.scoreTrial(simulation, criteria, "all");

output_dir = "";
csv_path = "";
summary_path = "";
plot_path = "";
mat_path = "";
if save_outputs
    timestamp = string(tvac.timestampLabel());
    output_dir = createUniqueRunDir( ...
        cfg.dirs.trial_results, "trial_" + timestamp);
    csv_path = fullfile(output_dir, "trial_results.csv");
    summary_path = fullfile(output_dir, "trial_summary.txt");
    plot_path = fullfile(output_dir, "trial_plot.png");
    mat_path = fullfile(output_dir, "trial_result.mat");
    writetable(simulation.data, csv_path);
    writeTrialSummary(summary_path, simulation, metrics, ...
        criteria, requirements_pass);
end

fig = createTrialPlot(simulation.data, setpoint_c, ...
    criteria.temperature_tolerance_c, show_plot);
if save_outputs
    exportgraphics(fig, plot_path, "Resolution", 150);
end
if ~show_plot
    close(fig);
end

trial_result = struct();
trial_result.offline_simulation = true;
trial_result.output_dir = tvac.projectRelativePath(output_dir);
trial_result.results_csv = tvac.projectRelativePath(csv_path);
trial_result.summary_txt = tvac.projectRelativePath(summary_path);
trial_result.plot_png = tvac.projectRelativePath(plot_path);
trial_result.result_mat = tvac.projectRelativePath(mat_path);
trial_result.metrics = metrics;
trial_result.parameters = params;
trial_result.controller_requirements_pass = requirements_pass;
trial_result.data = simulation.data;
trial_result.simulation = rmfield(simulation, "data");
if save_outputs
    save(mat_path, "trial_result", "-v7.3");
end

if ~quiet
    printTrialSummary(simulation, metrics, criteria, ...
        requirements_pass, output_dir);
end
end


function params = selectControllerParams(artifact)
if isfield(artifact, "controller_params")
    params = artifact.controller_params;
elseif isfield(artifact, "params")
    params = artifact.params;
else
    error("TVAC:InvalidControllerArtifact", ...
        "Controller artifact has no controller_params field.");
end
end


function criteria = selectCriteria(artifact, cfg, params)
if isfield(artifact, "criteria")
    criteria = artifact.criteria;
else
    criteria = struct( ...
        "target_rate_cpm", params.ramp_rate_cpm, ...
        "rate_tolerance_cpm", cfg.tuning_defaults.rate_tolerance_cpm, ...
        "temperature_tolerance_c", ...
            cfg.tuning_defaults.temperature_tolerance_c, ...
        "hold_hours", cfg.tuning_defaults.hold_hours);
end
end


function value = requiredOption(options, name)
if ~isfield(options, name)
    error("TVAC:MissingTrialOption", "Trial option '%s' is required.", name);
end
value = options.(name);
end


function value = getAliasedOption(options, aliases, default_value)
value = default_value;
for alias = string(aliases)
    if isfield(options, alias)
        value = options.(alias);
        return;
    end
end
end


function output_dir = createUniqueRunDir(parent_dir, base_name)
output_dir = fullfile(parent_dir, base_name);
suffix = 2;
while isfolder(output_dir)
    output_dir = fullfile(parent_dir, base_name + "_" + suffix);
    suffix = suffix + 1;
end
mkdir(output_dir);
end


function fig = createTrialPlot(T, setpoint_c, tolerance_c, show_plot)
visibility = "off";
if show_plot
    visibility = "on";
end
fig = figure( ...
    "Visible", visibility, ...
    "Color", "w", ...
    "Name", "TVAC offline controller trial", ...
    "Position", [100, 100, 1200, 850]);
layout = tiledlayout(fig, 3, 1, ...
    "TileSpacing", "compact", "Padding", "compact");

nexttile(layout);
plot(T.t_min, T.object_temp_c, "LineWidth", 1.5, ...
    "DisplayName", "Predicted reference temperature");
hold on;
plot(T.t_min, T.ramp_target_c, "--", "LineWidth", 1.2, ...
    "DisplayName", "Ramp target");
yline(setpoint_c, "-", "LineWidth", 1.1, "DisplayName", "Setpoint");
yline(setpoint_c + tolerance_c, ":", ...
    "DisplayName", sprintf("+/- %.3g C tolerance", tolerance_c));
yline(setpoint_c - tolerance_c, ":", "HandleVisibility", "off");
hold off;
grid on;
ylabel("Temperature (C)");
legend("Location", "best");
title("Model-predicted temperature");

nexttile(layout);
plot(T.t_min, T.ref_rate_cpm, "LineWidth", 1.2);
hold on;
yline(0, ":");
hold off;
grid on;
ylabel("Rate (C/min)");
title("60-second reference-temperature rate estimate");

nexttile(layout);
stairs(T.t_min, T.heater_duty_pct, "LineWidth", 1.2, ...
    "DisplayName", "Heater");
hold on;
stairs(T.t_min, T.solenoid_duty_pct, "LineWidth", 1.2, ...
    "DisplayName", "Cooling solenoid");
hold off;
grid on;
xlabel("Time (min)");
ylabel("Duty (%)");
legend("Location", "best");
title("Mutually exclusive controller outputs");
title(layout, "TVAC offline simulation - no hardware connection");
end


function writeTrialSummary(path, simulation, metrics, criteria, tuned_pass)
file_id = fopen(path, "w");
if file_id < 0
    error("TVAC:FileWriteFailed", "Could not create file: %s", path);
end
cleanup = onCleanup(@() fclose(file_id));
fprintf(file_id, "TVAC OFFLINE SIMULATION ONLY\n");
fprintf(file_id, "============================\n");
fprintf(file_id, "No hardware was connected or controlled.\n\n");
fprintf(file_id, "Direction: %s\n", simulation.direction);
fprintf(file_id, "Initial temperature: %.6f C\n", ...
    simulation.initial_temp_c);
fprintf(file_id, "Setpoint: %.6f C\n", simulation.setpoint_c);
fprintf(file_id, "Duration: %.6f hours\n", simulation.duration_hours);
fprintf(file_id, "Tuned artifact requirements pass: %s\n\n", ...
    yesNo(tuned_pass));
fprintf(file_id, "Requirement settings\n");
fprintf(file_id, "  Target rate: %.6f C/min\n", criteria.target_rate_cpm);
fprintf(file_id, "  Rate tolerance: %.6f C/min\n", ...
    criteria.rate_tolerance_cpm);
fprintf(file_id, "  Temperature tolerance: %.6f C\n\n", ...
    criteria.temperature_tolerance_c);
fprintf(file_id, "Trial metrics\n");
writeMetric(file_id, "Overall normalized score", metrics.score, "");
fprintf(file_id, "  Trial requirements pass: %s\n", ...
    yesNo(metrics.requirements_pass));
writeMetric(file_id, "Ramp normalized score", metrics.ramp_score, "");
writeMetric(file_id, "Ramp rate MAE", metrics.ramp_rate_mae_cpm, "C/min");
writeMetric(file_id, "Ramp tracking RMSE", ...
    metrics.ramp_tracking_rmse_c, "C");
writeMetric(file_id, "Arrival error", metrics.arrival_error_c, "C");
writeMetric(file_id, "Hold normalized score", metrics.hold_score, "");
writeMetric(file_id, "Hold maximum absolute error", ...
    metrics.hold_max_abs_error_c, "C");
writeMetric(file_id, "Hold RMS error", metrics.hold_rms_error_c, "C");
writeMetric(file_id, "Overshoot", metrics.overshoot_c, "C");
writeMetric(file_id, "End temperature", metrics.end_temp_c, "C");
writeMetric(file_id, "End error", metrics.end_error_c, "C");
end


function writeMetric(file_id, label, value, unit)
if isnan(value)
    fprintf(file_id, "  %s: unavailable\n", label);
elseif isinf(value)
    fprintf(file_id, "  %s: Inf %s\n", label, unit);
else
    fprintf(file_id, "  %s: %.9g %s\n", label, value, unit);
end
end


function printTrialSummary(simulation, metrics, criteria, tuned_pass, output_dir)
fprintf("Offline trial complete\n");
fprintf("Direction: %s\n", simulation.direction);
fprintf("Tuned artifact passed requirements: %s\n", yesNo(tuned_pass));
fprintf("Trial normalized score: %.4f (pass boundary = 1)\n", metrics.score);
fprintf("Trial requirements pass: %s\n", yesNo(metrics.requirements_pass));
fprintf("Ramp rate MAE: %.4f C/min (limit %.4f)\n", ...
    metrics.ramp_rate_mae_cpm, criteria.rate_tolerance_cpm);
fprintf("Ramp tracking RMSE: %.4f C\n", metrics.ramp_tracking_rmse_c);
fprintf("Arrival error: %.4f C\n", metrics.arrival_error_c);
fprintf("Hold maximum absolute error: %.4f C (limit %.4f)\n", ...
    metrics.hold_max_abs_error_c, criteria.temperature_tolerance_c);
fprintf("End temperature / error: %.4f C / %.4f C\n", ...
    metrics.end_temp_c, metrics.end_error_c);
if strlength(string(output_dir)) > 0
    fprintf("Outputs: %s\n\n", output_dir);
else
    fprintf("Outputs were not saved.\n\n");
end
end


function value = yesNo(condition)
if condition
    value = "yes";
else
    value = "no";
end
end
