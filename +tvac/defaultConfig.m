function cfg = defaultConfig()
%DEFAULTCONFIG Central configuration for the TVAC handover workflow.
%
% Feedforward tables and search ranges are deliberately hardcoded here so
% that there is one visible source of defaults for import, tuning, trials,
% reports, and firmware/HMI parameter export.

root_dir = tvac.projectRoot();

cfg = struct();
cfg.schema_version = 1;
cfg.root_dir = root_dir;
cfg.sample_time_sec = 1.0;
cfg.random_seed = 20260723;

cfg.dirs = struct( ...
    "heat_fit", fullfile(root_dir, "recordings", "model_fit", "heating"), ...
    "cool_fit", fullfile(root_dir, "recordings", "model_fit", "cooling"), ...
    "validation", fullfile(root_dir, "recordings", "validation"), ...
    "data_artifacts", fullfile(root_dir, "artifacts", "data"), ...
    "model_artifacts", fullfile(root_dir, "artifacts", "models"), ...
    "controller_artifacts", fullfile(root_dir, "artifacts", "controllers"), ...
    "import_results", fullfile(root_dir, "results", "import"), ...
    "validation_results", fullfile(root_dir, "results", "validation"), ...
    "tuning_results", fullfile(root_dir, "results", "tuning"), ...
    "trial_results", fullfile(root_dir, "results", "trials"));

cfg.paths = struct( ...
    "current_data", fullfile(cfg.dirs.data_artifacts, "current_data.mat"), ...
    "current_models", fullfile(cfg.dirs.model_artifacts, "current_models.mat"), ...
    "current_controller", fullfile(cfg.dirs.controller_artifacts, "current_controller.mat"), ...
    "current_controller_json", fullfile(cfg.dirs.controller_artifacts, "current_controller.json"));

cfg.firmware_bounds = struct( ...
    "temperature_c", [-200.0, 200.0], ...
    "ramp_rate_cpm", [0.1, 10.0]);

cfg.columns = struct();
cfg.columns.time = ["timestamp_ms", "time_ms", "timestamp"];
cfg.columns.reference = ["ref_temp", "y_ref_temp", "tc4_object"];
cfg.columns.heater = ["heater_duty_pct", "heater_duty", ...
    "controller_output_pct", "Heater", "u_heat"];
cfg.columns.cooler = ["solenoid_duty_pct", "solenoid_output", ...
    "solenoid_duty", "u_cool"];

cfg.quality = struct( ...
    "large_gap_sec", 5.0, ...
    "abrupt_temp_step_c", 5.0, ...
    "minimum_rows", 10, ...
    "minimum_duration_sec", 5.0, ...
    "reference_min_c", cfg.firmware_bounds.temperature_c(1), ...
    "reference_max_c", cfg.firmware_bounds.temperature_c(2));

params = struct();
params.sample_time_sec = cfg.sample_time_sec;
params.rate_window_sec = 60.0;
params.rate_min_history_sec = 1.0;
params.ramp_rate_cpm = 1.5;
params.ramp_deadband_c = 0.9;
params.direction_threshold_c = 2.0;
params.heater_max_pct = 90.0;
params.solenoid_max_pct = 70.0;
params.heater_window_s = 20.0;
params.solenoid_window_s = 20.0;

params.heat_ramp_kp = 3.0;
params.heat_ramp_ki = 0.5;
params.heat_ramp_lookahead_min = 7.0;
params.heat_ramp_coast_margin_c = 10.0;
params.cool_ramp_kp = 7.0;
params.cool_ramp_ki = 0.7;
params.cool_ramp_lookahead_min = 3.7;
params.cool_ramp_coast_margin_c = 0.5;

params.heat_hold_kp = 4.0;
params.heat_hold_ki = 0.75;
params.heat_hold_lookahead_min = 15.0;
params.cool_hold_kp = 4.0;
params.cool_hold_ki = 0.75;
params.cool_hold_lookahead_min = 15.0;

params.heat_ramp_ff_breakpoints_c = [25, 50, 85, 100];
params.heat_ramp_ff_pct = [34.40, 45.63, 61.35, 68.08];
params.heat_hold_ff_breakpoints_c = [25, 50, 85, 100];
params.heat_hold_ff_pct = [0.00, 11.23, 26.95, 33.68];
params.cool_ramp_ff_breakpoints_c = [-100, -50, 0, 50, 100];
params.cool_ramp_ff_pct = [20, 18, 15, 12, 10];
params.cool_hold_ff_breakpoints_c = [-100, -50, 0, 50, 100];
params.cool_hold_ff_pct = [20, 18, 15, 12, 10];

% These firmware features require additional thermal-state measurements.
% They stay disabled in this reference-temperature-only workflow.
params.stored_gap_prediction_gain = 0.0;
params.stored_gap_duty_pct_per_c = 0.0;
params.startup_assist_max_pct = 0.0;
params.startup_assist_error_c = 10.0;
params.startup_assist_rate_cpm = 0.2;
params.startup_assist_gap_c = 8.0;
params.stored_heat_mask = 7;

cfg.controller_defaults = params;

ranges = struct();
ranges.heat_ramp_kp = [0, 50];
ranges.heat_ramp_ki = [0, 5];
ranges.heat_ramp_lookahead_min = [0, 15];
ranges.heat_ramp_coast_margin_c = [0, 15];
ranges.cool_ramp_kp = [0, 50];
ranges.cool_ramp_ki = [0, 5];
ranges.cool_ramp_lookahead_min = [0, 15];
ranges.cool_ramp_coast_margin_c = [0, 15];
ranges.heat_hold_kp = [0, 12];
ranges.heat_hold_ki = [0, 2];
ranges.heat_hold_lookahead_min = [0, 20];
ranges.cool_hold_kp = [0, 12];
ranges.cool_hold_ki = [0, 2];
ranges.cool_hold_lookahead_min = [0, 20];
cfg.tuning_ranges = ranges;

cfg.tuning_defaults = struct( ...
    "target_rate_cpm", 1.5, ...
    "rate_tolerance_cpm", 0.5, ...
    "temperature_tolerance_c", 1.0, ...
    "hold_hours", 5.0);
end
