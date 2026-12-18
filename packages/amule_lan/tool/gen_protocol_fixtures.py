import hashlib, hmac, json, os, re, sys, ipaddress
OUT = sys.argv[1]
def w(rel, obj):
    p = os.path.join(OUT, rel); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        text = json.dumps(obj, ensure_ascii=False, indent=2)
        # A lone surrogate cannot be written as UTF-8: it goes out as a JSON escape.
        f.write(re.sub("[\ud800-\udfff]", lambda m: "\\u%04x" % ord(m.group()), text)); f.write("\n")
def sha(b): return hashlib.sha256(b).hexdigest()
def mac(key, msg): return hmac.new(key, msg.encode("utf-8"), hashlib.sha256).hexdigest()

# ---------- sanitize ----------
WS = set([0x20,0xA0,0x1680,0x2028,0x2029,0x202F,0x205F,0x3000,0xFEFF] + list(range(0x2000,0x200B)))
def units(s): b=s.encode("utf-16-le", errors="surrogatepass"); return [int.from_bytes(b[i:i+2],"little") for i in range(0,len(b),2)]
def from_units(u): return b"".join(x.to_bytes(2,"little") for x in u).decode("utf-16-le", errors="surrogatepass")
def sanitize(s):
    u=[c for c in units(s) if not (c<=0x1F or 0x7F<=c<=0x9F)]
    while u and u[0] in WS: u.pop(0)
    while u and u[-1] in WS: u.pop()
    u=u[:64]
    if u and 0xD800<=u[-1]<=0xDBFF: u.pop()
    while u and u[-1] in WS: u.pop()
    return from_units(u)

# ---------- ipv4 ----------
IPRE = re.compile(r'^(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})\.(0|[1-9][0-9]{0,2})$')
def ipv4(s):
    m=IPRE.match(s)
    if not m or any(int(g)>255 for g in m.groups()): return None
    return ipaddress.IPv4Address(s)
PRIV=[ipaddress.ip_network(n) for n in ("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16")]
def rfc1918(s):
    a=ipv4(s); return a is not None and any(a in n for n in PRIV)

