function plant = simulatePreparePlant(model, sample_time_sec, label)
%SIMULATEPREPAREPLANT Convert one SISO plant model to a simulation form.
%
% The saved models describe positive temperature rise/drop. Pure input,
% output, and I/O delays are represented by an explicit sample FIFO so they
% are not lost. The complete model is discretized/resampled first. This
% matters for continuous fractional delays: c2d folds the fractional part
% into the discrete numerator and leaves an integer delay for the FIFO.

arguments
    model
    sample_time_sec (1, 1) double {mustBeFinite, mustBePositive}
    label (1, 1) string = "plant"
end

if size(model, 1) ~= 1 || size(model, 2) ~= 1
    error("TVAC:InvalidPlant", "%s model must be SISO.", label);
end
if ~isstable(model)
    error("TVAC:InvalidPlant", "%s model must be stable.", label);
end
model_gain = real(dcgain(model));
if ~isscalar(model_gain) || ~isfinite(model_gain) || model_gain <= 0
    error("TVAC:InvalidPlant", ...
        "%s model must have a finite positive DC gain.", label);
end

model_ts = model.Ts;
if model_ts < 0
    error("TVAC:InvalidPlant", ...
        "%s model has unspecified sample time.", label);
end

if model_ts == 0
    discrete_model = c2d(model, sample_time_sec, "zoh");
elseif abs(model_ts - sample_time_sec) <= ...
        max(1e-12, 1e-9 * sample_time_sec)
    discrete_model = model;
else
    discrete_model = d2d(model, sample_time_sec);
end

raw_delay_samples = readDelay(discrete_model, "InputDelay") ...
    + readDelay(discrete_model, "OutputDelay") ...
    + readDelay(discrete_model, "IODelay");
delay_samples = round(raw_delay_samples);
if abs(raw_delay_samples - delay_samples) > 1e-9
    error("TVAC:NonIntegerDiscreteDelay", ...
        "%s model resampled to a noninteger delay of %.12g samples.", ...
        label, raw_delay_samples);
end

core = discrete_model;
core = clearDelay(core, "InputDelay");
core = clearDelay(core, "OutputDelay");
core = clearDelay(core, "IODelay");
[A, B, C, D] = ssdata(ss(core));

plant = struct();
plant.label = label;
plant.A = full(real(A));
plant.B = full(real(B));
plant.C = full(real(C));
plant.D = full(real(D));
plant.delay_samples = delay_samples;
plant.sample_time_sec = sample_time_sec;
plant.dc_gain = model_gain;
plant.pole_count = numel(pole(model));
plant.zero_count = numel(zero(model));
end


function delay = readDelay(model, property_name)
delay = 0;
try
    value = model.(property_name);
    if ~isempty(value)
        delay = double(value(1));
    end
catch
    delay = 0;
end
if ~isfinite(delay) || delay < 0
    error("TVAC:InvalidPlant", ...
        "Plant %s must be finite and nonnegative.", property_name);
end
end


function model = clearDelay(model, property_name)
try
    value = model.(property_name);
    if ~isempty(value)
        model.(property_name) = zeros(size(value));
    end
catch
    % Some LTI subclasses do not expose every delay property.
end
end
