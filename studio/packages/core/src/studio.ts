import { mkdir } from 'node:fs/promises';
import { MAX_COHORT_SIZE } from '@studio/shared';
import path from 'node:path';
import type {
    AvailableOrgsResponse,
    ErrorRecordResponse,
    ImportTodosRequest,
    ImportTodosResponse,
    TodoItem,
    TodoListResponse,
    UpdateTodoRequest,
    DeletePresetRequest,
    LimitsResponse,
    PresetDiff,
    PresetInfo,
    PresetListResponse,
    RestorePresetRequest,
    SavePresetRequest,
    CleanEvent,
    CleanPlan,
    CleanPlanRequest,
    StartCleanRequest,
    Cohort,
    CohortListResponse,
    CohortPreview,
    CreateCohortRequest,
    CreateSeriesRequest,
    CreateSeriesResponse,
    SeriesPreview,
    SeriesPreviewRequest,
    DescribeResponse,
    ExcludeRequest,
    LoginRequest,
    ReloginRequest,
    MappingRequest,
    ObjectDetail,
    ObjectListResponse,
    ParentModeRequest,
    QueryCheck,
    QuickQueryRequest,
    QuickQueryResult,
    QueryModel,
    ProjectConfig,
    OrgsResponse,
    RunDetail,
    RunListResponse,
    RunEvent,
    RunMode,
    SaveFiltersRequest,
    SetFieldsRequest,
    SetFieldsResponse,
    StaticValueRequest,
    SelectOrgsRequest,
    ValueMappingRequest,
    ValueMappingSync,
    ValueMappingSyncRequest,
    ValueMappingSyncResponse,
    MappingFilesResponse,
    SelectMappingFileRequest
} from '@studio/shared';
import { badRequest, conflict, notFound } from './errors';
import { DescribeCache } from './orgs/describe';
import { listAvailableOrgs } from './orgs/available';
import { loginOrg } from './orgs/login';
import { checkPinnedOrg, checkTargetAllowed } from './orgs/safety';
import { checkOrg } from './orgs/status';
import {
    fromProject,
    loadRunConfig,
    realPath,
    type OrgPin,
    type RunConfig
} from './project/runConfig';
import { saveProject } from './project/save';
import { LastRunStore } from './runs/lastRuns';
import {
    ROOT_OBJECT,
    CohortStore,
    applyCohort,
    cohortId,
    cohortPreview,
    cohortRecordsSoql,
    countSeriesRecords,
    resolveSeriesIds,
    seriesCohorts,
    blockCount,
    linksFor,
    resolveCohortIds
} from './cohorts';
import {
    CleanerManager,
    buildPlan,
    executePlan,
    loadCleanerRules,
    type ChildRelation
} from './cleaner';
import { readOrgLimits } from './limits';
import { sf } from './orgs/sf';
import { PresetStore, diffConfigs } from './presets';
import { checkQuery, sfQuery } from './query/check';
import { objectOf, targetObject } from './sfdmu/exportConfig';
import { listFolders, readExport } from './sfdmu/exportConfig';
import { writeFileAtomic } from './util/fs';
import { runQuickQuery } from './query/quick';
import { changeFields, queryModel, saveFilters, setParentMode } from './query/model';
import { RunManager } from './runs/runManager';
import { archiveRun } from './results/archive';
import { TodoStore, draftsFromRun, mergeTodos } from './todos';
import { ResultStore } from './results/store';
import { toCsv } from './sfdmu/csv';
import { listObjects, objectDetail } from './sfdmu/objects';
import { setFieldExcluded, setFieldMapping, setValueMapping } from './sfdmu/mutations';
import { setStaticValue } from './sfdmu/staticValue';
import {
    MappingFileExistsError,
    listMappingFiles,
    saveMappingFile,
    loadPicklistMapping,
    planValueMappings,
    selectMappingFile,
    selectedMappingFile
} from './valuemap';

// Einstiegspunkt für den Server: bündelt Konfiguration, Läufe und Org-Zugriffe eines Projekts.
export class Studio {
    private describeCache = new DescribeCache();
    private readonly lastRuns: LastRunStore;
    private runs: RunManager;
    private readonly results: ResultStore;
    private readonly cohorts: CohortStore;
    private readonly cleaner: CleanerManager;
    private readonly presets: PresetStore;
    private readonly todos: TodoStore;
    private todoQueue: Promise<unknown> = Promise.resolve(); // Änderungen der Liste nacheinander
    private loginInProgress = false;

