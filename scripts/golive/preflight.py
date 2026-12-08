#!/usr/bin/env python3
"""Read-only preflight check of a target org against the SFDMU jobs (default: Account and Contact).

Writes nothing. Checks what broke or would break a live run:
  - target fields of each job exist and are writable for the running user (incl. audit fields)
  - trace ID fields are External ID / unique
  - value mapping targets exist as picklist values in the target
  - every source OwnerId / CreatedById resolves to a target user via old_US_SF_ID__c
  - active duplicate rules, validation rules, triggers and record-triggered flows (info)
  - USD active, records that already carry a trace ID

Usage:
  python3 scripts/golive/preflight.py --source jk-us-production --target jk-eu-production
  python3 scripts/golive/preflight.py --source jk-us-production --target jk-eu-fullcopy 010_Account
"""
import argparse
import csv
import json
import re
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SFDMU = ROOT / "sfdmu"
COMPOUND = {"BillingAddress", "ShippingAddress", "MailingAddress", "OtherAddress"}
AUDIT = {"CreatedDate", "LastModifiedDate", "CreatedById", "LastModifiedById"}
# Contact job: these source users are replaced by the fallback user before the lookup (see 020_Contact/export.json).
FALLBACK_RE = re.compile(r"\[(.*?)\]\.includes\(formula\.owner\) \? '(\w+)'")

problems, warnings = [], []


def sf(args):
    out = subprocess.run(["sf", *args, "--json"], capture_output=True, text=True, cwd=ROOT)
    try:
        data = json.loads(out.stdout)
    except json.JSONDecodeError:
        raise RuntimeError(out.stderr.strip() or out.stdout.strip())
    if data.get("status", 0) != 0:
        raise RuntimeError(data.get("message", "unknown error"))
    return data["result"]


def query(alias, soql, tooling=False):
    args = ["data", "query", "-q", soql, "-o", alias]
    if tooling:
        args.append("--use-tooling-api")
    return sf(args)["records"]




def count(alias, soql):
    return sf(["data", "query", "-q", soql, "-o", alias])["totalSize"]


def k15(i):
    return (i or "")[:15]


def bad(msg):
    problems.append(msg)
    print(f"  [FEHLER]  {msg}")


def warn(msg):
    warnings.append(msg)
    print(f"  [WARNUNG] {msg}")


def ok(msg):
    print(f"  [OK]      {msg}")


def info(msg):
    print(f"  [INFO]    {msg}")


def describe(alias, obj, cache={}):
    key = (alias, obj)
    if key not in cache:
        res = sf(["sobject", "describe", "-s", obj, "-o", alias])
        cache[key] = {f["name"]: f for f in res["fields"]}
    return cache[key]


def address_values(alias, cache={}):
    """Names, ISO codes and integration values of active states/countries (Metadata AddressSettings)."""
    if alias not in cache:
        tmp = Path(tempfile.mkdtemp(prefix="preflight_addr_"))
        print(f"  ...         lade State/Country-Setup von {alias} (dauert 1-3 Min.)")
        sf(["project", "retrieve", "start", "-m", "Settings:Address", "-o", alias,
            "--target-metadata-dir", str(tmp), "--unzip", "--wait", "15"])
        xml = next(tmp.rglob("Address.settings")).read_text()
        res = {"states": set(), "countries": set()}
        for c in re.findall(r"<countries>(.*?)</countries>", xml, re.S):
            states = re.findall(r"<states>(.*?)</states>", c, re.S)
            for st in states:
                if "<active>true</active>" in st:
                    res["states"] |= set(re.findall(r"<(?:label|isoCode|integrationValue)>(.*?)</", st))
            head = re.sub(r"<states>.*?</states>", "", c, flags=re.S)
            if "<active>true</active>" in head:
                res["countries"] |= set(re.findall(r"<(?:label|isoCode|integrationValue)>(.*?)</", head))
        cache[alias] = res
    return cache[alias]


