#!/bin/bash
# RTL simulation for all four designs

set -e

DESIGNS=("behavioral" "behavioral-icg" "structural-baseline" "structural-icg")

for DESIGN in "${DESIGNS[@]}"; do
    mkdir -p $DESIGN/sim_out

    iverilog -o $DESIGN/sim_out/tb_rtl \
        $DESIGN/RTL/*.v \
        $DESIGN/tb/tb_Top.v 2>&1 | grep -v "warning:" || true
    cd $DESIGN
    vvp sim_out/tb_rtl 2>&1 | tee sim_out/rtl_results.log
    cd ..

    iverilog -o $DESIGN/sim_out/tb_power \
        $DESIGN/RTL/*.v \
        $DESIGN/tb/tb_Top_power.v 2>&1 | grep -v "warning:" || true
    cd $DESIGN
    vvp sim_out/tb_power 2>&1 | grep -v "dumpfile" | tee sim_out/power_tb_results.log || true
    cd ..
done