    private constructor(private config: RunConfig) {
        this.lastRuns = new LastRunStore(config.projectDir);
        this.results = new ResultStore(config.projectDir);
        this.cohorts = new CohortStore(config.projectDir);
        this.cleaner = new CleanerManager(config.projectDir);
        this.presets = new PresetStore(config.sfdmuDir);
        this.todos = new TodoStore(config.projectDir);
        this.runs = new RunManager(config.sfdmuDir, this.lastRuns, async (end) => {
            const c = this.config;
            const { object } = await this.object(end.folder);
            return archiveRun({
                ...end,
                projectDir: c.projectDir,
                sfdmuDir: c.sfdmuDir,
                object,
                sourceAlias: c.source?.alias ?? '',
                targetAlias: c.target?.alias ?? ''
            });
        });
    }

    static async open(projectDir: string): Promise<Studio> {
        return new Studio(await loadRunConfig(projectDir));
    }

    async objects(): Promise<ObjectListResponse> {
        return {
            objects: await listObjects(this.config.sfdmuDir, await this.lastRuns.all()),
            running: this.runs.status().running,
            configured: this.config.source !== null && this.config.target !== null,
            staleProjectPath: this.config.staleProjectPath,
            sourceAlias: this.config.source?.alias ?? '',
            targetAlias: this.config.target?.alias ?? ''
        };
    }

    async object(folder: string, parentIndex?: number): Promise<ObjectDetail> {
        return objectDetail(this.config.sfdmuDir, folder, await this.lastRuns.all(), parentIndex);
    }

    async orgs(): Promise<OrgsResponse> {
        const { source: s, target: t } = this.requireOrgs();
        const [source, target] = await Promise.all([
            checkOrg(s.alias, s.orgId),
            checkOrg(t.alias, t.orgId)
        ]);
        return { source, target, checkedAt: new Date().toISOString() };
    }

    async describe(folder: string, refresh: boolean): Promise<DescribeResponse> {
        const { object } = await this.object(folder);
        const { source: s, target: t } = this.requireOrgs();
        const [source, target] = await Promise.all([
            this.describeCache.describe(s.alias, object, refresh),
            this.describeCache.describe(t.alias, object, refresh)
        ]);
        return { source, target };
    }

    async setMapping(req: MappingRequest): Promise<ObjectDetail> {
        this.assertIdle();
        const detail = await this.object(req.folder, req.parentIndex);
        const target = await this.describeCache.describe(
            this.requireOrgs().target.alias,
            detail.object
        );
        await setFieldMapping(this.config.sfdmuDir, detail, req, target);
        return this.object(req.folder, req.parentIndex);
    }

    async setExcluded(req: ExcludeRequest): Promise<ObjectDetail> {
        this.assertIdle();
        await setFieldExcluded(
            this.config.sfdmuDir,
            await this.object(req.folder, req.parentIndex),
            req
        );
        return this.object(req.folder, req.parentIndex);
    }

    // Fester Wert für ein Zielfeld ohne Quelle (value null: entfernen), siehe sfdmu/staticValue.ts.
    async setStaticValue(req: StaticValueRequest): Promise<ObjectDetail> {
        this.assertIdle();
        const detail = await this.object(req.folder, req.parentIndex);
        const { source, target } = this.requireOrgs();
        const [src, tgt] = await Promise.all([
            this.describeCache.describe(source.alias, detail.object),
            this.describeCache.describe(target.alias, detail.object)
        ]);
        await setStaticValue(this.config.sfdmuDir, detail, req, src, tgt);
        return this.object(req.folder, req.parentIndex);
    }

    async setValueMapping(req: ValueMappingRequest): Promise<ObjectDetail> {
        this.assertIdle();
        await setValueMapping(
            this.config.sfdmuDir,
            await this.object(req.folder, req.parentIndex),
            req
        );
        return this.object(req.folder, req.parentIndex);
    }

    // Übernimmt Wertemappings aus der Mapping-Datei für die Picklist-Felder eines Eintrags.
    // only: nur diese Felder (zum Beispiel gerade in die Query aufgenommene). Vorhandene Zeilen bleiben.
    private async syncFromMappingFile(
        folder: string,
        parentIndex: number | undefined,
        only?: string[]
    ): Promise<ValueMappingSync> {
        const mapping = await loadPicklistMapping(this.config.projectDir);
        if (!mapping) return { file: null, added: [], conflicts: [] };
        const detail = await this.object(folder, parentIndex);
        const source = await this.describeCache.describe(
            this.requireOrgs().source.alias,
            detail.object
        );
        if (!source.ok) throw badRequest(`Quell-Describe fehlgeschlagen: ${source.error}`);
        const fields = detail.fields
            .filter((f) => !f.excluded && f.name !== 'Id' && (!only || only.includes(f.name)))
            .map((f) => f.name);
        const { added, conflicts } = planValueMappings({
            object: detail.object,
            fields,
            source: source.fields,
            existing: detail.valueMappings,
            rows: mapping.rows
        });
        for (const field of new Set(added.map((a) => a.field))) {
            const rows = [...detail.valueMappings, ...added]
                .filter((r) => r.field === field)
                .map(({ from, to }) => ({ from, to }));
            await setValueMapping(this.config.sfdmuDir, detail, { field, rows });
        }
        return { file: mapping.file, added, conflicts };
    }

