import re,sys,hashlib,base64,subprocess,tempfile,os
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
csp=re.search(r'http-equiv="Content-Security-Policy" content="([^"]*)"',s).group(1)
src=re.search(r"script-src ([^;]*)",csp).group(1)
hs=set(re.findall(r"'(sha256-[^']+)'",src))
ins=[m.group(2) for m in re.finditer(r'<script(?![^>]*\bsrc=)([^>]*)>(.*?)</script>',s,re.S)]
calc=set('sha256-'+base64.b64encode(hashlib.sha256(x.encode()).digest()).decode() for x in ins)
print(p,'inline',len(ins),'csp',len(hs),'missing',len(calc-hs),'stale',len(hs-calc),'stale:',hs-calc)
bad=0
for i,x in enumerate(ins):
  if re.search(r'type=["\'](application/json|text/plain|module)',''): pass
  f=tempfile.NamedTemporaryFile('w',suffix='.js',delete=False);f.write(x);f.close()
  r=subprocess.run(['node','--check',f.name],capture_output=True,text=True)
  if r.returncode: bad+=1;print('node --check FAIL script',i,r.stderr[:300])
  os.unlink(f.name)
print('node --check fails:',bad)
