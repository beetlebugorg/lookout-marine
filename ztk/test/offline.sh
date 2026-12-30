#!/bin/sh
# Tests offline.py: a test that stays on its own computer passes, and one that goes out
# fails and names the address. 192.0.2.1 and `.test` belong to nobody by the rules of the
# internet, so even with a broken offline.py this asks no server of somebody.
here=$(cd "$(dirname "$0")" && pwd)
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cat > "$t/go.py" << 'END'
import socket, sys
own = socket.create_server(("127.0.0.1", 0))
socket.create_connection(own.getsockname(), 5)
for name in sys.argv[1:]:
    try:
        socket.create_connection((name, 80), 5)
    except OSError:
        pass
END
bad=0
try() {
    want=$1 word=$2
    shift 2
    code=0
    python3 "$here/offline.py" "$@" > "$t/said" 2>&1 || code=$?
    [ $code = "$want" ] && { [ -z "$word" ] || grep -qF -- "$word" "$t/said"; } || { bad=1; echo "wrong: $*: code $code and not $want, or no \"$word\" in: $(cat "$t/said")"; }
}
try 0 "" python3 "$t/go.py"
try 7 "" sh -c 'exit 7'
if [ "$(uname)" = Linux ]; then
    try 1 "192.0.2.1 port 80" python3 "$t/go.py" 192.0.2.1
    try 1 "nobody.test" python3 "$t/go.py" nobody.test
    # Two programs deep, and with a proxy that would hide the address
    try 1 "192.0.2.1 port 80" env https_proxy=http://127.0.0.1:1 sh -c "python3 '$t/go.py' 192.0.2.1"
else
    try 1 "" python3 -c 'import socket; socket.create_connection(("192.0.2.1", 80), 5)'
fi
[ $bad = 0 ] && echo "offline: all as it must be"
exit $bad
