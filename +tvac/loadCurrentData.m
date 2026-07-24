function tvac_data = loadCurrentData(cfg)
%LOADCURRENTDATA Load the canonical imported-data artifact.

if nargin < 1
    cfg = tvac.defaultConfig();
end
if ~isfile(cfg.paths.current_data)
    error("TVAC:MissingData", ...
        "No imported data found. Run tvac_import first: %s", ...
        cfg.paths.current_data);
end
loaded = load(cfg.paths.current_data, "tvac_data");
if ~isfield(loaded, "tvac_data")
    error("TVAC:InvalidDataArtifact", ...
        "Data artifact does not contain tvac_data: %s", ...
        cfg.paths.current_data);
end
tvac_data = loaded.tvac_data;
end

