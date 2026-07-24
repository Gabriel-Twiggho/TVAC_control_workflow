function controller_artifact = tvac_tune(candidate_count, options)
%TVAC_TUNE Tune the paired heating/cooling controller offline.
%
% Interactive:
%   controller = tvac_tune(1000)
%
% Repeatable/non-interactive:
%   options = struct( ...
%       "scenarios_c", [25 85; 100 25], ...
%       "target_rate_cpm", 1.5, ...
%       "rate_tolerance_cpm", 0.5, ...
%       "temperature_tolerance_c", 1.0, ...
%       "hold_hours", 5, ...
%       "screening_sample_time_sec", 10, ...
%       "refine_candidate_count", 10);
%   controller = tvac_tune(1000, options)
%
% candidate_count is applied independently to every active stage:
% heat ramp, heat hold, cool ramp, and cool hold.
% Every candidate is screened deterministically at 10-second resolution by
% default. The best 10 per stage are then re-evaluated at the exact
% firmware-aligned 1-second resolution before selection. Final evaluation
% is always at 1 second. No Parallel Computing Toolbox is required.

arguments
    candidate_count (1, 1) double {mustBeInteger, mustBePositive} = 1000
    options (1, 1) struct = struct()
end

if candidate_count < 3
    error("TVAC:CandidateCountTooSmall", ...
        "candidate_count must be at least 3 to include defaults and bounds.");
end

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);
interactive = isempty(fieldnames(options));
settings = resolveSettings(options, cfg, interactive, candidate_count);
validateSettings(settings, cfg);

if isfield(options, "plant_models")
    plant_models = options.plant_models;
else
    plant_models = tvac.loadCurrentModels(cfg);
end
params = cfg.controller_defaults;
params.ramp_rate_cpm = settings.target_rate_cpm;
exact_sample_time_sec = params.sample_time_sec;
if settings.screening_sample_time_sec == exact_sample_time_sec
    full_resolution_candidate_count = candidate_count;
else
    full_resolution_candidate_count = min( ...
        settings.refine_candidate_count, candidate_count);
end
prepared_models = tvac.simulatePrepareModels( ...
    plant_models, params.sample_time_sec);
if settings.screening_sample_time_sec == exact_sample_time_sec
    screening_models = prepared_models;
else
    screening_models = tvac.simulatePrepareModels( ...
        plant_models, settings.screening_sample_time_sec);
end
criteria = struct( ...
    "target_rate_cpm", settings.target_rate_cpm, ...
    "rate_tolerance_cpm", settings.rate_tolerance_cpm, ...
    "temperature_tolerance_c", settings.temperature_tolerance_c, ...
    "hold_hours", settings.hold_hours);

quiet = settings.quiet;
save_outputs = settings.save_outputs;
timestamp = string(tvac.timestampLabel());
run_dir = "";
if save_outputs
    run_dir = createUniqueRunDir(cfg.dirs.tuning_results, ...
        "tuning_" + timestamp);
    [~, run_name] = fileparts(run_dir);
    timestamp = erase(string(run_name), "tuning_");
end

if ~quiet
    fprintf("\nTVAC offline controller tuning\n");
    fprintf("------------------------------\n");
    fprintf("This command does not communicate with chamber hardware.\n");
    fprintf("Candidates per active stage: %d\n", candidate_count);
    fprintf("Screening resolution: %.3f s\n", ...
        settings.screening_sample_time_sec);
    fprintf("Full-resolution finalists per stage: %d\n", ...
        full_resolution_candidate_count);
    fprintf("Final evaluation resolution: %.3f s\n", ...
        exact_sample_time_sec);
    fprintf("Scenarios: %d\n", size(settings.scenarios_c, 1));
    fprintf("Target / tolerance: %.3f +/- %.3f C/min\n", ...
        criteria.target_rate_cpm, criteria.rate_tolerance_cpm);
    fprintf("Temperature tolerance: +/- %.3f C\n", ...
        criteria.temperature_tolerance_c);
    fprintf("Hold evaluation: %.3f hours\n\n", criteria.hold_hours);
