from PIL import Image
import os; D=os.path.dirname(os.path.abspath(__file__))+'/'
im=Image.open(D+'IMG_0240.PNG').convert('RGB'); W,H=im.size
hx=lambda p:'#%02X%02X%02X'%p
pts={'kb_bg_strip':(300,1260),'kb_bg_between_rows':(700,1435),'kb_bg_bottom':(700,1980),'key_num':(60,1300),'key_sym_row3':(330,1650),
'key_hash':(60,1640),'key_ABC':(60,1820),'space':(760,1860),'return':(1100,1830),'backspace_key':(1235,1640),'text_white':(90,1352),'menu_btn_bg':(70,1180),'divider':(586,1200),'host_bg':(700,1080)}
for k,(x,y) in pts.items(): print(k,(x,y),hx(im.getpixel((x,y))))
def runs(line):
    out=[];prev=None;start=0
    for i,c in enumerate(line):
        if c!=prev:
            if prev is not None: out.append((start,i-1,hx(prev)))
            prev=c;start=i
    out.append((start,len(line)-1,hx(prev)));return out
q=lambda c:tuple((v//6)*6 for v in c)
col=[q(im.getpixel((120,y))) for y in range(1100,H)]
print('col x=120:',[(a+1100,b+1100,c) for a,b,c in runs(col) if b-a>4])
for y in (1300,1640,1880):
    row=[q(im.getpixel((x,y))) for x in range(W)]
    print('row y=%d:'%y,[r for r in runs(row) if r[1]-r[0]>4])
for y in range(1282,1306):
    xs=[x for x in range(25,80) if sum(im.getpixel((x,y)))>3*55]
    print(y, xs[0] if xs else None)
e=Image.open(D+'IMG_0241.PNG').convert('RGB')
print('emoji search bg',hx(e.getpixel((700,1170))),'emoji panel bg',hx(e.getpixel((700,1700))),'cat selected bg',hx(e.getpixel((268,1740))),'accent blue',hx(e.getpixel((505,1930))),'bottom bar bg',hx(e.getpixel((350,1880))),'placeholder text', hx(e.getpixel((180,1205))))
g=Image.open(D+'IMG_0243.PNG').convert('RGB')
print('gif chip sel',hx(g.getpixel((60,1745))),'gif bg',hx(g.getpixel((700,1700))))
