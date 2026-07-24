function results = run_workflow_tests()
%RUN_WORKFLOW_TESTS Run the self-contained MATLAB regression suite.

root_dir = fileparts(mfilename("fullpath"));
addpath(root_dir);

test_dir = fullfile(root_dir, "tests");
if ~isfolder(test_dir)
    error("TVAC:MissingTests", "Test folder is missing: %s", test_dir);
end

results = runtests(test_dir, "IncludeSubfolders", true);
disp(table(results));
assertSuccess(results);
end

