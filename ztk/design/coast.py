# The land of the United States for the map of the NOAA waters, from the
# coastline of the app (vendor/gshhg, LGPL). Each line: land or lake, then
# X Y ... (small lakes are left out) from 0 to 1 over the width of the map. The last line is its height.
import gzip,json,math,sys
W,S,E,N=-127.5,23.5,-65.5,50.5
my=lambda la:(1-math.asinh(math.tan(math.radians(la)))/math.pi)/2
x0,k=(W+180)/360,360/(E-W); y0=my(N)
out={1:[],2:[]}
for f in json.load(gzip.open(sys.argv[1]))["features"]:
    g=f["geometry"]; polys=[g["coordinates"]] if g["type"]=="Polygon" else g["coordinates"]
    for p in polys:
        xs=[a[0] for a in p[0]]; ys=[a[1] for a in p[0]]
        if max(xs)<W or min(xs)>E or max(ys)<S or min(ys)>N or max(xs)-min(xs)>350: continue
        if f["properties"]["level"]==2 and (max(xs)-min(xs))*(max(ys)-min(ys))<.7: continue
        q=[(((a+180)/360-x0)*k,(my(b)-y0)*k) for a,b in p[0]]
        q=[(min(2,max(-1,a)),min(2,max(-1,b))) for a,b in q]
        out[f["properties"]["level"]].append(q)
for lv,name in((1,"land"),(2,"lake")):
    for q in out[lv]: print(name," ".join(f"{a:.4f} {b:.4f}" for a,b in q))
print("height",f"{(my(S)-y0)*k:.4f}")