end

stage_names = ["heat_ramp", "heat_hold", "cool_ramp", "cool_hold"];
stage_results = struct();
stage_seed = cfg.random_seed;
for stage_index = 1:numel(stage_names)
    stage_name = stage_names(stage_index);
    definition = tvac.tuneStageDefinition(stage_name);
    deltas = settings.scenarios_c(:, 2) - settings.scenarios_c(:, 1);
    if definition.direction == "heating"
        applicable = deltas > params.direction_threshold_c;
    else
        applicable = deltas < -params.direction_threshold_c;
    end

    if ~any(applicable)
        skipped = struct( ...
            "stage", stage_name, ...
            "status", "skipped_no_applicable_scenarios", ...
            "direction", definition.direction, ...
            "phase", definition.phase, ...
            "parameter_names", definition.parameter_names);
        stage_results.(stage_name) = skipped;
        if ~quiet
            fprintf("%s: skipped (no %s scenario)\n", ...
                stage_name, definition.direction);
        end
        continue;
    end

    if ~quiet
        fprintf("%s: screening %d candidates at %.3f s\n", ...
            stage_name, candidate_count, ...
            settings.screening_sample_time_sec);
    end
    candidates = tvac.sampleCandidates( ...
        stage_name, candidate_count, params, cfg.tuning_ranges, ...
        stage_seed + stage_index);

    screening_params = params;
    screening_params.sample_time_sec = settings.screening_sample_time_sec;
    screening_result = tvac.tuneStage( ...
        stage_name, screening_models, screening_params, ...
        settings.scenarios_c, criteria, candidates, struct( ...
            "quiet", quiet, ...
            "progress_label", stage_name + " screen"));

    if settings.screening_sample_time_sec == exact_sample_time_sec
        stage_result = screening_result;
        refined_count = candidate_count;
    else
        refined_count = min(settings.refine_candidate_count, candidate_count);
        finalist_ids = selectRefinedCandidateIds( ...
            screening_result, candidates, refined_count);
        [found, candidate_rows] = ismember( ...
            finalist_ids, candidates.candidate_id);
        if ~all(found)
            error("TVAC:CandidateMappingFailed", ...
                "Could not map screened finalists back to candidate rows.");
        end
        refined_candidates = candidates(candidate_rows, :);
        if ~quiet
            fprintf("%s: refining the best %d candidates at %.3f s\n", ...
                stage_name, refined_count, exact_sample_time_sec);
        end
        stage_result = tvac.tuneStage( ...
            stage_name, prepared_models, params, settings.scenarios_c, ...
            criteria, refined_candidates, struct( ...
                "quiet", quiet, ...
                "progress_label", stage_name + " refine"));
    end

    stage_result.screening_sample_time_sec = ...
        settings.screening_sample_time_sec;
    stage_result.exact_sample_time_sec = exact_sample_time_sec;
    stage_result.screening_candidate_count = candidate_count;
    stage_result.refined_candidate_count = refined_count;
    stage_result.screening_candidate_results = ...
        screening_result.candidate_results;
    stage_result.screening_scenario_results = ...
        screening_result.scenario_results;
    params = stage_result.best_params;
    stage_results.(stage_name) = stage_result;

    if save_outputs
        writetable(stage_result.screening_candidate_results, ...
            fullfile(run_dir, stage_name + "_screening_candidates.csv"));
        writetable(stage_result.screening_scenario_results, ...
            fullfile(run_dir, stage_name + "_screening_scenarios.csv"));
        writetable(stage_result.candidate_results, fullfile(run_dir, ...
            stage_name + "_refined_candidates.csv"));
        writetable(stage_result.scenario_results, fullfile(run_dir, ...
            stage_name + "_refined_scenarios.csv"));
    end
    if ~quiet
        fprintf("  selected full-resolution candidate %d: " + ...
            "worst %.4f, mean %.4f, pass %s\n\n", ...
            stage_result.best_candidate_id, ...
            stage_result.best_worst_score, ...
            stage_result.best_mean_score, ...
            yesNo(stage_result.best_requirements_pass));
    end
