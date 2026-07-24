function plant_models = tvac_save_models(tf_heat, tf_cool)
%TVAC_SAVE_MODELS Validate and save the paired heating and cooling plants.
%
% Example:
%   tvac_save_models(tf_heat, tf_cool)
%
% The two inputs may be Control System Toolbox LTI models or linear System
% Identification Toolbox models. Both are saved as canonical SISO transfer
% functions for the rest of the workflow.

if nargin ~= 2
    error("TVAC:ModelArguments", ...
        "Supply both identified models: tvac_save_models(tf_heat, tf_cool)");
end

cfg = tvac.defaultConfig();
tvac.ensureDirectories(cfg);

heat_variable = string(inputname(1));
cool_variable = string(inputname(2));
if strlength(heat_variable) == 0
    heat_variable = "<expression>";
end
if strlength(cool_variable) == 0
    cool_variable = "<expression>";
end
[heat_tf, heat_info] = tvac.validatePlantModel(tf_heat, "heat");
[cool_tf, cool_info] = tvac.validatePlantModel(tf_cool, "cool");

stamp = string(tvac.timestampLabel());
archive_path = uniqueArchivePath(cfg.dirs.model_artifacts, stamp);

plant_models = struct();
plant_models.schema_version = 1;
plant_models.saved_at = string(datetime("now", ...
    "Format", "yyyy-MM-dd'T'HH:mm:ssXXX"));
plant_models.heat_tf = heat_tf;
plant_models.cool_tf = cool_tf;
% Friendly aliases are retained while heat_tf/cool_tf remain the shared
% workflow contract.
plant_models.heat = heat_tf;
plant_models.cool = cool_tf;
plant_models.heat_info = heat_info;
plant_models.cool_info = cool_info;
plant_models.provenance = makeProvenance(cfg, archive_path);
plant_models.provenance.heat_workspace_variable = heat_variable;
plant_models.provenance.cool_workspace_variable = cool_variable;

save(archive_path, "plant_models");
save(cfg.paths.current_models, "plant_models");

fprintf("\nTVAC plant models saved.\n");
fprintf("  Current: %s\n", cfg.paths.current_models);
fprintf("  Archive: %s\n", archive_path);
fprintf("  Heating: DC gain %.6g, Ts %.6g s\n", ...
    plant_models.heat_info.dc_gain, plant_models.heat_info.sample_time_sec);
fprintf("  Cooling: DC gain %.6g, Ts %.6g s\n\n", ...
    plant_models.cool_info.dc_gain, plant_models.cool_info.sample_time_sec);
fprintf("Next step: tvac_validate\n\n");
end

function provenance = makeProvenance(cfg, archive_path)
provenance = struct();
provenance.saved_by = "tvac_save_models";
provenance.matlab_version = string(version);
provenance.current_model_path = ...
    tvac.projectRelativePath(cfg.paths.current_models);
provenance.archive_model_path = tvac.projectRelativePath(archive_path);
provenance.data_artifact_path = ...
    tvac.projectRelativePath(cfg.paths.current_data);
provenance.data_artifact_present = isfile(cfg.paths.current_data);
provenance.data_artifact_modified_at = "";

if provenance.data_artifact_present
    details = dir(cfg.paths.current_data);
    if ~isempty(details)
        provenance.data_artifact_modified_at = ...
            string(datetime(details.datenum, "ConvertFrom", "datenum", ...
            "Format", "yyyy-MM-dd'T'HH:mm:ssXXX"));
    end
end
end

function archive_path = uniqueArchivePath(folder, stamp)
base = "plant_models_" + stamp;
archive_path = fullfile(folder, base + ".mat");
counter = 2;
while isfile(archive_path)
    archive_path = fullfile(folder, base + "_" + counter + ".mat");
    counter = counter + 1;
end
end
