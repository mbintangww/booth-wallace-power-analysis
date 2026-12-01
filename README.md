# Booth-Wallace Multiplier Power Analysis on Sky130

![PDK](https://img.shields.io/badge/PDK-Sky130-blue)
![Tools](https://img.shields.io/badge/Flow-LibreLane%20%2B%20OpenROAD-green)
![Architecture](https://img.shields.io/badge/Architecture-Booth%20%2B%20Wallace%20%2B%20Brent--Kung-blueviolet)
![Power](<https://img.shields.io/badge/Analysis-Dynamic%20Power%20(VCD)-red>)

In neural network inference, a lot of multiplications involve at least one zero (pruned weights, ReLU outputs). A standard multiplier keeps running anyway, burning power on a result that is already known to be zero.

Detecting zero inputs early and shutting off the clock before the multiplier starts, a technique called Integrated Clock Gating (ICG), cuts dynamic power by up to **53%** at typical neural network sparsity levels.

This project builds a 16-bit signed multiplier from scratch using Radix-4 Booth encoding, a Wallace tree, and a Brent-Kung adder, then compares it against a synthesizer-inferred baseline. ICG is then added to both. All four designs are taken through a full RTL-to-GDS flow on Sky130 and measured with actual gate-level simulation to see where and how much the power saving is worth it.

## Designs

Four 16-bit signed multiplier implementations were built and taped out on Sky130:

| Design              | Description                                             |
| ------------------- | ------------------------------------------------------- |
| Behavioral          | `A * B` left to the synthesizer, no optimization        |
| Behavioral ICG      | Same as behavioral, with zero-input clock gating added  |
| Structural Baseline | Radix-4 Booth + Wallace tree + Brent-Kung adder, no ICG |
| Structural ICG      | Same structural design, with zero-input clock gating    |

The two plain designs are the baselines. The two ICG designs add one extra check: if either input is zero, the clock to the multiplier registers is stopped for that cycle and the entire datapath stays idle. The comparison shows how much the saving depends on the multiplier microarchitecture behind the gate.

## Power Measurement

### Static Estimation

LibreLane generates a built-in power report at the end of synthesis. It assumes every signal toggles at a fixed rate and has no knowledge of what inputs the design will actually see. Clock gating is invisible to it.

| Design              | Static Power (LibreLane) |
| ------------------- | ------------------------ |
| Behavioral          | 2.87 mW                  |
| Behavioral ICG      | 2.95 mW                  |
| Structural Baseline | 2.48 mW                  |
| Structural ICG      | 2.77 mW                  |

Based on static estimates, the ICG designs look slightly worse than the plain ones. This is the opposite of reality. Static analysis cannot see that the clock tree stops toggling on gated cycles, so it reports higher power than what actually happens.

### Dynamic Measurement

The real measurement uses gate-level simulation. Random input vectors are fed into the post-layout netlist, every signal transition is recorded in a VCD file, and OpenROAD reads that VCD together with the parasitics from place-and-route to compute actual switching power. This is the only way to see the effect of clock gating.

Two sparsity parameters are swept independently. Weight sparsity controls how often operand A is zero, like a pruned weight. Activation sparsity controls how often operand B is zero, like a ReLU output.

## Power Results

### Weight Sparsity Sweep, Activation Fixed at 50%

![Power vs Sparsity](docs/power_vs_sparsity.png)

| Weight (%) | Behavioral (mW) | Behav ICG (mW) | Struct Baseline (mW) | Struct ICG (mW) | Struct ICG saving | Behav ICG saving |
| :--------: | :-------------: | :------------: | :------------------: | :-------------: | :---------------: | :--------------: |
|     0      |      1.240      |     1.110      |        1.200         |      1.070      |      +10.8%       |      +10.5%      |
|     30     |      1.110      |     0.912      |        1.190         |      0.879      |      +26.1%       |      +17.8%      |
|     60     |      0.930      |     0.707      |        1.110         |      0.683      |      +38.5%       |      +24.0%      |
|     90     |      0.691      |     0.488      |        1.000         |      0.469      |      +53.1%       |      +29.4%      |

Both ICG designs save power at every sparsity level. Even at 0% weight pruning, the 50% activation sparsity alone is enough to trigger clock gating and offset its overhead.

At 90% weight pruning, structural ICG saves 53.1% over its baseline. Behavioral ICG saves 29.4%. The structural design saves more because the Booth-Wallace tree has more internal switching to suppress compared to the compact synthesizer-inferred design.

Static estimation overestimates by 2.1x to 3.4x compared to these numbers, and cannot distinguish ICG designs from non-ICG at all.

### Heatmap

<p align="center">
  <img src="docs/heatmap_saving_structural.png" width="420">
  <img src="docs/heatmap_saving_behavioral.png" width="420">
</p>

The heatmaps show ICG saving percentage across all combinations of weight and activation sparsity. Green is better, red means ICG costs more than it saves.

The highest saving is at high weight sparsity with low activation sparsity (top-left corner). When only weights are sparse, B is still active every cycle and the baseline burns a lot of power. ICG suppresses almost all of it.

When both are sparse (bottom-right corner), the baseline is already quiet because B rarely toggles. ICG still helps but there is less switching to suppress, so the saving is smaller.

## Physical Design

All four designs went through the full RTL-to-GDS flow on Sky130 HD using LibreLane at 62.5 MHz.

| Metric                | Behavioral | Behavioral ICG | Structural Baseline | Structural ICG |
| --------------------- | :--------: | :------------: | :-----------------: | :------------: |
| Instance count        |   2,154    |     2,268      |        1,770        |     1,876      |
| Instance area (µm²)   |   14,187   |     15,444     |       12,251        |     13,269     |
| Setup WNS tt (ns)     |     0      |       0        |          0          |       0        |
| Setup WNS ss (ns)     |     0      |     -0.40      |          0          |       0        |
| DRC errors            |     0      |       0        |          0          |       0        |
| LVS errors            |     0      |       0        |          0          |       0        |
| Total wirelength (µm) |   34,732   |     35,799     |       34,047        |     34,173     |

Three designs close timing at all PVT corners. Behavioral ICG has 4 setup violations at the slow ss corner because the synthesizer-inferred multiply path is longer and cannot absorb the extra clock skew that ICG introduces. At the tt corner used for power measurement, timing is clean.

The figures below are from the structural ICG design.

*Floorplan*

<p align="center">
  <img src="docs/pd/floorplan.png" width="480">
</p>

*Power delivery network*

<p align="center">
  <img src="docs/pd/pdn.png" width="480">
</p>

*Detailed routing*

<p align="center">
  <img src="docs/pd/detailed_route.png" width="480">
</p>

*GDSII*

<p align="center">
  <img src="docs/pd/gdsii.png" width="480">
</p>
