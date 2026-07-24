function prepared = simulatePrepareModels(plant_models, sample_time_sec)
%SIMULATEPREPAREMODELS Normalize and discretize paired heat/cool models.

arguments
    plant_models (1, 1) struct
    sample_time_sec (1, 1) double {mustBeFinite, mustBePositive}
end

if isfield(plant_models, "prepared_for_tvac_simulation") ...
        && plant_models.prepared_for_tvac_simulation
    prepared = plant_models;
    if abs(prepared.sample_time_sec - sample_time_sec) > 1e-12
        error("TVAC:SampleTimeMismatch", ...
            "Prepared model sample time does not match controller sample time.");
    end
    return;
end

heat_model = selectModel(plant_models, ...
    ["heat_tf", "heating_tf", "heat"], "heating");
cool_model = selectModel(plant_models, ...
    ["cool_tf", "cooling_tf", "cool"], "cooling");

prepared = struct();
prepared.prepared_for_tvac_simulation = true;
prepared.sample_time_sec = sample_time_sec;
prepared.heat = tvac.simulatePreparePlant( ...
    heat_model, sample_time_sec, "heating");
prepared.cool = tvac.simulatePreparePlant( ...
    cool_model, sample_time_sec, "cooling");
end


function model = selectModel(container, aliases, label)
for alias = aliases
    if isfield(container, alias)
        model = container.(alias);
        return;
    end
end
error("TVAC:MissingPlant", ...
    "Saved plant_models does not contain the %s model (%s).", ...
    label, strjoin(aliases, ", "));
end
