if {$argc < 3} { error "Expected the TinyLLM directory, part and memory block names" }
lassign $argv root part
set tops [lrange $argv 2 end]
set_param general.maxThreads 1

read_verilog -sv [file join $root rtl/tinyllm_pkg.sv]
foreach dir {common control dma memory} {
    read_verilog -sv [glob -directory [file join $root rtl $dir] *.sv]
}
foreach top $tops {
    puts "Synthesis tool: [version -short]; part: $part; top: $top"
    synth_design -top $top -part $part -mode out_of_context
    report_utilization -file $top.utilization.rpt
    report_ram_utilization -file $top.ram.rpt
    write_verilog -force -mode funcsim $top.netlist.v
    close_design
}
