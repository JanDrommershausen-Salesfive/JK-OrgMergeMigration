#!/usr/bin/env python3
"""Erzeugt die CSV fuer den Owner-Nachlauf (US -> EU), Standard: Lead; auch fuer Quote (--sobject Quote --trace-field QuoteCrossOrgTraceID__c).

SFDMU laedt Lead und Quote ohne OwnerId (polymorphes Feld User/Group, siehe docs/Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md).
Dieses Skript liest nur (Quelle und Ziel), schreibt nichts in eine Org und legt eine CSV an:
    <Trace-Feld>, OwnerId
Nur Leads, die im Ziel schon angelegt sind. Owner: EU-User mit old_US_SF_ID__c = US-Owner. Ohne Treffer gilt der Fallback-User.

Aufruf:  python3 scripts/lead_owner_csv.py <ausgabe.csv> [--sobject Lead] [--trace-field LeadCrossOrgTraceID__c] [--source us-prod] [--target "JK EU Prod"] [--fallback 005Ty00000fi8bnIAA]
Danach (schreibt!):
    sf data upsert bulk --sobject <Objekt> --file <ausgabe.csv> --external-id <Trace-Feld> --target-org "JK EU Prod"
"""
import argparse
import csv
import json
import subprocess
import sys


def query(soql, org):
    r = subprocess.run(['sf', 'data', 'query', '-q', soql, '--target-org', org, '--json'], capture_output=True, text=True)
    d = json.loads(r.stdout)
    if d.get('status') != 0:
        sys.exit(f'Abfrage in {org} fehlgeschlagen: {d.get("message", "")[:200]}')
    return d['result']['records']


def main():
    p = argparse.ArgumentParser()
    p.add_argument('out')
    p.add_argument('--sobject', default='Lead')
    p.add_argument('--trace-field', default='LeadCrossOrgTraceID__c')
    p.add_argument('--source', default='us-prod')
    p.add_argument('--target', default='JK EU Prod')
    p.add_argument('--fallback', default='005Ty00000fi8bnIAA')
    a = p.parse_args()

    eu_users = query('SELECT Id, old_US_SF_ID__c FROM User WHERE old_US_SF_ID__c != null', a.target)
    owner_map = {u['old_US_SF_ID__c'][:15]: u['Id'] for u in eu_users}

    # Nur Leads, die im Ziel schon existieren (z. B. fehlen konvertierte Leads); sonst wuerde der Upsert neue Leads anlegen.
    # Seitenweise nach Id, weil die sf-CLI pro Abfrage nur 50.000 Zeilen liefert.
    existing, last = set(), ''
    while True:
        where = f"AND Id > '{last}' " if last else ''
        page = query(f'SELECT Id, {a.trace_field} FROM {a.sobject} WHERE {a.trace_field} != null {where}ORDER BY Id LIMIT 40000', a.target)
        existing |= {r[a.trace_field][:15] for r in page}
        if len(page) < 40000:
            break
        last = page[-1]['Id']

    # In Seiten nach Id holen, damit das 2000er-Limit der Abfrage nicht greift.
    leads, last = [], ''
    while True:
        where = f"WHERE Id > '{last}' " if last else ''
        page = query(f'SELECT Id, OwnerId FROM {a.sobject} {where}ORDER BY Id LIMIT 2000', a.source)
        leads += page
        if len(page) < 2000:
            break
        last = page[-1]['Id']

    stats = {'gemappt': 0, 'fallback': 0}
    with open(a.out, 'w', newline='') as f:
        w = csv.writer(f, lineterminator='\n')
        w.writerow([a.trace_field, 'OwnerId'])
        leads = [l for l in leads if l['Id'][:15] in existing]
        for l in leads:
            eu = owner_map.get(l['OwnerId'][:15])
            stats['gemappt' if eu else 'fallback'] += 1
            w.writerow([l['Id'], eu or a.fallback])
    print(f'{len(leads)} {a.sobject}-Datensaetze -> {a.out} | {stats}')


if __name__ == '__main__':
    main()
