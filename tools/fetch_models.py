import gzip,json,sys,os,urllib.request,concurrent.futures as cf
P=json.load(gzip.open('object-paths.json.gz'))
N=dict(volvo='9462b07c10244fd4a28d86846dc9e3a9',hondae='814cf3f8cfd64594b1c4f96e873c3cef',carpack='20f9af9b8a404d5cb022ac6fe87f21f5',service='8ff2a13f30914932a70c7950cfa58465',vino='2205f4e69bc64df3aab03c71ab9d7492',scooter='8f5246e6bf854d4cb50dbe0e24e0addc',shop1='724109095f6c4336b2aaa4c661313e0b',shop2='270ff673bf8349be8016b410cfa9ad15',shop3='6bd2909ed89d42f98fd1fea36ee6fd44',bangkok='9428cbbad32f483ca8c268c615c9d447',airco='2571ba721a9246cb930bba77428d99aa',pole='f8b3249e56484746b193389914df9331',jppole='f3dc37ced5d548ef98c7ee8bd2ad5491',swift='218c3c0c6afd4d0eb343bd50d8868fd0',i20='c1f8bb74d4ef4ec9aa56a6ad159476c3',k5='98b27f2c284146b7b64698f094c0f7d5',auris='21b2d277397049879e2756b63199ded8',asian3='d32bf4e8937e428cb1cf9a94c4808e6c')
def f(kv):
    k,u=kv;o=f'glb/{k}.glb'
    if not os.path.exists(o):
        d=urllib.request.urlopen(urllib.request.Request('https://huggingface.co/datasets/allenai/objaverse/resolve/main/'+P[u],headers={'User-Agent':'asset-search'}),timeout=100).read();open(o,'wb').write(d)
    m=json.load(urllib.request.urlopen(urllib.request.Request('https://api.sketchfab.com/v3/models/'+u,headers={'User-Agent':'asset-search'}),timeout=20))
    return dict(id=k,uid=u,name=m['name'],author=m['user']['displayName'],url=m['viewerUrl'],license=m['license']['label'],mb=round(os.path.getsize(o)/1e6,1))
R=[]
with cf.ThreadPoolExecutor(6) as ex:
    fs={ex.submit(f,x):x for x in N.items()}
    for q in cf.as_completed(fs):
        try:r=q.result();R.append(r);print(r['id'],r['mb'],'MB',r['license'],'|',r['name'],'|',r['author'])
        except Exception as e:print('ERR',fs[q][0],e)
json.dump(R,open('manifest.json','w'),ensure_ascii=False,indent=1)
