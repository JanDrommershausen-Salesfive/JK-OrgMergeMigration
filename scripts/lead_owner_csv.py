#!/usr/bin/env python3
"""Erzeugt die CSV fuer den Owner-Nachlauf der Leads (US -> EU).

SFDMU laedt 015_Lead ohne OwnerId (polymorphes Feld, siehe docs/Migration_Ergebnisse_und_offene_Punkte_EU_Prod.md).
Dieses Skript liest nur (Quelle und Ziel), schreibt nichts in eine Org und legt eine CSV an:
    LeadCrossOrgTraceID__c, OwnerId
Nur Leads, die im Ziel schon angelegt sind. Owner: EU-User mit old_US_SF_ID__c = US-Owner. Ohne Treffer gilt der Fallback-User.

Aufruf:  python3 scripts/lead_owner_csv.py <ausgabe.csv> [--source us-prod] [--target "JK EU Prod"] [--fallback 005Ty00000fi8bnIAA]
Danach (schreibt!):
    sf data upsert bulk --sobject Lead --file <ausgabe.csv> --external-id LeadCrossOrgTraceID__c --target-org "JK EU Prod"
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
    p.add_argument('--source', default='us-prod')
    p.add_argument('--target', default='JK EU Prod')
    p.add_argument('--fallback', default='005Ty00000fi8bnIAA')
    a = p.parse_args()

    eu_users = query('SELECT Id, old_US_SF_ID__c FROM User WHERE old_US_SF_ID__c != null', a.target)
    owner_map = {u['old_US_SF_ID__c'][:15]: u['Id'] for u in eu_users}

    # Nur Leads, die im Ziel schon existieren (z. B. fehlen konvertierte Leads); sonst wuerde der Upsert neue Leads anlegen.
    existing = {r['LeadCrossOrgTraceID__c'][:15] for r in query('SELECT LeadCrossOrgTraceID__c FROM Lead WHERE LeadCrossOrgTraceID__c != null', a.target)}

    # In Seiten nach Id holen, damit das 2000er-Limit der Abfrage nicht greift.
    leads, last = [], ''
    while True:
        where = f"WHERE Id > '{last}' " if last else ''
        page = query(f'SELECT Id, OwnerId FROM Lead {where}ORDER BY Id LIMIT 2000', a.source)
        leads += page
        if len(page) < 2000:
            break
        last = page[-1]['Id']

    stats = {'gemappt': 0, 'fallback': 0}
    with open(a.out, 'w', newline='') as f:
        w = csv.writer(f, lineterminator='\n')
        w.writerow(['LeadCrossOrgTraceID__c', 'OwnerId'])
        leads = [l for l in leads if l['Id'][:15] in existing]
        for l in leads:
            eu = owner_map.get(l['OwnerId'][:15])
            stats['gemappt' if eu else 'fallback'] += 1
            w.writerow([l['Id'], eu or a.fallback])
    print(f'{len(leads)} Leads -> {a.out} | {stats}')


if __name__ == '__main__':
    main()
