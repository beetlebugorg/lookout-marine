# A boat that is not there. It sails north from Annapolis, to try a plugin at a desk.
package require lookout

lookout::work {
    set start [lookout::now]
    lookout::status main running "This boat is not real."
    lookout::timer 1 1 sail
    sail
}

proc sail {} {
    # 5 knots are 5 minutes of latitude in an hour.
    set north [expr {([lookout::now] - $::start) * 5.0 / 3600 / 60}]
    lookout::publish-position main [expr {38.95 + $north}] -76.45 0
    # The speed is in meters per second, and the course in degrees.
    lookout::publish main {navigation.speedOverGround navigation.courseOverGroundTrue} {2.57 0} 0
}
