function root_dir = projectRoot()
%PROJECTROOT Return the root of the self-contained TVAC workflow.

% The override keeps end-to-end tests isolated from real recordings and
% artifacts. Normal users do not set it; a moved checkout resolves from the
% location of this package as before.
override = string(getenv("TVAC_WORKFLOW_TEST_ROOT"));
if strlength(override) > 0
    root_dir = char(override);
    return;
end

package_dir = fileparts(mfilename("fullpath"));
root_dir = fileparts(package_dir);
end
