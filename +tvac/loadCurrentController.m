function controller_artifact = loadCurrentController(cfg)
%LOADCURRENTCONTROLLER Load the canonical tuned-controller artifact.

if nargin < 1
    cfg = tvac.defaultConfig();
end
if ~isfile(cfg.paths.current_controller)
    error("TVAC:MissingController", ...
        "No tuned controller found. Run tvac_tune first: %s", ...
        cfg.paths.current_controller);
end
loaded = load(cfg.paths.current_controller, "controller_artifact");
if ~isfield(loaded, "controller_artifact")
    error("TVAC:InvalidControllerArtifact", ...
        "Controller artifact does not contain controller_artifact: %s", ...
        cfg.paths.current_controller);
end
controller_artifact = loaded.controller_artifact;
end

