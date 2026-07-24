function tests = TestTvacImporter
%TESTTVACIMPORTER Focused tests for recording preparation and merging.
tests = functiontests(localfunctions);
end

function setupOnce(testCase)
tests_dir = fileparts(mfilename("fullpath"));
root_dir = fileparts(tests_dir);
addpath(root_dir);
testCase.TestData.cfg = tvac.defaultConfig();
end

function testHeatingSortDedupeNormalizeAndResample(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "heating.csv");
T = table( ...
    [2000; 0; 1000; 1000; 3000; 6000], ...
    [22; 20; 21; 21.5; 23; 26], ...
    [20; 0; 10; 15; 30; 60], ...
    'VariableNames', ...
    {'timestamp_ms', 'ref_temp', 'heater_duty_pct'});
writetable(T, csv_path);

record = tvac.prepareRecording(csv_path, "heating", ...
    "heating_fit", testCase.TestData.cfg);

testCase.verifyEqual(record.t, (0:6).');
testCase.verifyEqual(record.u_heat(2), 0.15, "AbsTol", 1e-12);
testCase.verifyEqual(record.y_model(1), 0, "AbsTol", 1e-12);
testCase.verifyEqual(record.y_model(end), 6, "AbsTol", 1e-12);
testCase.verifyTrue(any(contains(record.warnings, ...
    "not monotonic")));
testCase.verifyTrue(any(contains(record.warnings, ...
    "duplicate-timestamp")));
end

function testCoolingDropAndValidationZeroFill(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "cooling.csv");
T = table( ...
    [0; 1000; 2000; 3000; 4000; 5000], ...
    [100; 99; 98; 97; 96; 95], ...
    [0; 0.2; 0.4; 0.6; 0.8; 1.0], ...
    'VariableNames', ...
    {'timestamp_ms', 'tc4_object', 'solenoid_output'});
writetable(T, csv_path);

cooling = tvac.prepareRecording(csv_path, "cooling", ...
    "cooling_fit", testCase.TestData.cfg);
validation = tvac.prepareRecording(csv_path, "validation", ...
    "validation", testCase.TestData.cfg);

testCase.verifyEqual(cooling.y_model, (0:5).', ...
    "AbsTol", 1e-12);
testCase.verifyEqual(cooling.u_cool, (0:0.2:1).', ...
    "AbsTol", 1e-12);
testCase.verifyEqual(validation.u_heat, zeros(6, 1));
testCase.verifyTrue(any(contains(validation.warnings, ...
    "u_heat was set to zero")));
end

function testMergeKeepsPhysicalExperimentsSeparate(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "heating.csv");
T = table( ...
    (0:1000:5000).', ...
    (20:25).', ...
    (0:20:100).', ...
    'VariableNames', ...
    {'timestamp_ms', 'ref_temp', 'heater_duty_pct'});
writetable(T, csv_path);

first = tvac.prepareRecording(csv_path, "first", ...
    "heating_fit", testCase.TestData.cfg);
second = tvac.prepareRecording(csv_path, "second", ...
    "heating_fit", testCase.TestData.cfg);
combined = tvac.mergeExperiments([first; second], ...
    "z_heat_fit_all", "heating");

testCase.verifyEqual(size(combined, 4), 2);
testCase.verifyEqual(size(combined, 1), [6, 6]);
end

function testMissingApplicableActuatorIsHardError(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "missing_heater.csv");
T = table( ...
    (0:1000:5000).', ...
    (20:25).', ...
    'VariableNames', {'timestamp_ms', 'ref_temp'});
writetable(T, csv_path);

testCase.verifyError(@() tvac.prepareRecording( ...
    csv_path, "bad", "heating_fit", testCase.TestData.cfg), ...
    "TVAC:MissingRequiredColumn");
end

function testSelectedReferenceFaultBitsAreExcluded(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "reference_faults.csv");
timestamp_ms = (0:1000:9000).';
ref_temp = (20:29).';
ref_temp(4) = 999;
ref_temp(7) = -999;
heater_duty_pct = (0:10:90).';
ref_tc_idx = 4 * ones(10, 1);
ref_tc_idx(7) = 2;
fault = zeros(10, 1);
fault(4) = 16; % bit 4: selected TC4 is faulty
fault(5) = 8;  % bit 3: not the selected TC4
fault(7) = 4;  % bit 2: selected TC2 is faulty
T = table(timestamp_ms, ref_temp, heater_duty_pct, ref_tc_idx, fault);
writetable(T, csv_path);

records = tvac.prepareRecording(csv_path, "fault_mapping", ...
    "heating_fit", testCase.TestData.cfg);

testCase.verifyEqual(numel(records), 3);
testCase.verifyEqual([records.segment_count], [3, 3, 3]);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.reference_sensor_fault_rows, records), ...
    [2; 2; 2]);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.source_usable_rows, records), [8; 8; 8]);
source_samples = vertcat(records.source_t_sec);
testCase.verifyFalse(any(source_samples == 3 | source_samples == 6));
testCase.verifyFalse(any(vertcat(records.y_ref) == 999 | ...
    vertcat(records.y_ref) == -999));
testCase.verifyTrue(any(contains(records(1).warnings, ...
    "selected ref_tc_idx sensor")));
end

function testCommsTimeoutRowsAreExcluded(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "timeout.csv");
timestamp_ms = (0:1000:9000).';
ref_temp = (20:29).';
ref_temp(6) = 500;
heater_duty_pct = (0:10:90).';
ref_tc_idx = 4 * ones(10, 1);
fault = zeros(10, 1);
temp_comms_timeout = repmat("false", 10, 1);
temp_comms_timeout(6) = "true";
T = table(timestamp_ms, ref_temp, heater_duty_pct, ref_tc_idx, ...
    fault, temp_comms_timeout);
