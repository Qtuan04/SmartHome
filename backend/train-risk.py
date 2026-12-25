"""Offline ESP32 alarm classification experiment. Requires xgboost."""
import json
from pathlib import Path
from urllib.request import Request, urlopen
from urllib.parse import urlencode
import xgboost as xgb

root = Path(__file__).resolve().parent
config = {}
for line in (root / '.env').read_text(encoding='utf-8-sig').splitlines():
    key, _, value = line.partition('=')
    config[key.strip()] = value.strip().strip('"\'')
output = root / 'data'
output.mkdir(exist_ok=True)
report = {}
for sensor in ('gas', 'fire'):
    rows = []
    while True:
        query = urlencode(dict(device_id='eq.' + config['BRIDGE_DEVICE_ID'],
                               entity='eq.' + sensor, kind='eq.safety', value='not.is.null',
                               select='value,state,occurred_at', order='occurred_at.asc,id.asc',
                               limit=1000, offset=len(rows)))
        url = config['SUPABASE_URL'].rstrip('/') + '/rest/v1/home_activity_records?' + query
        with urlopen(Request(url, headers={'apikey': config['SUPABASE_KEY']}), timeout=30) as response:
            page = json.load(response)
        rows.extend(page)
        if len(page) < 1000:
            break
    split = int(len(rows) * .8)
    stats = report[sensor] = dict(samples=len(rows), positives=sum(r['state'] for r in rows))
    if len({r['state'] for r in rows[:split]}) < 2:
        print(sensor, stats, 'insufficient training classes')
        continue
    train = xgb.DMatrix([[r['value']] for r in rows[:split]], label=[int(r['state']) for r in rows[:split]])
    model = xgb.train(dict(objective='binary:logistic', max_depth=3, nthread=2), train, 30)
    test = rows[split:]
    predictions = model.predict(xgb.DMatrix([[r['value']] for r in test]))
    stats.update(test=len(test), alarms=sum(r['state'] for r in test),
                 missed=sum(int(p < .5 and r['state']) for p, r in zip(predictions, test)),
                 false_positive=sum(int(p >= .5 and not r['state']) for p, r in zip(predictions, test)))
    model.save_model(output / f'{sensor}.ubj')
    print(sensor, stats)
temp = output / 'risk.tmp'
temp.write_text(json.dumps(dict(device=config['BRIDGE_DEVICE_ID'], results=report)))
temp.replace(output / 'risk.json')
