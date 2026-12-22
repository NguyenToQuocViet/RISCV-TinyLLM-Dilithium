# Out-of-context synthesis and optional place-and-route of one RTL top.
# Arguments: rtl.f top stage(synth|route) threads clock_site margin [NAME=VALUE ...]
lassign $argv manifest top stage threads clock_site margin
set generics [lrange $argv 6 end]
set input [open $manifest r]
foreach source [split [string trim [read $input]] "\n"] { read_verilog -sv [string trim $source] }
close $input
set_param general.maxThreads $threads
read_xdc core.xdc
if {[file exists implement.xdc]} { read_xdc -mode out_of_context implement.xdc }
set options [list -top $top -part xcu200-fsgd2104-2-e -mode out_of_context]
foreach generic $generics { lappend options -generic $generic }
synth_design {*}$options

# A module alone has no clock buffer, so Vivado would route no clock network and see no
# skew. Drive the clock from a global buffer in the netlist: placement and routing then
# use the real network. The segment from the port to the buffer is common to all paths.
proc insert_clock_buffer {site} {
    set net [get_nets -of_objects [get_ports clk]]
    create_net clock_port
    create_net clock_enable
    create_cell -reference BUFGCE clock_source
    create_cell -reference VCC clock_enable_high
    disconnect_net -net $net -objects [get_ports clk]
    connect_net -net clock_port -objects [list [get_ports clk] [get_pins clock_source/I]]
    connect_net -net clock_enable -objects [list [get_pins clock_enable_high/P] [get_pins clock_source/CE]]
    connect_net -net $net -objects [get_pins clock_source/O]
    set_property LOC $site [get_cells clock_source]
}

proc report {name} {
    report_utilization -hierarchical -hierarchical_depth 6 -file $name.hierarchy.rpt
    report_timing_summary -delay_type min_max -max_paths 5 -file $name.timing.rpt
    set output [open $name.paths.tsv w]
    foreach path [get_timing_paths -max_paths 20000 -nworst 1 -slack_lesser_than 0.3] {
        puts $output [join [list [get_property SLACK $path] [get_property LOGIC_LEVELS $path] \
            [get_property DATAPATH_LOGIC_DELAY $path] [get_property DATAPATH_NET_DELAY $path] \
            [get_property STARTPOINT_PIN $path] [get_property ENDPOINT_PIN $path]] "\t"]
    }
    close $output
}
report synth
report_ram_utilization -file synth.ram.rpt
write_checkpoint -force synth.dcp
if {$stage eq "route"} {
    insert_clock_buffer $clock_site
    opt_design
    # Placement stops improving once timing is met, so it works to a tighter clock. The
    # router keeps a third of that margin, and the reports use none.
    set_clock_uncertainty -setup $margin [get_clocks clk]
    place_design
    phys_opt_design
    set_clock_uncertainty -setup [expr {$margin / 3}] [get_clocks clk]
    route_design
    phys_opt_design
    set_clock_uncertainty -setup 0 [get_clocks clk]
    report route
    report_clock_utilization -file route.clock.rpt
    report_route_status -file route.status.rpt
    report_power -file route.power.rpt
    report_design_analysis -congestion -file route.congestion.rpt
    write_checkpoint -force route.dcp
}
puts "IMPLEMENT_DONE $stage"
