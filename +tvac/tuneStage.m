function result = tuneStage( ...
        stage_name, prepared_models, base_params, scenarios_c, ...
        criteria, candidates, options)
%TUNESTAGE Evaluate and rank one deterministic tuning stage.

arguments
    stage_name (1, 1) string
    prepared_models (1, 1) struct
    base_params (1, 1) struct
    scenarios_c (:, 2) double
    criteria (1, 1) struct
    candidates table
    options (1, 1) struct = struct()
end

definition = tvac.tuneStageDefinition(stage_name);
quiet = isfield(options, "quiet") && logical(options.quiet);
progress_label = definition.name;
if isfield(options, "progress_label")
    progress_label = string(options.progress_label);
end
deltas = scenarios_c(:, 2) - scenarios_c(:, 1);
if definition.direction == "heating"
    selected_ids = find(deltas > base_params.direction_threshold_c);
else
    selected_ids = find(deltas < -base_params.direction_threshold_c);
end
if isempty(selected_ids)
    error("TVAC:NoApplicableScenarios", ...
        "No %s scenarios apply to stage %s.", ...
        definition.direction, definition.name);
end

candidate_count = height(candidates);
source_candidate_ids = (1:candidate_count)';
if ismember("candidate_id", string(candidates.Properties.VariableNames))
    source_candidate_ids = candidates.candidate_id;
end
if numel(unique(source_candidate_ids)) ~= candidate_count
    error("TVAC:DuplicateCandidateId", ...
        "Candidate identifiers must be unique within a tuning pass.");
end
scenario_count = numel(selected_ids);
row_count = candidate_count * scenario_count;
stage_column = repmat(definition.name, row_count, 1);
candidate_id = zeros(row_count, 1);
scenario_id = zeros(row_count, 1);
initial_temp_c = zeros(row_count, 1);
setpoint_c = zeros(row_count, 1);
direction = repmat(definition.direction, row_count, 1);
score = inf(row_count, 1);
requirements_pass = false(row_count, 1);
ramp_score = inf(row_count, 1);
hold_score = inf(row_count, 1);
ramp_rate_mae_cpm = nan(row_count, 1);
ramp_tracking_rmse_c = nan(row_count, 1);
arrival_error_c = nan(row_count, 1);
hold_max_abs_error_c = nan(row_count, 1);
hold_rms_error_c = nan(row_count, 1);
overshoot_c = nan(row_count, 1);

worst_score = inf(candidate_count, 1);
mean_score = inf(candidate_count, 1);
candidate_pass = false(candidate_count, 1);
progress_interval = max(1, floor(candidate_count / 20));
stage_timer = tic;

