function [output, runtime] = simulatePlantStep(plant, runtime, command)
%SIMULATEPLANTSTEP Advance a prepared plant by one controller sample.

arguments
    plant (1, 1) struct
    runtime (1, 1) struct
    command (1, 1) double {mustBeFinite}
end

command = min(max(command, 0), 1);
if plant.delay_samples > 0
    if plant.delay_samples > 1
        runtime.delay_buffer(1:end - 1) = runtime.delay_buffer(2:end);
    end
    runtime.delay_buffer(end) = command;
    applied = runtime.delay_buffer(1);

    % At t(k+1), an N-sample delayed discrete model first exposes the
    % delayed input through D, then advances the delay-free core state for
    % the following sample. This ordering matches lsim of the full model.
    output = real(plant.C * runtime.state + plant.D * applied);
    runtime.state = plant.A * runtime.state + plant.B * applied;
else
    applied = command;
    % Saved thermal models are strictly proper when no explicit delay is
    % present. Advance across the ZOH interval, then report t(k+1).
    runtime.state = plant.A * runtime.state + plant.B * applied;
    output = real(plant.C * runtime.state + plant.D * applied);
end

output = output(1);
runtime.last_applied_input = applied;
end
