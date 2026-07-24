function tests = TestTvacModels
%TESTTVACMODELS Regression tests for the saved plant-model contract.
tests = functiontests(localfunctions);
end

function setupOnce(~)
tests_dir = fileparts(mfilename("fullpath"));
root_dir = fileparts(tests_dir);
addpath(root_dir);
end

function testSaveRejectsImproperTransferFunction(testCase)
improper_heat = tf([1, 1], 1);
valid_cool = tf(1, [10, 1]);

testCase.verifyError(@() tvac_save_models(improper_heat, valid_cool), ...
    "TVAC:ImproperPlantModel");
end

function testSaveRejectsUnspecifiedDiscreteSampleTime(testCase)
unspecified_heat = tf(1, [1, 0.5], -1);
valid_cool = tf(1, [10, 1]);

testCase.verifyError(@() tvac_save_models(unspecified_heat, valid_cool), ...
    "TVAC:UnspecifiedPlantSampleTime");
end

function testSaveRejectsDirectFeedthrough(testCase)
static_heat = tf(2);
valid_cool = tf(1, [10, 1]);

testCase.verifyError(@() tvac_save_models(static_heat, valid_cool), ...
    "TVAC:DirectFeedthroughPlantModel");
end

function testExplicitDelayMakesDirectCoreCausal(testCase)
delayed_heat = tf(2, "InputDelay", 0.4);

[saved_heat, info] = tvac.validatePlantModel(delayed_heat, "heat");

testCase.verifyEqual(saved_heat.InputDelay, 0.4, "AbsTol", 1e-12);
testCase.verifyEqual(info.dc_gain, 2, "AbsTol", 1e-12);
end
