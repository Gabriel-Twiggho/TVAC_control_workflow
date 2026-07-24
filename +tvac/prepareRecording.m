function records = prepareRecording(csv_path, recording_name, role, cfg)
%PREPARERECORDING Prepare trustworthy, contiguous experiments from one CSV.
%
% A source CSV can return multiple records. Rows with invalid reference
% health are removed, and interpolation never crosses those rows, large
% timestamp gaps, or a change of selected reference thermocouple.

raw = tvac.readRecordingTable(csv_path, role, cfg);
source_warnings = strings(0, 1);

if raw.row_count < cfg.quality.minimum_rows
    source_warnings(end + 1, 1) = sprintf( ...
        "Only %d raw rows; the configured minimum is %d.", ...
        raw.row_count, cfg.quality.minimum_rows);
end

[time_sec, time_units] = normalizeTime(raw.time, raw.time_column);
[u_heat, heater_units] = normalizeDuty( ...
    raw.heater, raw.heater_column, raw.heater_present);
[u_cool, cooler_units] = normalizeDuty( ...
    raw.cooler, raw.cooler_column, raw.cooler_present);

if role == "validation" && ~raw.heater_present
    source_warnings(end + 1, 1) = ...
        "No heater duty column was found; u_heat was set to zero.";
end
if role == "validation" && ~raw.cooler_present
    source_warnings(end + 1, 1) = ...
        "No cooling duty column was found; u_cool was set to zero.";
end

[fixed_reference_index, fixed_reference_label] = ...
    fixedReferenceChannel(raw.reference_column);
[reference_index, invalid_reference_index, generic_reference] = ...
    effectiveReferenceIndex(raw, fixed_reference_index);
[reference_fault, unmappable_fault] = selectedReferenceFaultMask( ...
    raw, reference_index, invalid_reference_index);
comms_timeout = raw.comms_timeout_present & ...
    isfinite(raw.comms_timeout) & raw.comms_timeout ~= 0;

comms_timeout_rows = nnz(comms_timeout);
reference_sensor_fault_rows = nnz(reference_fault);
invalid_reference_index_rows = nnz(invalid_reference_index);
invalid_reference = comms_timeout | reference_fault | ...
    invalid_reference_index;
invalid_reference_rows = nnz(invalid_reference);
unmappable_fault_rows = nnz(unmappable_fault);

if comms_timeout_rows > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d row(s) were excluded because temp_comms_timeout was " + ...
        "active; their reference temperature is not trustworthy.", ...
        comms_timeout_rows);
end
if reference_sensor_fault_rows > 0
    if isfinite(fixed_reference_index)
        source_warnings(end + 1, 1) = sprintf( ...
            "%d row(s) were excluded because fault bit %d for the " + ...
            "fixed %s reference column was set.", ...
            reference_sensor_fault_rows, fixed_reference_index, ...
            fixed_reference_label);
    else
        source_warnings(end + 1, 1) = sprintf( ...
            "%d row(s) were excluded because the fault bit for the " + ...
            "selected ref_tc_idx sensor was set.", ...
            reference_sensor_fault_rows);
    end
end
if invalid_reference_index_rows > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d row(s) were excluded because ref_tc_idx was not an " + ...
        "integer channel from 0 through 5.", ...
        invalid_reference_index_rows);
end
if unmappable_fault_rows > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d row(s) have a nonzero thermocouple fault bitmask but no " + ...
        "reference-channel mapping; those rows were retained because " + ...
        "the applicable fault bit could not be determined.", ...
        unmappable_fault_rows);
end

finite_required = isfinite(time_sec) & isfinite(raw.reference);
if raw.heater_present
    finite_required = finite_required & isfinite(u_heat);
end
if raw.cooler_present
    finite_required = finite_required & isfinite(u_cool);
end
dropped_nonfinite = nnz(~finite_required);
if dropped_nonfinite > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d row(s) with non-finite required values were excluded.", ...
        dropped_nonfinite);
end

finite_time_in_source_order = time_sec(isfinite(time_sec));
was_unsorted = any(diff(finite_time_in_source_order) < 0);
if was_unsorted
    source_warnings(end + 1, 1) = ...
        "Timestamps were not monotonic; rows were sorted by time.";