def main_object(export):
    for o in export["objects"]:
        if o.get("operation") != "Readonly":
            return o
    raise ValueError("no writing object")


def fields_of(q):
    m = re.match(r"\s*SELECT\s+(.*?)\s+FROM\s+(\w+)", q, re.I | re.S)
    return [f.strip() for f in m.group(1).split(",")], m.group(2)


def check_org(alias, role):
    org = query(alias, "SELECT Id, Name, IsSandbox, OrganizationType FROM Organization")[0]
    user = sf(["org", "display", "user", "-o", alias])
    info(f"{role}: {alias} = {org['Name']} ({org['Id']}), Sandbox={org['IsSandbox']}, User {user['username']}")
    if role == "Ziel":
        perms = [  # (API name, label, required)
            ("PermissionsApiEnabled", "API Enabled", True),
            ("PermissionsCreateAuditFields", "Set Audit Fields upon Record Creation", True),
            ("PermissionsUpdateWithInactiveOwner", "Update Records with Inactive Owners", True),
            ("PermissionsModifyAllData", "Modify All Data", False),
        ]
        for api, label, required in perms:
            try:
                n = count(alias, f"SELECT COUNT() FROM PermissionSetAssignment WHERE AssigneeId = '{user['id']}' "
                                 f"AND PermissionSet.{api} = true")
                (ok if n else bad if required else warn)(f"Migrationsuser hat '{label}': {bool(n)}")
            except RuntimeError as e:
                warn(f"Recht '{label}' nicht prüfbar: {e}")
    return org, user


