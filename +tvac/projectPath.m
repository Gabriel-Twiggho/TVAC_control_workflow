function absolute_path = projectPath(path_value)
%PROJECTPATH Resolve a stored project-relative path against this workflow.
%
% Absolute paths are accepted for backward compatibility with older saved
% artifacts. New artifacts should use tvac.projectRelativePath.

path_text = string(path_value);
if strlength(path_text) == 0
    absolute_path = '';
    return;
end
if isAbsolutePath(path_text)
    absolute_path = char(path_text);
    return;
end

parts = split(replace(path_text, "\", "/"), "/");
parts(parts == "" | parts == ".") = [];
absolute_path = tvac.projectRoot();
for k = 1:numel(parts)
    absolute_path = fullfile(absolute_path, char(parts(k)));
end
end

function tf_value = isAbsolutePath(path_text)
tf_value = startsWith(path_text, "/") ...
    || startsWith(path_text, "\\") ...
    || ~isempty(regexp(char(path_text), "^[A-Za-z]:[\\/]", "once"));
end