# ---------- links ----------
UNRES=set(b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
def enc(s): return "".join(chr(b) if b in UNRES else "%%%02X"%b for b in s.encode("utf-8"))
def build(scheme,hosts,port,secret,name):
    return f"{scheme}://lan/pair?v=1&h={','.join(hosts)}&p={port}&s={secret}&n={enc(name)}"
def pctdec(s):
    s=s.replace("+"," "); out=bytearray(); i=0; b=s.encode("utf-8")
    while i<len(b):
        if b[i]==0x25:
            h=b[i+1:i+3]
            if len(h)<2 or not re.match(rb'^[0-9A-Fa-f]{2}$',h): raise ValueError
            out.append(int(h,16)); i+=3
        else: out.append(b[i]); i+=1
    return out.decode("utf-8")
def parse_query(q):
    m={}
    for el in q.split("&"):
        if el=="": continue
        k,_,v=el.partition("=")
        try: k=pctdec(k); v=pctdec(v)
        except Exception: return None
        m.setdefault(k,[]).append(v)
    for k in "vhpsn":
        if len(m.get(k,[]))!=1: return None
    if m["v"][0]!="1": return None
    hs=m["h"][0].split(",")
    if not (1<=len(hs)<=6) or len(set(hs))!=len(hs) or not all(rfc1918(h) for h in hs): return None
    p=m["p"][0]
    if not re.match(r'^[1-9][0-9]{0,4}$',p) or int(p)>65535: return None
    if not re.match(r'^[0-9a-f]{32}$',m["s"][0]): return None
    n=sanitize(m["n"][0])
    if n=="": return None
    return {"version":1,"hosts":hs,"port":int(p),"secret":m["s"][0],"name":n}
def parse_link(link,scheme):
    m=re.match(r'^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#]*)([^?#]*)(\?[^#]*)?(#.*)?$',link)
    if not m: return None
    sch,auth,path,q,frag=m.groups()
    if sch.lower()!=scheme or auth.lower()!="lan" or path!="/pair" or frag is not None or q is None: return None
    return parse_query(q[1:])

SCHEME="example"
CERT=bytes(range(1,33)); FP=sha(CERT); S=bytes([0x55])*16; SHEX=S.hex()
LINK=build(SCHEME,["192.168.1.20"],53123,SHEX,"Desktop")
def ann_msg(host,port,fp,name): return f"amule-lan-announce-v1\n{host}\n{port}\n{fp}\n{name}"
def claim_msg(fp): return f"amule-lan-claim-v1\n{fp}"
MAC=mac(S,ann_msg("192.168.1.30",4714,FP,"Phone")); PROOF=mac(S,claim_msg(FP))
TOKEN="4"*64
w("pairing/vectors.json",{
 "description":"Worked example of spec section 6.6. certificateDer is a 32-byte stand-in, not a real certificate.",
 "certificateDerHex":CERT.hex(),"fingerprint":FP,"secretHex":SHEX,"scheme":SCHEME,"link":LINK,
 "announce":{"host":"192.168.1.30","port":4714,"fingerprint":FP,"name":"Phone",
   "macInput":ann_msg("192.168.1.30",4714,FP,"Phone"),"mac":MAC},
 "announceNonAscii":{"host":"10.0.0.7","port":4714,"fingerprint":FP,"name":"Téléphone ☎",
   "macInput":ann_msg("10.0.0.7",4714,FP,"Téléphone ☎"),"mac":mac(S,ann_msg("10.0.0.7",4714,FP,"Téléphone ☎"))},
 "claim":{"proofInput":claim_msg(FP),"proof":PROOF},
 "token":TOKEN,"tokenSha256":sha(TOKEN.encode("ascii"))})

# names
names=[("Desktop","Desktop"),("  Desktop  ","Desktop"),("Desk\ttop","Desktop"),("Desk\u0085top","Desktop"),
 (" Desktop﻿","Desktop"),(" Living room　","Living room"),("Line\nbreak","Linebreak"),
 ("Café","Café"),("","") ,("   ",""),("\u0001\u0002",""),
 ("A"*70,"A"*64),("A"*63+"\U0001F600","A"*63),("A"*62+"\U0001F600x","A"*62+"\U0001F600"),
 ("A"*63+" B","A"*63),("Desktop ​","Desktop ​"),
 ("abc\ud800","abc"),("abc\ud800 ","abc"),("A"*63+"\ud800xyz","A"*63),("abc\udc00","abc\udc00"),("a\udc00b","a\udc00b")]
w("pairing/name_vectors.json",{"description":"sanitizeDeviceName (spec 6.2). Strings are JSON-escaped; lengths are UTF-16 code units. U+200B is not in the whitespace set and is kept. A final unpaired high surrogate is dropped with or without truncation; any other unpaired surrogate is kept.",
 "cases":[{"raw":a,"sanitized":sanitize(a)} for a,_ in names]})
for a,e in names: assert sanitize(a)==e,(a,sanitize(a),e)

# links
good=[("single host",LINK),
 ("three hosts, name with space and non-ASCII",build(SCHEME,["10.0.0.5","192.168.1.20","172.16.4.1"],4000,SHEX,"Living room PC é")),
 ("unknown parameter ignored",LINK+"&x=1"),
 ("plus decodes to space",f"{SCHEME}://lan/pair?v=1&h=192.168.1.20&p=53123&s={SHEX}&n=Living+room"),
 ("scheme and host case-insensitive",LINK.replace("example://lan","EXAMPLE://LAN")),
 ("parameters in another order",f"{SCHEME}://lan/pair?n=Desktop&s={SHEX}&p=53123&h=192.168.1.20&v=1"),
 ("six hosts",build(SCHEME,[f"10.0.0.{i}" for i in range(1,7)],53123,SHEX,"Desktop")),
 ("name trimmed by sanitizing",f"{SCHEME}://lan/pair?v=1&h=192.168.1.20&p=53123&s={SHEX}&n=%20Desktop%20"),
 ("port 65535 and 172.31 edge",build(SCHEME,["172.31.255.254"],65535,SHEX,"Desktop"))]
bad=[("duplicate n",LINK+"&n=Other"),("missing n",LINK.split("&n=")[0]),("v=2",LINK.replace("v=1","v=2")),
 ("seven hosts",build(SCHEME,[f"10.0.0.{i}" for i in range(1,8)],53123,SHEX,"Desktop")),
 ("uppercase hex secret",LINK.replace(SHEX,SHEX.upper().replace("5","5")).replace("s=5555","s=AAAA")),
 ("secret too short",LINK.replace(SHEX,SHEX[:30])),
 ("name empty after sanitizing",LINK.replace("n=Desktop","n=%20%09")),
 ("public IPv4",LINK.replace("192.168.1.20","8.8.8.8")),("172.32 is not private",LINK.replace("192.168.1.20","172.32.0.1")),
 ("leading zero octet",LINK.replace("192.168.1.20","192.168.01.20")),("octet over 255",LINK.replace("192.168.1.20","192.168.1.256")),
 ("duplicate host",LINK.replace("h=192.168.1.20","h=192.168.1.20,192.168.1.20")),("empty host item",LINK.replace("h=192.168.1.20","h=192.168.1.20,")),
 ("port 0",LINK.replace("p=53123","p=0")),("port 65536",LINK.replace("p=53123","p=65536")),("port leading zero",LINK.replace("p=53123","p=053123")),
 ("wrong host",LINK.replace("://lan/","://pair/")),("wrong path",LINK.replace("/pair?","/pairing?")),("trailing slash path",LINK.replace("/pair?","/pair/?")),
 ("with port in authority",LINK.replace("://lan/","://lan:80/")),("fragment",LINK+"#x"),("other scheme",LINK.replace("example:","https:")),
 ("bad percent escape",LINK.replace("n=Desktop","n=Desk%zztop")),("invalid UTF-8",LINK.replace("n=Desktop","n=%FF"))]
cases=[]
for d,l in good:
    r=parse_link(l,SCHEME); assert r,d; cases.append({"description":d,"link":l,"valid":True,"parsed":r})
for d,l in bad:
    assert parse_link(l,SCHEME) is None,d; cases.append({"description":d,"link":l,"valid":False})
builds=[{"hosts":["192.168.1.20"],"port":53123,"secret":SHEX,"name":"Desktop","link":LINK},
 {"hosts":["10.0.0.5","192.168.1.20"],"port":4000,"secret":SHEX,"name":"Living room PC é + 1/2","link":build(SCHEME,["10.0.0.5","192.168.1.20"],4000,SHEX,"Living room PC é + 1/2")}]
w("pairing/links.json",{"description":"parsePairingLink(link, scheme) with scheme 'example', and buildPairingLink (spec 6.2). A rejected link has no reason field on purpose: only the verdict is contract.","scheme":SCHEME,"parse":cases,"build":builds})

# interfaces
ifs=[("en0",False),("en1",False),("eth0",False),("wlan0",False),("Wi-Fi",False),("Ethernet",False),("Ethernet 2",False),
 ("docker0",True),("br-1a2b3c",True),("veth12ab",True),("vmnet8",True),("vboxnet0",True),("bridge100",True),("vnic0",True),
 ("VMware Network Adapter VMnet8",True),("VirtualBox Host-Only Network",True),("vEthernet (WSL)",True),("vEthernet (Default Switch)",True),("Bridge",True),("utun3",False)]
VIRT=["docker","br-","veth","vmnet","vboxnet","vethernet","bridge","vnic","vmware","virtualbox"]
for n,e in ifs: assert any(v in n.lower() for v in VIRT)==e,n
w("pairing/interface_vectors.json",{"description":"Interface names excluded from the link's h (spec 6.2): case-insensitive substring match.","substrings":VIRT,
 "cases":[{"name":n,"excluded":e} for n,e in ifs]})

# offers
def in_prefix(host,prefix):
    return ipaddress.IPv4Address(host) in ipaddress.ip_network(prefix)
def decide(link_valid,offer,f):
    if not link_valid: return {"outcome":"invalid"}
    if not f["available"]: return {"outcome":"unavailable"}
    if not f["enabled"]: return {"outcome":"sharingOff"}
    if f["blocking"]=="serviceStopped": return {"outcome":"serviceStopped"}
    if f["blocking"]=="bindFailed": return {"outcome":"bindFailed"}
    if f["wifiPrefix"] is None: return {"outcome":"noWifi"}
    for h in offer["hosts"]:
        if in_prefix(h,f["wifiPrefix"]): return {"outcome":"ready","host":h,"unknownNetworkWarning":not f["onKnownNetwork"]}
    return {"outcome":"notSameNetwork"}
base={"available":True,"enabled":True,"wifiPrefix":"192.168.1.0/24","onKnownNetwork":True,"blocking":None}
o1=parse_link(LINK,SCHEME); o3=parse_link(build(SCHEME,["10.0.0.5","192.168.1.20","192.168.1.21"],53123,SHEX,"Desktop"),SCHEME)
ov=[("ready on a known network",LINK,base),("ready on an unknown network warns",LINK,{**base,"onKnownNetwork":False}),
 ("invalid link",LINK.replace("v=1","v=2"),base),("unavailable wins over everything else",LINK,{**base,"available":False,"enabled":False,"wifiPrefix":None}),
 ("sharing off",LINK,{**base,"enabled":False}),("service stopped",LINK,{**base,"blocking":"serviceStopped"}),("bind failed",LINK,{**base,"blocking":"bindFailed"}),
 ("no wifi",LINK,{**base,"wifiPrefix":None}),("not same network",LINK,{**base,"wifiPrefix":"192.168.0.0/24"}),
 ("first host inside the prefix, in link order",build(SCHEME,["10.0.0.5","192.168.1.20","192.168.1.21"],53123,SHEX,"Desktop"),base),
 ("wider prefix",LINK,{**base,"wifiPrefix":"192.168.0.0/16"})]
oc=[]
for d,l,f in ov:
    p=parse_link(l,SCHEME); oc.append({"description":d,"link":l,"facts":f,"expected":decide(p is not None,p,f)})
w("pairing/offer_vectors.json",{"description":"decidePairingOffer(parsePairingLink(link,'example'), facts) (spec 6.3). Rows of the spec's table are checked top to bottom.","cases":oc})

# announce
def ann_body(host="192.168.1.30",port=4714,fp=FP,name="Phone",m=None,extra=None):
    d={"host":host,"port":port,"fingerprint":fp,"name":name,"mac":m if m is not None else mac(S,ann_msg(host,port,fp,name))}
    if extra: d.update(extra)
    return d
def raw(d): return json.dumps(d,ensure_ascii=False,separators=(",",":"))
A=[]
def add(desc,body,status,code,method="POST",target="/api/v1/pairing/announce"):
    A.append({"description":desc,"method":method,"target":target,"body":body,"status":status,"code":code})
add("valid",raw(ann_body()),204,None)
add("valid with unknown key",raw(ann_body(extra={"future":1})),204,None)
add("valid non-ASCII name",raw(ann_body(host="10.0.0.7",name="Téléphone ☎")),204,None)
add("wrong mac",raw(ann_body(m="0"*64)),403,"pairing_proof_invalid")
add("mac over another port",raw({**ann_body(),"port":4715}),403,"pairing_proof_invalid")
add("uppercase mac",raw(ann_body(m=MAC.upper())),400,"bad_request")
add("public host",raw(ann_body(host="8.8.8.8")),400,"bad_request")
add("host with leading zero",raw(ann_body(host="192.168.1.030")),400,"bad_request")
add("port as string",raw({**ann_body(),"port":"4714"}),400,"bad_request")
add("port with fraction",'{"host":"192.168.1.30","port":4714.0,"fingerprint":"%s","name":"Phone","mac":"%s"}'%(FP,MAC),400,"bad_request")
add("port 0",raw(ann_body(port=0)),400,"bad_request")
add("port 65536",raw(ann_body(port=65536)),400,"bad_request")
add("short fingerprint",raw(ann_body(fp=FP[:63])),400,"bad_request")
add("empty name",raw(ann_body(name="")),400,"bad_request")
add("name not sanitized",raw(ann_body(name="Phone ")),400,"bad_request")
add("missing name",raw({k:v for k,v in ann_body().items() if k!="name"}),400,"bad_request")
add("body is an array","[]",400,"bad_request")
add("body is not JSON","host=1",400,"bad_request")
add("body over 4096 bytes",raw(ann_body(extra={"pad":"x"*4100})),400,"bad_request")
add("other path",raw(ann_body()),404,"not_found",target="/api/v1/pairing/claim")
add("other method",None,405,"method_not_allowed",method="GET")
for c in A:
    if c["body"] and c["status"]==204: assert len(c["body"].encode())<=4096
w("pairing/announce_vectors.json",{"description":"The client's pairing listener (spec 6.4) with the secret of pairing/vectors.json. body is the exact request body (UTF-8), null for none. A 405 carries Allow: POST.",
 "secretHex":SHEX,"cases":A})
w("pairing/claim_request.json",{"proof":PROOF})
w("pairing/claim_response.json",{"token":TOKEN,"clientId":"0123456789abcdef0123456789abcdef"})

# auth headers
T=TOKEN
H=[("Bearer exact",["Bearer "+T],True),("lowercase scheme",["bearer "+T],True),("uppercase scheme",["BEARER "+T],True),
 ("surrounding spaces and tab trimmed",[" \tBearer "+T+" "],True),
 ("missing",[],False),("two headers",["Bearer "+T,"Bearer "+T],False),("two spaces",["Bearer  "+T],False),
 ("tab separator",["Bearer\t"+T],False),("uppercase token",["Bearer "+"A"*64],False),("63 chars",["Bearer "+T[:63]],False),
 ("65 chars",["Bearer "+T+"4"],False),("other scheme",["Basic "+T],False),("no scheme",[T],False),("non-hex",["Bearer "+"g"*64],False),("empty",[""],False)]
w("auth/header_vectors.json",{"description":"Authorization header lines of one request -> accepted format or 401 (spec 7). 'valid' is about the format only; the hash must then match a stored client.",
 "cases":[{"description":d,"headers":h,"valid":v} for d,h,v in H],
 "tokenHashes":[{"token":t,"tokenSha256":sha(t.encode("ascii"))} for t in [T,"0"*64,"0123456789abcdef"*4]]})

# info
w("info_response.json",{"protocolVersions":[1],"clientId":"0123456789abcdef0123456789abcdef","clientName":"Desktop","maxStreamsPerClient":2})

# ids & media
def fid(sig): return sha(("amule-lan-file-v1\n"+sig).encode("utf-8"))[:32]
sigs=["Film.mkv:1048576:1763251200000",".hidden song.mp3:5242880:1763164800000","a:b:c.mkv:10:1","Café\tnoir.flac:123:1700000000000","Film.mkv:1048576:1763251200001"]
w("files/id_vectors.json",{"description":"id = first 32 hex of SHA-256('amule-lan-file-v1\\n' + signature) (spec 9.1). signature = exportSignature(name, length, lastModified) = name:length:lastModified.",
 "cases":[{"signature":s,"id":fid(s)} for s in sigs]})
assert fid(sigs[0])=="1870a8574271178938d92ccf4636f5a7"
TABLE={"mkv":("video","video/x-matroska"),"webm":("video","video/webm"),"mp4":("video","video/mp4"),"m4v":("video","video/mp4"),"mov":("video","video/quicktime"),
 "avi":("video","video/x-msvideo"),"mpg":("video","video/mpeg"),"mpeg":("video","video/mpeg"),"ts":("video","video/mp2t"),"m2ts":("video","video/mp2t"),
 "wmv":("video","video/x-ms-wmv"),"ogv":("video","video/ogg"),"mka":("audio","audio/x-matroska"),"mp3":("audio","audio/mpeg"),"m4a":("audio","audio/mp4"),
 "aac":("audio","audio/aac"),"flac":("audio","audio/flac"),"ogg":("audio","audio/ogg"),"oga":("audio","audio/ogg"),"opus":("audio","audio/ogg"),
 "wav":("audio","audio/wav"),"wma":("audio","audio/x-ms-wma")}
def ext(n):
    t=n.rstrip(" .")
    return t.rsplit(".",1)[1].lower() if "." in t else ""
def disp(n): return n.lstrip(".") or "file"
MN=["Film.mkv","x.MKV ","film.mkv.","film.mkv. . ",".mkv","Clip.Mp4","song.OPUS","a.m2ts","noext","file.","film.apk","movie.mkv.exe","archive.zip","page.html",".hidden song.mp3","Track 01.FLAC"]
mc=[]
for n in MN:
    e=ext(n)
    if e in TABLE: mc.append({"name":n,"listed":True,"extension":e,"kind":TABLE[e][0],"mimeType":TABLE[e][1],"displayName":disp(n)})
    else: mc.append({"name":n,"listed":False,"extension":e})
w("files/media_vectors.json",{"description":"File name in Incoming -> listed or not, kind, mimeType and the list's display name (spec 9.1). extension = fileExtensionOf(name): trailing spaces and dots dropped, text after the last dot, lowercased.","table":{k:{"kind":v[0],"mimeType":v[1]} for k,v in TABLE.items()},"cases":mc})

# list
f1={"id":fid(sigs[0]),"name":"Film.mkv","sizeBytes":1048576,"mimeType":"video/x-matroska","kind":"video","state":"complete","completedAtMs":1763251200000}
f2={"id":fid(sigs[1]),"name":"hidden song.mp3","sizeBytes":5242880,"mimeType":"audio/mpeg","kind":"audio","state":"complete","completedAtMs":1763164800000}
unk_state={"id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","name":"Future.mkv","sizeBytes":10,"mimeType":"video/x-matroska","kind":"video","state":"downloading","completedAtMs":1763337600000,"availableRanges":[{"start":0,"end":9}]}
unk_kind={"id":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","name":"Book.epub","sizeBytes":20,"mimeType":"application/epub+zip","kind":"document","state":"complete","completedAtMs":1763200000000}
w("files/list_response.json",{"files":[unk_state,{**f1,"futureField":"ignored"},unk_kind,f2],"futureTopLevel":True})
w("files/list_expectations.json",{"description":"What each side does with files/list_response.json (spec 9). The client keeps keptIds in that order; the phone, given phoneFiles in Incoming, encodes exactly encodedFiles (the response's known entries without unknown fields).",
 "keptIds":[f1["id"],f2["id"]],
 "phoneFiles":[{"name":".hidden song.mp3","sizeBytes":5242880,"lastModified":1763164800000},{"name":"Film.mkv","sizeBytes":1048576,"lastModified":1763251200000},{"name":"setup.exe","sizeBytes":100,"lastModified":1763300000000}],
 "encodedFiles":[f1,f2]})

# ranges
RX=re.compile(r'^[\t\n\x0b\x0c\r \xa0]*bytes[\t\n\x0b\x0c\r \xa0]*=[\t\n\x0b\x0c\r \xa0]*([0-9]*)[\t\n\x0b\x0c\r \xa0]*-[\t\n\x0b\x0c\r \xa0]*([0-9]*)[\t\n\x0b\x0c\r \xa0]*$')
L=2**63-1
def toint(s):
    v=int(s); return v if v<=L else None
def drange(h,size):
    if size<=0: return None
    if h is None: return (0,size-1,False)
    m=RX.match(h)
    if not m: return None
    a,b=m.groups()
    if a=="" and b=="": return None
    if a=="":
        n=toint(b)
        if n is None or n==0: return None
        st=max(0,size-n); en=size-1
    else:
        fr=toint(a); to=size-1 if b=="" else toint(b)
        if fr is None or to is None or to<fr: return None
        st=fr; en=min(to,size-1)
    if st>=size: return None
    return (st,en,True)
SIZE=1000
RH=[None,"bytes=0-99","bytes=0-0","bytes=500-","bytes=-100","bytes=-2000","bytes=999-","bytes=0-5000"," bytes = 10 - 19 ","bytes= 10-19",
 "bytes=1000-","bytes=1000-1001","bytes=-0","bytes=-","bytes=5-3","Bytes=0-99","BYTES=0-99","bytes=0-99,200-299","items=0-99","bytes 0-99","bytes=abc","",
 "bytes=9223372036854775807-","bytes=9223372036854775808-","bytes=0-9223372036854775808","bytes=-9223372036854775808","bytes=0x10-20","bytes=+5-10","bytes=١-٩"]
rc=[]
for h in RH:
    r=drange(h,SIZE)
    if r is None: rc.append({"range":h,"status":416,"contentRange":f"bytes */{SIZE}","contentLength":None})
    else:
        st,en,p=r
        rc.append({"range":h,"status":206 if p else 200,"contentRange":f"bytes {st}-{en}/{SIZE}" if p else None,"contentLength":en-st+1})
w("content/range_vectors.json",{"description":"Range header value (null: no header) on a file of sizeBytes -> status, Content-Range, Content-Length (spec 9). On 416 contentLength is that of the error body, not given here. Whitespace in the regex is ECMAScript \\s restricted to ISO-8859-1: TAB LF VT FF CR SP NBSP. Digits are ASCII only.","sizeBytes":SIZE,"cases":rc})

# routing
INDEX_EMPTY=True
def route(method,target,auth,pending,body=None):
    path=target.split("?",1)[0]
    if not path.startswith("/api/"): return (404,"not_found",None)
    rest=path[len("/api/"):]
    seg=rest.split("/",1)[0]
    if seg=="" or not re.match(r'^v(0|[1-9][0-9]*)$',seg): return (404,"not_found",None)
    if seg!="v1": return (404,"unsupported_version",None)
    sub=path[len("/api/v1"):]
    if sub=="/pairing/claim":
        if method!="POST": return (405,"method_not_allowed","POST")
        if not pending: return (403,"pairing_closed",None)
        try: d=json.loads(body)
        except Exception: return (400,"bad_request",None)
        if not isinstance(d,dict) or not isinstance(d.get("proof"),str) or not re.match(r'^[0-9a-f]{64}$',d["proof"]): return (400,"bad_request",None)
        return (200,None,None) if d["proof"]==PROOF else (403,"pairing_proof_invalid",None)
    if auth!="valid": return (401,"unauthorized",None)
    routes={"/info":["GET"],"/clients/self":["DELETE"],"/files":["GET"]}
    if sub in routes:
        if method not in routes[sub]: return (405,"method_not_allowed",", ".join(routes[sub]))
        return ({"GET":200,"DELETE":204}[method],None,None)
    m=re.match(r'^/files/([^/]+)/content$',sub)
    if m:
        if method not in ("GET","HEAD"): return (405,"method_not_allowed","GET, HEAD")
        return (404,"file_not_found",None)
    return (404,"not_found",None)
RV=[("GET","/","none",False),("GET","/api","none",False),("GET","/api/","none",False),("GET","/API/v1/files","valid",False),
 ("GET","/api/vX/files","none",False),("GET","/api/v01/files","none",False),("GET","/api/v0/files","none",False),("GET","/api/v2","none",False),
 ("GET","/api/v2/files","valid",False),("POST","/api/v2/pairing/claim","none",True),
 ("GET","/api/v1","none",False),("GET","/api/v1","valid",False),("GET","/api/v1/","valid",False),
 ("GET","/api/v1/files","none",False),("GET","/api/v1/files","invalid",False),("GET","/api/v1/nothing","none",False),("GET","/api/v1/nothing","valid",False),
 ("GET","/api/v1/files","valid",False),("GET","/api/v1/files?x=1","valid",False),("GET","/api/v1/files/","valid",False),("HEAD","/api/v1/files","valid",False),
 ("get","/api/v1/files","valid",False),("get","/api/v1/files","none",False),
 ("GET","/api/v1/info","valid",False),("POST","/api/v1/info","valid",False),("DELETE","/api/v1/clients/self","valid",False),("GET","/api/v1/clients/self","valid",False),
 ("DELETE","/api/v1/clients/self","none",False),
 ("GET","/api/v1/files/"+"a"*32+"/content","valid",False),("HEAD","/api/v1/files/"+"a"*32+"/content","valid",False),("GET","/api/v1/files/XYZ/content","valid",False),
 ("POST","/api/v1/files/"+"a"*32+"/content","valid",False),("GET","/api/v1/files/"+"a"*32+"/content","none",False),
 ("GET","/api/v1/pairing/claim","none",True),("POST","/api/v1/pairing/claim","none",False),("POST","/api/v1/pairing/claim","valid",False)]
cases=[]
for m,t,a,p in RV:
    st,code,allow=route(m,t,a,p); cases.append({"method":m,"target":t,"auth":a,"pendingPairing":p,"body":None,"status":st,"code":code,"allow":allow})
for d,body in [("wrong proof",raw({"proof":"0"*64})),("right proof",raw({"proof":PROOF})),("uppercase proof",raw({"proof":PROOF.upper()})),("no proof",raw({})),("not JSON","proof"),("unknown key ignored",raw({"proof":PROOF,"x":1}))]:
    st,code,allow=route("POST","/api/v1/pairing/claim","none",True,body)
    cases.append({"method":"POST","target":"/api/v1/pairing/claim","auth":"none","pendingPairing":True,"body":body,"status":st,"code":code,"allow":allow,"description":d})
w("routing/order_vectors.json",{"description":"Phone request handling (spec 8 and 6.5). auth: none (no header), invalid (a well-formed token no client has), valid. The file index is empty. The pending pairing, when present, has the secret of pairing/vectors.json and the phone's fingerprint is that file's. A 401 carries WWW-Authenticate: Bearer; allow is the Allow header of a 405. A 200 on claim returns claim_response.json's shape (token and clientId are random).",
 "cases":cases})

# network ids
def netid(f):
    v4=[x for x in f["linkAddresses"] if ":" not in x]
    if not v4: return None
    addrs=sorted((ipaddress.IPv4Interface(x) for x in v4), key=lambda i:int(i.ip))
    ch=addrs[0]; prefix=str(ch.network)
    gw=""
    for r in f["routes"]:
        g=r.get("gateway")
        if r["isDefaultRoute"] and g and ":" not in g and g!="0.0.0.0": gw=g; break
    dh=f["dhcpServer"] if f["apiLevel"]>=30 else None
    dh="" if dh in (None,"0.0.0.0") else dh
    dns=sorted(set(x for x in f["dnsServers"] if ":" not in x), key=lambda s:int(ipaddress.IPv4Address(s)))
    dom=f["domains"] or ""
    canon="\n".join([prefix,gw,dh,",".join(dns),dom])
    return {"bindAddress":str(ch.ip),"wifiPrefix":prefix,"canonical":canon,"networkId":sha(("amule-lan-net-v1\n"+canon).encode())}
home={"apiLevel":34,"linkAddresses":["192.168.1.37/24","fe80::1/64"],"routes":[{"isDefaultRoute":True,"gateway":"192.168.1.1"}],"dhcpServer":"192.168.1.1","dnsServers":["192.168.1.1"],"domains":None}
NV=[("spec example",{**home,"linkAddresses":["192.168.1.37/24"]}),("IPv6 address ignored",home),
 ("two IPv4 addresses, lowest chosen",{**home,"linkAddresses":["192.168.1.50/24","192.168.1.9/24"]}),
 ("same two in the other order",{**home,"linkAddresses":["192.168.1.9/24","192.168.1.50/24"]}),
 ("DHCP 0.0.0.0 is empty",{**home,"dhcpServer":"0.0.0.0"}),("DHCP null is empty",{**home,"dhcpServer":None}),
 ("API 29 has no DHCP field",{**home,"apiLevel":29}),
 ("DNS out of order, IPv6 and duplicate dropped",{**home,"dnsServers":["8.8.8.8","192.168.1.1","2001:4860:4860::8888","8.8.8.8","1.1.1.1"]}),
 ("domains kept as returned",{**home,"domains":"lan home.arpa"}),
 ("first default IPv4 route with a gateway",{**home,"routes":[{"isDefaultRoute":False,"gateway":"192.168.1.254"},{"isDefaultRoute":True,"gateway":"fe80::1"},{"isDefaultRoute":True,"gateway":"0.0.0.0"},{"isDefaultRoute":True,"gateway":"192.168.1.254"},{"isDefaultRoute":True,"gateway":"192.168.1.1"}]}),
 ("no default route",{**home,"routes":[]}),("ten slash eight",{**home,"linkAddresses":["10.20.30.40/8"],"routes":[{"isDefaultRoute":True,"gateway":"10.0.0.1"}]}),
 ("no IPv4 is noIpv4",{**home,"linkAddresses":["fe80::1/64"]}),
 ("ISP default collides with the spec example",{**home,"linkAddresses":["192.168.1.200/24"]})]
nc=[]
for d,f in NV: nc.append({"description":d,"facts":f,"expected":netid(f)})
assert nc[0]["expected"]["networkId"]=="8d887803ee6df1f663d37aa0860f2a8fe8f9b834015106623d4c9ec772218b30"
w("network/id_vectors.json",{"description":"Wi-Fi LinkProperties facts -> bind address, wifiPrefix, canonical string and networkId (spec 4.1, 4.2). expected null means noIpv4.","cases":nc})

# network ids, iOS recipe (docs/plans/ios.md, section 6): no LinkProperties, no DHCP server,
# domains not read. A file of its own, so the Kotlin suite's reading of id_vectors.json is untouched.
def netid_ios(f):
    if f["address"] is None or f["prefixLength"] is None: return None
    prefix=str(ipaddress.IPv4Interface(f'{f["address"]}/{f["prefixLength"]}').network)
    gw=f["gateway"] or ""
    if ":" in gw or gw=="0.0.0.0": gw=""
    dns=sorted(set(x for x in f["dnsServers"] if ":" not in x), key=lambda s:int(ipaddress.IPv4Address(s)))
    canon="\n".join([prefix,gw,"",",".join(dns),""])
    return {"wifiPrefix":prefix,"canonical":canon,"networkId":sha(("amule-lan-net-ios-v1\n"+canon).encode())}
ihome={"address":"192.168.1.37","prefixLength":24,"gateway":"192.168.1.1","dnsServers":["192.168.1.1"]}
INV=[("home network",ihome),
 ("host bits masked",{**ihome,"address":"192.168.1.200"}),
 ("DNS out of order, IPv6 and duplicate dropped",{**ihome,"dnsServers":["8.8.8.8","192.168.1.1","2001:4860:4860::8888","8.8.8.8","1.1.1.1"]}),
 ("no DNS",{**ihome,"dnsServers":[]}),
 ("no gateway",{**ihome,"gateway":None}),
 ("ten slash eight",{**ihome,"address":"10.20.30.40","prefixLength":8,"gateway":"10.0.0.1"}),
 ("no IPv4 is noIpv4",{**ihome,"address":None,"prefixLength":None})]
w("network/ios_id_vectors.json",{"description":"iOS Wi-Fi facts (getifaddrs, the routing table, the resolver) -> wifiPrefix, canonical string and networkId (docs/plans/ios.md, section 6: the iOS recipe, amule-lan-net-ios-v1, with DHCP and domains always empty). expected null means noIpv4.",
 "cases":[{"description":d,"facts":f,"expected":netid_ios(f)} for d,f in INV]})

# upload
CAP=100
def dec(t,act,eng,prefs,rec):
    if t=="streamStarted":
        if not eng or rec is not None or prefs is None: return {"type":"none"}
        if prefs["up"]!=0 and prefs["up"]<=CAP: return {"type":"none"}
        return {"type":"lower","patchUp":CAP,"record":{"previousUp":prefs["up"],"applied":{"down":prefs["down"],"up":CAP}}}
    if rec is None or act>0 or not eng or prefs is None: return {"type":"none"}
    if prefs==rec["applied"]: return {"type":"restore","patchUp":rec["previousUp"],"deleteRecord":True}
    return {"type":"forget","deleteRecord":True}
bal={"down":2048,"up":256}; rec_bal={"previousUp":256,"applied":{"down":2048,"up":100}}
UV=[("lower from Bilanciata","streamStarted",1,True,bal,None),("lower from Massima (unlimited)","streamStarted",1,True,{"down":0,"up":0},None),
 ("Notte (128) is above the cap: lowered","streamStarted",1,True,{"down":512,"up":128},None),
 ("already at or below the cap","streamStarted",1,True,{"down":0,"up":100},None),("below the cap","streamStarted",1,True,{"down":0,"up":50},None),
 ("engine not active","streamStarted",1,False,bal,None),("amuleapi not answering","streamStarted",1,True,None,None),
 ("record already there (stream restarted within 60 s)","streamStarted",1,True,{"down":2048,"up":100},rec_bal),
 ("restore after idle","idle60s",0,True,{"down":2048,"up":100},rec_bal),
 ("Notte chosen mid-stream: forget, keep Notte","idle60s",0,True,{"down":512,"up":128},rec_bal),
 ("download changed only: forget","idle60s",0,True,{"down":1024,"up":100},rec_bal),
 ("restore at engine start","engineReady",0,True,{"down":2048,"up":100},rec_bal),
 ("engine start while a stream runs: wait","engineReady",1,True,{"down":2048,"up":100},rec_bal),
 ("no record","idle60s",0,True,bal,None),("amuleapi not answering: keep record","engineReady",0,True,None,rec_bal),
 ("engine suspended: keep record","idle60s",0,False,{"down":2048,"up":100},rec_bal),
 ("restore to unlimited","idle60s",0,True,{"down":0,"up":100},{"previousUp":0,"applied":{"down":0,"up":100}})]
w("upload/policy_vectors.json",{"description":"decideUpload (spec 5.5) with cap 100 KiB/s. prefs null: login refused or amuleapi not answering.","capKibps":CAP,
 "cases":[{"description":d,"trigger":t,"activeStreams":a,"engineActive":e,"prefs":p,"record":r,"expected":dec(t,a,e,p,r)} for d,t,a,e,p,r in UV]})

# errors
ERR=[("bad_request",400,"Malformed request."),("unauthorized",401,"Missing or invalid token."),("unsupported_version",404,"Unsupported protocol version."),
 ("not_found",404,"No such route."),("method_not_allowed",405,"Method not allowed on this route."),("pairing_closed",403,"No pairing is pending."),
 ("pairing_proof_invalid",403,"Pairing proof does not match."),("file_not_found",404,"No such file."),("file_unavailable",503,"File cannot be read."),
 ("range_not_satisfiable",416,"Range not satisfiable."),("too_many_streams",503,"Too many streams."),("internal_error",500,"Internal error."),
 ("playback_stopped",409,"Playback stopped on the phone.")]
for c,st,msg in ERR:
    w(f"errors/{c}.json",{"status":st,"body":{"error":{"code":c,"message":msg}}})
print("ok")
