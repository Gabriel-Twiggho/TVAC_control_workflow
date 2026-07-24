# TVAC Control Workflow

This folder is a self-contained MATLAB handover workflow for:

1. importing HMI recordings;
2. fitting separate heating and cooling transfer functions manually;
3. validating those models on held-out recordings;
4. tuning the firmware-style controller offline; and
5. running an interactive synthetic trial.

The workflow uses MATLAB, System Identification Toolbox, and Control System
Toolbox. Simulink is not required. Nothing in this folder sends commands to the
real chamber.

## Quick Start

Open MATLAB in this folder and run:

```matlab
setup_tvac
```

Put CSV recordings into these folders:

```text
recordings/
  model_fit/
    heating/      recordings used to identify the heating TF
    cooling/      recordings used to identify the cooling TF
  validation/     recordings kept out of model fitting
```

Then run:

```matlab
tvac_import
```

The importer scans every CSV in those folders. Heating and cooling recordings
remain separate experiments inside MATLAB; they are never joined end-to-end.
If a CSV contains an invalid-reference interval, a large timestamp gap, or a
reference-sensor change, each trustworthy contiguous segment becomes another
separate experiment.
The main workspace variables are:

```matlab
z_heat_fit_all
z_cool_fit_all
```

Individual experiment objects are also created with names beginning with
`z_heat_` or `z_cool_`. Split CSVs include a segment and reference-channel
suffix, such as `z_heat_run_seg01_tc4`.

## Create The Transfer Functions

Open the System Identification app:

```matlab
systemIdentification
```

### Heating model

Import `z_heat_fit_all` as Working Data. Fit a stable, single-input,
single-output model:

```text
input:  u_heat
output: y_ref_temp_rise
```

Export the selected model to the MATLAB workspace as:

```matlab
tf_heat
```

### Cooling model

Import `z_cool_fit_all` as Working Data. Fit a stable, single-input,
single-output model:

```text
input:  u_cool
output: y_ref_temp_drop
```

Cooling is represented as a positive temperature drop, so the selected cooling
model should have positive DC gain. Export it as:

```matlab
tf_cool
```

Both saved thermal models must be stable, have no instantaneous temperature
response, and have a finite positive DC gain. A direct model term is accepted
only when an explicit transport delay prevents same-sample response.

Save both models together:

```matlab
tvac_save_models(tf_heat, tf_cool)
```

This creates `artifacts/models/current_models.mat` and a timestamped archive.

## Validate The Models

Run:

```matlab
tvac_validate
```

Only recordings under `recordings/validation/` are scored. For recordings that
contain both actuators, prediction is:

```text
initial reference temperature
  + heating-model temperature rise
  - cooling-model temperature drop
```

Measured-versus-predicted comparison plots are shown in MATLAB. Comparison,
error, and input plots plus a metrics CSV are also written under a timestamped
`results/validation/` folder. For a non-interactive or automated run, use:

```matlab
tvac_validate(struct("show_plots", false))
```

Do not copy the same recording into both a model-fit folder and the validation
folder unless you intentionally want an in-sample replay. The importer warns
about duplicates but continues.

## Tune The Controller

Run, for example:

```matlab
tvac_tune(1000)
```

Enter a scenario matrix with one `[initial_temperature, setpoint]` pair per row:

```matlab
[25 50; 25 85; 100 25]
```

The command also prompts for:

- requested absolute ramp rate;
- allowed ramp-rate error;
- arrival/hold temperature tolerance; and
- hold duration.

Scenario temperatures must remain within `-200..200 C`, and the requested ramp
rate must remain within `0.1..10 C/min`, matching the ESP32 limits. The command
rejects values the firmware would otherwise silently clamp.

The candidate argument is **per active tuning stage**. If the scenarios require
heating and cooling with holds, `tvac_tune(1000)` screens 1,000 candidates for
each of heat ramp, heat hold, cool ramp, and cool hold.

To keep multi-hour searches practical, screening uses a deterministic
10-second simulation step. The best 10 candidates from each stage, including
the default and range-boundary candidates, are then re-evaluated at the exact
one-second step before the stage winner is selected. The final combined
controller evaluation also runs at one second. `tvac_trial` always runs at one
second, so its firmware-aligned behavior is unchanged. Progress messages show
elapsed time and an ETA, and no Parallel Computing Toolbox is required.

Advanced repeatable runs can change the screening/refinement budgets:

```matlab
options = struct( ...
    "scenarios_c", [25 85; 100 25], ...
    "screening_sample_time_sec", 10, ...
    "refine_candidate_count", 10);
tvac_tune(1000, options)
```

Set `screening_sample_time_sec` to `1` to evaluate every candidate at full
resolution. This is deterministic but can take much longer.

The tuner saves complete screening and full-resolution finalist results plus:

```text
artifacts/controllers/current_controller.mat
artifacts/controllers/current_controller.json
```

If no candidate satisfies every requirement, the closest candidate is still
saved with `requirements_pass = false`. It is not an approved hardware setting.

