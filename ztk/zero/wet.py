# Makes wet.txt from answers.tcl and grid.bin: "1" where a point of the grid and the
# next ones to the right and below are water (a depth area or a dredged one, no land).
import struct,subprocess,sys
d=sys.argv[1]; nx,ny=500,414
tcl='''namespace eval ask {}
source -encoding utf-8 %s/answers.tcl
set out {}
foreach a $::ask::answers { set d 0; foreach id $a { set c [dict get [lindex $::ask::things $id] class]; if {$c in {DEPARE DRGARE}} {set d 1}; if {$c eq "LNDARE"} {set d 0; break} }; append out $d }
puts $out
'''%d
r=subprocess.run(['/opt/homebrew/bin/tclsh'],input=tcl,capture_output=True,text=True); w=r.stdout.strip()
if not w: sys.exit(r.stderr)
g=struct.unpack('>%dH'%(nx*ny),open(d+'/grid.bin','rb').read()); b=bytearray(b'0'*(nx*ny))
for j in range(ny-1):
    for i in range(nx-1):
        n=j*nx+i
        if all(w[g[k]]=='1' for k in(n,n+1,n+nx,n+nx+1)): b[n]=49
open(d+'/wet.txt','wb').write(b); print('water share %.3f'%(b.count(49)/(nx*ny)))