    async mappingFiles(): Promise<MappingFilesResponse> {
        const [files, selected] = await Promise.all([
            listMappingFiles(this.config.projectDir),
            selectedMappingFile(this.config.projectDir)
        ]);
        return { files, selected };
    }

    async selectMappingFile({ file }: SelectMappingFileRequest): Promise<MappingFilesResponse> {
        await selectMappingFile(this.config.projectDir, file).catch((e: Error) => {
            throw badRequest(e.message);
        });
        return this.mappingFiles();
    }

    // Datei aus dem Finder: in Mappings/ ablegen und gleich als Mapping-Datei wählen.
    async uploadMappingFile(
        name: string,
        data: Uint8Array,
        replace: boolean
    ): Promise<MappingFilesResponse> {
        const file = await saveMappingFile(this.config.projectDir, name, data, replace).catch(
            (e: Error) => {
                throw e instanceof MappingFileExistsError
                    ? conflict(e.message)
                    : badRequest(e.message);
            }
        );
        return this.selectMappingFile({ file });
    }

    async syncValueMappings(req: ValueMappingSyncRequest): Promise<ValueMappingSyncResponse> {
        this.assertIdle();
        const sync = await this.syncFromMappingFile(req.folder, req.parentIndex);
        return { detail: await this.object(req.folder, req.parentIndex), sync };
    }

    // Live-Läufe laufen nur, wenn das Ziel eine Sandbox ist und die Orgs den gepinnten IDs entsprechen.
    async startRun(
        folder: string,
        mode: RunMode,
        cohortId?: string,
        keepFilters = false
    ): Promise<void> {
        this.assertIdle();
        await this.object(folder); // unbekannter Ordner → 404
        if (mode === 'live') await this.assertLiveAllowed();
        const options = cohortId ? await this.cohortRunOptions(folder, cohortId, keepFilters) : {};
        this.runs.start(folder, mode, this.requireOrgs().target.alias, options);
    }

    // Erzeugt die Konfiguration für einen Lauf auf eine Kohorte (die gespeicherte export.json bleibt unberührt).
    private async cohortRunOptions(folder: string, id: string, keepFilters: boolean) {
        const cohort = await this.cohorts.get(id);
        const config = await readExport(this.config.sfdmuDir, folder);
        const scope = applyCohort(config, cohort, await linksFor(config, this.sourceLookups()), {
            keepFilters
        });
        if (!scope.scoped) {
            throw conflict(
                `${folder} folgt der Kohorte nicht. ${scope.notes[0] ?? ''} Starte ohne Kohorte, wenn das gewollt ist.`.trim()
            );
        }
        const dir = path.join(this.config.projectDir, 'runs', '.effective');
        await mkdir(dir, { recursive: true });
        const exportFile = path.join(dir, `${folder}.json`);
        await writeFileAtomic(exportFile, JSON.stringify(scope.config, null, 2) + '\n');
        return { exportFile, cohort: { id: cohort.id, name: cohort.name, count: cohort.count } };
    }

    private sourceLookups() {
        const alias = this.requireOrgs().source.alias;
        return async (object: string) => {
            const d = await this.describeCache.describe(alias, object);
            return d.ok ? d.fields : null;
        };
    }

    async listCohorts(): Promise<CohortListResponse> {
        return { cohorts: await this.cohorts.list() };
    }

    // Zieht die Root-Datensätze lesend aus der Quelle und friert die Ids ein.
    async createCohort(req: CreateCohortRequest): Promise<Cohort> {
        const { source } = this.requireOrgs();
        const ids = await resolveCohortIds({
            rootObject: ROOT_OBJECT,
            rule: req.rule,
            sourceAlias: source.alias,
            run: sfQuery
        });
        const cohort: Cohort = {
            id: cohortId(req.name),
            name: req.name,
            createdAt: new Date().toISOString(),
            rootObject: ROOT_OBJECT,
            rule: req.rule,
            ids,
            count: ids.length
        };
        await this.cohorts.save(cohort);
        return cohort;
    }

    // Wie viele Datensätze und Blöcke eine Serie ergäbe (lesend, ohne etwas anzulegen).
    async seriesPreview(req: SeriesPreviewRequest): Promise<SeriesPreview> {
        const size = req.blockSize ?? MAX_COHORT_SIZE;
        const total = req.ids
            ? new Set(req.ids).size
            : await countSeriesRecords({
                  rootObject: ROOT_OBJECT,
                  filters: req.filters ?? [],
                  sourceAlias: this.requireOrgs().source.alias,
                  run: sfQuery
              });
        return {
            total,
            blocks: blockCount(total, size),
            lastBlock: total % size || Math.min(size, total)
        };
    }