end

[final_scenarios, final_worst_score, final_mean_score, ...
    requirements_pass] = evaluateFinal( ...
        prepared_models, params, settings.scenarios_c, criteria, quiet);

controller_artifact = struct();
controller_artifact.schema_version = cfg.schema_version;
controller_artifact.created_at = char(datetime( ...
    "now", "Format", "yyyy-MM-dd HH:mm:ss"));
controller_artifact.controller_params = params;
controller_artifact.requirements_pass = requirements_pass;
controller_artifact.candidate_count_per_active_stage = candidate_count;
controller_artifact.screening_sample_time_sec = ...
    settings.screening_sample_time_sec;
controller_artifact.refine_candidate_count_per_active_stage = ...
    full_resolution_candidate_count;
controller_artifact.final_evaluation_sample_time_sec = ...
    exact_sample_time_sec;
controller_artifact.criteria = criteria;
controller_artifact.scenarios_c = settings.scenarios_c;
controller_artifact.final_worst_score = final_worst_score;
controller_artifact.final_mean_score = final_mean_score;
if strlength(string(run_dir)) > 0
    [~, relative_run_name] = fileparts(run_dir);
    controller_artifact.results_dir = ...
        "results/tuning/" + string(relative_run_name);
else
    controller_artifact.results_dir = "";
end
controller_artifact.model_artifact = ...
    "artifacts/models/current_models.mat";
controller_artifact.notes = [ ...
    "Offline model-based result; parameters are not applied to hardware.", ...
    "Feedforward tables were fixed, not searched.", ...
    "Stored-gap correction and startup assist are fixed at zero."];

tuning_result = struct();
tuning_result.schema_version = cfg.schema_version;
tuning_result.created_at = controller_artifact.created_at;
tuning_result.settings = settings;
tuning_result.criteria = criteria;
tuning_result.stage_results = stage_results;
tuning_result.final_scenarios = final_scenarios;
tuning_result.controller_artifact = controller_artifact;

artifact_paths = struct();
if save_outputs
    writetable(final_scenarios, fullfile(run_dir, "final_scenarios.csv"));
    save(fullfile(run_dir, "tuning_result.mat"), ...
        "tuning_result", "-v7.3");
    writeTuningSummary(fullfile(run_dir, "tuning_summary.txt"), ...
        controller_artifact, stage_results);
    artifact_paths = tvac.writeControllerArtifacts( ...
        controller_artifact, cfg, timestamp);
end

if ~quiet
    fprintf("TVAC tuning complete\n");
    fprintf("Worst / mean final score: %.4f / %.4f\n", ...
        final_worst_score, final_mean_score);
    fprintf("All requirements pass: %s\n", yesNo(requirements_pass));
    if ~requirements_pass
        fprintf("The closest candidate was still saved with " + ...
            "requirements_pass=false.\n");
    end
    if save_outputs
        fprintf("Tuning results: %s\n", run_dir);
        fprintf("Current controller: %s\n", artifact_paths.current_mat);
        fprintf("HMI JSON: %s\n\n", artifact_paths.current_json);
    else
        fprintf("Outputs were not saved (test option save_outputs=false).\n\n");
    end
end
end


function settings = resolveSettings( ...
        options, cfg, interactive, candidate_count)
defaults = cfg.tuning_defaults;
settings = struct();
settings.exact_sample_time_sec = ...
    cfg.controller_defaults.sample_time_sec;
if interactive
    scenarios = input( ...
        "Scenarios [initial setpoint; ...] in C " + ...
        "(default [25 85; 100 25]): ");
    if isempty(scenarios)
        scenarios = [25, 85; 100, 25];
    end
    settings.scenarios_c = scenarios;
    settings.target_rate_cpm = promptDefault( ...
        "Target ramp rate (C/min)", defaults.target_rate_cpm);
    settings.rate_tolerance_cpm = promptDefault( ...
        "Allowed rate error (+/- C/min)", defaults.rate_tolerance_cpm);
    settings.temperature_tolerance_c = promptDefault( ...
        "Allowed temperature error (+/- C)", ...
        defaults.temperature_tolerance_c);
    settings.hold_hours = promptDefault( ...
        "Hold evaluation duration (hours)", defaults.hold_hours);
    settings.screening_sample_time_sec = 10;
    settings.refine_candidate_count = min(10, candidate_count);
    settings.quiet = false;
    settings.save_outputs = true;
    return;