def check_job(folder, src, tgt, tgt_user):
    print(f"\n=== {folder}")
    export = json.loads((SFDMU / folder / "export.json").read_text())
    obj = main_object(export)
    fields, sobject = fields_of(obj["query"])
    mapping = {m["sourceField"]: m["targetField"] for m in obj.get("fieldMapping", [])}
    tdesc = describe(tgt, sobject)

    # 1. target fields
    missing, readonly = [], []
    for f in fields:
        if f == "Id" or f in COMPOUND:
            continue
        t = mapping.get(f, f)
        d = tdesc.get(t)
        if not d:
            missing.append(t)
            continue
        if f in AUDIT:
            if not d["createable"]:
                readonly.append(f"{t} (Audit, 'Set Audit Fields upon Record Creation' fehlt)")
        elif not (d["createable"] and d["updateable"]):
            readonly.append(t)
    if missing:
        known = {r["QualifiedApiName"] for r in query(
            tgt, "SELECT QualifiedApiName FROM FieldDefinition WHERE EntityDefinition.QualifiedApiName = "
                 f"'{sobject}'")}
        absent = [m for m in missing if m not in known]
        hidden = [m for m in missing if m in known]
        if absent:
            bad(f"{sobject}: {len(absent)} Zielfelder EXISTIEREN NICHT: {', '.join(absent)}")
        if hidden:
            bad(f"{sobject}: {len(hidden)} Zielfelder existieren, sind aber per Feldsicherheit unsichtbar: {', '.join(hidden)}")
    if readonly:
        bad(f"{sobject}: nicht beschreibbar: {', '.join(readonly)}")
    if not missing and not readonly:
        ok(f"{sobject}: alle {len(fields)} Felder vorhanden und beschreibbar (inkl. Audit-Felder)")

    # 2. trace field
    trace = mapping.get("Id")
    if trace and trace in tdesc:
        d = tdesc[trace]
        if d.get("externalId") and d.get("unique"):
            ok(f"{trace} ist External ID + Unique")
        elif d.get("externalId"):
            warn(f"{trace} ist External ID, aber nicht Unique")
        else:
            bad(f"{trace} ist keine External ID")
        n = count(tgt, f"SELECT COUNT() FROM {sobject} WHERE {trace} != null")
        total = count(tgt, f"SELECT COUNT() FROM {sobject}")
        (info if n == 0 else warn)(f"Ziel: {n} von {total} {sobject} haben schon eine {trace}")

    # 3. value mapping targets
    vm = SFDMU / folder / "ValueMapping.csv"
    if vm.exists():
        gaps, soft = [], []
        with vm.open(newline="", encoding="utf-8-sig") as fh:
            rows = [r for r in csv.DictReader(fh) if r["ObjectName"] == sobject]
        for (field, value) in sorted({(r["FieldName"], r["Value"]) for r in rows}):
            if value in ("", "#N/A"):  # #N/A = SFDMU null value
                continue
            if re.search(r"(State|Country)$", field) and tdesc.get(field + "Code"):
                # State/country picklists: SFDMU writes the text field, Salesforce matches name or integration value.
                kind = "states" if field.endswith("State") else "countries"
                if value not in address_values(tgt)[kind]:
                    gaps.append(f"{field}='{value}' (kein Name/Integration Value im State/Country-Setup)")
                continue
            d = tdesc.get(field)
            if not d or d["type"] not in ("picklist", "multipicklist"):
                continue  # free text field
            allowed = {v["value"] for v in d["picklistValues"] if v["active"]}
            if value not in allowed:
                (gaps if d.get("restrictedPicklist") else soft).append(f"{field}='{value}'")
        if gaps:
            bad(f"Value Mapping: {len(gaps)} Zielwerte nicht schreibbar: {', '.join(gaps)}")
        if soft:
            warn(f"Value Mapping: {len(soft)} Werte fehlen in unrestricted Picklists (werden trotzdem geschrieben): {', '.join(soft)}")
        if not gaps and not soft:
            ok(f"Value Mapping: alle Zielwerte ({len(rows)} Zeilen) im Ziel vorhanden")

    # 4. users via old_US_SF_ID__c
    if "OwnerId" in fields or "CreatedById" in fields:
        fb_ids, fb_user = set(), None
        for addon in export.get("dataRetrievedAddons", []):
            for t in addon.get("args", {}).get("transformations", []):
                m = FALLBACK_RE.search(t.get("formula", ""))
                if m:
                    fb_ids = {k15(x.strip().strip('"')) for x in m.group(1).split(",")}
                    fb_user = k15(m.group(2))
        if "old_US_SF_ID__c" not in describe(tgt, "User"):
            bad("User.old_US_SF_ID__c existiert im Ziel nicht: Owner/CreatedBy-Mapping kann nicht laufen")
            info(f"Quelle: {count(src, f'SELECT COUNT() FROM {sobject}')} {sobject}")
            return sobject
        tusers = query(tgt, "SELECT Id, Name, IsActive, old_US_SF_ID__c FROM User WHERE old_US_SF_ID__c != null")
        legacy = {}
        for u in tusers:
            legacy.setdefault(k15(u["old_US_SF_ID__c"]), []).append(u)
        dupes = [k for k, v in legacy.items() if len(v) > 1]
        info(f"Ziel: {len(tusers)} User mit old_US_SF_ID__c ({sum(u['IsActive'] for u in tusers)} aktiv)")
        if dupes:
            bad(f"old_US_SF_ID__c mehrfach vergeben: {', '.join(dupes)}")
        if fb_user:
            if fb_user in legacy:
                ok(f"Fallback-User {fb_user} -> {legacy[fb_user][0]['Name']} (aktiv={legacy[fb_user][0]['IsActive']})")
            else:
                bad(f"Fallback-User {fb_user} hat im Ziel keinen User mit old_US_SF_ID__c")
        for fld in ("OwnerId", "CreatedById"):
            if fld not in fields:
                continue
            ids = Counter()
            for r in query(src, f"SELECT {fld} u, COUNT(Id) n FROM {sobject} GROUP BY {fld}"):
                ids[fb_user if fb_user and k15(r["u"]) in fb_ids else k15(r["u"])] += r["n"]
            unmapped = {i: n for i, n in ids.items() if i not in legacy}
            inactive = {i: n for i, n in ids.items() if i in legacy and not legacy[i][0]["IsActive"]}
            if unmapped:
                names = {k15(u["Id"]): u["Name"] for u in query(src, "SELECT Id, Name FROM User WHERE Id IN ('" + "','".join(unmapped) + "')")}
                detail = ", ".join(f"{names.get(i, i)} ({i}): {n}" for i, n in sorted(unmapped.items(), key=lambda x: -x[1]))
                bad(f"{sobject}.{fld}: {sum(unmapped.values())} Datensätze ohne Ziel-User -> {detail}")
            else:
                ok(f"{sobject}.{fld}: alle {len(ids)} Quell-User im Ziel gefunden")
            if inactive:
                warn(f"{sobject}.{fld}: {sum(inactive.values())} Datensätze auf inaktive Ziel-User "
                     f"(braucht 'Update Records with Inactive Owners' bzw. Audit-Recht)")

    info(f"Quelle: {count(src, f'SELECT COUNT() FROM {sobject}')} {sobject}")
    return sobject