    // Legt aus allen Root-Datensätzen (nach Erstelldatum) feste Blöcke als Kohorten an.
    async createSeries(req: CreateSeriesRequest): Promise<CreateSeriesResponse> {
        const ids = await resolveSeriesIds({
            rootObject: ROOT_OBJECT,
            filters: req.filters ?? [],
            ids: req.ids,
            sourceAlias: this.requireOrgs().source.alias,
            run: sfQuery
        });
        const cohorts = seriesCohorts({
            name: req.name,
            rootObject: ROOT_OBJECT,
            ids,
            blockSize: req.blockSize ?? MAX_COHORT_SIZE,
            filters: req.filters ?? [],
            seriesId: cohortId(req.name)
        });
        for (const c of cohorts) await this.cohorts.save(c);
        return {
            seriesId: cohorts[0]!.series!.id,
            blocks: cohorts.length,
            total: ids.length,
            firstCohortId: cohorts[0]!.id
        };
    }

    async deleteSeries(seriesId: string): Promise<number> {
        const members = (await this.cohorts.list()).filter((c) => c.series?.id === seriesId);
        if (!members.length) throw notFound('Unbekannte Serie.');
        for (const c of members) await this.cohorts.delete(c.id);
        return members.length;
    }

    async deleteCohort(id: string): Promise<void> {
        await this.cohorts.delete(id);
    }

    async cohortPreview(id: string): Promise<CohortPreview> {
        const cohort = await this.cohorts.get(id);
        const configs = await Promise.all(
            listFolders(this.config.sfdmuDir).map(async (folder) => ({
                folder,
                config: await readExport(this.config.sfdmuDir, folder)
            }))
        );
        return cohortPreview({
            cohort,
            configs,
            lookups: this.sourceLookups(),
            run: sfQuery,
            sourceAlias: this.requireOrgs().source.alias
        });
    }

    // Die Datensätze einer Kohorte, live aus der Quelle (lesend).
    async cohortRecords(id: string): Promise<QuickQueryResult> {
        const cohort = await this.cohorts.get(id);
        return runQuickQuery(this.requireOrgs().source.alias, cohortRecordsSoql(cohort));
    }

    stopRun(): void {
        this.runs.stop();
    }

    runStatus() {
        return this.runs.status();
    }

    subscribeRun(listener: (event: RunEvent) => void): () => void {
        return this.runs.subscribe(listener);
    }

    async queryModel(folder: string): Promise<QueryModel> {
        return queryModel(this.config.sfdmuDir, folder);
    }

    async saveFilters(req: SaveFiltersRequest): Promise<QueryModel> {
        this.assertIdle();
        await saveFilters(this.config.sfdmuDir, req.folder, req);
        return this.queryModel(req.folder);
    }

    async changeQueryFields(req: SetFieldsRequest): Promise<SetFieldsResponse> {
        this.assertIdle();
        const model = await this.queryModel(req.folder);
        const parent = req.parentIndex === undefined ? null : model.parents[req.parentIndex];
        if (req.parentIndex !== undefined && !parent)
            throw badRequest('Unbekannter Parent-Eintrag.');
        const object = parent ? parent.object : model.object;
        const carriers = (await this.object(req.folder, req.parentIndex)).fields.filter(
            (f) => f.staticValue !== undefined && req.remove.includes(f.name)
        );
        if (carriers.length) {
            throw badRequest(
                `${carriers[0]?.name} trägt den festen Wert für ${carriers[0]?.targetField}. Erst den festen Wert im Mapping entfernen.`
            );
        }
        const source = await this.describeCache.describe(this.requireOrgs().source.alias, object);
        await changeFields(this.config.sfdmuDir, req.folder, req, source);
        if (!req.add.length) return this.queryModel(req.folder);
        // Die Feldauswahl ist gespeichert; scheitert das Wertemapping, meldet die Antwort das nur.
        const valueMappingSync = await this.syncFromMappingFile(
            req.folder,
            req.parentIndex,
            req.add
        ).catch((e: unknown) => ({
            file: null,
            added: [],
            conflicts: [],
            error: e instanceof Error ? e.message : String(e)
        }));
        return { ...(await this.queryModel(req.folder)), valueMappingSync };
    }

    // Describe für ein beliebiges Objekt (zum Beispiel einen Parent), nicht nur das Zielobjekt eines Ordners.
    async describeObject(object: string, refresh = false): Promise<DescribeResponse> {
        if (!/^\w+$/.test(object)) throw badRequest('Ungültiger Objektname.');
        const { source, target } = this.requireOrgs();
        const [src, tgt] = await Promise.all([
            this.describeCache.describe(source.alias, object, refresh),
            this.describeCache.describe(target.alias, object, refresh)
        ]);
        return { source: src, target: tgt };
    }