end

source_row = (1:raw.row_count).';
[time_sec, order] = sort(time_sec);
source_row = source_row(order);
y_ref = raw.reference(order);
u_heat = u_heat(order);
u_cool = u_cool(order);
reference_index = reference_index(order);
finite_required = finite_required(order);
invalid_reference = invalid_reference(order);

[time_sec, unique_index] = unique(time_sec, "last");
source_row = source_row(unique_index);
y_ref = y_ref(unique_index);
u_heat = u_heat(unique_index);
u_cool = u_cool(unique_index);
reference_index = reference_index(unique_index);
finite_required = finite_required(unique_index);
invalid_reference = invalid_reference(unique_index);

finite_unique_time = isfinite(time_sec);
duplicate_time_rows = nnz(isfinite(raw.time)) - nnz(finite_unique_time);
if duplicate_time_rows > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d duplicate-timestamp row(s) were removed (last value kept).", ...
        duplicate_time_rows);
end

if ~any(finite_unique_time)
    error("TVAC:UnusableRecording", ...
        "Recording %s has no finite timestamps.", csv_path);
end
source_time_origin = min(time_sec(finite_unique_time));
source_t_sec = time_sec - source_time_origin;
valid = finite_unique_time & finite_required & ~invalid_reference;

channel_switch_count = 0;
if generic_reference && raw.reference_index_present
    observed_channels = reference_index(isfinite(reference_index));
    if numel(observed_channels) > 1
        channel_switch_count = nnz(diff(observed_channels) ~= 0);
    end
    if channel_switch_count > 0
        source_warnings(end + 1, 1) = sprintf( ...
            "Selected ref_tc_idx changes %d time(s). The CSV is split " + ...
            "into stable-reference-channel experiments.", ...
            channel_switch_count);
    end
end

valid_index = find(valid);
if numel(valid_index) < 2
    error("TVAC:UnusableRecording", ...
        "Recording %s has fewer than two trustworthy rows.", csv_path);
end

source_valid_intervals = diff(source_t_sec(valid_index));
source_large_gap_count = nnz( ...
    source_valid_intervals > cfg.quality.large_gap_sec);
if source_large_gap_count > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d gap(s) between trustworthy rows exceed %.3g seconds. " + ...
        "Experiments are split at those gaps (largest %.3g s).", ...
        source_large_gap_count, cfg.quality.large_gap_sec, ...
        max(source_valid_intervals));
end

[candidate_segments, boundary_reasons] = contiguousSegments( ...
    valid_index, source_t_sec, reference_index, generic_reference, ...
    cfg.quality.large_gap_sec);
[usable_segments, usable_reasons, skipped_segment_count] = ...
    usableSegments(candidate_segments, boundary_reasons, ...
    source_t_sec, cfg.sample_time_sec);

if isempty(usable_segments)
    error("TVAC:UnusableRecording", ...
        "Recording %s has no contiguous trustworthy segment long " + ...
        "enough for the %.3g second sample time.", ...
        csv_path, cfg.sample_time_sec);
end
if skipped_segment_count > 0
    source_warnings(end + 1, 1) = sprintf( ...
        "%d trustworthy fragment(s) were skipped because they had " + ...
        "fewer than two rows or were shorter than %.3g seconds.", ...
        skipped_segment_count, cfg.sample_time_sec);
end

segment_count = numel(usable_segments);
requires_segment_names = segment_count > 1 || ...
    invalid_reference_rows > 0 || dropped_nonfinite > 0 || ...
    source_large_gap_count > 0 || channel_switch_count > 0 || ...
    skipped_segment_count > 0;
if requires_segment_names
    source_warnings(end + 1, 1) = sprintf( ...
        "Source CSV produced %d separate contiguous experiment(s); " + ...
        "they must not be concatenated end-to-end.", segment_count);
end

