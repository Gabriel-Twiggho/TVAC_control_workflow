function raw = readRecordingTable(csv_path, role, cfg)
%READRECORDINGTABLE Read an HMI CSV and resolve supported column aliases.

try
    opts = detectImportOptions(csv_path, "VariableNamingRule", "preserve");
    T = readtable(csv_path, opts);
catch ME
    error("TVAC:UnreadableRecording", ...
        "Could not read CSV %s (%s).", csv_path, ME.message);
end

names = string(T.Properties.VariableNames);
time_column = pickColumn(names, cfg.columns.time);
reference_column = pickColumn(names, cfg.columns.reference);
heater_column = pickColumn(names, cfg.columns.heater);
cooler_column = pickColumn(names, cfg.columns.cooler);
reference_index_column = pickColumn(names, "ref_tc_idx");
fault_column = pickColumn(names, ["fault", "fault_mask", "tc_fault_mask"]);
comms_timeout_column = pickColumn(names, "temp_comms_timeout");

missing = strings(0, 1);
if time_column == ""
    missing(end + 1, 1) = ...
        "timestamp (" + strjoin(cfg.columns.time, ", ") + ")";
end
if reference_column == ""
    missing(end + 1, 1) = ...
        "reference temperature (" + ...
        strjoin(cfg.columns.reference, ", ") + ")";
end

role = string(role);
if role == "heating_fit" && heater_column == ""
    missing(end + 1, 1) = ...
        "heater duty (" + strjoin(cfg.columns.heater, ", ") + ")";
elseif role == "cooling_fit" && cooler_column == ""
    missing(end + 1, 1) = ...
        "cooling duty (" + strjoin(cfg.columns.cooler, ", ") + ")";
elseif role == "validation" && heater_column == "" && cooler_column == ""
    missing(end + 1, 1) = ...
        "at least one actuator duty (heater or cooling)";
end

if ~isempty(missing)
    error("TVAC:MissingRequiredColumn", ...
        "Recording %s is missing required field(s): %s", ...
        csv_path, strjoin(missing, "; "));
end

row_count = height(T);
raw = struct();
raw.row_count = row_count;
raw.time_column = time_column;
raw.reference_column = reference_column;
raw.heater_column = heater_column;
raw.cooler_column = cooler_column;
raw.reference_index_column = reference_index_column;
raw.fault_column = fault_column;
raw.comms_timeout_column = comms_timeout_column;
raw.time = numericColumn(T, time_column, csv_path);
raw.reference = numericColumn(T, reference_column, csv_path);

if heater_column == ""
    raw.heater = zeros(row_count, 1);
    raw.heater_present = false;
else
    raw.heater = numericColumn(T, heater_column, csv_path);
    raw.heater_present = true;
end
if cooler_column == ""
    raw.cooler = zeros(row_count, 1);
    raw.cooler_present = false;
else
    raw.cooler = numericColumn(T, cooler_column, csv_path);
    raw.cooler_present = true;
end

if reference_index_column == ""
    raw.reference_index = nan(row_count, 1);
    raw.reference_index_present = false;
else
    raw.reference_index = numericColumn( ...
        T, reference_index_column, csv_path);
    raw.reference_index_present = true;
end
if fault_column == ""
    raw.fault_mask = zeros(row_count, 1);
    raw.fault_present = false;
else
    raw.fault_mask = numericColumn(T, fault_column, csv_path);
    raw.fault_present = true;
end
if comms_timeout_column == ""
    raw.comms_timeout = zeros(row_count, 1);
    raw.comms_timeout_present = false;
else
    raw.comms_timeout = numericColumn( ...
        T, comms_timeout_column, csv_path);
    raw.comms_timeout_present = true;
end
end

function name = pickColumn(names, aliases)
name = "";
for k = 1:numel(aliases)
    index = find(strcmpi(names, aliases(k)), 1, "first");
    if ~isempty(index)
        name = names(index);
        return;
    end
end
end

function values = numericColumn(T, name, csv_path)
column = T.(char(name));
if isnumeric(column) || islogical(column)
    values = double(column);
elseif isduration(column)
    values = seconds(column);
elseif isdatetime(column)
    values = posixtime(column);
else
    text = lower(strtrim(string(column)));
    values = str2double(text);
    values(text == "true" | text == "yes" | text == "on") = 1;
    values(text == "false" | text == "no" | text == "off") = 0;
end
values = values(:);
if numel(values) ~= height(T)
    error("TVAC:InvalidColumn", ...
        "Column %s in %s could not be converted to one numeric value per row.", ...
        name, csv_path);
end
end
