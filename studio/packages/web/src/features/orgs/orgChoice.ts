import type { AvailableOrg } from '@studio/shared';

export const orgLabel = (o: AvailableOrg) => o.alias ?? o.username;
export const orgType = (o: AvailableOrg) =>
    o.isScratch ? 'Scratch' : o.isSandbox ? 'Sandbox' : 'Production';
export const isConnected = (o: AvailableOrg) => o.status === 'Connected';

// Warum eine Org für die jeweilige Rolle nicht wählbar ist (null: wählbar).
// productionTargetOrgId: in migration.project.json bewusst als Ziel freigegebene Produktivorg.
export function disabledReason(
    org: AvailableOrg,
    role: 'source' | 'target',
    productionTargetOrgId: string | null = null
): string | null {
    if (!org.alias) return 'Ohne Alias nicht wählbar (Alias beim Anmelden vergeben)';
    if (role === 'target' && !org.isSandbox && !isReleasedProduction(org, productionTargetOrgId))
        return 'Produktivorgs sind als Ziel gesperrt';
    return null;
}

export const isReleasedProduction = (org: AvailableOrg, productionTargetOrgId: string | null) =>
    !org.isSandbox &&
    !!productionTargetOrgId &&
    org.orgId.slice(0, 15) === productionTargetOrgId.slice(0, 15);
