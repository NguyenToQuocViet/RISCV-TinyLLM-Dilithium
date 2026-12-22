# Out-of-context synthesis and optional place-and-route of one RTL top.
# Arguments: rtl.f top stage(synth|route) threads [NAME=VALUE ...]
lassign $argv manifest top stage threads
set generics [lrange $argv 4 end]
set input [open $manifest r]
foreach source [split [string trim [read $input]] "\n"] { read_verilog -sv [string trim $source] }
close $input
set_param general.maxThreads $threads
read_xdc core.xdc
if {[file exists implement.xdc]} { read_xdc -mode out_of_context implement.xdc }
set options [list -top $top -part xcu200-fsgd2104-2-e -mode out_of_context]
foreach generic $generics { lappend options -generic $generic }
synth_design {*}$options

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
    opt_design
    place_design
    phys_opt_design
    route_design
    phys_opt_design
    report route
    report_route_status -file route.status.rpt
    report_power -file route.power.rpt
    report_design_analysis -congestion -file route.congestion.rpt
    write_checkpoint -force route.dcp
}
puts "IMPLEMENT_DONE $stage"
