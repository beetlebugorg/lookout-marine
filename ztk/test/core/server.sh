# For boat.sh, signalk.sh, noaa.sh, and online.sh, which read this file.
#     serve PROGRAM SCRIPT.tcl ?WORD ...?     starts the server SCRIPT.tcl, and sets `port`
# The program under test gets a home of its own: the app remembers a turned chart, and
# it must not change the settings of the person who runs this.
t=$(mktemp -d)
beat=
server=
more=
pace=0.2
trap 'kill $beat $server $more 2>/dev/null || :; rm -rf "$t"' EXIT
trap 'exit 1' INT TERM

serve() {
    program=$1 script=$2
    shift 2
    # The clock of ztk does not run with no display, so the server gets a line each
    # $pace seconds, and it ends with the last one. The servers of serve-http.tcl have
    # to answer at once, so noaa.sh and online.sh set a shorter pace.
    mkfifo "$t/beat"
    ZTK_HEADLESS=1 HOME=$t/server XDG_CONFIG_HOME=$t/server XDG_DATA_HOME=$t/server "$program" "$here/$script" "$t" "$@" &
    server=$!
    while echo; do sleep $pace; done > "$t/beat" 2>/dev/null &
    beat=$!
    n=0
    until [ -f "$t/port" ]; do
        n=$((n + 1))
        if [ $n -gt 100 ]; then echo "FAILED $script did not start"; exit 1; fi
        sleep 0.1
    done
    port=$(cat "$t/port")
    export HOME=$t/home XDG_CONFIG_HOME=$t/home/config XDG_DATA_HOME=$t/home/data XDG_CACHE_HOME=$t/home/cache ZTK_HEADLESS="${ZTK_HEADLESS-1}"
    mkdir "$HOME"
}
