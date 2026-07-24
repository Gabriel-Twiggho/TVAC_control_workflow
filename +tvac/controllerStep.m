function [command, state] = controllerStep( ...
        ref_temp_c, setpoint_c, ramp_target_c, ref_rate_cpm, ...
        direction, hold_active, params, state)
%CONTROLLERSTEP Firmware-aligned reference-temperature controller step.
%
% Stored-gap correction and startup assist are intentionally absent because
% this workflow models only the reference temperature. The associated
% exported gains remain fixed at zero.

arguments
    ref_temp_c (1, 1) double {mustBeFinite}
    setpoint_c (1, 1) double {mustBeFinite}
    ramp_target_c (1, 1) double {mustBeFinite}
    ref_rate_cpm (1, 1) double {mustBeFinite}
    direction (1, 1) string
    hold_active (1, 1) logical
    params (1, 1) struct
    state (1, 1) struct
end

direction = lower(direction);
if ~any(direction == ["heating", "cooling", "none"])
    error("TVAC:InvalidDirection", "Unknown controller direction: %s", direction);
end

state = ensureState(state);
dt_min = params.sample_time_sec / 60;
command = emptyCommand(ref_temp_c);

if direction == "none"
    command.control_reason = "no_direction";
    return;
end

if hold_active && ~state.hold_initialized
    if direction == "heating"
        state.heat_hold_integral_cmin = 0;
    else
        state.cool_hold_integral_cmin = 0;
    end
    state.hold_initialized = true;
end

if hold_active && direction == "heating"
    predicted = ref_temp_c + ref_rate_cpm * params.heat_hold_lookahead_min;
    actual_error = setpoint_c - ref_temp_c;
    predicted_error = setpoint_c - predicted;
    ff = lookupDuty(ref_temp_c, ...
        params.heat_hold_ff_breakpoints_c, params.heat_hold_ff_pct);
    integral = state.heat_hold_integral_cmin;
    pi_term = params.heat_hold_kp * predicted_error ...
        + params.heat_hold_ki * integral;
    raw = ff + pi_term;
    [integral, anti_windup] = updateIntegral( ...
        integral, actual_error, params.heat_hold_ki, ...
        params.heater_max_pct, raw, dt_min, false);
    pi_term = params.heat_hold_kp * predicted_error ...
        + params.heat_hold_ki * integral;
    raw = ff + pi_term;
    state.heat_hold_integral_cmin = integral;

    command.heater_duty_pct = clamp(raw, 0, params.heater_max_pct);
    command.predicted_temp_c = predicted;
    command.control_error_c = actual_error;
    command.feedforward_pct = ff;
    command.pi_term_pct = pi_term;
    command.active_integral_cmin = integral;
    command.control_reason = "hold_heat_pi";
    command.anti_windup_state = anti_windup;
    return;
end

if hold_active && direction == "cooling"
    predicted = ref_temp_c + ref_rate_cpm * params.cool_hold_lookahead_min;
    actual_error = ref_temp_c - setpoint_c;
    predicted_error = predicted - setpoint_c;
    ff = lookupDuty(ref_temp_c, ...
        params.cool_hold_ff_breakpoints_c, params.cool_hold_ff_pct);
    integral = state.cool_hold_integral_cmin;
    pi_term = params.cool_hold_kp * predicted_error ...
        + params.cool_hold_ki * integral;
    raw = ff + pi_term;
    [integral, anti_windup] = updateIntegral( ...
        integral, actual_error, params.cool_hold_ki, ...
        params.solenoid_max_pct, raw, dt_min, false);
    pi_term = params.cool_hold_kp * predicted_error ...
        + params.cool_hold_ki * integral;
    raw = ff + pi_term;
    state.cool_hold_integral_cmin = integral;

    command.solenoid_duty_pct = clamp(raw, 0, params.solenoid_max_pct);
    command.predicted_temp_c = predicted;
    command.control_error_c = -actual_error;
    command.feedforward_pct = -ff;
    command.pi_term_pct = -pi_term;
    command.active_integral_cmin = -integral;
    command.control_reason = "hold_cool_pi";
    command.anti_windup_state = anti_windup;
    return;
end

