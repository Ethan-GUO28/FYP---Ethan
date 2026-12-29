# =============================================================================
# One-Click Vivado Build, Simulation, PPA Report & Bitstream Script for Artix-7
# Usage from repository root in Windows CMD / PowerShell or Vivado Tcl Console:
#   vivado -mode batch -source scripts/vivado_artix7_flow.tcl
#
# Supported Artix-7 Boards (change FPGA_PART if needed):
#   - Arty A7-100T / Nexys A7-100T : xc7a100tcsg324-1  (default)
#   - Arty A7-35T                  : xc7a35ticsg324-1L
#   - Basys 3                      : xc7a35tcpg236-1
#   - Nexys Video (Artix-7 200T)   : xc7a200tsbg484-1
# =============================================================================

set FPGA_PART  "xc7a100tcsg324-1"
set PROJ_NAME  "rv_asconfhe_artix7"
set SCRIPT_DIR [file dirname [file normalize [info script]]]
set ROOT_DIR   [file dirname $SCRIPT_DIR]
set RTL_DIR    [file join $ROOT_DIR "rtl"]
set TB_DIR     [file join $ROOT_DIR "tb"]
set XDC_DIR    [file join $ROOT_DIR "constraints"]
set OUT_DIR    [file join $ROOT_DIR "vivado_out"]
file mkdir $OUT_DIR

create_project -force $PROJ_NAME [file join $OUT_DIR $PROJ_NAME] -part $FPGA_PART

# 1. Add pure IEEE 1364-2001 Verilog RTL sources & Artix-7 XDC constraints
add_files -norecurse [list \
    [file join $RTL_DIR "solinas31_reconfig_mul.v"] \
    [file join $RTL_DIR "stochastic_ms_prng.v"] \
    [file join $RTL_DIR "mo_pbs_extractor.v"] \
    [file join $RTL_DIR "cbs_automorph_unit.v"] \
    [file join $RTL_DIR "rocc_ascon_fhe_top.v"] \
    [file join $RTL_DIR "artix7_board_top.v"] \
]
add_files -fileset sim_1 -norecurse [file join $TB_DIR "tb_rv_asconfhe.v"]
add_files -fileset constrs_1 -norecurse [file join $XDC_DIR "artix7_constraints.xdc"]

set_property top artix7_board_top [current_fileset]
set_property top tb_rv_asconfhe   [get_filesets sim_1]
update_compile_order -fileset sources_1
update_compile_order -fileset sim_1

# 2. Run Behavioral Simulation in Vivado xsim
launch_simulation
run all
close_sim

# 3. Run Synthesis, Implementation & Post-Implementation PPA Reports
launch_runs synth_1 -jobs 4
wait_on_run synth_1

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1

open_run impl_1
report_utilization               -file [file join $OUT_DIR "artix7_post_impl_utilization.rpt"]
report_utilization -hierarchical -file [file join $OUT_DIR "artix7_hier_utilization.rpt"]
report_timing_summary            -file [file join $OUT_DIR "artix7_post_impl_timing.rpt"]
report_power                     -file [file join $OUT_DIR "artix7_post_impl_power.rpt"]

file copy -force [file join $OUT_DIR $PROJ_NAME "${PROJ_NAME}.runs" "impl_1" "artix7_board_top.bit"] \
                 [file join $OUT_DIR "artix7_rv_asconfhe.bit"]

puts "=================================================================="
puts " SUCCESS! Bitstream & Post-Implementation Reports generated in:"
puts "   $OUT_DIR/artix7_rv_asconfhe.bit"
puts "   $OUT_DIR/artix7_post_impl_utilization.rpt"
puts "   $OUT_DIR/artix7_post_impl_timing.rpt"
puts "   $OUT_DIR/artix7_post_impl_power.rpt"
puts "=================================================================="
