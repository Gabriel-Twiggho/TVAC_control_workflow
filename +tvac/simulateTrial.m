function simulation = simulateTrial(plant_models, params, options)
%SIMULATETRIAL Run one offline firmware-aligned heat or cooling trial.
%
% Temperature is reconstructed as:
%   initial temperature + heating response - cooling response
% where the two positive-gain models retain independent state and delay.

arguments
    plant_models (1, 1) struct
    params (1, 1) struct
    options (1, 1) struct
end

required_options = ["initial_temp_c", "setpoint_c", "duration_hours"];
for name = required_options
    if ~isfield(options, name)
        error("TVAC:MissingTrialOption", ...
            "Simulation option '%s' is required.", name);
    end
end
validateattributes(options.initial_temp_c, {'numeric'}, ...
    {'scalar', 'real', 'finite'}, mfilename, "initial_temp_c");
validateattributes(options.setpoint_c, {'numeric'}, ...
    {'scalar', 'real', 'finite'}, mfilename, "setpoint_c");
validateattributes(options.duration_hours, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, "duration_hours");
validateControllerParams(params);

prepared = tvac.simulatePrepareModels(plant_models, params.sample_time_sec);
initial_temp_c = double(options.initial_temp_c);
setpoint_c = double(options.setpoint_c);
duration_sec = double(options.duration_hours) * 3600;
sample_count = round(duration_sec / params.sample_time_sec) + 1;
if sample_count < 2
    error("TVAC:TrialTooShort", ...
        "Trial duration must contain at least one controller interval.");
end

delta_c = setpoint_c - initial_temp_c;
if delta_c > params.direction_threshold_c
    direction = "heating";
elseif delta_c < -params.direction_threshold_c
    direction = "cooling";
else
    direction = "none";
end

t_sec = (0:(sample_count - 1))' * params.sample_time_sec;
t_min = t_sec / 60;
setpoint = repmat(setpoint_c, sample_count, 1);
ramp_target = repmat(initial_temp_c, sample_count, 1);
object_temp = repmat(initial_temp_c, sample_count, 1);
heat_response = zeros(sample_count, 1);
cool_response = zeros(sample_count, 1);
ref_rate = zeros(sample_count, 1);
predicted_temp = repmat(initial_temp_c, sample_count, 1);
control_error = zeros(sample_count, 1);
heater_duty_pct = zeros(sample_count, 1);
solenoid_duty_pct = zeros(sample_count, 1);
u_heat = zeros(sample_count, 1);
u_cool = zeros(sample_count, 1);
feedforward_pct = zeros(sample_count, 1);
pi_term_pct = zeros(sample_count, 1);
active_integral = zeros(sample_count, 1);
hold_active = false(sample_count, 1);
control_reason = strings(sample_count, 1);
anti_windup_state = strings(sample_count, 1);

heat_runtime = newRuntime(prepared.heat);
cool_runtime = newRuntime(prepared.cool);
controller_state = struct();
rate_window_samples = max(1, ...
    round(params.rate_window_sec / params.sample_time_sec));
ramp_step_c = params.ramp_rate_cpm * params.sample_time_sec / 60;

for k = 1:(sample_count - 1)
    ref_rate(k) = estimateRate( ...
        object_temp, t_sec, k, rate_window_samples, ...
        params.rate_min_history_sec);
    hold_active(k) = abs(setpoint_c - ramp_target(k)) <= 0.05;
    [command, controller_state] = tvac.controllerStep( ...
        object_temp(k), setpoint_c, ramp_target(k), ref_rate(k), ...
        direction, hold_active(k), params, controller_state);

    heater_duty_pct(k) = command.heater_duty_pct;
    solenoid_duty_pct(k) = command.solenoid_duty_pct;
    predicted_temp(k) = command.predicted_temp_c;
    control_error(k) = command.control_error_c;
    feedforward_pct(k) = command.feedforward_pct;
    pi_term_pct(k) = command.pi_term_pct;
    active_integral(k) = command.active_integral_cmin;
    control_reason(k) = command.control_reason;
    anti_windup_state(k) = command.anti_windup_state;
    u_heat(k) = heater_duty_pct(k) / 100;
    u_cool(k) = solenoid_duty_pct(k) / 100;

    if u_heat(k) > 0 && u_cool(k) > 0
        error("TVAC:ControllerInvariant", ...
            "Heating and cooling were commanded simultaneously.");
    end
    [heat_response(k + 1), heat_runtime] = tvac.simulatePlantStep( ...
        prepared.heat, heat_runtime, u_heat(k));
    [cool_response(k + 1), cool_runtime] = tvac.simulatePlantStep( ...
        prepared.cool, cool_runtime, u_cool(k));
    object_temp(k + 1) = initial_temp_c ...
        + heat_response(k + 1) - cool_response(k + 1);

    if direction == "heating"
        ramp_target(k + 1) = min(ramp_target(k) + ramp_step_c, setpoint_c);
    elseif direction == "cooling"
        ramp_target(k + 1) = max(ramp_target(k) - ramp_step_c, setpoint_c);
    else
        ramp_target(k + 1) = ramp_target(k);
    end
