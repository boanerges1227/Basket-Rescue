"""隔离临时数据库，验证重复凭据、版本冲突和并发收货。"""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from tempfile import TemporaryDirectory
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from journal import ledger
with TemporaryDirectory() as folder:
    db=Path(folder)/'demo.sqlite'
    def post(key,n,rev):
        """提交同一采购和运输行的收货凭据。"""
        event=dict(id=key,kind='receipt',qty=n,at=10,owner='QA',eta=50,due=40,
                   line='BR14-PO-1',shipment='BR14-SHIP-1')
        try:
            return ledger(db,'QA',dict(event=event,revision=rev))
        except ValueError:
            return False
    assert post('a',6,0)==post('a',6,0)
    assert not post('a',5,1)
    assert not post('b',15,1)
    assert not post('c',2,0)
    with ThreadPoolExecutor(2) as pool:
        results=list(pool.map(lambda k:post(k,9,1),['x','y']))
    assert sum(map(bool,results))==1
    assert len(ledger(db,'QA')['events'])==2
    print('BR16_JOURNAL_OK')