def check_target_logic(tgt, sobjects):
    print("\n=== Ziel-Automationen (Info, Vergleich mit Fullcopy)")
    in_list = "('" + "','".join(sobjects) + "')"
    try:
        for r in query(tgt, f"SELECT DeveloperName, SobjectType, IsActive FROM DuplicateRule WHERE SobjectType IN {in_list}"):
            (warn if r["IsActive"] else info)(f"DuplicateRule {r['SobjectType']}.{r['DeveloperName']} aktiv={r['IsActive']}")
    except RuntimeError as e:
        warn(f"DuplicateRule nicht lesbar: {e}")
    try:
        vrs = query(tgt, f"SELECT ValidationName, EntityDefinition.QualifiedApiName FROM ValidationRule "
                         f"WHERE Active = true AND EntityDefinition.QualifiedApiName IN {in_list}", tooling=True)
        for r in vrs:
            info(f"ValidationRule {r['EntityDefinition']['QualifiedApiName']}.{r['ValidationName']}")
    except RuntimeError as e:
        warn(f"ValidationRule nicht lesbar: {e}")
    try:
        for r in query(tgt, f"SELECT Name, TableEnumOrId FROM ApexTrigger WHERE Status = 'Active' AND TableEnumOrId IN {in_list}", tooling=True):
            info(f"ApexTrigger {r['TableEnumOrId']}.{r['Name']}")
    except RuntimeError as e:
        warn(f"ApexTrigger nicht lesbar: {e}")
    try:
        for r in query(tgt, "SELECT ApiName, TriggerObjectOrEventLabel, ProcessType FROM FlowDefinitionView "
                            f"WHERE IsActive = true AND TriggerObjectOrEventLabel IN {in_list}"):
            info(f"Flow {r['TriggerObjectOrEventLabel']}: {r['ApiName']} ({r['ProcessType']})")
    except RuntimeError as e:
        warn(f"Flows nicht lesbar: {e}")
    try:
        usd = query(tgt, "SELECT IsoCode, IsActive FROM CurrencyType WHERE IsoCode = 'USD'")
        (ok if usd and usd[0]["IsActive"] else bad)(f"Währung USD aktiv: {bool(usd and usd[0]['IsActive'])}")
    except RuntimeError as e:
        warn(f"CurrencyType nicht lesbar (Multi-Currency aus?): {e}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--source", required=True)
    ap.add_argument("--target", required=True)
    ap.add_argument("folders", nargs="*", default=["010_Account", "020_Contact"])
    a = ap.parse_args()

    print("=== Orgs")
    check_org(a.source, "Quelle")
    _, tuser = check_org(a.target, "Ziel")
    sobjects = [check_job(f, a.source, a.target, tuser) for f in a.folders]
    check_target_logic(a.target, sobjects)

    print(f"\n=== Ergebnis: {len(problems)} Fehler, {len(warnings)} Warnungen")
    for p in problems:
        print(f"  - {p}")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