    async setParentMode(req: ParentModeRequest): Promise<QueryModel> {
        this.assertIdle();
        await setParentMode(this.config.sfdmuDir, req.folder, req.index, req.mode);
        return this.queryModel(req.folder);
    }

    // Freie, lesende SOQL-Abfrage gegen die Quelle oder das Ziel dieses Projekts (Tools → Query-Editor).
    async quickQuery(req: QuickQueryRequest): Promise<QuickQueryResult> {
        const orgs = this.requireOrgs();
        return runQuickQuery((req.org === 'source' ? orgs.source : orgs.target).alias, req.soql);
    }

    // Basis-URL der Org für Links auf Datensätze; null, wenn sie sich nicht ermitteln lässt.
    private async instanceUrl(alias: string): Promise<string | null> {
        const r = await sf(['org', 'display', '-o', alias]);
        return r.status === 0 ? (r.result?.instanceUrl ?? null) : null;
    }

    // Lesende Prüfung gegen Quelle und Ziel: Treffer, Beispielzeilen, fehlende Parents.
    async checkQuery(folder: string): Promise<QueryCheck> {
        const model = await this.queryModel(folder);
        const { source, target } = this.requireOrgs();
        return checkQuery({
            model,
            recordBaseUrl: await this.instanceUrl(source.alias),
            sourceAlias: source.alias,
            targetAlias: target.alias,
            sourceDescribe: await this.describeCache.describe(source.alias, model.object)
        });
    }

    // --- Versionen (Presets) der Konfiguration eines Objekts ---

    async listPresets(folder: string): Promise<PresetListResponse> {
        return { presets: await this.presets.list(folder) };
    }

    async savePreset(req: SavePresetRequest): Promise<PresetInfo> {
        return this.presets.save(req.folder, { name: req.name, note: req.note });
    }

    // Sichert den aktuellen Stand als Backup, außer er entspricht schon einer gespeicherten Version.
    // Rückgabe: Name des neuen Backups oder null.
    async backupIfUnsaved(folder: string, name: string, note: string): Promise<string | null> {
        if ((await this.presets.list(folder)).some((p) => p.matchesCurrent)) return null;
        return (await this.presets.save(folder, { name, note, source: 'backup' })).name;
    }

    // Was würde sich ändern, wenn dieser Stand geladen wird?
    async presetDiff(folder: string, id: string): Promise<PresetDiff> {
        return {
            changes: diffConfigs(
                await this.presets.current(folder),
                await this.presets.get(folder, id)
            )
        };
    }

    // Lädt einen Stand in den Objektordner. Auf Wunsch wird der aktuelle Stand vorher als Backup-Preset gesichert.
    async restorePreset(req: RestorePresetRequest): Promise<{ backup: PresetInfo | null }> {
        this.assertIdle();
        await this.presets.get(req.folder, req.id); // unbekannter Stand → 404, bevor etwas gesichert wird
        const backup = req.backupName
            ? await this.presets.save(req.folder, {
                  name: req.backupName,
                  note: 'Automatisch vor dem Laden eines anderen Stands',
                  source: 'backup'
              })
            : null;
        await this.presets.restore(req.folder, req.id);
        return { backup };
    }

    async deletePreset(req: DeletePresetRequest): Promise<void> {
        await this.presets.delete(req.folder, req.id);
    }

    // --- Org-Limits ---

    async orgLimits(): Promise<LimitsResponse> {
        const { source, target } = this.requireOrgs();
        const orgs = await Promise.all([
            readOrgLimits('source', source.alias),
            readOrgLimits('target', target.alias)
        ]);
        return { orgs, checkedAt: new Date().toISOString() };
    }

    // --- Org Cleaner (löscht Daten in der Ziel-Sandbox) ---

    // Löschen ist nur in der gepinnten Ziel-Org erlaubt, und nur wenn sie eine Sandbox ist und nicht als geschützt gilt.
    private async assertCleanAllowed(): Promise<{ alias: string; username: string }> {
        const { source, target } = await this.orgs();
        if (!source.connected || !target.connected)
            throw conflict('Quelle und Ziel müssen verbunden sein.');
        const pins = this.requireOrgs();
        for (const p of [
            checkPinnedOrg(pins.source.orgId, source.orgId),
            checkPinnedOrg(pins.target.orgId, target.orgId)
        ]) {
            if (!p.ok) throw conflict(p.reason);
        }
        const safety = checkTargetAllowed({
            source: { alias: source.alias, orgId: source.orgId, isSandbox: source.isSandbox },
            target: { alias: target.alias, orgId: target.orgId, isSandbox: target.isSandbox },
            protectedOrgIds: this.config.protectedOrgIds
        });
        if (!safety.ok) throw conflict(`Löschen blockiert: ${safety.reason}`);
        return { alias: target.alias, username: target.username ?? '' };
    }

