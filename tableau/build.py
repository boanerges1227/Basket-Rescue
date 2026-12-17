"""Create a portable Tableau workbook. 生成可在 Mac 上打开的 Tableau 打包工作簿。"""
import csv
from collections import Counter
from pathlib import Path
from xml.etree.ElementTree import Element, SubElement, indent, tostring
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent
CSV = ROOT.parent / 'dist' / 'Purchases.csv'
FIELDS = ['Supplier','Purchase','Requested','Outcome','Warehouse','Orders']


def add(parent, tag, **attrs):
    """Write Tableau attributes safely. 用 XML 序列化器转义字段。"""
    return SubElement(parent, tag, {k.replace('_','-'):v for k,v in attrs.items()})


def columns(target, instances=False):
    """Keep date labels discrete and PO IDs intact. 日期作离散值，订单编号保持文本。"""
    for field in FIELDS:
        is_count = field == 'Orders'
        name = '[' + field + ']'
        kind = 'quantitative' if is_count else 'nominal'
        add(target, 'column', name=name, datatype='integer' if is_count else 'string',
            role='measure' if is_count else 'dimension', type=kind)
    if instances:
        for field in FIELDS:
            add(target,'column-instance',column='['+field+']', derivation='Sum' if field=='Orders' else 'None',
                name=ref(field).split('.',1)[1], pivot='key', type='quantitative' if field=='Orders' else 'nominal')


def ref(field):
    """Reference an aggregate or a dimension. 采购单逐行计数，其余字段作为维度。"""
    return '[sco].' + ('[sum:Orders:qk]' if field == 'Orders' else '[none:'+field+':nk]')


def sheet(book, title, dimensions, detail):
    """Create the comparison and follow-up views. 按供应商、交付状态筛选，再定位采购单。"""
    ws = add(book.find('worksheets'),'worksheet',name=title)
    table = add(ws,'table')
    view = add(table,'view')
    add(add(view,'datasources'),'datasource',caption='SCO purchases',name='sco')
    columns(add(view,'datasource-dependencies',datasource='sco'),True)
    # 每张工作表明确绑定筛选维度；明细页默认只显示已到期未收货的采购单。
    for field in ['Supplier', 'Outcome']:
        item = add(view, 'filter', column=ref(field), **{'class': 'categorical'})
        attrs = {'level': ref(field).split('.')[1], 'user:ui-marker': 'enumerate'}
        if detail and field == 'Outcome':
            attrs.update(function='member', member='"outstanding"', **{'user:ui-enumeration': 'inclusive'})
        else:
            attrs.update(function='level-members', **{'user:ui-enumeration': 'all'})
        add(item, 'groupfilter', **attrs)

    add(view,'aggregation',value='true')
    add(table,'style')
    pane = add(add(table,'panes'),'pane',selection_relaxation_option='selection-relaxation-allow')
    add(add(pane,'view'),'breakdown',value='auto')
    add(pane,'mark',**{'class':'Text' if detail else 'Bar'})
    enc = add(pane,'encodings')
    add(enc,'color',column=ref('Outcome'))
    add(enc,'text',column=ref('Orders'))
    add(pane,'style')
    add(table,'rows').text='('+' / '.join(map(ref,dimensions))+')'
    add(table,'cols').text='' if detail else ref('Orders')
    win = add(book.find('windows'),'window',name=title,**{'class':'worksheet'})
    cards = add(win,'cards')
    top = add(add(cards,'edge',name='top'),'strip',size='2147483647')
    add(top,'card',type='title')
    right = add(add(cards,'edge',name='right'),'strip',size='192')
    for f in ['Supplier','Outcome']:
        add(right,'card',type='filter',param=ref(f),mode='dropdown')
    add(right,'card',type='color',column=ref('Outcome'))



def build():
    """Reject changed totals, then package a relative CSV connection. 校验样本后封装相对路径数据源。"""
    with CSV.open(encoding='utf-8') as source:
        data = list(csv.DictReader(source))
    assert list(data[0]) == FIELDS and len(set(r['Purchase'] for r in data)) == len(data)
    assert all(r['Orders']=='1' for r in data)
    assert Counter(r['Outcome'] for r in data)=={'on-time':1006,'late':229,'outstanding':32,'future':243}
    assert sum(r['Supplier']=='SUP-0003' and r['Outcome']=='outstanding' for r in data)==8
    book = Element('workbook',{'source-build':'10.5.0 (10500.18.0109.1050)','version':'10.5','original-version':'10.5','source-platform':'mac','xmlns:user':'http://www.tableausoftware.com/xml/user'})
    ds = add(add(book,'datasources'),'datasource',name='sco',caption='SCO purchases',inline='true',version='10.5')
    conn = add(ds,'connection',**{'class':'textscan'},directory='Data',filename=CSV.name,
               separator=',',charset='UTF-8',header='yes',locale='en_US')
    relation = add(conn,'relation',type='table',table='[Purchases#csv]',name='Purchases.csv')
    cols = add(relation,'columns',header='yes',**{'character-set':'UTF-8','separator':',','locale':'en_US'})
    for i,f in enumerate(FIELDS):
        add(cols,'column',name=f,ordinal=str(i),datatype='integer' if f=='Orders' else 'string')
    columns(ds)
    add(book,'worksheets')
    add(book,'windows',**{'saved-dpi-scale-factor':'1.0','source-height':'850'})
    sheet(book,'Supplier performance · 11 Dec 2026',['Supplier','Outcome'],False)
    sheet(book,'Follow up · filter by supplier and outcome',['Supplier','Outcome','Requested','Purchase'],True)
    indent(book)
    with ZipFile(ROOT/'BasketRescue.twbx','w',ZIP_DEFLATED) as z:
        z.writestr('BasketRescue.twb',tostring(book,encoding='utf-8',xml_declaration=True))
        z.write(CSV,'Data/'+CSV.name)
    print('PASS: 1510 unique SCO orders, 32 outstanding, 8 for SUP-0003')


if __name__=='__main__':
    build()
