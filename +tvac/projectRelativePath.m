function relative_path = projectRelativePath(path_value)
%PROJECTRELATIVEPATH Store paths inside this workflow without pinning a drive.
%
% Paths beneath the project root are returned with forward slashes so saved
% MAT/CSV/JSON provenance remains meaningful after the folder is moved.
% External paths are retained because they cannot be made project-relative.

path_text = string(path_value);
root_text = string(tvac.projectRoot());
path_normalized = replace(path_text, "\", "/");
root_normalized = strip(replace(root_text, "\", "/"), "right", "/");

if strcmpi(path_normalized, root_normalized)
    relative_path = ".";
    return;
end

prefix = root_normalized + "/";
if startsWith(lower(path_normalized), lower(prefix))
    relative_path = extractAfter(path_normalized, strlength(prefix));
else
    relative_path = path_normalized;
end
end
