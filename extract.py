"""Standard library only. Offline unless --live is explicitly requested."""
import csv, json, os, random, re, sys, urllib.request
from pathlib import Path
from datetime import date, timedelta

AB = 'A1 A2 A3 B1 B2 B3 B4'.split()
DEV = '大运动 精细运动 语言 认知 社交 社会适应能力'.split()
FEATURES = AB + 'C1 C2 C3 C4 C5'.split()
CITIES = "Beijing Jilin Chengdu Wuhan Zhengzhou Shenzhen Wenzhou Mianyang Xi'an Shanghai Qingdao".split()
LEVELS = ['否','不能确定','是']
META = ['id','city','date','diagnosis']
TEXT = ['age_months','sex','complaint','history','observation']

def parse(reply, keys):
    reply = reply.split('</think>')[-1].replace('**','')
    out = {}
    for key in keys:
        found = re.findall(r'(?m)^[ \t]*'+key+r'[ \t]*[:：][ \t]*(是|否|不能确定)[ \t。]*\r?\n[ \t]*(?:'+key+r')?原文依据[:：][ \t]*([^\r\n]+)',reply)
        if len(found)!=1 or not found[0][1].strip():
            raise ValueError('Review output for '+key)
        out[key] = found[0]
    return out

def prompts(row):
    note = '\n'.join(k+'：'+row[f] for k,f in zip(['月龄','性别','主诉','现病史','诊室行为观察'],TEXT))
    a,b = [Path(n+'.txt').read_text(encoding='utf8') for n in ['ASD','GDD']]
    assert a.count('【电子病历内容】：')==b.count('（在此处填写病历）')==1
    return a.replace('【电子病历内容】：','【电子病历内容】：\n'+note), b.replace('（在此处填写病历）',note)

def infer(prompt):
    data = dict(model=os.environ['MODEL_ID'],temperature=0.7,top_p=0.8,
                messages=[dict(role='user',content=prompt)])
    req = urllib.request.Request('http://127.0.0.1:8000/v1/chat/completions',
        json.dumps(data).encode(),{'Content-Type':'application/json',
        'Authorization':'Bearer '+os.getenv('LOCAL_TOKEN','unused')})
    with urllib.request.urlopen(req,timeout=600) as r:
        return json.load(r)['choices'][0]['message']['content']

def fixtures():
    rng = random.Random(1208)
    for i in range(480):
        j = 0 if i<288 else 1 if i<370 else 2
        start = [date(2022,1,1),date(2024,6,1),date(2022,1,1)][j]
        end = date(2024,5,31) if not j else date(2024,12,31)
        day = rng.choice([start,end]) if i%30==0 else start+timedelta(days=rng.randint(0,(end-start).days))
        y = rng.random()<0.45
        row = dict(id='SIM%04d'%i, city=CITIES[i%11] if j==2 else 'Chongqing',
                   date=str(day),diagnosis='ASD' if y else rng.choice(['GDD','LD']))
        def mock(keys, effects):
            lines = []
            for key,e in zip(keys,effects):
                p = .35 + e*(int(y)-.5)
                v = rng.choices(LEVELS,[.8-p,.2,p])[0]
                lines.append(key+'：'+v+'\n原文依据：模拟占位文本')
            return '\n'.join(lines)
        yield row,mock(AB,[.42,.38,.25,.22,.1,.08,.06]),mock(DEV,[-.16,-.12,.03,-.1,.3,-.04])

def live(path):
    with open(path,encoding='utf-8-sig',newline='') as f:
        for row in csv.DictReader(f):
            yield row,*map(infer,prompts(row))

def run(rows,dest):
    with open(dest,'w',encoding='utf8',newline='') as f, open(dest+'.jsonl','w',encoding='utf8') as log:
        writer = csv.writer(f)
        writer.writerow(META+FEATURES)
        for row,a,b in rows:
            log.write(json.dumps([row['id'],a,b],ensure_ascii=False)+'\n')
            values = {**parse(a,AB),**parse(b,DEV)}
            writer.writerow([row[k] for k in META]+[LEVELS.index(values[k][0]) for k in AB+DEV[:4]+DEV[-1:]])

if __name__=='__main__':
    if len(sys.argv)==1:
        prompts(dict.fromkeys(TEXT,'模拟'))
        run(fixtures(),'example.csv')
    elif len(sys.argv)==3 and sys.argv[1]=='--live':
        run(live(sys.argv[2]),'private.csv')
    else:
        sys.exit('python extract.py [--live records.csv]')
