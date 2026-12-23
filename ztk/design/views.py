# place of the boat on the screen of each device -> the middle of the chart picture
for n,w,h,z,x,y in (("narrow",360,780,15.35,262,372),("phone",390,844,15.35,235,470),("moved",390,844,15.0,290,560),("tablet",1180,820,15.7,740,520),("computer",1440,868,15.95,900,560)):
    d=360/(256*2**z); lon=-76.45957-(x-w/2)*d; lat=38.96706+(y-h/2)*d*.7775
    print(n,f"{lon:.5f},{lat:.5f},{z}",f"{2*w}x{2*h}")