end

last = sample_count;
ref_rate(last) = estimateRate( ...
    object_temp, t_sec, last, rate_window_samples, ...
    params.rate_min_history_sec);
hold_active(last) = abs(setpoint_c - ramp_target(last)) <= 0.05 ...
    && direction ~= "none";
if last > 1
    predicted_temp(last) = predicted_temp(last - 1);
    control_error(last) = control_error(last - 1);
    heater_duty_pct(last) = heater_duty_pct(last - 1);
    solenoid_duty_pct(last) = solenoid_duty_pct(last - 1);
    u_heat(last) = u_heat(last - 1);
    u_cool(last) = u_cool(last - 1);
    feedforward_pct(last) = feedforward_pct(last - 1);
    pi_term_pct(last) = pi_term_pct(last - 1);
    active_integral(last) = active_integral(last - 1);
    control_reason(last) = control_reason(last - 1);
    anti_windup_state(last) = anti_windup_state(last - 1);
end
direction_column = repmat(direction, sample_count, 1);

data = table( ...
    t_sec, t_min, setpoint, ramp_target, object_temp, ...
    heat_response, cool_response, ref_rate, predicted_temp, ...
    control_error, heater_duty_pct, solenoid_duty_pct, ...
    u_heat, u_cool, feedforward_pct, pi_term_pct, active_integral, ...
    hold_active, direction_column, control_reason, anti_windup_state, ...
    'VariableNames', { ...
        't_sec', 't_min', 'setpoint_c', 'ramp_target_c', ...
        'object_temp_c', 'heat_response_c', 'cool_response_c', ...
        'ref_rate_cpm', 'predicted_temp_c', 'control_error_c', ...
        'heater_duty_pct', 'solenoid_duty_pct', 'u_heat', 'u_cool', ...
        'feedforward_pct', 'pi_term_pct', 'active_integral_cmin', ...
        'hold_active', 'direction', 'control_reason', ...
        'anti_windup_state'});

simulation = struct();
simulation.data = data;
simulation.direction = direction;
simulation.initial_temp_c = initial_temp_c;
simulation.setpoint_c = setpoint_c;
simulation.duration_hours = options.duration_hours;
simulation.parameters = params;
simulation.models = struct( ...
    "heat_dc_gain", prepared.heat.dc_gain, ...
    "heat_delay_samples", prepared.heat.delay_samples, ...
    "heat_pole_count", prepared.heat.pole_count, ...
    "cool_dc_gain", prepared.cool.dc_gain, ...
    "cool_delay_samples", prepared.cool.delay_samples, ...
    "cool_pole_count", prepared.cool.pole_count);
end


function runtime = newRuntime(plant)
runtime = struct();
runtime.state = zeros(size(plant.A, 1), 1);
runtime.delay_buffer = zeros(plant.delay_samples, 1);
runtime.last_applied_input = 0;
end


function rate_cpm = estimateRate( ...
        temperature, time_sec, idx, window_samples, min_history_sec)
previous_idx = max(1, idx - window_samples);
elapsed_sec = time_sec(idx) - time_sec(previous_idx);
if elapsed_sec <= min_history_sec
    rate_cpm = 0;
else
    rate_cpm = (temperature(idx) - temperature(previous_idx)) ...
        * 60 / elapsed_sec;
end
end


function validateControllerParams(params)
required = [ ...
    "sample_time_sec", "rate_window_sec", "rate_min_history_sec", ...
    "ramp_rate_cpm", "ramp_deadband_c", "direction_threshold_c", ...
    "heater_max_pct", "solenoid_max_pct", ...
    "heat_ramp_kp", "heat_ramp_ki", "heat_ramp_lookahead_min", ...
    "heat_ramp_coast_margin_c", ...
    "cool_ramp_kp", "cool_ramp_ki", "cool_ramp_lookahead_min", ...
    "cool_ramp_coast_margin_c", ...
    "heat_hold_kp", "heat_hold_ki", "heat_hold_lookahead_min", ...
    "cool_hold_kp", "cool_hold_ki", "cool_hold_lookahead_min", ...
    "heat_ramp_ff_breakpoints_c", "heat_ramp_ff_pct", ...
    "heat_hold_ff_breakpoints_c", "heat_hold_ff_pct", ...
    "cool_ramp_ff_breakpoints_c", "cool_ramp_ff_pct", ...
    "cool_hold_ff_breakpoints_c", "cool_hold_ff_pct"];
for name = required
    if ~isfield(params, name)
        error("TVAC:MissingControllerParameter", ...
            "Controller parameter '%s' is missing.", name);
    end
end
validateattributes(params.sample_time_sec, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, "sample_time_sec");
validateattributes(params.ramp_rate_cpm, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, "ramp_rate_cpm");
end
