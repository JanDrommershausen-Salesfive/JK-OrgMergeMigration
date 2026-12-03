import type { AvailableOrg } from '@studio/shared';
import { describe, expect, it } from 'vitest';
import { disabledReason } from './orgChoice';

const org = (over: Partial<AvailableOrg>): AvailableOrg => ({
    alias: 'x',
    username: 'u',
    orgId: '00D',
    instanceUrl: '',
    isSandbox: false,
    isScratch: false,
    status: 'Connected',
    ...over
});

describe('disabledReason', () => {
    it('erlaubt Produktivorgs als Ziel (Bestätigung folgt im Dialog)', () => {
        expect(disabledReason(org({}))).toBeNull();
    });

    it('sperrt Orgs ohne Alias', () => {
        expect(disabledReason(org({ alias: null }))).toMatch(/Alias/);
    });
});
