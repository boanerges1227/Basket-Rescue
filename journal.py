"""仅供已授权的本机演练采购员使用，独立于 SCO 库存及客户签收账。"""
import json
import re
import sqlite3
from contextlib import closing
from pathlib import Path

CASE=json.loads((Path(__file__).parent/'data/rescue-impact.json').read_text())


def validate(event):
    """限定本次演练绑定的采购和运输行，验证不可变凭据字段。"""
    if not isinstance(event,dict) or set(event)!={'id','kind','line','shipment','at','qty','eta','owner','due'}:
        raise ValueError('event')
    if event['line']!=CASE['purchaseLineId'] or event['shipment']!=CASE['shipmentLineId']:
        raise ValueError('link')
    if not isinstance(event['id'],str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,50}',event['id']):
        raise ValueError('reference')
    owner=event['owner']
    if not isinstance(owner,str) or not owner.strip() or len(owner)>60 or not owner.isprintable():
        raise ValueError('owner')
    if not all(type(event[k]) is int and 0<=event[k]<=1079 for k in ('qty','at','due','eta')):
        raise ValueError('number')
    kind=event['kind']
    if kind not in ('reply','receipt','decline','request') or event['qty']>20:
        raise ValueError('kind')
    if (kind in ('reply','receipt'))!=(event['qty']>0):
        raise ValueError('qty')
    if (kind=='reply' and event['eta']<event['at']) or (kind!='receipt' and event['due']<event['at']):
        raise ValueError('time')


def ledger(path,actor,cmd=None):
    """在独占写事务中重读版本，同号同内容幂等，异内容和总量超限均拒绝。"""
    path.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
    with closing(sqlite3.connect(path)) as db, db:
        db.execute('CREATE TABLE IF NOT EXISTS events(id TEXT PRIMARY KEY, body TEXT, actor TEXT)')
        db.execute('BEGIN IMMEDIATE' if cmd is not None else 'BEGIN')
        events=[dict(json.loads(body),actor=name) for body,name in db.execute('SELECT body,actor FROM events ORDER BY rowid')]
        if cmd is not None:
            event=cmd.get('event')
            validate(event)
            entry=dict(event,actor=actor)
            existing=next((x for x in events if x['id']==entry['id']),None)
            if existing!=entry:
                if existing or cmd.get('revision')!=len(events):
                    raise ValueError('conflict')
                events.append(entry)
                if sum(x['qty'] for x in events if x['kind']=='receipt')>20:
                    raise ValueError('over')
                db.execute('INSERT INTO events VALUES(?,?,?)',(entry['id'],json.dumps(event),actor))
        return dict(events=events,revision=len(events))
