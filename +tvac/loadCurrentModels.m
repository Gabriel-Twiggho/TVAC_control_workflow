function plant_models = loadCurrentModels(cfg)
%LOADCURRENTMODELS Load the canonical paired plant-model artifact.

if nargin < 1
    cfg = tvac.defaultConfig();
end
if ~isfile(cfg.paths.current_models)
    error("TVAC:MissingModels", ...
        "No saved plant models found. Run tvac_save_models first: %s", ...
        cfg.paths.current_models);
end
loaded = load(cfg.paths.current_models, "plant_models");
if ~isfield(loaded, "plant_models")
    error("TVAC:InvalidModelArtifact", ...
        "Model artifact does not contain plant_models: %s", ...
        cfg.paths.current_models);
end
plant_models = loaded.plant_models;
end

