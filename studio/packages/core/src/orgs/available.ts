import type { AvailableOrg } from '@studio/shared';
import { sf } from './sf';

interface SfOrgEntry {
    alias?: string;
    username?: string;
    orgId?: string;
    instanceUrl?: string;
    isSandbox?: boolean;
    isScratch?: boolean;
    connectedStatus?: string;
}

// Fehlt isSandbox in der Anmeldedatei (null), zeigt die Instanz-URL (*.sandbox.my.salesforce.com) die Sandbox an.
// Ein ausdrückliches false bleibt false. Schreibende Läufe prüfen weiterhin live per Organization.IsSandbox.
function detectSandbox(o: SfOrgEntry): boolean {
    if (typeof o.isSandbox === 'boolean') return o.isSandbox;
    try {
        return new URL(o.instanceUrl ?? '').hostname.endsWith('.sandbox.my.salesforce.com');
    } catch {
        return false;
    }
}

// Fasst die Gruppen aus `sf org list --json` zusammen und entfernt doppelte Benutzer.
export function parseOrgList(result: Record<string, SfOrgEntry[] | undefined>): AvailableOrg[] {
    const byUser = new Map<string, AvailableOrg>();
    for (const group of Object.values(result)) {
        for (const o of Array.isArray(group) ? group : []) {
            if (!o.username || !o.orgId || byUser.has(o.username)) continue;
            byUser.set(o.username, {
                alias: o.alias ?? null,
                username: o.username,
                orgId: o.orgId,
                instanceUrl: o.instanceUrl ?? '',
                isSandbox: detectSandbox(o),
                isScratch: !!o.isScratch,
                status: o.connectedStatus ?? 'Nicht geprüft'
            });
        }
    }
    return [...byUser.values()].sort((a, b) =>
        (a.alias ?? a.username).localeCompare(b.alias ?? b.username)
    );
}

export async function listAvailableOrgs(): Promise<AvailableOrg[]> {
    // Ohne Verbindungsprüfung: Mit vielen (auch abgelaufenen) Anmeldungen dauert `sf org list` sonst
    // 30-60 s und die Auswahl lädt scheinbar endlos. Die Verbindung prüft selectOrgs ohnehin live.
    const r = await sf(['org', 'list', '--skip-connection-status']);
    if (r.status !== 0 || !r.result) {
        throw new Error(r.message?.split('\n')[0] ?? 'sf org list fehlgeschlagen');
    }
    return parseOrgList(r.result);
}
