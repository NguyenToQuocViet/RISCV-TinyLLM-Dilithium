# Export what check.py reads from a synthesized tinyllm_core checkpoint.
if {$argc != 1} { error "Expected a synthesized checkpoint" }
open_checkpoint [lindex $argv 0]
set fp [open mapping.txt w]
puts $fp "blackboxes [llength [get_cells -hier -filter {IS_BLACKBOX == 1}]]"
foreach cell [get_cells -hier -filter {REF_NAME == DSP48E2}] {
    puts $fp "$cell [get_property USE_MULT $cell] [get_property MREG $cell] [get_property PREG $cell]"
}
close $fp
report_utilization -hierarchical -hierarchical_depth 6 -file hierarchy.rpt
report_ram_utilization -file ram.rpt
write_verilog -force -mode funcsim core.netlist.v