end

settings.scenarios_c = getOption(options, ...
    ["scenarios_c", "scenarios"], [25, 85; 100, 25]);
settings.target_rate_cpm = getOption(options, ...
    "target_rate_cpm", defaults.target_rate_cpm);
settings.rate_tolerance_cpm = getOption(options, ...
    "rate_tolerance_cpm", defaults.rate_tolerance_cpm);
settings.temperature_tolerance_c = getOption(options, ...
    "temperature_tolerance_c", defaults.temperature_tolerance_c);
settings.hold_hours = getOption(options, "hold_hours", defaults.hold_hours);
settings.screening_sample_time_sec = getOption(options, ...
    "screening_sample_time_sec", 10);
settings.refine_candidate_count = getOption(options, ...
    ["refine_candidate_count", "full_resolution_candidate_count"], ...
    min(10, candidate_count));
settings.quiet = logical(getOption(options, "quiet", false));
settings.save_outputs = logical(getOption(options, "save_outputs", true));
end


function value = getOption(options, aliases, default_value)
value = default_value;
for alias = string(aliases)
    if isfield(options, alias)
        value = options.(alias);
        return;
    end
end
end


function value = promptDefault(label, default_value)
value = input(sprintf("%s (default %.6g): ", label, default_value));
if isempty(value)
    value = default_value;
end
end


function validateSettings(settings, cfg)
validateattributes(settings.scenarios_c, {'numeric'}, ...
    {'2d', 'real', 'finite', 'nonempty', 'ncols', 2}, ...
    mfilename, "scenarios_c");
names = [ ...
    "target_rate_cpm", "rate_tolerance_cpm", ...
    "temperature_tolerance_c", "hold_hours", ...
    "screening_sample_time_sec"];
for name = names
    validateattributes(settings.(name), {'numeric'}, ...
        {'scalar', 'real', 'finite', 'positive'}, mfilename, name);
end
rate_bounds = cfg.firmware_bounds.ramp_rate_cpm;
if settings.target_rate_cpm < rate_bounds(1) ...
        || settings.target_rate_cpm > rate_bounds(2)
    error("TVAC:RampRateOutsideFirmwareRange", ...
        "target_rate_cpm must be within the firmware range [%.3g, %.3g].", ...
        rate_bounds(1), rate_bounds(2));
end
temperature_bounds = cfg.firmware_bounds.temperature_c;
if any(settings.scenarios_c(:) < temperature_bounds(1) ...
        | settings.scenarios_c(:) > temperature_bounds(2))
    error("TVAC:TemperatureOutsideFirmwareRange", ...
        "Scenario initial temperatures and setpoints must be within the " + ...
        "firmware range [%.3g, %.3g] C.", ...
        temperature_bounds(1), temperature_bounds(2));
end
validateattributes(settings.refine_candidate_count, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'integer', '>=', 3}, ...
    mfilename, "refine_candidate_count");
if settings.refine_candidate_count < 3
    error("TVAC:RefineCountTooSmall", ...
        "refine_candidate_count must be at least 3 so the default, " + ...
        "lower-bound, and upper-bound candidates receive exact evaluation.");
end
if settings.screening_sample_time_sec < settings.exact_sample_time_sec
    error("TVAC:InvalidScreeningSampleTime", ...
        "screening_sample_time_sec cannot be below the exact sample time.");
end
if settings.screening_sample_time_sec > 60
    error("TVAC:InvalidScreeningSampleTime", ...
        "screening_sample_time_sec cannot exceed the 60-second rate window.");