`current_controller.json` is a single-line ESP32 `control_params` command for
deliberate transfer after review; this workflow never sends it. It includes
`offline_model_based` and `offline_requirements_pass` labels. The dashboard does
not currently import this file, so parameters can instead be reviewed and
entered through its Control Parameters panel.

## Run An Offline Trial

Run:

```matlab
tvac_trial
```

Enter the initial reference temperature, setpoint, and total duration. The
command automatically loads the current heating model, cooling model, and
controller. It saves a CSV, plot, and summary under `results/trials/`.

`tvac_trial` is an offline synthetic simulation. It does not use serial ports,
the dashboard, the HMI, heaters, or the LN2 solenoid.

## Recording Requirements

Each CSV needs:

- a time column, normally `timestamp_ms`;
- a reference temperature column, normally `ref_temp`; and
- the actuator column required for its folder.

Recognised heating columns include:

```text
heater_duty_pct
heater_duty
controller_output_pct
Heater
u_heat
```

Recognised cooling columns include:

```text
solenoid_duty_pct
solenoid_output
solenoid_duty
u_cool
```

Duty may be stored as `0..100` percent or `0..1` fraction. The importer
normalises it to `0..1`.

Recordings are sorted, duplicate timestamps are removed, and each recording is
resampled independently to a uniform one-second interval. Actuator duty uses
zero-order hold; reference temperature uses linear interpolation.

Current HMI recordings also contain `ref_tc_idx`, the thermocouple `fault`
bitmask, and `temp_comms_timeout`. When present, the importer excludes raw rows
where communications timed out or where the applicable reference-sensor bit is
set in `fault`. For generic `ref_temp`, the applicable bit comes from the
zero-based `ref_tc_idx`. For a fixed channel such as `tc4_object`, bit 4 is
checked regardless of `ref_tc_idx`.

The importer does not interpolate across excluded rows. It splits the CSV into
contiguous experiments with segment names and source-time provenance. A change
of `ref_tc_idx` also starts a new experiment so measurements from different
sensors are not silently combined. Counts and clear warnings are included in
the import reports. Each report row is one experiment; columns prefixed
`source_` describe the original CSV and can therefore repeat across its
segments. Recordings from older HMI versions that do not have these optional
health columns remain supported.

Quality problems such as sensor jumps, large timestamp gaps, invalid values, or
mixed heating and cooling are reported but do not block import. Missing required
columns or unusably short files are errors. Raw CSV files are never modified.

## Hardcoded Controller Assumptions

The single source of defaults is:

```text
+tvac/defaultConfig.m
```

The following feedforward tables are deliberately fixed and are not searched:

| Mode | Temperature breakpoints (C) | Duty (%) |
| --- | --- | --- |
| Heat ramp | `25, 50, 85, 100` | `34.40, 45.63, 61.35, 68.08` |
| Heat hold | `25, 50, 85, 100` | `0, 11.23, 26.95, 33.68` |
| Cool ramp | `-100, -50, 0, 50, 100` | `20, 18, 15, 12, 10` |
| Cool hold | `-100, -50, 0, 50, 100` | `20, 18, 15, 12, 10` |

Other fixed defaults include a `0.9 C` ramp deadband, `2 C` direction
threshold, `90%` heater limit, and `70%` solenoid limit.

Stored-gap correction and startup assist remain zero because this workflow
models only the reference temperature. Every tuning report records these
assumptions.

Default search ranges are also defined in `+tvac/defaultConfig.m`:

| Parameter group | Range |
| --- | --- |
| Ramp Kp | `0..50` |
| Ramp Ki | `0..5` |
| Ramp lookahead | `0..15 min` |
| Ramp coast margin | `0..15 C` |
| Hold Kp | `0..12` |
| Hold Ki | `0..2` |
| Hold lookahead | `0..20 min` |

## Generated Files

`artifacts/` contains the current data, model, and controller contracts used by
the next command. Each save also creates timestamped evidence under `results/`
or the applicable artifact archive.

Generated MAT/CSV/JSON results and raw recordings are ignored by Git by
default. The empty directory layout remains tracked for a clean handover.
Paths saved inside artifacts are project-relative, so the whole folder can be
moved or placed in a new repository without retaining the original drive path.

## Regression Tests

Run:

```matlab
run_workflow_tests
```

The suite covers import/resampling and current HMI health flags, multi-recording
experiments, model contract checks, known-model validation, portable artifact
paths, controller tuning/trials, actuator exclusivity, and controller JSON.

## Important Limitations

- The heating and cooling plants are linear models identified from the supplied
  recordings. Their predictions are only as trustworthy as those recordings.
- A recording used to identify a model is not independent validation evidence.
- The two SISO model responses are added/subtracted during mixed validation and
  simulation.
- Safety interlocks, communications faults, individual surface temperatures,
  stored thermal-gap prediction, and real PWM switching are not plant models in
  this offline workflow.
- Offline best-scoring parameters must be reviewed and tested conservatively
  before anyone enters them into the HMI.
