import { formatDuration, stripMarkdown } from '../format';
import { arr, isObj, nested, own, positiveInt, text, validHttpUrl, type Obj } from '../guards';
import type { Draft } from '../draft';
import type { Level } from '../levels';
import type { Card, Field, StepState } from '../card';

const RUN_FAILED = new Set(['failure', 'timed_out', 'startup_failure']);
const RUN_CAUTION = new Set(['cancelled', 'action_required']);

function branchOf(ref: string | null): string | null {
  if (ref === null) return null;
  return ref.startsWith('refs/heads/') ? ref.slice('refs/heads/'.length) : ref;
}

function firstLine(message: string | null): string | null {
  if (message === null) return null;
  const line = message.split('\n')[0]?.trim() ?? '';
  return line === '' ? null : line.slice(0, 200);
}

function shortSha(raw: string | null): string | null {
  return raw !== null && /^[0-9a-f]{7,40}$/i.test(raw) ? raw.slice(0, 7).toLowerCase() : null;
}

function secondsBetween(start: string | null, end: string | null): number | null {
  if (start === null || end === null) return null;
  const from = Date.parse(start);
  const to = Date.parse(end);
  if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) return null;
  return (to - from) / 1000;
}

/** GitHub webhooks: workflow_run, workflow_job (progress), push, pull_request, issues, release. */
export function recogniseGitHub(obj: Obj): Draft | null {
  const repository = nested(obj, 'repository');
  const repo = repository === null ? null : text(own(repository, 'full_name'), 120);
  if (repo === null) return null;

  const run = nested(obj, 'workflow_run');
  if (run !== null) return workflowRun(obj, run, repo);
  const job = nested(obj, 'workflow_job');
  if (job !== null) return workflowJob(job, repo);
  const pr = nested(obj, 'pull_request');
  if (pr !== null) return pullRequest(obj, pr, repo);
  const issue = nested(obj, 'issue');
  if (issue !== null) return issueEvent(obj, issue, repo);
  const release = nested(obj, 'release');
  if (release !== null) return releaseEvent(release, repo);
  if (nested(obj, 'head_commit') !== null || arr(obj, 'commits', 1).length > 0) return push(obj, repo);
  return { title: repo, subtitle: 'GitHub', body: text(own(obj, 'action'), 40), level: 'green', card: null };
}

function workflowRun(obj: Obj, run: Obj, repo: string): Draft {
  const conclusion = text(own(run, 'conclusion'), 30);
  const status = text(own(run, 'status'), 30);
  const name = text(own(run, 'name'), 80) ?? 'Workflow';
  const branch = text(own(run, 'head_branch'), 80);
  const running = conclusion === null && status !== null && status !== 'completed';
  const outcome =
    conclusion === 'success' ? 'passed'
    : conclusion === 'failure' ? 'failed'
    : conclusion === 'timed_out' ? 'timed out'
    : conclusion === 'cancelled' ? 'was cancelled'
    : conclusion === 'startup_failure' ? 'failed to start'
    : conclusion === 'action_required' ? 'needs action'
    : running ? (status === 'queued' ? 'is queued' : 'is running')
    : 'finished';
  const level: Level =
    conclusion !== null && RUN_FAILED.has(conclusion) ? 'red'
    : conclusion !== null && RUN_CAUTION.has(conclusion) ? 'yellow'
    : running ? 'yellow'
    : 'green';
  const word = level === 'red' ? 'Failed' : level === 'yellow' ? (running ? 'Running' : 'Cancelled') : 'Passed';
  const headCommit = nested(run, 'head_commit');
  const took = formatDuration(secondsBetween(text(own(run, 'run_started_at'), 40), text(own(run, 'updated_at'), 40)) ?? -1);
  const sha = shortSha(text(own(run, 'head_sha'), 40));
  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (branch !== null) fields.push({ k: 'BRANCH', v: branch });
  if (sha !== null) fields.push({ k: 'COMMIT', v: sha });
  if (took !== null) fields.push({ k: 'TOOK', v: took });
  const card: Card = {
    template: 'status',
    source: 'GitHub',
    badge: word.toUpperCase(),
    value: word.toUpperCase(),
    open: 'Open run',
    fields,
  };
  const runId = positiveInt(own(run, 'id'));
  return {
    title: `${name} ${outcome}${branch === null ? '' : ` on ${branch}`}`,
    subtitle: `GitHub · ${word}`,
    body: firstLine(headCommit === null ? null : text(own(headCommit, 'message'), 500)) ?? (took !== null ? `Took ${took}` : null),
    level,
    url: validHttpUrl(own(run, 'html_url')),
    card,
    incidentKey: runId === null ? null : `gh:run:${runId}`,
  };
}

