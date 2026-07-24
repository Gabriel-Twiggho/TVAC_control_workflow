function z_all = mergeExperiments(records, object_name, direction)
%MERGEEXPERIMENTS Build one iddata object containing separate experiments.

if isempty(records)
    z_all = [];
    return;
end

parts = cell(1, numel(records));
for k = 1:numel(records)
    if isempty(records(k).z_iddata)
        error("TVAC:MissingIdentificationData", ...
            "Fit recording %s does not contain iddata.", records(k).name);
    end
    parts{k} = records(k).z_iddata;
end

if isscalar(parts)
    z_all = parts{1};
else
    z_all = merge(parts{:});
end
z_all.Name = string(object_name);
z_all.Notes = sprintf( ...
    "%s fit data with %d separate physical experiment(s). " + ...
    "Recordings were not concatenated end-to-end.", ...
    direction, numel(parts));
end
