function [plant_tf, info] = validatePlantModel(candidate, role)
%VALIDATEPLANTMODEL Validate and canonicalize one identified TVAC plant.
%
% The returned model is an ordinary Control System Toolbox transfer
% function. Continuous- or discrete-time models and finite transport
% delays are supported.

arguments
    candidate
    role (1, 1) string {mustBeMember(role, ["heat", "cool"])}
end

if isnumeric(candidate) || islogical(candidate) || ~isscalar(candidate)
    error("TVAC:InvalidPlantModel", ...
        "The %s model must be a scalar LTI or System Identification model object.", ...
        role);
end

is_control_model = isa(candidate, "DynamicSystem") || isa(candidate, "lti");
is_identified_model = isa(candidate, "idmodel");
if ~(is_control_model || is_identified_model)
    error("TVAC:InvalidPlantModel", ...
        "The %s model has unsupported class '%s'. Supply a SISO LTI or idmodel object.", ...
        role, class(candidate));
end

model_size = size(candidate);
if numel(model_size) < 2 || model_size(1) ~= 1 || model_size(2) ~= 1
    error("TVAC:InvalidPlantModel", ...
        "The %s model must have exactly one output and one input.", role);
end

try
    plant_tf = tf(candidate);
catch ME
    error("TVAC:InvalidPlantModel", ...
        "Could not convert the %s model (%s) to a Control System Toolbox transfer function: %s", ...
        role, class(candidate), ME.message);
end

if size(plant_tf, 1) ~= 1 || size(plant_tf, 2) ~= 1
    error("TVAC:InvalidPlantModel", ...
        "The converted %s model is not SISO.", role);
end

if plant_tf.Ts < 0
    error("TVAC:UnspecifiedPlantSampleTime", ...
        "The %s model is discrete-time but its sample time is unspecified " + ...
        "(Ts = -1). Set the model sample time explicitly before saving, " + ...
        "for example: model.Ts = 1.", role);
end

try
    model_is_proper = isproper(plant_tf);
catch ME
    error("TVAC:PlantCausalityCheckFailed", ...
        "Could not verify that the %s model is causal/proper: %s", ...
        role, ME.message);
end
if ~isscalar(model_is_proper) || ~model_is_proper
    error("TVAC:ImproperPlantModel", ...
        "The %s model is improper/non-causal (its numerator order exceeds " + ...
        "its denominator order). Fit or select a proper transfer function " + ...
        "before saving.", role);
end

validateDelays(plant_tf, role);
total_delay = totalDelay(plant_tf);

try
    [~, ~, ~, direct_term] = ssdata(ss(plant_tf));
catch ME
    error("TVAC:PlantCausalityCheckFailed", ...
        "Could not inspect direct feedthrough in the %s model: %s", ...
        role, ME.message);
end
if any(abs(direct_term(:)) > 1e-12) && total_delay <= 1e-12
    error("TVAC:DirectFeedthroughPlantModel", ...
        "The %s thermal model has direct feedthrough (nonzero D). Select " + ...
        "a strictly proper model so an actuator command cannot change " + ...
        "temperature instantaneously.", role);
end

if ~isstable(plant_tf)
    error("TVAC:UnstablePlantModel", ...
        "The %s model is unstable. Fit or select a stable plant model before saving.", ...
        role);
end

steady_gain = dcgain(plant_tf);
if ~isnumeric(steady_gain) || ~isscalar(steady_gain) || ...
        ~isreal(steady_gain) || ~isfinite(steady_gain) || steady_gain <= 0
    error("TVAC:InvalidPlantGain", ...
        "The %s model must have a finite, real, positive DC gain.", role);
end

if role == "heat"
    canonical_name = "TVAC heating plant";
    input_name = "u_heat";
    output_name = "y_ref_temp_rise";
else
    canonical_name = "TVAC cooling plant";
    input_name = "u_cool";
    output_name = "y_ref_temp_drop";
end

plant_tf.Name = char(canonical_name);
plant_tf.InputName = {char(input_name)};
plant_tf.OutputName = {char(output_name)};

info = struct();
info.role = role;
info.original_class = string(class(candidate));
info.saved_class = string(class(plant_tf));
info.name = canonical_name;
info.input_name = input_name;
info.output_name = output_name;
info.sample_time_sec = plant_tf.Ts;
info.dc_gain = steady_gain;
info.stable = true;
info.pole_count = numel(pole(plant_tf));
info.zero_count = numel(zero(plant_tf));
info.delay = delayMetadata(plant_tf);
end

function value = totalDelay(model)
value = 0;
delay_fields = ["InputDelay", "OutputDelay", "IODelay"];
for k = 1:numel(delay_fields)
    field_name = delay_fields(k);
    if isprop(model, field_name)
        delay_value = model.(field_name);
        if ~isempty(delay_value)
            value = value + sum(double(delay_value(:)));
        end
    end
end
end

function validateDelays(model, role)
delay_fields = ["InputDelay", "OutputDelay", "IODelay"];
for k = 1:numel(delay_fields)
    field_name = delay_fields(k);
    if ~isprop(model, field_name)
        continue;
    end
    values = model.(field_name);
    if isempty(values)
        continue;
    end
    if ~isnumeric(values) || ~isreal(values) || ...
            any(~isfinite(values(:))) || any(values(:) < 0)
        error("TVAC:InvalidPlantDelay", ...
            "The %s model has a non-finite, complex, or negative %s.", ...
            role, field_name);
    end
end
end

function metadata = delayMetadata(model)
metadata = struct("input", [], "output", [], "io", []);
if isprop(model, "InputDelay")
    metadata.input = model.InputDelay;
end
if isprop(model, "OutputDelay")
    metadata.output = model.OutputDelay;
end
if isprop(model, "IODelay")
    metadata.io = model.IODelay;
end
end