    private async migrationObjects(): Promise<string[]> {
        const out: string[] = [];
        for (const f of listFolders(this.config.sfdmuDir)) {
            out.push(objectOf(targetObject(await readExport(this.config.sfdmuDir, f))));
        }
        return out;
    }

    private async buildCleanPlan(req: CleanPlanRequest): Promise<CleanPlan> {
        const { alias, username } = await this.assertCleanAllowed();
        const userRows = await sfQuery(
            alias,
            `SELECT Id FROM User WHERE Username = '${username.replace(/'/g, "\\'")}'`
        );
        const userId = String(userRows.records[0]?.Id ?? '');
        if (!userId) throw conflict(`Benutzer ${username} in ${alias} nicht gefunden.`);

        const childCache = new Map<string, ChildRelation[]>();
        return buildPlan({
            request: req,
            migrationObjects: await this.migrationObjects(),
            rules: await loadCleanerRules(this.config.projectDir),
            alias,
            username,
            userId,
            deps: {
                count: async (soql) => (await sfQuery(alias, soql)).totalSize,
                children: async (object) => {
                    const hit = childCache.get(object);
                    if (hit) return hit;
                    const r = await sf(['sobject', 'describe', '-s', object, '-o', alias], 120_000);
                    if (r.status !== 0) throw new Error(r.message ?? 'Describe fehlgeschlagen');
                    const rels: ChildRelation[] = (r.result?.childRelationships ?? []).map(
                        (c: ChildRelation) => ({
                            childSObject: c.childSObject,
                            field: c.field,
                            restrictedDelete: !!c.restrictedDelete,
                            cascadeDelete: !!c.cascadeDelete
                        })
                    );
                    childCache.set(object, rels);
                    return rels;
                },
                activatedOrderStatuses: async () =>
                    (
                        await sfQuery(
                            alias,
                            "SELECT ApiName FROM OrderStatus WHERE StatusCode = 'Activated'"
                        ).catch(() => ({ records: [] }))
                    ).records.map((x) => String(x.ApiName))
            }
        });
    }

    async cleanerRules() {
        return loadCleanerRules(this.config.projectDir);
    }

    async cleanerPlan(req: CleanPlanRequest): Promise<CleanPlan> {
        return this.buildCleanPlan(req);
    }

    cleanerRunning(): boolean {
        return this.cleaner.running;
    }

    // Startet das Löschen. Der Plan wird frisch berechnet (nicht aus der Anfrage übernommen), der Alias muss eingetippt sein.
    async startCleaner(req: StartCleanRequest): Promise<void> {
        this.assertIdle();
        const { alias } = await this.assertCleanAllowed();
        if (req.confirm !== alias) throw conflict(`Zur Bestätigung den Alias ${alias} eingeben.`);
        const plan = await this.buildCleanPlan(req);
        this.cleaner.start((ctx) =>
            executePlan({
                plan,
                alias,
                hardDelete: req.hardDelete,
                run: sfQuery,
                sf,
                workDir: ctx.workDir,
                emit: ctx.emit,
                isStopped: ctx.isStopped
            })
        );
    }

    resetCleaner(): void {
        this.cleaner.reset();
    }

    stopCleaner(): void {
        this.cleaner.stop();
    }

    subscribeCleaner(listener: (e: CleanEvent) => void): () => void {
        return this.cleaner.subscribe(listener);
    }

