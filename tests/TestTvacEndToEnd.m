function tests = TestTvacEndToEnd
%TESTTVACENDTOEND Exercise the public handover commands in an isolated root.
tests = functiontests(localfunctions);
end

function setup(testCase)
tests_dir = fileparts(mfilename("fullpath"));
root_dir = fileparts(tests_dir);
addpath(root_dir);

original_override = getenv("TVAC_WORKFLOW_TEST_ROOT");
isolated_root = tempname;
mkdir(isolated_root);
setenv("TVAC_WORKFLOW_TEST_ROOT", isolated_root);
testCase.addTeardown(@() cleanupIsolatedRoot( ...
    isolated_root, original_override));

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);
testCase.TestData.cfg = cfg;
end

function testImportSaveAndKnownModelValidation(testCase)
cfg = testCase.TestData.cfg;
heat_tf = tf(20, [15, 1]);
cool_tf = tf(15, [20, 1]);
t_sec = (0:120).';
heat_zoh = c2d(heat_tf, 1, "zoh");
cool_zoh = c2d(cool_tf, 1, "zoh");

u_heat_a = zeros(size(t_sec));
u_heat_a(t_sec >= 10) = 0.4;
writeHeating(fullfile(cfg.dirs.heat_fit, "heat_a.csv"), ...
    t_sec, 25 + lsim(heat_zoh, u_heat_a, t_sec), u_heat_a);

u_heat_b = zeros(size(t_sec));
u_heat_b(t_sec >= 20) = 0.6;
writeHeating(fullfile(cfg.dirs.heat_fit, "heat_b.csv"), ...
    t_sec, 30 + lsim(heat_zoh, u_heat_b, t_sec), u_heat_b);

u_cool = zeros(size(t_sec));
u_cool(t_sec >= 10) = 0.5;
writeCooling(fullfile(cfg.dirs.cool_fit, "cool.csv"), ...
    t_sec, 60 - lsim(cool_zoh, u_cool, t_sec), u_cool);

validation_heat = linspace(0, 0.45, numel(t_sec)).';
validation_cool = zeros(size(t_sec));
validation_cool(t_sec >= 65) = 0.3;
validation_ref = 40 ...
    + lsim(heat_zoh, validation_heat, t_sec) ...
    - lsim(cool_zoh, validation_cool, t_sec);
writeValidation(fullfile(cfg.dirs.validation, "held_out.csv"), ...
    t_sec, validation_ref, validation_heat, validation_cool);

tvac_data = tvac_import();
testCase.verifyEqual(numel(tvac_data.heating_fit), 2);
testCase.verifyEqual(size(tvac_data.z_heat_fit_all, 4), 2);
testCase.verifyTrue(evalin("base", ...
    "exist('z_heat_fit_all','var') == 1"));
testCase.verifyFalse(contains( ...
    tvac_data.source_folders.heating_fit, ":"));

plant_models = tvac_save_models(heat_tf, cool_tf);
testCase.verifyFalse(contains( ...
    plant_models.provenance.current_model_path, ":"));
testCase.verifyTrue(isfile(cfg.paths.current_models));

validation = tvac_validate(struct("show_plots", false));
testCase.verifyEqual(validation.status, "ok");
testCase.verifyLessThan(validation.summary.rmse_c(1), 1e-9);
testCase.verifyFalse(contains(validation.result_dir, ":"));
testCase.verifyTrue(isfile(tvac.projectPath( ...
    validation.paths.summary_csv)));
testCase.verifyTrue(isfile(tvac.projectPath( ...
    validation.recordings(1).plot_paths.comparison)));
end

function testControllerJsonIsSingleLineAndSafetyLabelled(testCase)
cfg = testCase.TestData.cfg;
controller_artifact = struct( ...
    "controller_params", cfg.controller_defaults, ...
    "requirements_pass", false);

paths = tvac.writeControllerArtifacts( ...
    controller_artifact, cfg, "integration_test");
json_text = strip(string(fileread(paths.current_json)));
testCase.verifyEqual(numel(splitlines(json_text)), 1);

payload = jsondecode(json_text);
testCase.verifyEqual(string(payload.cmd), "control_params");
testCase.verifyTrue(payload.offline_model_based);
testCase.verifyFalse(payload.offline_requirements_pass);
testCase.verifyLessThan(strlength(json_text), 4096);
end

function writeHeating(path_value, t_sec, ref_temp, u_heat)
T = table(1000 * t_sec, ref_temp, 100 * u_heat, ...
    'VariableNames', ...
    {'timestamp_ms', 'ref_temp', 'heater_duty_pct'});
writetable(T, path_value);
end

function writeCooling(path_value, t_sec, ref_temp, u_cool)
T = table(1000 * t_sec, ref_temp, 100 * u_cool, ...
    'VariableNames', ...
    {'timestamp_ms', 'ref_temp', 'solenoid_duty_pct'});
writetable(T, path_value);
end

function writeValidation(path_value, t_sec, ref_temp, u_heat, u_cool)
T = table(1000 * t_sec, ref_temp, 100 * u_heat, 100 * u_cool, ...
    'VariableNames', {'timestamp_ms', 'ref_temp', ...
    'heater_duty_pct', 'solenoid_duty_pct'});
writetable(T, path_value);
end

function cleanupIsolatedRoot(isolated_root, original_override)
evalin("base", "clear tvac_data z_heat_fit_all z_cool_fit_all");
setenv("TVAC_WORKFLOW_TEST_ROOT", original_override);
if isfolder(isolated_root)
    rmdir(isolated_root, "s");
end
end
