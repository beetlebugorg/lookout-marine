# A sounder that sends the depth over TCP: one number in meters on each line.
package require lookout

lookout::work {
    lookout::links connections -line depth
}

proc depth {id line} {
    if {![string is double -strict $line]} return
    lookout::publish $id environment.depth.belowTransducer $line 0
}