    async listTodos(): Promise<TodoListResponse> {
        const items = await this.todos.load();
        return { items: items.sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)) };
    }

    // Übernimmt Fehler und fehlende Parents eines Laufs als To-Do-Einträge (gleiche Fehler zusammengefasst).
    importRunToTodos({
        folder,
        id,
        errorIndexes,
        includeMissingParents = true
    }: ImportTodosRequest): Promise<ImportTodosResponse> {
        return this.changeTodos(async (items) => {
            const meta = await this.results.meta(folder, id);
            const { errors, missing } = await this.results.tables(folder, id);
            const picked = errorIndexes
                ? errorIndexes.flatMap((i) => (errors[i] ? [errors[i]] : []))
                : errors;
            return mergeTodos(
                items,
                draftsFromRun(meta, picked, includeMissingParents ? missing.rows : []),
                meta,
                new Date().toISOString()
            );
        });
    }

    updateTodo({ id, status, note }: UpdateTodoRequest): Promise<TodoItem> {
        return this.changeTodos(async (items) => {
            const item = items.find((t) => t.id === id);
            if (!item) throw notFound('Unbekannter To-Do-Eintrag.');
            if (status) item.status = status;
            if (note !== undefined) item.note = note;
            item.updatedAt = new Date().toISOString();
            return { items, result: item };
        });
    }

    deleteTodo(id: string): Promise<void> {
        return this.changeTodos(async (items) => {
            if (!items.some((t) => t.id === id)) throw notFound('Unbekannter To-Do-Eintrag.');
            return { items: items.filter((t) => t.id !== id), result: undefined };
        });
    }

    private changeTodos<T>(fn: (items: TodoItem[]) => Promise<{ items: TodoItem[]; result: T }>) {
        const run = this.todoQueue.then(async () => {
            const { items, result } = await fn(await this.todos.load());
            await this.todos.save(items);
            return result;
        });
        this.todoQueue = run.catch(() => undefined);
        return run;
    }

    async runResults(folder: string): Promise<RunListResponse> {
        await this.object(folder); // unbekannter Ordner → 404
        return { runs: await this.results.list(folder) };
    }

    async allRuns(): Promise<RunListResponse> {
        return { runs: await this.results.listAll() };
    }

    async runDetail(folder: string, id: string): Promise<RunDetail> {
        return this.results.detail(folder, id);
    }

    async runLog(folder: string, id: string): Promise<string> {
        return this.results.log(folder, id);
    }

    // CSV für Excel (UTF-8 mit BOM) mit allen Fehlern bzw. fehlenden Parents eines Laufs.
    // Alle gesendeten Felder einer Fehlerzeile (Position wie in der Fehlerliste des Laufs).
    async errorRecord(folder: string, id: string, index: number): Promise<ErrorRecordResponse> {
        const { errorRecords } = await this.results.tables(folder, id);
        const record = errorRecords[index];
        if (!record) throw notFound('Fehlerzeile nicht gefunden.');
        return {
            fields: Object.fromEntries(Object.entries(record).filter(([k]) => k !== 'Errors'))
        };
    }

    async exportRun(
        folder: string,
        id: string,
        kind: 'errors' | 'missing-parents' | 'inserted' | 'updated'
    ) {
        const { errors, errorRecords, records, missing } = await this.results.tables(folder, id);
        if (kind === 'inserted' || kind === 'updated') {
            // Erfolgreiche Zeilen mit allen Spalten, die SFDMU in die Zieldatei geschrieben hat (ohne "Errors").
            const wanted = records.filter(
                (r) => r.row.file === (kind === 'inserted' ? 'insert' : 'update')
            );
            const columns = [
                ...new Set(
                    wanted.flatMap((r) => Object.keys(r.fields)).filter((k) => k !== 'Errors')
                )
            ];
            const table = [
                columns.length ? columns : ['Id'],
                ...wanted.map((r) => columns.map((c) => r.fields[c] ?? ''))
            ];
            return { filename: `${folder}_${id}_${kind}.csv`, text: '\uFEFF' + toCsv(table, true) };
        }
        // Fehler-Export: die festen Spalten plus alle Felder, die an die Ziel-Org gesendet wurden (für die Fehlersuche).
        const base = new Set(['Id', 'Old Id', 'Errors']);
        const fieldNames = [
            ...new Set(errorRecords.flatMap((r) => Object.keys(r).filter((k) => !base.has(k))))
        ];
        const rows =
            kind === 'errors'
                ? [
                      ['Datei', 'Id', 'Old Id', 'Bezeichnung', 'Fehler', ...fieldNames],
                      ...errors.map((e, i) => [
                          e.file,
                          e.id,
                          e.oldId,
                          e.label,
                          e.error,
                          ...fieldNames.map((f) => errorRecords[i]?.[f] ?? '')
                      ])
                  ]
                : [
                      ['Lookup-Feld', 'Parent-Objekt', 'Fehlender Wert', 'Record Id', 'Objekt'],
                      ...missing.rows.map((r) => [
                          r.lookupField,
                          r.parentObject,
                          r.value,
                          r.recordId,
                          r.object
                      ])
                  ];
        return { filename: `${folder}_${id}_${kind}.csv`, text: '\uFEFF' + toCsv(rows, true) };
    }

    async availableOrgs(): Promise<AvailableOrgsResponse> {
        return { orgs: await listAvailableOrgs() };
    }

    // Meldet eine Org per Browser an. Nur ein Login zugleich.
    async login(req: LoginRequest): Promise<AvailableOrgsResponse> {
        if (this.loginInProgress) throw conflict('Es läuft bereits ein Login.');
        this.loginInProgress = true;
        try {
            await loginOrg(req);
        } finally {
            this.loginInProgress = false;
        }
        return this.availableOrgs();
    }

    // Erneuert die Anmeldung der gepinnten Org (Browser-Login mit gleichem Alias). Die Adresse stammt aus der alten
    // Anmeldung, damit Sandbox oder My Domain stimmen; danach prüft der Status, ob es dieselbe Org ist.
    async relogin({ role }: ReloginRequest): Promise<OrgsResponse> {
        const alias = this.requireOrgs()[role].alias;
        if (this.loginInProgress) throw conflict('Es läuft bereits ein Login.');
        this.loginInProgress = true;
        try {
            const display = await sf(['org', 'display', '-o', alias]);
            const url: string | undefined =
                display.status === 0 ? display.result?.instanceUrl : undefined;
            await loginOrg(
                url ? { alias, kind: 'custom', instanceUrl: url } : { alias, kind: 'production' }
            );
        } finally {
            this.loginInProgress = false;
        }
        return this.orgs();
    }

    // Legt Quelle und Ziel fest und pinnt deren Org-IDs in migration.project.json.
    // run.sh vergleicht bei jedem Lauf die aufgelösten Orgs mit diesen IDs.
    async selectOrgs({
        sourceAlias,
        targetAlias,
        confirmProductionTarget
    }: SelectOrgsRequest): Promise<ObjectListResponse> {
        this.assertIdle();
        const [source, target] = await Promise.all([
            checkOrg(sourceAlias, ''),
            checkOrg(targetAlias, '')
        ]);
        for (const org of [source, target]) {
            if (!org.connected) throw badRequest(`${org.alias} ist nicht verbunden: ${org.error}`);
        }
        if (!source.connected || !target.connected) return this.objects(); // für den Typ-Narrowing

        // Eine Produktivquelle ist ab jetzt als Ziel gesperrt.
        const protectedOrgIds = new Set(this.config.protectedOrgIds);
        if (!source.isSandbox) protectedOrgIds.add(source.orgId);
        // Eine Produktivorg als Ziel gilt nur, wenn der Alias bewusst wiederholt wurde.
        // Die Freigabe wird mit dieser Auswahl gespeichert und gilt nur für genau diese Org.
        let productionTargetOrgId: string | undefined;
        if (!target.isSandbox) {
            if (confirmProductionTarget !== target.alias) {
                throw badRequest(
                    `Produktivziel nicht bestätigt: Alias ${target.alias} zur Bestätigung eingeben.`
                );
            }
            productionTargetOrgId = target.orgId;
        }
        const safety = checkTargetAllowed({
            source: { alias: source.alias, orgId: source.orgId, isSandbox: source.isSandbox },
            target: { alias: target.alias, orgId: target.orgId, isSandbox: target.isSandbox },
            protectedOrgIds: [...protectedOrgIds],
            productionTargetOrgId
        });
        if (!safety.ok) throw badRequest(`Auswahl nicht möglich: ${safety.reason}`);

        const project: ProjectConfig = {
            name: this.config.name ?? `${source.alias} → ${target.alias}`,
            source: { alias: source.alias, orgId: source.orgId },
            target: { alias: target.alias, orgId: target.orgId },
            protectedOrgIds: [...protectedOrgIds],
            ...(productionTargetOrgId ? { productionTargetOrgId } : {}),
            projectPath: realPath(this.config.projectDir),
            objectsDir: this.relativeObjectsDir(),
            docsDir: this.config.docsDir
        };
        await saveProject(this.config.projectDir, project);
        this.config = fromProject(this.config.projectDir, project);
        this.describeCache = new DescribeCache();
        return this.objects();
    }

    private relativeObjectsDir(): string {
        return path.relative(this.config.projectDir, this.config.sfdmuDir) || 'sfdmu';
    }

    private requireOrgs(): { source: OrgPin; target: OrgPin } {
        const { source, target } = this.config;
        if (!source || !target) throw conflict('Noch keine Orgs ausgewählt.');
        return { source, target };
    }

    private assertIdle(): void {
        if (this.runs.status().running || this.cleaner.running) {
            throw conflict('Während eines Laufs oder Löschauftrags ist das nicht möglich.');
        }
    }

    private async assertLiveAllowed(): Promise<void> {
        const { source, target } = await this.orgs();
        if (!source.connected || !target.connected) {
            throw conflict('Quelle und Ziel müssen verbunden sein.');
        }
        const pins = this.requireOrgs();
        const pinned = [
            checkPinnedOrg(pins.source.orgId, source.orgId),
            checkPinnedOrg(pins.target.orgId, target.orgId)
        ];
        for (const p of pinned) if (!p.ok) throw conflict(p.reason);
        const safety = checkTargetAllowed({
            source: { alias: source.alias, orgId: source.orgId, isSandbox: source.isSandbox },
            target: { alias: target.alias, orgId: target.orgId, isSandbox: target.isSandbox },
            protectedOrgIds: this.config.protectedOrgIds,
            productionTargetOrgId: this.config.productionTargetOrgId
        });
        if (!safety.ok) throw conflict(`Live-Lauf blockiert: ${safety.reason}`);
    }
}