if direction == "heating"
    error_c = ramp_target_c - ref_temp_c;
    predicted = ref_temp_c + ref_rate_cpm * params.heat_ramp_lookahead_min;
    command.predicted_temp_c = predicted;
    command.control_error_c = error_c;
    if error_c <= params.ramp_deadband_c
        state.heat_ramp_integral_cmin = decayIntegral( ...
            state.heat_ramp_integral_cmin, dt_min);
        command.active_integral_cmin = state.heat_ramp_integral_cmin;
        command.control_reason = "deadband";
        return;
    end

    ff = lookupDuty(ref_temp_c, ...
        params.heat_ramp_ff_breakpoints_c, params.heat_ramp_ff_pct);
    integral = state.heat_ramp_integral_cmin;
    pi_term = params.heat_ramp_kp * error_c ...
        + params.heat_ramp_ki * integral;
    raw = ff + pi_term;
    prediction_coast = predicted >= ...
        ramp_target_c + params.heat_ramp_coast_margin_c;
    [integral, anti_windup] = updateIntegral( ...
        integral, error_c, params.heat_ramp_ki, ...
        params.heater_max_pct, raw, dt_min, prediction_coast);
    pi_term = params.heat_ramp_kp * error_c ...
        + params.heat_ramp_ki * integral;
    raw = ff + pi_term;
    state.heat_ramp_integral_cmin = integral;

    if prediction_coast
        command.control_reason = "predict_coast";
    else
        command.heater_duty_pct = clamp(raw, 0, params.heater_max_pct);
        command.control_reason = "pi_heat";
    end
    command.feedforward_pct = ff;
    command.pi_term_pct = pi_term;
    command.active_integral_cmin = integral;
    command.anti_windup_state = anti_windup;
    return;
end

cool_error_c = ref_temp_c - ramp_target_c;
predicted = ref_temp_c + ref_rate_cpm * params.cool_ramp_lookahead_min;
command.predicted_temp_c = predicted;
command.control_error_c = -cool_error_c;
if cool_error_c <= params.ramp_deadband_c
    state.cool_ramp_integral_cmin = decayIntegral( ...
        state.cool_ramp_integral_cmin, dt_min);
    command.active_integral_cmin = -state.cool_ramp_integral_cmin;
    command.control_reason = "deadband";
    return;
end

ff = lookupDuty(ref_temp_c, ...
    params.cool_ramp_ff_breakpoints_c, params.cool_ramp_ff_pct);
integral = state.cool_ramp_integral_cmin;
pi_term = params.cool_ramp_kp * cool_error_c ...
    + params.cool_ramp_ki * integral;
raw = ff + pi_term;
prediction_coast = predicted <= ...
    ramp_target_c - params.cool_ramp_coast_margin_c;
[integral, anti_windup] = updateIntegral( ...
    integral, cool_error_c, params.cool_ramp_ki, ...
    params.solenoid_max_pct, raw, dt_min, prediction_coast);
pi_term = params.cool_ramp_kp * cool_error_c ...
    + params.cool_ramp_ki * integral;
raw = ff + pi_term;
state.cool_ramp_integral_cmin = integral;

if prediction_coast
    command.control_reason = "predict_coast";
else
    command.solenoid_duty_pct = clamp(raw, 0, params.solenoid_max_pct);
    command.control_reason = "pi_cool";
end
command.feedforward_pct = -ff;
command.pi_term_pct = -pi_term;
command.active_integral_cmin = -integral;
command.anti_windup_state = anti_windup;
end


function command = emptyCommand(ref_temp_c)
command = struct( ...
    "heater_duty_pct", 0, ...
    "solenoid_duty_pct", 0, ...
    "predicted_temp_c", ref_temp_c, ...
    "control_error_c", 0, ...
    "feedforward_pct", 0, ...
    "pi_term_pct", 0, ...
    "active_integral_cmin", 0, ...
    "control_reason", "idle", ...
    "anti_windup_state", "clear");
end


function state = ensureState(state)
defaults = struct( ...
    "heat_ramp_integral_cmin", 0, ...
    "cool_ramp_integral_cmin", 0, ...
    "heat_hold_integral_cmin", 0, ...
    "cool_hold_integral_cmin", 0, ...
    "hold_initialized", false);
names = string(fieldnames(defaults));
for name = names'
    if ~isfield(state, name)
        state.(name) = defaults.(name);
    end
end
end


function [integral, status] = updateIntegral( ...
        integral, error_c, ki, max_duty, raw_duty, dt_min, prediction_coast)
status = "clear";
would_wind_high = raw_duty >= max_duty && error_c > 0;
would_wind_low = raw_duty <= 0 && error_c < 0;
if prediction_coast
    status = "prediction_hold";
elseif would_wind_high
    status = "clamped_high";
elseif would_wind_low
    status = "clamped_low";
elseif dt_min > 0 && ki > 0
    integral = integral + error_c * dt_min;
    integral = clampIntegral(integral, ki, max_duty);
end
end


function integral = clampIntegral(integral, ki, max_duty)
if ki <= 0.001
    integral = 0;
    return;
end
limit = clamp(max_duty / ki, 5, 120);
integral = clamp(integral, -limit, limit);
end


function integral = decayIntegral(integral, dt_min)
decay = 2 * dt_min;
if integral > decay
    integral = integral - decay;
elseif integral < -decay
    integral = integral + decay;
else
    integral = 0;
end
end


function duty = lookupDuty(temp_c, breakpoints_c, duty_pct)
if temp_c <= breakpoints_c(1)
    duty = duty_pct(1);
elseif temp_c >= breakpoints_c(end)
    duty = duty_pct(end);
else
    duty = interp1(breakpoints_c, duty_pct, temp_c, "linear");
end
end


function value = clamp(value, lower, upper)
value = min(max(value, lower), upper);
end
