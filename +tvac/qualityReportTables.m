function [summary, warning_details] = qualityReportTables( ...
        heating, cooling, validation)
%QUALITYREPORTTABLES Create portable CSV summaries of an import.

records = [heating(:); cooling(:); validation(:)];
count = numel(records);

name = strings(count, 1);
role = strings(count, 1);
source_csv = strings(count, 1);
source_recording = strings(count, 1);
segment_index = zeros(count, 1);
segment_count = zeros(count, 1);
segment_reason_before = strings(count, 1);
source_time_start_sec = zeros(count, 1);
source_time_end_sec = zeros(count, 1);
reference_channel = strings(count, 1);
time_column = strings(count, 1);
reference_column = strings(count, 1);
heater_column = strings(count, 1);
cooler_column = strings(count, 1);
source_raw_rows = zeros(count, 1);
usable_rows = zeros(count, 1);
unique_rows = zeros(count, 1);
resampled_rows = zeros(count, 1);
duration_sec = zeros(count, 1);
initial_temp_c = zeros(count, 1);
heater_min = zeros(count, 1);
heater_max = zeros(count, 1);
cooler_min = zeros(count, 1);
cooler_max = zeros(count, 1);
source_comms_timeout_rows = zeros(count, 1);
source_reference_sensor_fault_rows = zeros(count, 1);
source_invalid_reference_index_rows = zeros(count, 1);
source_invalid_reference_rows = zeros(count, 1);
source_unmappable_fault_rows = zeros(count, 1);
large_gap_count = zeros(count, 1);
source_large_gap_count = zeros(count, 1);
source_reference_channel_switch_count = zeros(count, 1);
abrupt_temp_step_count = zeros(count, 1);
warning_count = zeros(count, 1);
warnings = strings(count, 1);

warning_record = strings(0, 1);
warning_role = strings(0, 1);
warning_source = strings(0, 1);
warning_message = strings(0, 1);

for k = 1:count
    record = records(k);
    q = record.quality;
    name(k) = record.name;
    role(k) = record.role;
    source_csv(k) = record.source_csv;
    source_recording(k) = record.source_recording_name;
    segment_index(k) = record.segment_index;
    segment_count(k) = record.segment_count;
    segment_reason_before(k) = record.segment_reason_before;
    source_time_start_sec(k) = record.source_time_start_sec;
    source_time_end_sec(k) = record.source_time_end_sec;
    reference_channel(k) = record.reference_channel;
    time_column(k) = record.time_column;
    reference_column(k) = record.reference_column;
    heater_column(k) = record.heater_column;
    cooler_column(k) = record.cooler_column;
    source_raw_rows(k) = q.raw_rows;
    usable_rows(k) = q.usable_rows;
    unique_rows(k) = q.unique_rows;
    resampled_rows(k) = q.resampled_rows;
    duration_sec(k) = q.duration_sec;
    initial_temp_c(k) = record.initial_temp_c;
    heater_min(k) = q.heater_min;
    heater_max(k) = q.heater_max;
    cooler_min(k) = q.cooler_min;
    cooler_max(k) = q.cooler_max;
    source_comms_timeout_rows(k) = q.comms_timeout_rows;
    source_reference_sensor_fault_rows(k) = ...
        q.reference_sensor_fault_rows;
    source_invalid_reference_index_rows(k) = ...
        q.invalid_reference_index_rows;
    source_invalid_reference_rows(k) = q.invalid_reference_rows;
    source_unmappable_fault_rows(k) = q.unmappable_fault_rows;
    large_gap_count(k) = q.large_gap_count;
    source_large_gap_count(k) = q.source_large_gap_count;
    source_reference_channel_switch_count(k) = ...
        q.reference_channel_switch_count;
    abrupt_temp_step_count(k) = q.abrupt_temp_step_count;
    warning_count(k) = numel(record.warnings);
    warnings(k) = strjoin(record.warnings, " | ");

    for j = 1:numel(record.warnings)
        warning_record(end + 1, 1) = record.name; %#ok<AGROW>
        warning_role(end + 1, 1) = record.role; %#ok<AGROW>
        warning_source(end + 1, 1) = record.source_csv; %#ok<AGROW>
        warning_message(end + 1, 1) = record.warnings(j); %#ok<AGROW>
    end
end

summary = table(name, role, source_csv, source_recording, segment_index, ...
    segment_count, segment_reason_before, source_time_start_sec, ...
    source_time_end_sec, reference_channel, time_column, reference_column, ...
    heater_column, cooler_column, source_raw_rows, usable_rows, unique_rows, ...
    resampled_rows, duration_sec, initial_temp_c, heater_min, heater_max, ...
    cooler_min, cooler_max, source_comms_timeout_rows, ...
    source_reference_sensor_fault_rows, ...
    source_invalid_reference_index_rows, ...
    source_invalid_reference_rows, source_unmappable_fault_rows, ...
    large_gap_count, source_large_gap_count, ...
    source_reference_channel_switch_count, ...
    abrupt_temp_step_count, warning_count, warnings);

warning_details = table(warning_record, warning_role, warning_source, ...
    warning_message, 'VariableNames', ...
    {'recording', 'role', 'source_csv', 'warning'});
end
