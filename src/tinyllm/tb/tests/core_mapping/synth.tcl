if {$argc != 1} { error "Expected an ordered RTL manifest (one path per line)" }
set input [open [lindex $argv 0] r]
set sources [split [string trim [read $input]] "\n"]
close $input
foreach source $sources { read_verilog -sv [string trim $source] }

set part xcu200-fsgd2104-2-e
puts "Vivado [version -short]; $part; tinyllm_core; default parameters"
set_param general.maxThreads 1
read_xdc [file join [file dirname [info script]] core.xdc]
synth_design -top tinyllm_core -part $part -mode out_of_context
set fp [open mapping.txt w]
set boxes [get_cells -hier -filter {IS_BLACKBOX == 1}]
puts $fp "blackboxes [llength $boxes]"
foreach cell $boxes { puts $fp $cell }
foreach pattern {DSP48E2 URAM288* RAMB36E2 RAMB18E2} {
    set cells [get_cells -hier -filter "REF_NAME =~ $pattern"]
    puts $fp "$pattern [llength $cells]"
}
foreach cell [get_cells -hier -filter {REF_NAME == DSP48E2}] {
    puts $fp "$cell [get_property USE_MULT $cell] [get_property MREG $cell] [get_property PREG $cell]"
}
close $fp
report_utilization -file utilization.rpt
report_utilization -hierarchical -hierarchical_depth 6 -file hierarchy.rpt
report_ram_utilization -file ram.rpt
report_clocks -file clocks.rpt
check_timing -verbose -file check_timing.rpt
report_timing_summary -delay_type min_max -report_unconstrained -max_paths 10 -file timing.rpt
write_checkpoint -force core.dcp
