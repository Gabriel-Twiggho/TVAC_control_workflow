function label = timestampLabel()
%TIMESTAMPLABEL Return a filesystem-safe local timestamp.

label = char(datetime("now", "Format", "yyyyMMdd_HHmmss"));
end