writetable(T, csv_path);

records = tvac.prepareRecording(csv_path, "timeout", ...
    "heating_fit", testCase.TestData.cfg);

testCase.verifyEqual(numel(records), 2);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.comms_timeout_rows, records), [1; 1]);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.source_usable_rows, records), [9; 9]);
testCase.verifyFalse(any(vertcat(records.source_t_sec) == 5));
testCase.verifyFalse(any(vertcat(records.y_ref) == 500));
testCase.verifyTrue(any(contains(records(1).warnings, ...
    "temp_comms_timeout")));
end

function testReferenceChannelChangesCreateStableExperiments(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "channel_switch.csv");
timestamp_ms = (0:1000:9000).';
ref_temp = (20:29).';
heater_duty_pct = (0:10:90).';
ref_tc_idx = [4 * ones(5, 1); 2 * ones(5, 1)];
fault = zeros(10, 1);
T = table(timestamp_ms, ref_temp, heater_duty_pct, ref_tc_idx, fault);
writetable(T, csv_path);

records = tvac.prepareRecording(csv_path, "channel_switch", ...
    "heating_fit", testCase.TestData.cfg);

testCase.verifyEqual(numel(records), 2);
testCase.verifyEqual([records.reference_channel_index], [4, 2]);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.reference_channel_switch_count, records), ...
    [1; 1]);
testCase.verifyEqual(records(1).source_t_sec, (0:4).');
testCase.verifyEqual(records(2).source_t_sec, (5:9).');
testCase.verifyTrue(any(contains(records(1).warnings, ...
    "stable-reference-channel")));
end

function testFixedReferenceColumnControlsFaultBit(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "fixed_tc4.csv");
timestamp_ms = (0:1000:9000).';
tc4_object = (20:29).';
tc4_object(4) = 999;
heater_duty_pct = (0:10:90).';
ref_tc_idx = 2 * ones(10, 1);
fault = zeros(10, 1);
fault(4) = 16; % fixed tc4_object column: bit 4 must exclude
fault(5) = 4;  % selected ref_tc_idx bit 2 must not exclude fixed TC4
T = table(timestamp_ms, tc4_object, heater_duty_pct, ref_tc_idx, fault);
writetable(T, csv_path);

records = tvac.prepareRecording(csv_path, "fixed_tc4", ...
    "heating_fit", testCase.TestData.cfg);

testCase.verifyEqual(numel(records), 2);
testCase.verifyEqual([records.reference_channel_index], [4, 4]);
testCase.verifyEqual(arrayfun( ...
    @(r) r.quality.reference_sensor_fault_rows, records), [1; 1]);
testCase.verifyFalse(any(vertcat(records.source_t_sec) == 3));
testCase.verifyTrue(any(vertcat(records.source_t_sec) == 4));
testCase.verifyFalse(any(vertcat(records.y_ref) == 999));
testCase.verifyTrue(any(contains(records(1).warnings, ...
    "fixed tc4 reference")));
end

function testImportFolderReturnsOneRecordPerValidSegment(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "segmented.csv");
timestamp_ms = (0:1000:9000).';
ref_temp = (20:29).';
heater_duty_pct = (0:10:90).';
ref_tc_idx = 4 * ones(10, 1);
fault = zeros(10, 1);
temp_comms_timeout = zeros(10, 1);
temp_comms_timeout(6) = 1;
T = table(timestamp_ms, ref_temp, heater_duty_pct, ref_tc_idx, ...
    fault, temp_comms_timeout);
writetable(T, csv_path);

cfg = testCase.TestData.cfg;
cfg.root_dir = folder;
[records, variables] = tvac.importFolder(folder, "heating_fit", cfg);
[summary, warning_details] = tvac.qualityReportTables( ...
    records, records([]), records([]));

testCase.verifyEqual(numel(records), 2);
testCase.verifyEqual(numel(variables), 2);
testCase.verifyNotEqual(records(1).name, records(2).name);
testCase.verifyNotEqual(variables(1), variables(2));
testCase.verifyFalse(any(vertcat(records.source_t_sec) == 5));
testCase.verifyEqual(height(summary), 2);
testCase.verifyEqual(summary.segment_index, [1; 2]);
testCase.verifyEqual(summary.segment_count, [2; 2]);
testCase.verifyGreaterThan(height(warning_details), 0);
end

function testOlderSchemaWithoutHealthFieldsRemainsCompatible(testCase)
folder = temporaryFolder(testCase);
csv_path = fullfile(folder, "older_schema.csv");
T = table( ...
    (0:1000:9000).', ...
    (20:29).', ...
    (0:10:90).', ...
    'VariableNames', ...
    {'timestamp_ms', 'ref_temp', 'heater_duty_pct'});
writetable(T, csv_path);

cfg = testCase.TestData.cfg;
cfg.root_dir = folder;
record = tvac.prepareRecording(csv_path, "older", ...
    "heating_fit", cfg);

testCase.verifyEqual(record.quality.comms_timeout_rows, 0);
testCase.verifyEqual(record.quality.reference_sensor_fault_rows, 0);
testCase.verifyEqual(record.quality.invalid_reference_rows, 0);
testCase.verifyEqual(record.reference_index_column, "");
testCase.verifyEqual(record.fault_column, "");
testCase.verifyEqual(record.comms_timeout_column, "");
testCase.verifyEqual(record.source_csv, "older_schema.csv");
end

function folder = temporaryFolder(testCase)
folder = tempname;
mkdir(folder);
testCase.addTeardown(@() removeTemporaryFolder(folder));
end

function removeTemporaryFolder(folder)
if isfolder(folder)
    rmdir(folder, "s");
end
end
