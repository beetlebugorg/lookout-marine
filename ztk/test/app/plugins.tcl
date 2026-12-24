# What `lookout::plugin list` gives for the five plugins of the app, with the
# texts of their manifests in `plugins/`.
set ::plugins {
    {id org.beetlebug.ais name {AIS targets} version 1.0 origin bundled live 1 state running detail {} items {} settings {
        {key cpa_limit label {Closest approach (CPA)} about {Alarm when a vessel will pass closer than this.} kind number unit m min 93 max 9260 default 926 section alarms group {Collision alarm} value 926}
        {key tcpa_limit label {Time to closest approach (TCPA)} about {Alarm only when that pass is this soon or sooner.} kind number unit min min 1 max 60 default 10 section alarms group {Collision alarm} value 10}
        {key cpa_alarm label {Collision alarm} about {Sound the alarm and colour the vessel red. Off silences both.} kind toggle default 1 section alarms group {Collision alarm} value 1}
        {key vector_min label {Course vectors} about {How far ahead of each vessel its course line is drawn.} kind number unit min min 1 max 24 default 6 section vessels group {AIS targets} value 6}
        {key min_sog label {Hide targets under} about {Leave out vessels slower than this. Zero shows every one, moored ships included.} kind number unit kn min 0 max 5 default 0 section vessels group {AIS targets} value 0}
    }}
    {id org.beetlebug.laylines name Laylines version 1.0 origin bundled live 1 state running detail {} items {} settings {
        {key upwind_deg label {Upwind angle} about {How close to the true wind the boat holds on the beat. Half the angle you tack through.} kind number unit deg min 25 max 60 default 45 section display group Laylines value 45}
        {key downwind_deg label {Downwind angle} about {How deep the boat runs, measured off the true wind the same way. At 180 the two lines lie on top of each other.} kind number unit deg min 120 max 180 default 170 section display group Laylines value 170}
    }}
    {id org.beetlebug.nmea0183 name {NMEA 0183} version 1.0 origin bundled live 1 state running detail {} items {} settings {
        {key connections label Connections about {} kind list section connections group Connections fields {{key name label Name about {What you call this source. Leave it empty to show the address.} kind text default {} placeholder {} optional 1} {key host label Address about {The name or IP address of the instrument network's gateway.} kind text default {} placeholder {} optional 0} {key port label Port about {Most WiFi gateways serve NMEA 0183 on port 10110.} kind number unit {} min 1 max 65535 default 10110} {key enabled label On about {Off closes the connection and stops reconnecting.} kind toggle default 1}} value {} max 16 add {Add Connection} empty {No connections yet.} footer {Give the address of your instrument network's gateway. Most WiFi gateways serve NMEA 0183 on port 10110. Everything switched on here feeds the same chart.} switch enabled}
    }}
    {id org.beetlebug.ownship name {Own ship} version 1.0 origin bundled live 1 state running detail {} items {} settings {
        {key vector_min label {Course vector} about {How far ahead of the boat its course line reaches, at the speed it is making now.} kind number unit min min 1 max 24 default 6 section vessels group {Own ship} value 6}
    }}
    {id org.beetlebug.signalk name {Signal K} version 1.0 origin bundled live 1 state running detail {} items {} settings {
        {key servers label {Signal K servers} about {} kind list section connections group {Signal K servers} fields {{key name label Name about {What you call this server. Leave it empty to show the address.} kind text default {} placeholder {} optional 1} {key host label Address about {The name or IP address of the Signal K server.} kind text default {} placeholder {} optional 0} {key port label Port about {Most Signal K servers stream on port 8375, and on port 3000 with WebSocket.} kind number unit {} min 1 max 65535 default 8375} {key websocket label WebSocket about {Read the WebSocket stream instead of the plain one. The reference server serves it on port 3000.} kind toggle default 0} {key enabled label On about {Off closes the stream and stops reconnecting.} kind toggle default 1}} value {} max 16 add {Add Server} empty {No servers yet.} footer {A Signal K server sends the whole boat as one stream of updates on port 8375. Give its address, and everything switched on here feeds the same chart.} switch enabled}
    }}
}
