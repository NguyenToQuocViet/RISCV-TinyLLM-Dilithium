# Run in a fresh output directory. Supply the RTL root, FPGA part and tops.
if {$argc < 3} { error "Expected the TinyLLM directory, part and one or more top names" }
lassign $argv root part
set tops [lrange $argv 2 end]
set_param general.maxThreads 1
set files {}
foreach top $tops {
    switch -- $top {
        tinyllm_pe {
            lappend files rtl/matmul/tinyllm_pe.sv
        }
        tinyllm_bram_sdp -
        tinyllm_bram_tdp -
        tinyllm_bram_rope_bits -
        tinyllm_uram_tdp {
            lappend files rtl/common/tinyllm_pipe.sv rtl/common/$top.sv
        }
        default { error "Unknown top $top" }
    }
}
foreach file [lsort -unique $files] { read_verilog -sv [file join $root $file] }
foreach top $tops {
    puts "Synthesis tool: [version -short]; part: $part; top: $top"
    synth_design -top $top -part $part -mode out_of_context
    report_utilization -file $top.utilization.rpt
    report_ram_utilization -file $top.ram.rpt
    write_verilog -force -mode funcsim $top.netlist.v
    close_design
}