end
sample_ratio = settings.screening_sample_time_sec ...
    / settings.exact_sample_time_sec;
if abs(sample_ratio - round(sample_ratio)) > 1e-9
    error("TVAC:InvalidScreeningSampleTime", ...
        "screening_sample_time_sec must be an integer multiple of " + ...
        "the exact controller sample time.");
end
if ~isscalar(settings.quiet) || ~isscalar(settings.save_outputs)
    error("TVAC:InvalidTuningOption", ...
        "quiet and save_outputs must be scalar logical values.");
end
end


function [scenario_table, worst_score, mean_score, all_pass] = ...
        evaluateFinal(models, params, scenarios_c, criteria, quiet)
scenario_count = size(scenarios_c, 1);
scenario_id = (1:scenario_count)';
initial_temp_c = scenarios_c(:, 1);
setpoint_c = scenarios_c(:, 2);
direction = strings(scenario_count, 1);
score = inf(scenario_count, 1);
requirements_pass = false(scenario_count, 1);
ramp_score = inf(scenario_count, 1);
hold_score = inf(scenario_count, 1);
ramp_rate_mae_cpm = nan(scenario_count, 1);
ramp_tracking_rmse_c = nan(scenario_count, 1);
arrival_error_c = nan(scenario_count, 1);
hold_max_abs_error_c = nan(scenario_count, 1);
hold_rms_error_c = nan(scenario_count, 1);
overshoot_c = nan(scenario_count, 1);
end_error_c = nan(scenario_count, 1);

if ~quiet
    fprintf("Final full-controller evaluation\n");
end
final_timer = tic;
for s = 1:scenario_count
    nominal_ramp_min = abs(setpoint_c(s) - initial_temp_c(s)) ...
        / criteria.target_rate_cpm;
    duration_hours = max( ...
        (nominal_ramp_min + criteria.hold_hours * 60) / 60, ...
        params.sample_time_sec / 3600);
    simulation = tvac.simulateTrial(models, params, struct( ...
        "initial_temp_c", initial_temp_c(s), ...
        "setpoint_c", setpoint_c(s), ...
        "duration_hours", duration_hours));
    metrics = tvac.scoreTrial(simulation, criteria, "all");
    direction(s) = metrics.direction;
    score(s) = metrics.score;
    requirements_pass(s) = metrics.requirements_pass;
    ramp_score(s) = metrics.ramp_score;
    hold_score(s) = metrics.hold_score;
    ramp_rate_mae_cpm(s) = metrics.ramp_rate_mae_cpm;
    ramp_tracking_rmse_c(s) = metrics.ramp_tracking_rmse_c;
    arrival_error_c(s) = metrics.arrival_error_c;
    hold_max_abs_error_c(s) = metrics.hold_max_abs_error_c;
    hold_rms_error_c(s) = metrics.hold_rms_error_c;
    overshoot_c(s) = metrics.overshoot_c;
    end_error_c(s) = metrics.end_error_c;
    if ~quiet
        elapsed_sec = toc(final_timer);
        eta_sec = elapsed_sec * (scenario_count - s) / s;
        fprintf("  final scenarios: %d/%d, elapsed %s, ETA %s\n", ...
            s, scenario_count, formatSeconds(elapsed_sec), ...
            formatSeconds(eta_sec));
    end
end
finite_scores = score;
finite_scores(~isfinite(finite_scores)) = realmax("double");
worst_score = max(finite_scores);
mean_score = mean(finite_scores);
all_pass = all(requirements_pass);

scenario_table = table( ...
    scenario_id, initial_temp_c, setpoint_c, direction, ...
    score, requirements_pass, ramp_score, hold_score, ...
    ramp_rate_mae_cpm, ramp_tracking_rmse_c, arrival_error_c, ...
    hold_max_abs_error_c, hold_rms_error_c, overshoot_c, end_error_c);
end


function run_dir = createUniqueRunDir(parent_dir, base_name)
run_dir = fullfile(parent_dir, base_name);
suffix = 2;
while isfolder(run_dir)
    run_dir = fullfile(parent_dir, base_name + "_" + suffix);
    suffix = suffix + 1;