function workflowJob(job: Obj, repo: string): Draft {
  const name = text(own(job, 'name'), 80) ?? 'Job';
  const branch = text(own(job, 'head_branch'), 80);
  const status = text(own(job, 'status'), 30);
  const conclusion = text(own(job, 'conclusion'), 30);
  const steps = arr(job, 'steps', 100).filter(isObj);
  const total = Math.min(steps.length, 50);
  const failedAt = steps.findIndex((step) => text(own(step, 'conclusion'), 30) === 'failure');
  const runningAt = steps.findIndex((step) => text(own(step, 'status'), 30) === 'in_progress');
  const stepName = (index: number): string | null => text(own(steps[index] ?? {}, 'name'), 60);

  let state: StepState | null = null;
  let current = 0;
  let level: Level = 'green';
  let title: string;
  let body: string | null = null;
  let word: string;
  if (conclusion === 'failure' || failedAt !== -1) {
    state = 'failed';
    current = failedAt === -1 ? total : failedAt + 1;
    level = 'red';
    word = 'Failed';
    title = `${name} failed${branch === null ? '' : ` on ${branch}`}`;
  } else if (conclusion === 'cancelled') {
    level = 'yellow';
    word = 'Cancelled';
    title = `${name} was cancelled`;
  } else if (status === 'in_progress' || runningAt !== -1) {
    state = 'running';
    current = runningAt === -1 ? 1 : runningAt + 1;
    level = 'yellow';
    word = 'Running';
    title = `${name} is running${branch === null ? '' : ` on ${branch}`}`;
  } else if (status === 'queued' || status === 'waiting') {
    level = 'yellow';
    word = 'Queued';
    title = `${name} is queued`;
  } else {
    state = 'done';
    current = total;
    word = 'Passed';
    title = `${name} passed${branch === null ? '' : ` on ${branch}`}`;
  }
  const shownCurrent = Math.min(Math.max(current, 1), Math.max(total, 1));
  const currentLabel = state === 'done' || total === 0 ? null : stepName(shownCurrent - 1);
  if (state !== null && total > 0) {
    body =
      state === 'done'
        ? `All ${total} steps passed`
        : `Step ${shownCurrent} of ${total}${currentLabel === null ? '' : `: ${currentLabel}`}`;
  }

  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (branch !== null) fields.push({ k: 'BRANCH', v: branch });
  const card: Card =
    state !== null && total > 0
      ? {
          template: 'progress',
          source: 'GitHub',
          badge: word.toUpperCase(),
          steps: {
            total,
            current: shownCurrent,
            state,
            ...(currentLabel !== null && state !== 'done' ? { label: currentLabel } : {}),
          },
          open: 'Open job',
          fields,
        }
      : { template: 'status', source: 'GitHub', badge: word.toUpperCase(), value: word.toUpperCase(), open: 'Open job', fields };
  const jobId = positiveInt(own(job, 'id'));
  return {
    title,
    subtitle: `GitHub · ${word}`,
    body,
    level,
    url: validHttpUrl(own(job, 'html_url')),
    card,
    incidentKey: jobId === null ? null : `gh:job:${jobId}`,
  };
}

function push(obj: Obj, repo: string): Draft {
  const branch = branchOf(text(own(obj, 'ref'), 200));
  const pusher = nested(obj, 'pusher');
  const who = pusher === null ? null : text(own(pusher, 'name'), 60);
  const head = nested(obj, 'head_commit');
  const commits = arr(obj, 'commits', 50).length;
  const count = commits > 0 ? commits : head === null ? 0 : 1;
  const deleted = own(obj, 'deleted') === true;
  const subject = firstLine(head === null ? null : text(own(head, 'message'), 500));
  const sha = shortSha(head === null ? null : text(own(head, 'id'), 40));
  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (branch !== null) fields.push({ k: 'BRANCH', v: branch });
  if (sha !== null) fields.push({ k: 'COMMIT', v: sha });
  const target = branch === null ? '' : ` to ${branch}`;
  const title = deleted
    ? `${who ?? 'Someone'} deleted ${branch ?? 'a branch'}`
    : `${who ?? 'Someone'} pushed ${count === 1 ? '1 commit' : `${count} commits`}${target}`;
  return {
    title,
    subtitle: 'GitHub · Pushed',
    body: subject,
    level: 'green',
    url: validHttpUrl(head === null ? null : own(head, 'url')) ?? validHttpUrl(own(obj, 'compare')),
    card: {
      template: subject !== null ? 'message' : 'data',
      source: 'GitHub',
      badge: 'PUSHED',
      ...(subject !== null ? { text: text(head === null ? null : own(head, 'message'), 300) ?? subject } : {}),
      fields,
    },
  };
}

