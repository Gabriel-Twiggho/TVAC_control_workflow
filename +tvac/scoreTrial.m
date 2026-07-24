function result = scoreTrial(simulation, criteria, phase)
%SCORETRIAL Score ramp and hold performance against shared requirements.
%
% A score of 1 is the requirement boundary. Lower is better. Ramp scoring
% uses mean absolute rate error, RMS ramp tracking error, and the error when
% the commanded ramp reaches setpoint. Hold scoring uses the maximum
% absolute hold error.

arguments
    simulation (1, 1) struct
    criteria (1, 1) struct
    phase (1, 1) string = "all"
end

phase = lower(phase);
if ~any(phase == ["ramp", "hold", "all"])
    error("TVAC:InvalidScorePhase", "Score phase must be ramp, hold, or all.");
end
validateattributes(criteria.target_rate_cpm, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, "target_rate_cpm");
validateattributes(criteria.rate_tolerance_cpm, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, ...
    mfilename, "rate_tolerance_cpm");
validateattributes(criteria.temperature_tolerance_c, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, ...
    mfilename, "temperature_tolerance_c");

T = simulation.data;
direction = simulation.direction;
temperature_tolerance = criteria.temperature_tolerance_c;
rate_tolerance = criteria.rate_tolerance_cpm;

result = emptyResult();
result.direction = direction;
result.peak_temp_c = max(T.object_temp_c);
result.minimum_temp_c = min(T.object_temp_c);
result.end_temp_c = T.object_temp_c(end);
result.end_error_c = T.object_temp_c(end) - simulation.setpoint_c;
result.max_heater_duty_pct = max(T.heater_duty_pct);
result.max_solenoid_duty_pct = max(T.solenoid_duty_pct);

if direction == "none"
    no_direction_score = abs(simulation.setpoint_c ...
        - simulation.initial_temp_c) / temperature_tolerance;
    result.ramp_score = no_direction_score;
    result.hold_score = no_direction_score;
    result.score = no_direction_score;
    result.requirements_pass = no_direction_score <= 1;
    return;
end

target_idx = find(abs(T.ramp_target_c - simulation.setpoint_c) <= 1e-9, ...
    1, "first");
if isempty(target_idx)
    result.ramp_score = Inf;
    result.hold_score = Inf;
    result.score = Inf;
    result.requirements_pass = false;
    return;
end

result.target_arrival_min = T.t_min(target_idx);
result.temp_at_target_arrival_c = T.object_temp_c(target_idx);
result.arrival_error_c = T.object_temp_c(target_idx) ...
    - simulation.setpoint_c;

skip_sec = min(simulation.parameters.rate_window_sec, ...
    0.2 * T.t_sec(target_idx));
ramp_rows = find(T.t_sec >= skip_sec & (1:height(T))' <= target_idx);
if numel(ramp_rows) < 2
    ramp_rows = (1:target_idx)';
end
if direction == "heating"
    expected_rate = criteria.target_rate_cpm;
else
    expected_rate = -criteria.target_rate_cpm;
end
rate_error = T.ref_rate_cpm(ramp_rows) - expected_rate;
tracking_error = T.object_temp_c(ramp_rows) - T.ramp_target_c(ramp_rows);
result.ramp_rate_mae_cpm = mean(abs(rate_error));
result.ramp_tracking_rmse_c = sqrt(mean(tracking_error .^ 2));
result.ramp_tracking_max_abs_c = max(abs(tracking_error));
result.ramp_score = max([ ...
    result.ramp_rate_mae_cpm / rate_tolerance, ...
    result.ramp_tracking_rmse_c / temperature_tolerance, ...
    abs(result.arrival_error_c) / temperature_tolerance]);
result.ramp_pass = result.ramp_score <= 1;

hold_rows = target_idx:height(T);
hold_error = T.object_temp_c(hold_rows) - simulation.setpoint_c;
result.hold_mean_abs_error_c = mean(abs(hold_error));
result.hold_rms_error_c = sqrt(mean(hold_error .^ 2));
result.hold_max_abs_error_c = max(abs(hold_error));
result.hold_within_tolerance_pct = ...
    100 * mean(abs(hold_error) <= temperature_tolerance);
result.hold_score = result.hold_max_abs_error_c / temperature_tolerance;
result.hold_pass = result.hold_score <= 1;

if direction == "heating"
    result.overshoot_c = max(0, max(T.object_temp_c) - simulation.setpoint_c);
else
    result.overshoot_c = max(0, simulation.setpoint_c - min(T.object_temp_c));
end

if phase == "ramp"
    result.score = result.ramp_score;
    result.requirements_pass = result.ramp_pass;
elseif phase == "hold"
    result.score = result.hold_score;
    result.requirements_pass = result.hold_pass;
else
    result.score = max(result.ramp_score, result.hold_score);
    result.requirements_pass = result.ramp_pass && result.hold_pass;
end
end


function result = emptyResult()
result = struct( ...
    "direction", "none", ...
    "score", Inf, ...
    "requirements_pass", false, ...
    "ramp_score", Inf, ...
    "ramp_pass", false, ...
    "hold_score", Inf, ...
    "hold_pass", false, ...
    "target_arrival_min", NaN, ...
    "temp_at_target_arrival_c", NaN, ...
    "arrival_error_c", NaN, ...
    "ramp_rate_mae_cpm", NaN, ...
    "ramp_tracking_rmse_c", NaN, ...
    "ramp_tracking_max_abs_c", NaN, ...
    "hold_mean_abs_error_c", NaN, ...
    "hold_rms_error_c", NaN, ...
    "hold_max_abs_error_c", NaN, ...
    "hold_within_tolerance_pct", NaN, ...
    "peak_temp_c", NaN, ...
    "minimum_temp_c", NaN, ...
    "overshoot_c", NaN, ...
    "end_temp_c", NaN, ...
    "end_error_c", NaN, ...
    "max_heater_duty_pct", NaN, ...
    "max_solenoid_duty_pct", NaN);
end