end
mkdir(run_dir);
end


function finalist_ids = selectRefinedCandidateIds( ...
        screening_result, candidates, refined_count)
% Always retain the default and two range-boundary candidates at 1 second.
mandatory_ids = candidates.candidate_id(1:min(3, height(candidates)));
ranked_ids = screening_result.candidate_results.candidate_id;
finalist_ids = mandatory_ids;
for candidate_id = ranked_ids'
    if numel(finalist_ids) >= refined_count
        break;
    end
    if ~ismember(candidate_id, finalist_ids)
        finalist_ids(end + 1, 1) = candidate_id; %#ok<AGROW>
    end
end
end


function writeTuningSummary(path, artifact, stage_results)
file_id = fopen(path, "w");
if file_id < 0
    error("TVAC:FileWriteFailed", "Could not create file: %s", path);
end
cleanup = onCleanup(@() fclose(file_id));
fprintf(file_id, "TVAC offline controller tuning\n");
fprintf(file_id, "==============================\n\n");
fprintf(file_id, "Created: %s\n", artifact.created_at);
fprintf(file_id, "Candidates per active stage: %d\n", ...
    artifact.candidate_count_per_active_stage);
fprintf(file_id, "Screening sample time: %.6f s\n", ...
    artifact.screening_sample_time_sec);
fprintf(file_id, "Full-resolution finalists per active stage: %d\n", ...
    artifact.refine_candidate_count_per_active_stage);
fprintf(file_id, "Final evaluation sample time: %.6f s\n", ...
    artifact.final_evaluation_sample_time_sec);
fprintf(file_id, "Target rate: %.6f C/min\n", ...
    artifact.criteria.target_rate_cpm);
fprintf(file_id, "Rate tolerance: %.6f C/min\n", ...
    artifact.criteria.rate_tolerance_cpm);
fprintf(file_id, "Temperature tolerance: %.6f C\n", ...
    artifact.criteria.temperature_tolerance_c);
fprintf(file_id, "Hold duration: %.6f hours\n\n", ...
    artifact.criteria.hold_hours);
fprintf(file_id, "Final worst score: %.9g\n", artifact.final_worst_score);
fprintf(file_id, "Final mean score: %.9g\n", artifact.final_mean_score);
fprintf(file_id, "Requirements pass: %s\n\n", ...
    yesNo(artifact.requirements_pass));
fprintf(file_id, "Stages\n");
for stage_name = ["heat_ramp", "heat_hold", "cool_ramp", "cool_hold"]
    stage = stage_results.(stage_name);
    if stage.status == "completed"
        fprintf(file_id, ...
            "  %s: candidate %d, worst %.9g, mean %.9g, pass %s; " + ...
            "%d screened at %.3g s, %d refined at %.3g s\n", ...
            stage_name, stage.best_candidate_id, ...
            stage.best_worst_score, stage.best_mean_score, ...
            yesNo(stage.best_requirements_pass), ...
            stage.screening_candidate_count, ...
            stage.screening_sample_time_sec, ...
            stage.refined_candidate_count, stage.exact_sample_time_sec);
    else
        fprintf(file_id, "  %s: %s\n", stage_name, stage.status);
    end
end
fprintf(file_id, "\nFixed assumptions\n");
fprintf(file_id, "  Feedforward tables were not searched.\n");
fprintf(file_id, "  Stored-gap prediction/correction are zero.\n");
fprintf(file_id, "  Startup assist is zero.\n");
fprintf(file_id, "  This is offline model-based evidence only.\n");
end


function value = yesNo(condition)
if condition
    value = "yes";
else
    value = "no";
end
end


function text_value = formatSeconds(seconds_value)
seconds_value = max(0, round(seconds_value));
hours = floor(seconds_value / 3600);
minutes = floor(mod(seconds_value, 3600) / 60);
seconds = mod(seconds_value, 60);
text_value = sprintf("%02d:%02d:%02d", hours, minutes, seconds);
end
