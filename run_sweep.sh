#!/bin/bash
# 1D weight sparsity sweep, activation fixed at 50%

set -e

# --- Auto-detect sky130_fd_sc_hd ---
_detect_sky() {
    if [ -n "$SKY" ] && [ -d "$SKY" ]; then
        echo "$SKY"; return
    fi
    if [ -n "$PDK_ROOT" ] && [ -d "$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd" ]; then
        echo "$PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd"; return
    fi
    local ciel_match
    ciel_match=$(ls -d "$HOME/.ciel/ciel/sky130/versions/"*/sky130A/libs.ref/sky130_fd_sc_hd 2>/dev/null | sort | tail -1)
    if [ -n "$ciel_match" ]; then
        echo "$ciel_match"; return
    fi
    if [ -d "$HOME/pdk/sky130A/libs.ref/sky130_fd_sc_hd" ]; then
        echo "$HOME/pdk/sky130A/libs.ref/sky130_fd_sc_hd"; return
    fi
    return 1
}

# --- Auto-detect OpenROAD ---
_detect_openroad() {
    if command -v openroad &>/dev/null; then
        command -v openroad; return
    fi
    local nix_match
    nix_match=$(ls /nix/store/*/bin/openroad 2>/dev/null | head -1)
    if [ -n "$nix_match" ]; then
        echo "$nix_match"; return
    fi
    return 1
}

SKY=$(_detect_sky) || {
    echo "ERROR: sky130_fd_sc_hd not found automatically."
    echo "Please set: export SKY=/path/to/sky130A/libs.ref/sky130_fd_sc_hd"
    exit 1
}

OPENROAD=$(_detect_openroad) || {
    echo "ERROR: openroad not found in PATH or /nix/store."
    echo "Please add OpenROAD to PATH."
    exit 1
}

DESIGNS=("behavioral" "behavioral-icg" "structural-baseline" "structural-icg")
SPARSITY=(0 10 20 30 40 50 60 70 80 90)
ACT_FIXED=50   # activation sparsity (B) fixed at 50% - CNN/ReLU typical

TOTAL=$(( ${#DESIGNS[@]} * ${#SPARSITY[@]} ))
COUNT=0

for DESIGN in "${DESIGNS[@]}"; do
    mkdir -p $DESIGN/sim_out

    RUN_DIR_FULL=$(ls -d $DESIGN/runs/RUN_* 2>/dev/null | sort | tail -1)
    if [ -z "$RUN_DIR_FULL" ]; then
        echo "ERROR: No LibreLane run found in $DESIGN/runs/ - skipping."
        continue
    fi
    RUN_DIR="${RUN_DIR_FULL#$DESIGN/}"

    NETLIST="$RUN_DIR_FULL/final/nl/Top.nl.v"
    ODB="$RUN_DIR_FULL/final/odb/Top.odb"
    SPEF="$RUN_DIR_FULL/final/spef/nom/Top.nom.spef"

    for ZPCT in "${SPARSITY[@]}"; do
        COUNT=$(( COUNT + 1 ))


        iverilog -o $DESIGN/sim_out/gate_sim_${ZPCT} \
            -DFUNCTIONAL \
            -DWEIGHT_ZERO_PCT=${ZPCT} \
            -DACT_ZERO_PCT=${ACT_FIXED} \
            $SKY/verilog/primitives.v \
            $SKY/verilog/sky130_fd_sc_hd.v \
            $NETLIST \
            $DESIGN/tb/tb_Top_power.v 2>&1 | grep -v "warning:" || true

        # Run simulation
        cd $DESIGN
        vvp sim_out/gate_sim_${ZPCT} 2>&1 | grep -v "dumpfile" | grep -v "^$" || true
        mv sim_out/gate_level.vcd sim_out/gate_level_${ZPCT}.vcd
        cd ..

        # OpenROAD power analysis
        cd $DESIGN
        TCL_SCRIPT=$(mktemp /tmp/power_analysis_XXXXXX.tcl)
        cat > "$TCL_SCRIPT" <<EOF
set ::env(CLOCK_PORT)               clk
set ::env(CLOCK_PERIOD)             16
set ::env(IO_DELAY_CONSTRAINT)      20
set ::env(OUTPUT_CAP_LOAD)          33.442
set ::env(SYNTH_DRIVING_CELL)       sky130_fd_sc_hd__inv_2/Y
set ::env(TIME_DERATING_CONSTRAINT) 5
define_corners nom_tt_025C_1v80
read_liberty -corner nom_tt_025C_1v80 $SKY/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_db $RUN_DIR/final/odb/Top.odb
read_sdc constraints/signoff.sdc
read_spef -corner nom_tt_025C_1v80 $RUN_DIR/final/spef/nom/Top.nom.spef
read_vcd -scope tb_Top_power/uut sim_out/gate_level_${ZPCT}.vcd
report_power -corner nom_tt_025C_1v80
exit
EOF
        $OPENROAD -no_init -exit "$TCL_SCRIPT" 2>&1 | tee sim_out/power_report_${ZPCT}.log
        rm -f "$TCL_SCRIPT"
        cd ..
    done
done
