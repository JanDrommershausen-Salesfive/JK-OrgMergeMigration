#!/usr/bin/env python3
"""Erzeugt die CSV fuer den Nachlauf der Verknuepfungen (WhoId, WhatId) von Task und Event (US -> EU).

SFDMU laedt Task und Event ohne WhoId/WhatId (polymorphe Felder, siehe docs/Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md).
Dieses Skript liest nur (Quelle und Ziel), schreibt nichts in eine Org und legt eine CSV an:
    ActivityCrossOrgTraceID__c, WhoId, WhatId
Die US-Ids aus WhoId/WhatId werden ueber die Trace-Felder der bereits migrierten Objekte auf EU-Ids abgebildet.
Nur Aktivitaeten, die im Ziel schon angelegt sind. Ohne Treffer im Ziel bleibt das Feld leer (leer = unveraendert beim Bulk-Upsert);
nicht abbildbare Bezuege werden pro Objektpraefix gezaehlt (z. B. Campaign, ListEmail, nicht migrierte konvertierte Leads).

Aufruf:  python3 scripts/activity_link_csv.py <ausgabe.csv> [--sobject Task|Event] [--source us-prod] [--target "JK EU Prod"] [--limit-file ids.json]
Danach (schreibt!):
    sf data upsert bulk --sobject <Objekt> --file <ausgabe.csv> --external-id ActivityCrossOrgTraceID__c --target-org "JK EU Prod"
"""
import argparse
import collections
import csv
import json
import subprocess
import sys

# Praefix der US-Id -> (Objekt, Trace-Feld im Ziel)
TARGETS = {
    '003': ('Contact', 'ContactCrossOrgTraceID__c'),
    '00Q': ('Lead', 'LeadCrossOrgTraceID__c'),
    '001': ('Account', 'AccountCrossOrgTraceID__c'),
    '500': ('Case', 'CaseCrossOrgTraceID__c'),
    '006': ('Opportunity', 'OpportunityCrossOrgTraceID__c'),
    '02i': ('Asset', 'AssetCrossOrgTraceID__c'),
    '801': ('Order', 'OrderCrossOrgTraceID__c'),
    '0Q0': ('Quote', 'QuoteCrossOrgTraceID__c'),
}
PAGE = 40000  # sf CLI liefert maximal 50.000 Zeilen je Abfrage


def query(soql, org):
    r = subprocess.run(['sf', 'data', 'query', '-q', soql, '--target-org', org, '--json'], capture_output=True, text=True)
    d = json.loads(r.stdout)
    if d.get('status') != 0:
        sys.exit(f'Abfrage in {org} fehlgeschlagen: {d.get("message", "")[:200]}')
    return d['result']['records']


def paged(select, sobject, where, org):
    """Alle Datensaetze, seitenweise nach Id, damit die 50.000-Grenze nicht greift."""
    last, out = '', []
    while True:
        cond = f"Id > '{last}'" if last else 'Id != null'
        if where:
            cond = f'({where}) AND {cond}'
        rows = query(f'SELECT {select} FROM {sobject} WHERE {cond} ORDER BY Id LIMIT {PAGE}', org)
        out += rows
        if len(rows) < PAGE:
            return out
        last = rows[-1]['Id']


def main():
    p = argparse.ArgumentParser()
    p.add_argument('out')
    p.add_argument('--sobject', default='Task')
    p.add_argument('--source', default='us-prod')
    p.add_argument('--target', default='JK EU Prod')
    p.add_argument('--limit-file', help='JSON-Liste von US-Ids, auf die die Ausgabe beschraenkt wird (z. B. Pilot)')
    a = p.parse_args()

    eu_acts = {r['ActivityCrossOrgTraceID__c'] for r in paged('Id, ActivityCrossOrgTraceID__c', a.sobject, 'ActivityCrossOrgTraceID__c != null', a.target)}
    us = paged('Id, WhoId, WhatId', a.sobject, 'WhoId != null OR WhatId != null', a.source)
    if a.limit_file:
        only = set(json.load(open(a.limit_file)))
        us = [r for r in us if r['Id'] in only]

    needed = {(r[f] or '')[:3] for r in us for f in ('WhoId', 'WhatId')} & set(TARGETS)
    maps = {}
    for prefix in sorted(needed):
        obj, trace = TARGETS[prefix]
        maps[prefix] = {r[trace]: r['Id'] for r in paged(f'Id, {trace}', obj, f'{trace} != null', a.target)}
        print(f'{obj}: {len(maps[prefix])} im Ziel mit Trace-Id', file=sys.stderr)

    stats = collections.Counter()
    rows = []
    for r in us:
        if r['Id'] not in eu_acts:
            stats['Aktivitaet nicht im Ziel'] += 1
            continue
        res = {}
        for f in ('WhoId', 'WhatId'):
            v = r[f]
            if not v:
                continue
            m = maps.get(v[:3])
            if m is None:
                stats[f'{f} nicht abbildbar (Praefix {v[:3]})'] += 1
            elif v in m:
                res[f] = m[v]
                stats[f'{f} -> {TARGETS[v[:3]][0]}'] += 1
            else:
                stats[f'{f} Ziel fehlt ({TARGETS[v[:3]][0]})'] += 1
        if res:
            rows.append((r['Id'], res.get('WhoId', ''), res.get('WhatId', '')))

    with open(a.out, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f, lineterminator='\n')
        w.writerow(['ActivityCrossOrgTraceID__c', 'WhoId', 'WhatId'])
        w.writerows(rows)
    print(f'{len(rows)} {a.sobject}-Datensaetze -> {a.out}')
    for k, v in sorted(stats.items()):
        print(f'  {k}: {v}')


if __name__ == '__main__':
    main()