total_trustworthy_rows = nnz(valid);
records = repmat(emptyRecord(), segment_count, 1);
for segment_index = 1:segment_count
    indices = usable_segments{segment_index};
    channel_index = stableChannel(reference_index(indices));
    segment_name = makeSegmentName(recording_name, segment_index, ...
        segment_count, channel_index, requires_segment_names);
    segment_warnings = source_warnings;
    if segment_count > 1
        segment_warnings(end + 1, 1) = sprintf( ...
            "This is contiguous segment %d of %d; boundary before: %s.", ...
            segment_index, segment_count, ...
            usable_reasons(segment_index)); %#ok<AGROW>
    end

    records(segment_index) = makeRecord( ...
        csv_path, segment_name, recording_name, role, cfg, raw, ...
        time_units, heater_units, cooler_units, source_row(indices), ...
        source_t_sec(indices), y_ref(indices), u_heat(indices), ...
        u_cool(indices), channel_index, segment_index, segment_count, ...
        usable_reasons(segment_index), segment_warnings, ...
        raw.row_count, total_trustworthy_rows, dropped_nonfinite, ...
        duplicate_time_rows, was_unsorted, comms_timeout_rows, ...
        reference_sensor_fault_rows, invalid_reference_index_rows, ...
        invalid_reference_rows, unmappable_fault_rows, ...
        channel_switch_count, source_large_gap_count);
end

for k = 1:numel(source_warnings)
    warning("TVAC:DataQuality", "%s: %s", ...
        records(1).source_name, source_warnings(k));
end
end

function record = makeRecord(csv_path, segment_name, recording_name, ...
        role, cfg, raw, time_units, heater_units, cooler_units, ...
        source_rows, source_t_sec, y_ref, u_heat, u_cool, channel_index, ...
        segment_index, segment_count, boundary_reason, warnings_list, ...
        raw_row_count, total_trustworthy_rows, dropped_nonfinite, ...
        duplicate_time_rows, was_unsorted, comms_timeout_rows, ...
        reference_sensor_fault_rows, invalid_reference_index_rows, ...
        invalid_reference_rows, unmappable_fault_rows, ...
        channel_switch_count, source_large_gap_count)

segment_t = source_t_sec - source_t_sec(1);
target_t = (0:cfg.sample_time_sec:segment_t(end)).';
resampled_ref = interp1(segment_t, y_ref, target_t, "linear");
resampled_heat = interp1(segment_t, u_heat, target_t, "previous");
resampled_cool = interp1(segment_t, u_cool, target_t, "previous");
resampled_source_t = target_t + source_t_sec(1);
initial_temp_c = resampled_ref(1);

z = [];
y_model = zeros(0, 1);
if role == "heating_fit"
    y_model = resampled_ref - initial_temp_c;
    z = makeIddata(y_model, resampled_heat, cfg.sample_time_sec, ...
        segment_name, "u_heat", "y_ref_temp_rise", "heating");
elseif role == "cooling_fit"
    y_model = initial_temp_c - resampled_ref;
    z = makeIddata(y_model, resampled_cool, cfg.sample_time_sec, ...
        segment_name, "u_cool", "y_ref_temp_drop", "cooling");
end

intervals = diff(segment_t);
duration_sec = segment_t(end);
if numel(source_rows) < cfg.quality.minimum_rows
    warnings_list(end + 1, 1) = sprintf( ...
        "Segment has %d trustworthy raw rows; configured minimum is %d.", ...
        numel(source_rows), cfg.quality.minimum_rows);
end
if duration_sec < cfg.quality.minimum_duration_sec
    warnings_list(end + 1, 1) = sprintf( ...
        "Segment duration is %.3g seconds; configured minimum is %.3g seconds.", ...
        duration_sec, cfg.quality.minimum_duration_sec);
end

abrupt_count = nnz(abs(diff(y_ref)) > ...
    cfg.quality.abrupt_temp_step_c);
if abrupt_count > 0
    warnings_list(end + 1, 1) = sprintf( ...
        "%d reference-temperature step(s) exceed %.3g C in this segment.", ...
        abrupt_count, cfg.quality.abrupt_temp_step_c);
end
if any(y_ref < cfg.quality.reference_min_c | ...
        y_ref > cfg.quality.reference_max_c)
    warnings_list(end + 1, 1) = sprintf( ...
        "Reference temperature leaves the configured range [%.3g, %.3g] C.", ...
        cfg.quality.reference_min_c, cfg.quality.reference_max_c);
