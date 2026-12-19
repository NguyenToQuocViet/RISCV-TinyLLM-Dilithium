if {$argc != 1} { error "Expected a synthesized checkpoint" }
open_checkpoint [lindex $argv 0]
# Retain connectivity for checking DSP MAC feedback and RAM port geometry.
write_verilog -force -mode funcsim core.netlist.v
