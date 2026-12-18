if {$argc < 3} { error "Expected the TinyLLM directory, part and block names" }
lassign $argv root part
set_param general.maxThreads 1

read_verilog -sv [file join $root rtl/tinyllm_pkg.sv]
foreach dir {common matmul postprocess} {
    set sources [glob -nocomplain -directory [file join $root rtl $dir] *.sv]
    if {[llength $sources]} { read_verilog -sv $sources }
}
foreach top [lrange $argv 2 end] {
    puts "Synthesis tool: [version -short]; part: $part; top: $top"
    synth_design -top $top -part $part -mode out_of_context
    create_clock -name clk -period 3.333 [get_ports clk]
    report_utilization -hierarchical -file $top.utilization.rpt
    report_ram_utilization -file $top.ram.rpt
    report_timing_summary -file $top.timing.rpt
    set fp [open $top.mapping.txt w]
    foreach type {DSP48E2 RAMB36E2 RAMB18E2 RAM32M16 RAM32M RAM32X1D RAM32X1S RAMD32 RAMS32} {
        set cells [get_cells -hier -filter "REF_NAME == $type"]
        puts $fp "$type [llength $cells]"
    }
    foreach dsp [get_cells -hier -filter {REF_NAME == DSP48E2}] {
        puts $fp "$dsp [get_property AREG $dsp] [get_property BREG $dsp] [get_property MREG $dsp] [get_property PREG $dsp]"
    }
    close $fp
    close_design
}