end
if any(u_heat < 0 | u_heat > 1)
    warnings_list(end + 1, 1) = ...
        "Normalized heater duty leaves the expected 0-to-1 range.";
end
if any(u_cool < 0 | u_cool > 1)
    warnings_list(end + 1, 1) = ...
        "Normalized cooling duty leaves the expected 0-to-1 range.";
end

simultaneous_actuator_rows = nnz(u_heat > 1e-6 & u_cool > 1e-6);
if simultaneous_actuator_rows > 0
    warnings_list(end + 1, 1) = sprintf( ...
        "Heating and cooling are simultaneously active in %d row(s).", ...
        simultaneous_actuator_rows);
end
if role == "heating_fit" && any(u_cool > 1e-6)
    warnings_list(end + 1, 1) = ...
        "Cooling is active in a heating-fit recording.";
elseif role == "cooling_fit" && any(u_heat > 1e-6)
    warnings_list(end + 1, 1) = ...
        "Heating is active in a cooling-fit recording.";
end

quality = struct();
quality.raw_rows = raw_row_count;
quality.usable_rows = numel(source_rows);
quality.source_usable_rows = total_trustworthy_rows;
quality.unique_rows = numel(source_rows);
quality.resampled_rows = numel(target_t);
quality.dropped_nonfinite_rows = dropped_nonfinite;
quality.comms_timeout_rows = comms_timeout_rows;
quality.reference_sensor_fault_rows = reference_sensor_fault_rows;
quality.invalid_reference_index_rows = invalid_reference_index_rows;
quality.invalid_reference_rows = invalid_reference_rows;
quality.unmappable_fault_rows = unmappable_fault_rows;
quality.duplicate_time_rows = duplicate_time_rows;
quality.was_unsorted = was_unsorted;
quality.duration_sec = duration_sec;
quality.min_interval_sec = min(intervals);
quality.median_interval_sec = median(intervals);
quality.max_interval_sec = max(intervals);
quality.large_gap_count = nnz(intervals > cfg.quality.large_gap_sec);
quality.source_large_gap_count = source_large_gap_count;
quality.reference_channel_switch_count = channel_switch_count;
quality.abrupt_temp_step_count = abrupt_count;
quality.reference_min_c = min(y_ref);
quality.reference_max_c = max(y_ref);
quality.heater_min = min(u_heat);
quality.heater_max = max(u_heat);
quality.cooler_min = min(u_cool);
quality.cooler_max = max(u_cool);
quality.simultaneous_actuator_rows = simultaneous_actuator_rows;

[~, source_stem, source_ext] = fileparts(csv_path);
record = emptyRecord();
record.name = string(segment_name);
record.source_name = string(source_stem) + string(source_ext);
record.role = string(role);
record.source_csv = portableSourcePath(csv_path, cfg.root_dir);
record.source_recording_name = string(recording_name);
record.segment_index = segment_index;
record.segment_count = segment_count;
record.segment_reason_before = string(boundary_reason);
record.source_row_start = source_rows(1);
record.source_row_end = source_rows(end);
record.source_time_start_sec = source_t_sec(1);
record.source_time_end_sec = source_t_sec(end);
record.reference_channel_index = channel_index;
record.reference_channel = channelLabel(channel_index);
record.time_column = raw.time_column;
record.reference_column = raw.reference_column;
record.heater_column = raw.heater_column;
record.cooler_column = raw.cooler_column;
record.reference_index_column = raw.reference_index_column;
record.fault_column = raw.fault_column;
record.comms_timeout_column = raw.comms_timeout_column;
record.time_units = time_units;
record.heater_units = heater_units;
record.cooler_units = cooler_units;
record.t = target_t;
record.t_sec = target_t;
record.source_t_sec = resampled_source_t;
record.u_heat = resampled_heat;
record.u_cool = resampled_cool;
record.y_ref = resampled_ref;
record.initial = initial_temp_c;
record.initial_temp_c = initial_temp_c;
record.y_model = y_model;
record.z_iddata = z;
record.workspace_variable = "";
record.warnings = warnings_list;
record.quality = quality;
end

