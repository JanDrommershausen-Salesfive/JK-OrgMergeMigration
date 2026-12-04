import type { AvailableOrg } from '@studio/shared';

export const orgLabel = (o: AvailableOrg) => o.alias ?? o.username;
export const orgType = (o: AvailableOrg) =>
    o.isScratch ? 'Scratch' : o.isSandbox ? 'Sandbox' : 'Production';
// 'Nicht geprüft': Die Liste wird ohne Verbindungsprüfung geladen; geprüft wird beim Festlegen.
export const isConnected = (o: AvailableOrg) =>
    o.status === 'Connected' || o.status === 'Nicht geprüft';

// Warum eine Org für die jeweilige Rolle nicht wählbar ist (null: wählbar).
// Produktivorgs sind als Ziel wählbar, die Auswahl verlangt aber eine ausdrückliche Bestätigung
// (siehe OrgPicker). Geschützte Orgs (die Produktivquelle) lehnt der Server ab.
export function disabledReason(org: AvailableOrg): string | null {
    if (!org.alias) return 'Ohne Alias nicht wählbar (Alias beim Anmelden vergeben)';
    return null;
}
