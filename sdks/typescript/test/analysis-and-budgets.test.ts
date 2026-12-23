import { expect, test } from 'vitest';
import { readFileSync } from 'node:fs';
import { Client, PlatformClient, MalformedResponse } from '../src/index.js';
import type { WorkAnalysis, PlatformUsageAnalysis } from '../src/index.js';

function fixture<T>(family: string, key: string): T {
  return (JSON.parse(readFileSync(new URL(`../../../contracts/nexus/v1/${family}.json`, import.meta.url), 'utf8')) as Record<string, T>)[key]!;
}
function clients(body: unknown, status = 200) {
  const requests: { url: URL; init: RequestInit | undefined }[] = [];
  const config = { baseURL: 'http://nexus.example', credential: 'credential', fetch: async (input: string | URL | Request, init?: RequestInit) => {
    requests.push({ url: new URL(String(input)), init });
    return Response.json(body, { status });
  } };
  return { member: new Client(config), platform: new PlatformClient(config), requests };
}

test('member analysis projects exact costs, independent missing samples and execution coverage', async () => {
  const body = fixture<{ analysis: WorkAnalysis }>('analyses', 'valid_member_fixture');
  const { member, requests } = clients(body);
  const query = { from: '2026-10-15T00:00:00.123456Z', to: '2026-10-16T00:00:00.654321Z', workspace_public_id: 'workspace', agent_public_id: 'agent', provider_id: 'dev', catalog_model_ref: 'dev/text', workload: 'text_generation', status: 'discarded' as const, group_by: 'provider_id' as const, rank_by: 'cost_amount' as const, limit: 3 };
  const analysis = await member.work.analysis(query);
  expect(analysis).toEqual(body.analysis);
  expect(analysis.model_usage.totals.cost_amount).toBe('0.040500000000000001');
  expect(analysis.model_usage.totals.cost_complete).toBe(false);
  expect(analysis.model_usage.totals.amount_sample_count).toBe(2);
  expect(analysis.model_usage.latency.duration_ms.p50).toBe(0);
  expect(analysis.model_usage.latency.time_to_first_token_ms.p50).toBeNull();
  expect(analysis.execution.tools.error_result_count).toBe(1);
  expect(requests[0]?.url.pathname).toBe('/agent_api/v1/work_analysis');
  for (const [key, value] of Object.entries(query)) expect(requests[0]?.url.searchParams.get(key)).toBe(String(value));
});

test('administrator analysis preserves its infrastructure-only response', async () => {
  const body = fixture<{ analysis: PlatformUsageAnalysis }>('analyses', 'valid_admin_fixture');
  const { platform, requests } = clients(body);
  expect(await platform.modelUsage.analysis()).toEqual(body.analysis);
  expect(requests[0]?.url.pathname).toBe('/api/v1/admin/model_usage/analysis');
  expect(requests[0]?.url.search).toBe('');
});

test('analysis group, rank and status maps carry unknown server values', async () => {
  const group = fixture<{ analysis: WorkAnalysis }>('analyses', 'unknown_group_fixture');
  expect((await clients(group).member.work.analysis()).model_usage.breakdown.group_by).toBe(group.analysis.model_usage.breakdown.group_by);
  const rank = fixture<{ analysis: PlatformUsageAnalysis }>('analyses', 'unknown_rank_fixture');
  expect((await clients(rank).platform.modelUsage.analysis()).model_usage.breakdown.rank_by).toBe(rank.analysis.model_usage.breakdown.rank_by);
  const status = fixture<{ analysis: WorkAnalysis }>('analyses', 'unknown_status_fixture');
  const analysis = await clients(status).member.work.analysis();
  expect(analysis.model_usage.status_counts).toEqual(status.analysis.model_usage.status_counts);
  expect(analysis.execution.status_counts).toEqual(status.analysis.execution.status_counts);
  expect(analysis.execution.tools.status_counts).toEqual(status.analysis.execution.tools.status_counts);
  expect(analysis.execution.tools.groups[0]?.status_counts).toEqual(status.analysis.execution.tools.groups[0]?.status_counts);
});

test('analysis validates required cost evidence, nullable percentiles and integer maps', async () => {
  for (const change of [
    (body: Record<string, any>) => { delete body.analysis.model_usage.totals.amount_sample_count; },
    (body: Record<string, any>) => { delete body.analysis.model_usage.latency.duration_ms.p95; },
    (body: Record<string, any>) => { body.analysis.execution.status_counts.future = '3'; },
    (body: Record<string, any>) => { body.analysis.execution.tools.groups[0].status_counts.future = 0.5; },
    (body: Record<string, any>) => { body.analysis.model_usage.totals.cost_amount = 0.0405; },
  ]) {
    const body = fixture<Record<string, any>>('analyses', 'valid_member_fixture');
    change(body);
    await expect(clients(body).member.work.analysis()).rejects.toBeInstanceOf(MalformedResponse);
  }
});