function [segments, boundary_reasons] = contiguousSegments( ...
        valid_index, source_t_sec, reference_index, generic_reference, ...
        large_gap_sec)
starts = 1;
reasons = "source_start";
for k = 2:numel(valid_index)
    previous = valid_index(k - 1);
    current = valid_index(k);
    reason = "";
    if current ~= previous + 1
        reason = "excluded_rows";
    elseif source_t_sec(current) - source_t_sec(previous) > large_gap_sec
        reason = "large_timestamp_gap";
    elseif generic_reference && ...
            ~sameChannel(reference_index(previous), ...
            reference_index(current))
        reason = "reference_channel_changed";
    end
    if reason ~= ""
        starts(end + 1) = k; %#ok<AGROW>
        reasons(end + 1) = reason; %#ok<AGROW>
    end
end

ends = [starts(2:end) - 1, numel(valid_index)];
segments = cell(numel(starts), 1);
boundary_reasons = strings(numel(starts), 1);
for k = 1:numel(starts)
    segments{k} = valid_index(starts(k):ends(k));
    boundary_reasons(k) = reasons(k);
end
end

function [usable, reasons, skipped_count] = usableSegments( ...
        candidates, candidate_reasons, source_t_sec, sample_time_sec)
usable = cell(0, 1);
reasons = strings(0, 1);
skipped_count = 0;
pending_reason = "";
for k = 1:numel(candidates)
    indices = candidates{k};
    is_usable = numel(indices) >= 2 && ...
        source_t_sec(indices(end)) - source_t_sec(indices(1)) >= ...
        sample_time_sec;
    if is_usable
        reason = candidate_reasons(k);
        if pending_reason ~= ""
            reason = pending_reason + "+" + reason;
            pending_reason = "";
        end
        usable{end + 1, 1} = indices; %#ok<AGROW>
        reasons(end + 1, 1) = reason; %#ok<AGROW>
    else
        skipped_count = skipped_count + 1;
        if pending_reason == ""
            pending_reason = candidate_reasons(k);
        else
            pending_reason = pending_reason + "+" + candidate_reasons(k);
        end
    end
end
end

function [fixed_index, label] = fixedReferenceChannel(column_name)
text = char(lower(string(column_name)));
token = regexp(text, '^tc(\d+)(?:_|$)', 'tokens', 'once');
if isempty(token)
    fixed_index = NaN;
    label = "";
else
    fixed_index = str2double(token{1});
    label = "tc" + fixed_index;
end
end

function [reference_index, invalid_index, generic_reference] = ...
        effectiveReferenceIndex(raw, fixed_reference_index)
if isfinite(fixed_reference_index)
    reference_index = repmat(fixed_reference_index, raw.row_count, 1);
    invalid_index = false(raw.row_count, 1);
    generic_reference = false;
    return;
end

generic_reference = true;
if ~raw.reference_index_present
    reference_index = nan(raw.row_count, 1);
    invalid_index = false(raw.row_count, 1);
    return;
end

reference_index = double(raw.reference_index(:));
invalid_index = ~isfinite(reference_index) | ...
    reference_index ~= floor(reference_index) | ...
    reference_index < 0 | reference_index > 5;
end

function [reference_fault, unmappable_fault] = ...
        selectedReferenceFaultMask(raw, reference_index, invalid_index)
reference_fault = false(raw.row_count, 1);
unmappable_fault = false(raw.row_count, 1);
if ~raw.fault_present
    return;
end

fault_mask = double(raw.fault_mask(:));
fault_nonzero = isfinite(fault_mask) & fault_mask ~= 0;
valid_fault = isfinite(fault_mask) & fault_mask >= 0 & ...
    fault_mask == floor(fault_mask);
valid_index = isfinite(reference_index) & ~invalid_index;
mappable = valid_fault & valid_index;
reference_fault(mappable) = mod( ...
    floor(fault_mask(mappable) ./ ...
    (2 .^ reference_index(mappable))), 2) ~= 0;
% Invalid indices are excluded separately. "Unmappable" is reserved for
% older schemas that have a fault mask but no reference-index column.
unmappable_fault = fault_nonzero & ~mappable & ~invalid_index;
end

