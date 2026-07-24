function paths = writeControllerArtifacts(controller_artifact, cfg, timestamp)
%WRITECONTROLLERARTIFACTS Save canonical, archived, and HMI JSON outputs.

arguments
    controller_artifact (1, 1) struct
    cfg (1, 1) struct
    timestamp (1, 1) string
end

if ~isfield(controller_artifact, "controller_params")
    error("TVAC:InvalidControllerArtifact", ...
        "controller_artifact must contain controller_params.");
end
rate_bounds = cfg.firmware_bounds.ramp_rate_cpm;
ramp_rate = controller_artifact.controller_params.ramp_rate_cpm;
if ~isscalar(ramp_rate) || ~isnumeric(ramp_rate) || ~isfinite(ramp_rate) ...
        || ramp_rate < rate_bounds(1) || ramp_rate > rate_bounds(2)
    error("TVAC:RampRateOutsideFirmwareRange", ...
        "Controller ramp_rate_cpm must be within the firmware range " + ...
        "[%.3g, %.3g] before JSON export.", ...
        rate_bounds(1), rate_bounds(2));
end
tvac.ensureDirectories(cfg);

safe_timestamp = regexprep(timestamp, "[^A-Za-z0-9_-]", "_");
archive_mat = fullfile(cfg.dirs.controller_artifacts, ...
    "controller_" + safe_timestamp + ".mat");
archive_json = fullfile(cfg.dirs.controller_artifacts, ...
    "controller_" + safe_timestamp + ".json");
payload = firmwarePayload(controller_artifact, timestamp);
% The ESP32 command receiver consumes one complete JSON object per line.
json_text = jsonencode(payload);

save(cfg.paths.current_controller, "controller_artifact");
save(archive_mat, "controller_artifact");
writeText(cfg.paths.current_controller_json, json_text);
writeText(archive_json, json_text);

paths = struct( ...
    "current_mat", string(cfg.paths.current_controller), ...
    "current_json", string(cfg.paths.current_controller_json), ...
    "archive_mat", string(archive_mat), ...
    "archive_json", string(archive_json));
end


function payload = firmwarePayload(controller_artifact, timestamp)
params = controller_artifact.controller_params;
payload = struct();
payload.cmd = "control_params";
payload.generated_at = timestamp;
payload.offline_model_based = true;
payload.offline_requirements_pass = isfield( ...
    controller_artifact, "requirements_pass") ...
    && logical(controller_artifact.requirements_pass);
payload.ramp_rate_cpm = params.ramp_rate_cpm;
payload.ramp_deadband_c = params.ramp_deadband_c;
payload.direction_threshold_c = params.direction_threshold_c;
payload.heater_max_pct = params.heater_max_pct;
payload.solenoid_max_pct = params.solenoid_max_pct;
payload.heat_ramp_kp = params.heat_ramp_kp;
payload.heat_ramp_ki = params.heat_ramp_ki;
payload.heat_ramp_lookahead_min = params.heat_ramp_lookahead_min;
payload.heat_ramp_coast_margin_c = params.heat_ramp_coast_margin_c;
payload.cool_ramp_kp = params.cool_ramp_kp;
payload.cool_ramp_ki = params.cool_ramp_ki;
payload.cool_ramp_lookahead_min = params.cool_ramp_lookahead_min;
payload.cool_ramp_coast_margin_c = params.cool_ramp_coast_margin_c;
payload.heat_hold_kp = params.heat_hold_kp;
payload.heat_hold_ki = params.heat_hold_ki;
payload.heat_hold_lookahead_min = params.heat_hold_lookahead_min;
payload.cool_hold_kp = params.cool_hold_kp;
payload.cool_hold_ki = params.cool_hold_ki;
payload.cool_hold_lookahead_min = params.cool_hold_lookahead_min;
payload.stored_gap_prediction_gain = 0;
payload.stored_gap_duty_pct_per_c = 0;
payload.startup_assist_max_pct = 0;
payload.startup_assist_error_c = params.startup_assist_error_c;
payload.startup_assist_rate_cpm = params.startup_assist_rate_cpm;
payload.startup_assist_gap_c = params.startup_assist_gap_c;
payload.stored_heat_mask = params.stored_heat_mask;
payload.heater_window_s = params.heater_window_s;
payload.solenoid_window_s = params.solenoid_window_s;

heat_ramp = params.heat_ramp_ff_pct;
heat_hold = params.heat_hold_ff_pct;
cool_ramp = params.cool_ramp_ff_pct;
cool_hold = params.cool_hold_ff_pct;
if numel(heat_ramp) ~= 4 || numel(heat_hold) ~= 4 ...
        || numel(cool_ramp) ~= 5 || numel(cool_hold) ~= 5
    error("TVAC:InvalidFeedforwardTable", ...
        "Feedforward tables do not match the firmware table sizes.");
end
payload.heat_ramp_ff_25_pct = heat_ramp(1);
payload.heat_ramp_ff_50_pct = heat_ramp(2);
payload.heat_ramp_ff_85_pct = heat_ramp(3);
payload.heat_ramp_ff_100_pct = heat_ramp(4);
payload.heat_hold_ff_25_pct = heat_hold(1);
payload.heat_hold_ff_50_pct = heat_hold(2);
payload.heat_hold_ff_85_pct = heat_hold(3);
payload.heat_hold_ff_100_pct = heat_hold(4);
payload.cool_ramp_ff_m100_pct = cool_ramp(1);
payload.cool_ramp_ff_m50_pct = cool_ramp(2);
payload.cool_ramp_ff_0_pct = cool_ramp(3);
payload.cool_ramp_ff_50_pct = cool_ramp(4);
payload.cool_ramp_ff_100_pct = cool_ramp(5);
payload.cool_hold_ff_m100_pct = cool_hold(1);
payload.cool_hold_ff_m50_pct = cool_hold(2);
payload.cool_hold_ff_0_pct = cool_hold(3);
payload.cool_hold_ff_50_pct = cool_hold(4);
payload.cool_hold_ff_100_pct = cool_hold(5);
end


function writeText(path, text_value)
file_id = fopen(path, "w");
if file_id < 0
    error("TVAC:FileWriteFailed", "Could not create file: %s", path);
end
cleanup = onCleanup(@() fclose(file_id));
fprintf(file_id, "%s\n", text_value);
end
