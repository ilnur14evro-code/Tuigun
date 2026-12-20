"""One writer, bounded replay and versioned, checksummed snapshots."""
import ctypes as c
from collections import deque
import hashlib, json, math, os, random, struct, tempfile, zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
F = c.c_float
ROW = struct.Struct('<259f')
def atomic(path, data):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            os.replace(f.name, path)
        finally:
            Path(f.name).unlink(missing_ok=True)

def store(path, obj):
    atomic(path, json.dumps(obj, ensure_ascii=True, allow_nan=False).encode())

def tuples(x):
    return tuple(map(tuples,x)) if isinstance(x,list) else x

class Learner:
    def __init__(self, path, capacity=4096):
        self.home=path
        self.lib=c.CDLL(str(HERE/'native.so'))
        self.lib.learn.restype=F
        self.lib.init(14381)
        self.rng=random.Random(3017)
        self.replay=deque(maxlen=capacity)
        self.stats=dict(version=0,steps=0,updates=0,episodes=0,loss=None,causes={},lives=[],next_seed=0)
        self.knowledge={}
        self.recent=[]
        self.hypotheses=[]
    def predict(self,x,fresh=False):
        if len(x)!=128 or not all(math.isfinite(v) and abs(v)<=1 for v in x):
            raise ValueError("invalid input")
        out=(F*41)()
        self.lib.predict((F*128)(*x),out,int(fresh))
        if not all(map(math.isfinite,out)): raise ArithmeticError('unstable inference')
        return list(out)
    def remember(self,x,a,r,y,terminal):
        self.replay.append(ROW.pack(*x,a,r/10,0 if terminal else .98,*y))
        self.stats['steps']+=1
    def update(self,batch):
        if len(self.replay)<batch:return
        raw=b''.join(self.replay[self.rng.randrange(len(self.replay))] for _ in range(batch))
        loss=self.lib.learn((F*(259*batch)).from_buffer_copy(raw),batch)
        if not math.isfinite(loss) or loss<0: raise ArithmeticError('invalid update rejected')
        self.stats['loss']=loss
        self.stats['updates']+=1
    def model(self):
        buf=c.create_string_buffer(self.lib.bytes())
        self.lib.snapshot(buf)
        return buf.raw
    def freeze(self):
        self.stats['version']+=1
        meta=json.dumps(dict(stats=self.stats,rng=self.rng.getstate(),knowledge=self.knowledge,
                             short=self.recent,hypotheses=self.hypotheses),allow_nan=False).encode()
        raw=struct.pack('<I',len(meta))+meta+self.model()+b''.join(self.replay)
        return self.home/('ddqn.%d'%(self.stats['version']%2)),raw
    @staticmethod
    def write(path,raw):
        atomic(path,b'TQD1'+hashlib.sha256(raw).digest()+zlib.compress(raw,1))
    def save(self):
        self.write(*self.freeze())
    def load(self, required=False):
        candidates=[]
        for file in self.home.glob('ddqn.[01]'):
            try:
                if file.stat().st_size>30_000_000: continue
                buf=file.read_bytes()
                stream=zlib.decompressobj()
                raw=stream.decompress(buf[36:],30_000_000)
                if not stream.eof or buf[:4]!=b'TQD1' or hashlib.sha256(raw).digest()!=buf[4:36]:continue
                stop=4+struct.unpack_from('<I',raw)[0]
                data=json.loads(raw[4:stop])
                model=raw[stop:stop+self.lib.bytes()]
                rows=raw[stop+len(model):]
                if len(model)!=self.lib.bytes() or len(rows)%ROW.size:continue
                candidates.append((data['stats']['version'],data,model,rows))
            except (OSError,ValueError,TypeError,KeyError,zlib.error,struct.error):continue
        for _,d,m,b in sorted(candidates,key=lambda x:-x[0]):
            if not self.lib.restore(c.create_string_buffer(m)):continue
            self.stats=d['stats']
            self.knowledge=d['knowledge']
            self.rng.setstate(tuples(d['rng']))
            self.recent=d['short']
            self.hypotheses=d['hypotheses']
            self.replay=deque((b[i:i+ROW.size] for i in range(0,len(b),ROW.size)),maxlen=self.replay.maxlen)
            return True
        if required or any(self.home.glob('ddqn.[01]')): raise ValueError('No valid DDQN snapshot')
        return False