function tf = sameChannel(first, second)
tf = (isnan(first) && isnan(second)) || first == second;
end

function value = stableChannel(values)
finite_values = unique(values(isfinite(values)));
if isempty(finite_values)
    value = NaN;
elseif isscalar(finite_values)
    value = finite_values(1);
else
    error("TVAC:MixedReferenceSegment", ...
        "Internal error: a segment contains multiple reference channels.");
end
end

function name = makeSegmentName(recording_name, segment_index, ...
        segment_count, channel_index, use_segment_name)
if ~use_segment_name && segment_count == 1
    name = string(recording_name);
    return;
end
name = string(recording_name) + "_seg" + ...
    compose("%02d", segment_index) + "_" + channelLabel(channel_index);
name = tvac.sanitizeName(name);
end

function value = channelLabel(channel_index)
if isfinite(channel_index)
    value = "tc" + channel_index;
else
    value = "ref_unknown";
end
end

function [time_sec, units] = normalizeTime(values, column_name)
name = lower(string(column_name));
values = double(values(:));
if contains(name, "ms")
    time_sec = values / 1000;
    units = "milliseconds";
    return;
end

finite_values = values(isfinite(values));
positive_intervals = diff(sort(finite_values));
positive_intervals = positive_intervals(positive_intervals > 0);
if ~isempty(positive_intervals) && median(positive_intervals) > 10
    time_sec = values / 1000;
    units = "milliseconds_inferred";
else
    time_sec = values;
    units = "seconds";
end
end

function [duty, units] = normalizeDuty(values, column_name, present)
values = double(values(:));
if ~present
    duty = values;
    units = "absent_assumed_zero";
    return;
end

name = lower(string(column_name));
finite_values = abs(values(isfinite(values)));
if contains(name, "pct") || ...
        (~isempty(finite_values) && max(finite_values) > 1.5)
    duty = values / 100;
    units = "percent_converted_to_fraction";
else
    duty = values;
    units = "fraction";
end
end

function z = makeIddata(y, u, sample_time, recording_name, ...
        input_name, output_name, direction)
z = iddata(y, u, sample_time, ...
    "InputName", input_name, ...
    "OutputName", output_name, ...
    "InputUnit", "0_to_1", ...
    "OutputUnit", "degC_delta", ...
    "TimeUnit", "seconds");
z.Name = string(recording_name) + "_" + direction + "_fit";
z.ExperimentName = string(recording_name);
end

function value = portableSourcePath(path_value, root_dir)
path_value = string(path_value);
root_dir = string(root_dir);
prefix = root_dir + string(filesep);
if startsWith(lower(path_value), lower(prefix))
    value = extractAfter(path_value, strlength(prefix));
else
    value = path_value;
end
value = replace(value, "\", "/");
end

function record = emptyRecord()
record = struct( ...
    "name", "", ...
    "source_name", "", ...
    "role", "", ...
    "source_csv", "", ...
    "source_recording_name", "", ...
    "segment_index", 0, ...
    "segment_count", 0, ...
    "segment_reason_before", "", ...
    "source_row_start", NaN, ...
    "source_row_end", NaN, ...
    "source_time_start_sec", NaN, ...
    "source_time_end_sec", NaN, ...
    "reference_channel_index", NaN, ...
    "reference_channel", "", ...
    "time_column", "", ...
    "reference_column", "", ...
    "heater_column", "", ...
    "cooler_column", "", ...
    "reference_index_column", "", ...
    "fault_column", "", ...
    "comms_timeout_column", "", ...
    "time_units", "", ...
    "heater_units", "", ...
    "cooler_units", "", ...
    "t", zeros(0, 1), ...
    "t_sec", zeros(0, 1), ...
    "source_t_sec", zeros(0, 1), ...
    "u_heat", zeros(0, 1), ...
    "u_cool", zeros(0, 1), ...
    "y_ref", zeros(0, 1), ...
    "initial", NaN, ...
    "initial_temp_c", NaN, ...
    "y_model", zeros(0, 1), ...
    "z_iddata", [], ...
    "workspace_variable", "", ...
    "warnings", strings(0, 1), ...
    "quality", struct());
end