function pullRequest(obj: Obj, pr: Obj, repo: string): Draft {
  const action = text(own(obj, 'action'), 30) ?? 'updated';
  const number = positiveInt(own(pr, 'number'));
  const merged = own(pr, 'merged') === true;
  const verb =
    action === 'closed' ? (merged ? 'merged' : 'closed')
    : action === 'opened' ? 'opened'
    : action === 'reopened' ? 'reopened'
    : action === 'ready_for_review' ? 'ready for review'
    : action === 'review_requested' ? 'review requested'
    : 'updated';
  const title = text(own(pr, 'title'), 200);
  const user = nested(pr, 'user');
  const head = nested(pr, 'head');
  const base = nested(pr, 'base');
  const headRef = head === null ? null : text(own(head, 'ref'), 80);
  const baseRef = base === null ? null : text(own(base, 'ref'), 80);
  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (headRef !== null && baseRef !== null) fields.push({ k: 'BRANCH', v: `${headRef} → ${baseRef}` });
  const author = user === null ? null : text(own(user, 'login'), 60);
  if (author !== null) fields.push({ k: 'AUTHOR', v: author });
  return {
    title: `PR${number === null ? '' : ` #${number}`} ${verb}`,
    subtitle: `GitHub · ${verb.charAt(0).toUpperCase()}${verb.slice(1)}`,
    body: title,
    level: verb === 'closed' ? 'yellow' : 'green',
    url: validHttpUrl(own(pr, 'html_url')),
    card: { template: 'message', source: 'GitHub', badge: verb.toUpperCase().slice(0, 14), fields },
  };
}

function issueEvent(obj: Obj, issue: Obj, repo: string): Draft {
  const action = text(own(obj, 'action'), 30) ?? 'updated';
  const number = positiveInt(own(issue, 'number'));
  const commented = nested(obj, 'comment') !== null;
  const verb = commented ? 'commented on' : action === 'opened' ? 'opened' : action === 'closed' ? 'closed' : action === 'reopened' ? 'reopened' : 'updated';
  const title = text(own(issue, 'title'), 200);
  const user = nested(issue, 'user');
  const author = user === null ? null : text(own(user, 'login'), 60);
  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (author !== null) fields.push({ k: 'AUTHOR', v: author });
  const level: Level = action === 'closed' ? 'green' : commented ? 'green' : 'yellow';
  return {
    title: `Issue${number === null ? '' : ` #${number}`} ${verb}`,
    subtitle: `GitHub · ${commented ? 'Comment' : verb.charAt(0).toUpperCase() + verb.slice(1)}`,
    body: title,
    level,
    url: validHttpUrl(own(issue, 'html_url')),
    card: { template: 'message', source: 'GitHub', badge: verb.toUpperCase().slice(0, 14), fields },
  };
}

function releaseEvent(release: Obj, repo: string): Draft {
  const tag = text(own(release, 'tag_name'), 80);
  const name = text(own(release, 'name'), 120);
  const prerelease = own(release, 'prerelease') === true;
  const notes = text(own(release, 'body'), 1000);
  const fields: Field[] = [{ k: 'REPO', v: repo }];
  if (tag !== null) fields.push({ k: 'TAG', v: tag });
  return {
    title: tag !== null ? `Released ${tag}` : `New release in ${repo}`,
    subtitle: `GitHub · ${prerelease ? 'Pre-release' : 'Released'}`,
    body: name !== null && name !== tag ? name : null,
    level: 'green',
    url: validHttpUrl(own(release, 'html_url')),
    card: {
      template: notes !== null ? 'text' : 'data',
      source: 'GitHub',
      badge: prerelease ? 'PRE-RELEASE' : 'RELEASE',
      ...(notes !== null ? { text: stripMarkdown(notes).slice(0, 300) } : {}),
      fields,
    },
  };
}
