# Run in Libero SoC from a clean output directory. No device programming.
set root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $root build libero]
if {[file exists $out]} {error "Move the existing build/libero directory before rebuilding"}
new_project -location $out -name unanimous -hdl VERILOG -family PolarFire \
    -die MPF300T -package FCG484 -speed {-1} -part_range EXT
create_and_configure_core -core_vlnv {Actel:SgCore:PF_INIT_MONITOR:2.0.308} \
    -component_name {splash_init} -params {}
foreach source {braking_monitor.sv approach.sv report_tx.sv splash.sv} {
    import_files -hdl_source [file join $root rtl $source]
}
build_design_hierarchy
set_root -module {splash::work}
import_files -io_pdc [file join $root board splash.pdc]
import_files -sdc [file join $root board splash.sdc]
set pins [file join $out constraint io splash.pdc]
set timing [file join $out constraint splash.sdc]
organize_tool_files -tool SYNTHESIZE -file $timing -module {splash::work} -input_type constraint
organize_tool_files -tool PLACEROUTE -file $pins -file $timing -module {splash::work} -input_type constraint
organize_tool_files -tool VERIFYTIMING -file $timing -module {splash::work} -input_type constraint
foreach stage {SYNTHESIZE PLACEROUTE VERIFYTIMING GENERATEPROGRAMMINGDATA} {
    run_tool -name $stage
    save_project
}
close_project
