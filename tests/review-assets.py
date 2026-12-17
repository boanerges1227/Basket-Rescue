"""Verify the review artifacts without a running server. 离线核验报表、接口和样本的一致性。"""
import csv
import json
import re
from collections import Counter
from pathlib import Path
from xml.etree import ElementTree as ET
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'dist' / 'demo'


def projection(name):
    """Read a local SCO export. 读取已导出的 SCO 投影。"""
    return json.loads((OUT/(name+'.json')).read_text(encoding='utf-8'))


def workbook():
    """Resolve the packaged connection and reproduce both filters. 核对数据源、筛选条件与明细。"""
    with ZipFile(ROOT/'tableau'/'BasketRescue.twbx') as package:
        assert package.testzip() is None
        tree = ET.fromstring(package.read('BasketRescue.twb'))
        connection = tree.find('datasources/datasource/connection')
        content = package.read(connection.get('directory')+'/'+connection.get('filename'))
        assert content == (OUT.parent/'Purchases.csv').read_bytes()
    rows = list(csv.DictReader(content.decode('utf-8').splitlines()))
    sheets = tree.findall('worksheets/worksheet')
    assert len(sheets)==2
    for sheet in sheets:
        window = tree.find(f"windows/window[@name='{sheet.get('name')}']")
        filters = {c.get('param') for c in window.findall(".//card[@type='filter']")}
        assert filters == {'[sco].[none:Supplier:nk]', '[sco].[none:Outcome:nk]'}
        # 控件必须指向工作表真实筛选器，防止文件能打开但筛选控件消失。
        bound = {f.get('column'): f.find('groupfilter') for f in sheet.findall('table/view/filter')}
        assert set(bound) == filters
        assert bound['[sco].[none:Supplier:nk]'].get('function') == 'level-members'
    assert '[none:Purchase:nk]' in sheets[1].findtext('table/rows')
    status = json.loads(sheets[1].find(".//filter[@column='[sco].[none:Outcome:nk]']/groupfilter").get('member'))
    assert status == 'outstanding'
    assert len(rows) == len({r['Purchase'] for r in rows}) == 1510
    summary = projection('suppliers')
    for metric in summary['']['suppliers']:
        supplier = metric['supplier']
        selected = [r for r in rows if r['Supplier']==supplier]
        counts = Counter(r['Outcome'] for r in selected)
        assert counts == {'late':metric['late'],'on-time':metric['onTime'],
                          'outstanding':metric['outstanding'],'future':metric['future']}
        for outcome in counts:
            assert {r['Purchase'] for r in selected if r['Outcome']==outcome} == {
                o['order'] for o in summary[supplier]['orders'] if o['status']==outcome}
    print('PASS: TWBX package, two sheets, filter definitions and all 24 supplier/outcome groups')


def api():
    """Compare published operations to dispatch metadata. 检查路由增删是否已反映到接口文档。"""
    source = (ROOT/'src/Workspace.cls').read_text()
    routes = ET.fromstring(source[source.index('<Routes>'):source.index('</Routes>')+9])
    expected = {re.sub(r':(\w+)',r'{\1}',row.get('Url')):row.get('Call') for row in routes
                if row.get('Method')=='GET' and row.get('Url') not in ('/','/docs','/openapi.json')
                and not row.get('Url').endswith(('.js','.css'))}
    paths = projection('openapi')['paths']
    assert {path:item['get']['operationId'] for path,item in paths.items()} == expected
    for path,entry in paths.items():
        assert set(entry)=={'get'}
        keys = {p['name'] for p in entry['get']['parameters'] if p['in']=='path' and p['required']}
        assert keys == set(re.findall(r'{(\w+)}',path))
    print('PASS:',len(paths),'GET projections and required path parameters')


if __name__=='__main__':
    workbook()
    api()