for c = 1:candidate_count
    params = applyCandidate(base_params, candidates(c, :), ...
        definition.parameter_names);
    this_scores = inf(scenario_count, 1);
    this_pass = false(scenario_count, 1);

    for s = 1:scenario_count
        source_id = selected_ids(s);
        initial = scenarios_c(source_id, 1);
        setpoint = scenarios_c(source_id, 2);
        nominal_ramp_min = abs(setpoint - initial) ...
            / criteria.target_rate_cpm;
        if definition.phase == "ramp"
            extra_minutes = 5;
        else
            extra_minutes = criteria.hold_hours * 60;
        end
        duration_hours = max( ...
            (nominal_ramp_min + extra_minutes) / 60, ...
            params.sample_time_sec / 3600);
        simulation = tvac.simulateTrial(prepared_models, params, struct( ...
            "initial_temp_c", initial, ...
            "setpoint_c", setpoint, ...
            "duration_hours", duration_hours));
        metrics = tvac.scoreTrial(simulation, criteria, definition.phase);

        row = (c - 1) * scenario_count + s;
        candidate_id(row) = source_candidate_ids(c);
        scenario_id(row) = source_id;
        initial_temp_c(row) = initial;
        setpoint_c(row) = setpoint;
        score(row) = metrics.score;
        requirements_pass(row) = metrics.requirements_pass;
        ramp_score(row) = metrics.ramp_score;
        hold_score(row) = metrics.hold_score;
        ramp_rate_mae_cpm(row) = metrics.ramp_rate_mae_cpm;
        ramp_tracking_rmse_c(row) = metrics.ramp_tracking_rmse_c;
        arrival_error_c(row) = metrics.arrival_error_c;
        hold_max_abs_error_c(row) = metrics.hold_max_abs_error_c;
        hold_rms_error_c(row) = metrics.hold_rms_error_c;
        overshoot_c(row) = metrics.overshoot_c;
        this_scores(s) = metrics.score;
        this_pass(s) = metrics.requirements_pass;
    end

    this_scores(~isfinite(this_scores)) = realmax("double");
    worst_score(c) = max(this_scores);
    mean_score(c) = mean(this_scores);
    candidate_pass(c) = all(this_pass);
    if ~quiet && (c == 1 || c == candidate_count ...
            || mod(c, progress_interval) == 0)
        elapsed_sec = toc(stage_timer);
        eta_sec = elapsed_sec * (candidate_count - c) / c;
        fprintf("  %s: %d/%d (%.1f%%), elapsed %s, ETA %s\n", ...
            progress_label, c, candidate_count, ...
            100 * c / candidate_count, ...
            formatSeconds(elapsed_sec), formatSeconds(eta_sec));
    end
end

[~, order] = sortrows( ...
    [worst_score, mean_score, source_candidate_ids], [1, 2, 3]);
rank = zeros(candidate_count, 1);
rank(order) = (1:candidate_count)';
best_row = order(1);
best_candidate_id = source_candidate_ids(best_row);

candidate_results = candidates;
candidate_results.worst_score = worst_score;
candidate_results.mean_score = mean_score;
candidate_results.requirements_pass = candidate_pass;
candidate_results.rank = rank;
candidate_results = sortrows(candidate_results, "rank");

scenario_results = table( ...
    stage_column, candidate_id, scenario_id, initial_temp_c, setpoint_c, ...
    direction, score, requirements_pass, ramp_score, hold_score, ...
    ramp_rate_mae_cpm, ramp_tracking_rmse_c, arrival_error_c, ...
    hold_max_abs_error_c, hold_rms_error_c, overshoot_c, ...
    'VariableNames', { ...
        'stage', 'candidate_id', 'scenario_id', 'initial_temp_c', ...
        'setpoint_c', 'direction', 'score', 'requirements_pass', ...
        'ramp_score', 'hold_score', 'ramp_rate_mae_cpm', ...
        'ramp_tracking_rmse_c', 'arrival_error_c', ...
        'hold_max_abs_error_c', 'hold_rms_error_c', 'overshoot_c'});

best_params = applyCandidate(base_params, ...
    candidates(best_row, :), definition.parameter_names);
result = struct();
result.stage = definition.name;
result.status = "completed";
result.direction = definition.direction;
result.phase = definition.phase;
result.parameter_names = definition.parameter_names;
result.applicable_scenario_ids = selected_ids;
result.candidate_results = candidate_results;
result.scenario_results = scenario_results;
result.best_candidate_id = best_candidate_id;
result.best_worst_score = worst_score(best_row);
result.best_mean_score = mean_score(best_row);
result.best_requirements_pass = candidate_pass(best_row);
result.best_params = best_params;
end


function params = applyCandidate(params, candidate_row, parameter_names)
for name = parameter_names
    params.(name) = candidate_row.(name);
end
end


function text_value = formatSeconds(seconds_value)
seconds_value = max(0, round(seconds_value));
hours = floor(seconds_value / 3600);
minutes = floor(mod(seconds_value, 3600) / 60);
seconds = mod(seconds_value, 60);
text_value = sprintf("%02d:%02d:%02d", hours, minutes, seconds);
end
