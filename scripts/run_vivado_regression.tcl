# Run with: vivado -mode batch -source scripts/run_vivado_regression.tcl
# Vivado 2026.1 and applicable AMD IP licenses required.
# Create isolated copy OUTSIDE the repository to preserve archived traces.
proc find_trace {dir name} {
    set hits {}
    foreach item [glob -nocomplain -directory $dir *] {
        if {[file isdirectory $item]} {
            set hits [concat $hits [find_trace $item $name]]
        } elseif {[file tail $item] eq $name} {
            lappend hits $item
        }
    }
    return $hits
}
proc verify_bytes {csv hex} {
    set f [open $hex r]
    set ref [regexp -all -inline {\S+} [read $f]]
    close $f
    if {[llength $ref] != 1024} {error "Expected 1024 reference bytes"}
    set f [open $csv r]
    set h [gets $f]
    if {[string trim $h] ne "Indice,Byte"} {close $f; error "Unexpected byte-trace header"}
    set i 0
    while {[gets $f line] >= 0} {
        if {![regexp {^([0-9]+),([0-9]+)$} [string trim $line] -> idx byte]} {
            close $f; error "Malformed trace row: $line"
        }
        if {$i >= 1024 || $idx != $i || [scan [lindex $ref $i] %x] != $byte} {
            close $f; error "Byte mismatch at row $i"
        }
        incr i
    }
    close $f
    if {$i != 1024} {error "Expected 1024 received bytes, got $i"}
    puts "PASS: 1024/1024 bytes match; 0/8192 erroneous bits"
}
# Source this file under regular Tcl for syntax and CSV verifier testing.
if {[llength [info commands open_project]] == 0} {
    if {[llength $argv] == 3 && [lindex $argv 0] eq "--verify"} {
        verify_bytes [lindex $argv 1] [lindex $argv 2]
    } else {
        puts "Vivado is required for simulation; use --verify CSV HEX for offline trace checking."
    }
    return
}
set repo [file normalize [file join [file dirname [info script]] ..]]
set source_dir [file join $repo PROYECTOS Sistema_16QAM_OFDM_REGRESION]
set run_dir [file normalize [file join $repo .. ofdm-vivado-runs run-[clock seconds]-[pid]]]
set trace bytes_rx_cordic_ip_vivado.csv
if {[file exists $run_dir]} {error "Run directory already exists"}
file mkdir [file dirname $run_dir]
file copy $source_dir $run_dir
# Strictly remove pre-existing archived target trace from the COPY only.
foreach old [find_trace $run_dir $trace] {file delete $old}
set rc [catch {
    open_project [file join $run_dir Sistema_16QAM_OFDM.xpr]
    set_property top tb_rom_fifo_qam_ofdm_phase_cordic_ip_bytes_top [get_filesets sim_1]
    set_property xsim.simulate.runtime 0ns [get_filesets sim_1]
    if {[llength [get_ips -quiet]] > 0} {generate_target all [get_ips]}
    update_compile_order -fileset sources_1
    update_compile_order -fileset sim_1
    launch_simulation -simset sim_1 -mode behavioral
    run all
    close_sim
    set traces [find_trace $run_dir $trace]
    if {[llength $traces] != 1} {error "Expected one fresh trace; got [llength $traces]"}
    verify_bytes [lindex $traces 0] [file join $run_dir matlab imagen_32x32.hex]
    close_project
    puts "Evidence directory: $run_dir"
} failure options]
if {$rc} {
    puts stderr "FAIL: $failure"
    puts stderr "Run directory retained for diagnosis: $run_dir"
    exit 1
}
exit 0
