function candidates = sampleCandidates( ...
        stage_name, candidate_count, params, ranges, seed)
%SAMPLECANDIDATES Create deterministic, range-covering stage candidates.
%
% Row one is the current/default controller. Rows two and three are the
% all-lower and all-upper bounds. Remaining rows use a reproducible
% stratified random design without requiring Statistics Toolbox.

arguments
    stage_name (1, 1) string
    candidate_count (1, 1) double {mustBeInteger, mustBePositive}
    params (1, 1) struct
    ranges (1, 1) struct
    seed (1, 1) double {mustBeInteger, mustBeNonnegative}
end

if candidate_count < 3
    error("TVAC:CandidateCountTooSmall", ...
        "candidate_count must be at least 3 to include defaults and bounds.");
end

definition = tvac.tuneStageDefinition(stage_name);
names = definition.parameter_names;
parameter_count = numel(names);
values = zeros(candidate_count, parameter_count);
lower_bounds = zeros(1, parameter_count);
upper_bounds = zeros(1, parameter_count);
for j = 1:parameter_count
    name = names(j);
    if ~isfield(params, name) || ~isfield(ranges, name)
        error("TVAC:MissingTuningDefinition", ...
            "Missing current value or range for %s.", name);
    end
    bounds = double(ranges.(name));
    if numel(bounds) ~= 2 || any(~isfinite(bounds)) ...
            || bounds(1) > bounds(2)
        error("TVAC:InvalidTuningRange", ...
            "Range for %s must be finite [minimum maximum].", name);
    end
    lower_bounds(j) = bounds(1);
    upper_bounds(j) = bounds(2);
    values(1, j) = min(max(double(params.(name)), bounds(1)), bounds(2));
end
values(2, :) = lower_bounds;
values(3, :) = upper_bounds;

random_count = candidate_count - 3;
if random_count > 0
    stream = RandStream("mt19937ar", "Seed", seed);
    for j = 1:parameter_count
        bin_order = randperm(stream, random_count);
        jitter = rand(stream, random_count, 1);
        fractions = (bin_order(:) - 1 + jitter) / random_count;
        values(4:end, j) = lower_bounds(j) ...
            + fractions * (upper_bounds(j) - lower_bounds(j));
    end
end

candidates = array2table(values, "VariableNames", cellstr(names));
candidates = addvars(candidates, (1:candidate_count)', ...
    'Before', 1, 'NewVariableNames', "candidate_id");
end
