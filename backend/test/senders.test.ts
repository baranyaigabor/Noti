import { describe, expect, it } from 'vitest';
import { parseWebhook, type ParseInput, type ParsedEvent } from '../src/services/parser';

const NO_QUERY = new URLSearchParams();

function post(value: unknown, channelName = 'Home server'): ParsedEvent {
  const input: ParseInput = {
    method: 'POST',
    contentType: 'application/json',
    bodyText: JSON.stringify(value),
    query: NO_QUERY,
    channelName,
  };
  return parseWebhook(input);
}

describe('NodeStats', () => {
  it('new shape, triggered high: metric card with bar, limit and the node name', () => {
    const event = post({
      source: 'NodeStats',
      eventId: 48213,
      nodeId: '7f0c2a4e-1111-4222-8333-444455556666',
      at: '2026-12-28T17:20:00.000Z',
      node: { id: '7f0c2a4e-1111-4222-8333-444455556666', name: 'home-server', platform: 'linux' },
      metric: { key: 'cpu.usage', label: 'CPU', unit: '%' },
      rule: { id: 'b1a7c1de-9921-40aa-91e4-2c18f09ab401', kind: 'high', metricKey: 'cpu.usage', threshold: 90, durationSeconds: 300 },
      transition: 'triggered',
      value: 96.4,
      startedAt: '2026-12-28T17:15:00.000Z',
      url: 'https://nodestats.example/nodes/7f0c',
    });
    expect(event).toMatchObject({
      title: 'CPU 96% on home-server',
      subtitle: 'NodeStats · Critical',
      body: 'Above 90% for 5 min',
      level: 'red',
      url: 'https://nodestats.example/nodes/7f0c',
      incidentKey: 'b1a7c1de-9921-40aa-91e4-2c18f09ab401',
    });
    expect(event.card).toMatchObject({
      template: 'metric',
      source: 'NodeStats',
      badge: 'CRITICAL',
      label: 'CPU',
      value: '96.4%',
      bar: { value: 96.4, min: 0, max: 100, limit: 90, unit: '%' },
    });
    expect(event.card?.fields).toEqual([
      { k: 'NODE', v: 'home-server' },
      { k: 'LIMIT', v: '90%' },
      { k: 'FOR', v: '5 min' },
      { k: 'SINCE', v: '17:15 UTC', at: 1798478100 },
    ]);
  });

  it('old shape, recovered without a node name: no id, no node in the title', () => {
    const event = post({
      eventId: 48219,
      nodeId: '7f0c2a4e-1111-4222-8333-444455556666',
      at: '2026-12-28T17:27:00.000Z',
      rule: { id: 'b1a7c1de-9921-40aa-91e4-2c18f09ab401', kind: 'high', metricKey: 'cpu.usage', threshold: 90, durationSeconds: 300 },
      transition: 'recovered',
      value: 41.2,
    });
    expect(event).toMatchObject({
      title: 'CPU back to normal',
      subtitle: 'NodeStats · Resolved',
      body: '41.2% now',
      level: 'green',
    });
    expect(JSON.stringify(event)).not.toContain('7f0c2a4e');
    expect(event.card).toMatchObject({ template: 'metric', badge: 'RESOLVED', value: '41.2%' });
  });

  it('offline: "<node> is offline" in red, with the length of the outage', () => {
    const event = post({
      source: 'NodeStats',
      node: { id: 'n1', name: 'nas' },
      rule: { id: 'r-offline', kind: 'offline', metricKey: 'heartbeat', durationSeconds: 120 },
      transition: 'triggered',
      durationSeconds: 150,
    });
    expect(event).toMatchObject({
      title: 'nas is offline',
      subtitle: 'NodeStats · Offline',
      body: 'Offline for 2 min 30 s',
      level: 'red',
      incidentKey: 'r-offline',
    });
    expect(event.card).toMatchObject({ template: 'status', value: 'OFFLINE', badge: 'CRITICAL' });
  });

  it('a node that comes back is green, not offline', () => {
    const event = post({
      source: 'NodeStats',
      node: { id: 'n1', name: 'nas' },
      rule: { id: 'r-offline', kind: 'offline', metricKey: null, durationSeconds: 120 },
      transition: 'recovered',
      durationSeconds: 150,
    });
    expect(event).toMatchObject({
      title: 'nas is back online',
      subtitle: 'NodeStats · Resolved',
      body: 'Was offline for 2 min 30 s',
      level: 'green',
      incidentKey: 'r-offline',
    });
    expect(event.card).toMatchObject({ template: 'status', value: 'ONLINE', badge: 'RESOLVED' });
  });

  it('uses the short metric name and readable units', () => {
    const base = { source: 'NodeStats', node: { id: 'n1', name: 'nas' }, transition: 'triggered' };
    const cpu = post({ ...base, rule: { id: 'r1', kind: 'high', metricKey: 'cpu.usage', threshold: 80 }, metric: { key: 'cpu.usage', label: 'CPU usage', unit: '%' }, value: 85 });
    expect(cpu.title).toBe('CPU 85% on nas');
    const disk = post({ ...base, rule: { id: 'r2', kind: 'low', metricKey: 'disk.free', threshold: 10737418240 }, metric: { key: 'disk.free', label: 'Disk free', unit: 'B' }, value: 5368709120 });
    expect(disk).toMatchObject({ title: 'Disk free 5.0 GB on nas', body: 'Below 10.0 GB' });
  });
});

describe('WideAwake', () => {
  it('low battery: metric card with the battery bar and the action', () => {
    const event = post({
      source: 'WideAwake',
      event: 'lowBattery',
      title: 'WideAwake — Low Battery',
      message: 'Battery: 18% (threshold: 20%)',
      severity: 'critical',
      host: 'MacBook',
      timestamp: '2026-12-28T17:45:00Z',
      isTest: false,
      details: [
        { label: 'Battery', value: '18%', note: '(threshold: 20%)' },
        { label: 'Action', value: 'Mac put to sleep' },
      ],
    });
    expect(event).toMatchObject({
      title: 'MacBook battery at 18%',
      subtitle: 'WideAwake · Critical',
      body: 'Mac put to sleep',
      level: 'red',
    });
    expect(event.card).toMatchObject({
      template: 'metric',
      label: 'BATTERY',
      value: '18%',
      bar: { value: 18, min: 0, max: 100, limit: 20, unit: '%' },
    });
    expect(event.card?.fields).toEqual([
      { k: 'HOST', v: 'MacBook' },
      { k: 'ACTION', v: 'Mac put to sleep' },
      { k: 'LIMIT', v: '20%' },
    ]);
  });

  it('left trusted Wi-Fi: warning is yellow, the session stop is the body', () => {
    const event = post({
      source: 'WideAwake',
      event: 'ssidLost',
      title: 'WideAwake — Left Trusted Wi-Fi',
      message: 'Wi-Fi: Left trusted network',
      severity: 'warning',
      host: 'MacBook',
      timestamp: '2026-12-28T17:50:00Z',
      isTest: false,
      details: [{ label: 'Wi-Fi', value: 'Left trusted network' }],
    });
    expect(event).toMatchObject({ title: 'MacBook left trusted Wi-Fi', subtitle: 'WideAwake · Warning', body: 'Session stopped', level: 'yellow' });
    expect(event.card).toMatchObject({ template: 'status', value: 'OFF NETWORK' });
  });

  it('test notification: green text card', () => {
    const event = post({
      source: 'WideAwake',
      event: 'test',
      title: 'WideAwake — Test Notification',
      message: 'This channel is configured correctly',
      severity: 'info',
      host: 'MacBook',
      timestamp: '2026-12-28T18:00:00Z',
      isTest: true,
      details: [{ label: 'Message', value: 'This channel is configured correctly' }],
    });
    expect(event).toMatchObject({ title: 'Test from MacBook', subtitle: 'WideAwake · Test', body: 'This channel is configured correctly', level: 'green' });
    expect(event.card?.template).toBe('text');
  });
});

describe('Seerr', () => {
  it('reads the default template, where every value is a string', () => {
    const real = {
      notification_type: 'MEDIA_AVAILABLE', event: 'Series Request Now Available', subject: 'Severance (2022)', message: 'Mark leads a team.',
      image: 'https://image.tmdb.org/t/p/w600_and_h900_bestv2/x.jpg',
      media: { media_type: 'tv', imdbId: '', tmdbId: '95396', tvdbId: '371980', status: 'AVAILABLE', status4k: 'UNKNOWN' },
      request: { request_id: '12', requestedBy_username: 'anna', requestedBy_email: 'a@example.com' },
      issue: null, comment: null, extra: [{ name: 'Requested Seasons', value: '1, 2' }],
    };
    const event = post(real);
    expect(event).toMatchObject({ title: 'Severance is ready to watch', body: 'TV show · 2022', openPath: '/tv/95396', incidentKey: 'seerr:request:12' });
    expect(event.card).toMatchObject({ title: 'Severance', detail: 'TV show · 2022' });
    expect(event.card?.fields).toEqual([{ k: 'REQUESTED BY', v: 'anna' }, { k: 'SEASONS', v: '1, 2' }]);
    expect(JSON.stringify(event)).not.toContain('a@example.com');
  });

  const media = { media_type: 'movie', tmdbId: 693134, status: 'PENDING' };

  it('pending request: yellow, opens the requests list, poster and requester', () => {
    const event = post({
      notification_type: 'MEDIA_PENDING',
      event: 'Movie Request Pending Approval',
      subject: 'Dune: Part Two',
      message: 'Follow the mythic journey of Paul Atreides.',
      image: 'https://image.tmdb.org/t/p/w600_and_h900_bestv2/dune.jpg',
      media,
      request: { request_id: 12, requestedBy_username: 'Anna' },
      issue: null,
      comment: null,
      extra: [],
    });
    expect(event).toMatchObject({
      title: 'Anna requested Dune: Part Two',
      subtitle: 'Seerr · Waiting for approval',
      body: 'Movie',
      level: 'yellow',
      openPath: '/requests',
      incidentKey: 'seerr:request:12',
    });
    expect(event.card).toMatchObject({
      template: 'media',
      title: 'Dune: Part Two',
      detail: 'Movie',
      image: 'https://image.tmdb.org/t/p/w600_and_h900_bestv2/dune.jpg',
      badge: 'PENDING',
      open: 'Open in Seerr',
    });
    expect(event.card?.fields).toEqual([{ k: 'REQUESTED BY', v: 'Anna' }]);
  });

  it('available: green, opens the title page on the sender', () => {
    const event = post({
      notification_type: 'MEDIA_AVAILABLE',
      subject: 'Dune: Part Two',
      message: '',
      image: 'https://image.tmdb.org/t/p/w600_and_h900_bestv2/dune.jpg',
      media: { media_type: 'movie', tmdbId: 693134, status: 'AVAILABLE' },
      request: null,
      issue: null,
      comment: null,
      extra: [],
    });
    expect(event).toMatchObject({
      title: 'Dune: Part Two is ready to watch',
      subtitle: 'Seerr · Available',
      level: 'green',
      openPath: '/movie/693134',
    });
  });

  it('issue created: yellow, body is the issue kind, opens the issue', () => {
    const event = post({
      notification_type: 'ISSUE_CREATED',
      subject: 'Dune: Part Two',
      message: null,
      image: null,
      media: { media_type: 'tv', tmdbId: 1234, status: 'AVAILABLE' },
      request: null,
      issue: { issue_id: 4, issue_type: 'video', issue_status: 'open', reportedBy_username: 'Anna' },
      comment: null,
      extra: [],
    });
    expect(event).toMatchObject({
      title: 'Anna reported a problem with Dune: Part Two',
      body: 'Video issue',
      level: 'yellow',
      openPath: '/issues/4',
      incidentKey: 'seerr:issue:4',
    });
    expect(event.card?.image).toBeUndefined();
  });

  it('an empty string is missing: no empty field, no empty title part', () => {
    const event = post({
      notification_type: 'MEDIA_DECLINED',
      subject: '',
      message: '',
      image: '',
      media: null,
      request: { request_id: 3, requestedBy_username: '' },
      issue: null,
      comment: null,
      extra: [],
    });
    expect(event.title).toBe('Media request declined');
    expect(event.level).toBe('red');
    expect(event.card?.fields).toBeUndefined();
  });
});

describe('Uptime Kuma', () => {
  it('down: "<name> is down", red, the response and the monitor link', () => {
    const event = post({
      heartbeat: { status: 0, msg: 'HTTP 503', time: '2026-12-28 17:20:00', ping: null },
      monitor: { id: 3, name: 'api.example.com', url: 'https://api.example.com' },
      msg: 'HTTP 503',
      important: true,
    });
    expect(event).toMatchObject({
      title: 'api.example.com is down',
      subtitle: 'Uptime · Critical',
      body: 'HTTP 503',
      level: 'red',
      url: 'https://api.example.com',
      incidentKey: 'kuma:3',
    });
    expect(event.card).toMatchObject({ template: 'status', value: 'DOWN', badge: 'CRITICAL', open: 'Open site' });
    expect(event.card?.fields).toEqual([
      { k: 'RESPONSE', v: 'HTTP 503' },
      { k: 'CHECKED', v: '2026-12-28 17:20 UTC' },
    ]);
  });
});

describe('GitHub', () => {
  it('workflow_job: a progress card with the failing step, red', () => {
    const event = post({
      action: 'completed',
      repository: { full_name: 'me/my-app' },
      workflow_job: {
        id: 55,
        name: 'build',
        status: 'completed',
        conclusion: 'failure',
        head_branch: 'main',
        head_sha: 'a1b2c3d4e5f6',
        steps: [
          { number: 1, name: 'Checkout', status: 'completed', conclusion: 'success' },
          { number: 2, name: 'Install', status: 'completed', conclusion: 'success' },
          { number: 3, name: 'Build', status: 'completed', conclusion: 'success' },
          { number: 4, name: 'Test', status: 'completed', conclusion: 'failure' },
          { number: 5, name: 'Upload', status: 'completed', conclusion: 'skipped' },
        ],
      },
    });
    expect(event).toMatchObject({
      title: 'build failed on main',
      subtitle: 'GitHub · Failed',
      body: 'Step 4 of 5: Test',
      level: 'red',
      incidentKey: 'gh:job:55',
    });
    expect(event.card).toMatchObject({
      template: 'progress',
      badge: 'FAILED',
      steps: { total: 5, current: 4, state: 'failed', label: 'Test' },
    });
  });

  it('push: the commit subject is the body, the link is the commit', () => {
    const event = post({
      ref: 'refs/heads/main',
      repository: { full_name: 'me/my-app' },
      pusher: { name: 'anna' },
      commits: [{ id: 'a'.repeat(40) }, { id: 'b'.repeat(40) }],
      head_commit: {
        id: 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678',
        message: 'fix: retry flaky test\n\nlong body',
        url: 'https://github.com/me/my-app/commit/a1b2',
      },
    });
    expect(event).toMatchObject({
      title: 'anna pushed 2 commits to main',
      subtitle: 'GitHub · Pushed',
      body: 'fix: retry flaky test',
      level: 'green',
      url: 'https://github.com/me/my-app/commit/a1b2',
    });
  });
});

describe('Stripe', () => {
  it('payment succeeded: amount in minor units, euro symbol, paid in green', () => {
    const event = post({
      id: 'evt_1',
      object: 'event',
      type: 'payment_intent.succeeded',
      data: {
        object: {
          object: 'payment_intent',
          amount_received: 4900,
          currency: 'eur',
          description: 'Pro plan, monthly',
          customer_details: { name: 'Anna K.', email: 'anna@example.com' },
          payment_method_details: { card: { brand: 'visa', last4: '4242' } },
        },
      },
    });
    expect(event).toMatchObject({
      title: '€49.00 payment received',
      subtitle: 'Stripe · Paid',
      body: 'Pro plan, monthly',
      level: 'green',
    });
    expect(event.card).toMatchObject({ template: 'amount', value: '€49.00', label: 'PAYMENT' });
    expect(event.card?.fields).toEqual([
      { k: 'CUSTOMER', v: 'Anna K.' },
      { k: 'METHOD', v: 'Visa 4242' },
    ]);
  });

  it('failed payment in a zero-decimal currency: yen without decimals, red, the decline reason', () => {
    const event = post({
      type: 'payment_intent.payment_failed',
      data: {
        object: {
          amount: 4900,
          currency: 'jpy',
          description: 'Pro plan',
          last_payment_error: { message: 'Your card was declined.' },
        },
      },
    });
    expect(event).toMatchObject({
      title: 'Payment of ¥4,900 failed',
      subtitle: 'Stripe · Failed',
      body: 'Your card was declined.',
      level: 'red',
    });
  });
});

describe('Sentry', () => {
  it('issue alert: error title from the culprit, counts, red', () => {
    const event = post({
      action: 'created',
      installation: { uuid: 'inst-1' },
      data: {
        issue: {
          id: '1',
          title: 'TypeError: items is undefined',
          culprit: 'checkout.ts',
          level: 'error',
          count: '14',
          userCount: 3,
          metadata: { type: 'TypeError', value: 'items is undefined' },
          permalink: 'https://sentry.io/organizations/x/issues/1/',
          project: { slug: 'shop' },
        },
      },
    });
    expect(event).toMatchObject({
      title: 'TypeError in checkout.ts',
      subtitle: 'Sentry · Error',
      body: '14 times, 3 users',
      level: 'red',
      url: 'https://sentry.io/organizations/x/issues/1/',
    });
    expect(event.card).toMatchObject({ template: 'error', badge: 'ERROR', text: 'items is undefined' });
    expect(event.card?.fields).toEqual([
      { k: 'SEEN', v: '14 times' },
      { k: 'USERS', v: '3' },
      { k: 'PROJECT', v: 'shop' },
    ]);
  });
});

describe('Alertmanager', () => {
  it('firing alert: "<alert> on <instance>", critical is red, the fingerprint is the incident', () => {
    const event = post({
      receiver: 'noti',
      status: 'firing',
      externalURL: 'https://am.example',
      alerts: [
        {
          status: 'firing',
          labels: { alertname: 'HighCPU', instance: 'node1', severity: 'critical' },
          annotations: { summary: 'CPU above 90%' },
          fingerprint: 'abc123',
          generatorURL: 'https://prom.example/graph?g0',
        },
      ],
    });
    expect(event).toMatchObject({
      title: 'HighCPU on node1',
      subtitle: 'Alertmanager · Critical',
      body: 'CPU above 90%',
      level: 'red',
      url: 'https://prom.example/graph?g0',
      incidentKey: 'alert:abc123',
    });
  });

  it('a grouped payload carries no single incident key', () => {
    const event = post({
      status: 'firing',
      alerts: [
        { status: 'firing', labels: { alertname: 'A' }, fingerprint: 'f1' },
        { status: 'firing', labels: { alertname: 'B' }, fingerprint: 'f2' },
      ],
    });
    expect(event.title).toBe('A (+1 more)');
    expect(event.incidentKey).toBeNull();
  });
});

describe('Home Assistant', () => {
  it('image notification: the snapshot is an https image card', () => {
    const event = post({
      title: 'Motion at front door',
      message: 'Person detected',
      data: { image: 'https://ha.example/snap.jpg', url: 'https://ha.example/lovelace/cam' },
    });
    expect(event).toMatchObject({
      title: 'Motion at front door',
      subtitle: 'Home Assistant · Info',
      body: 'Person detected',
      level: 'green',
      url: 'https://ha.example/lovelace/cam',
    });
    expect(event.card).toMatchObject({ template: 'image', image: 'https://ha.example/snap.jpg' });
  });

  it('an http image is dropped', () => {
    const event = post({ title: 'Door', message: 'open', data: { image: 'http://ha.example/snap.jpg' } });
    expect(event.card?.image).toBeUndefined();
  });
});

describe('Discord webhook body', () => {
  it('embed: markdown stripped, colour red, the embed link', () => {
    const event = post({
      username: 'Build bot',
      embeds: [
        {
          title: 'Build failed on main',
          description: '**Step 4** failed: `npm test`',
          url: 'https://ci.example/run/9',
          color: 0xed4245,
          author: { name: 'CI' },
          fields: [{ name: 'Branch', value: 'main', inline: true }],
        },
      ],
    });
    expect(event).toMatchObject({
      title: 'Build failed on main',
      subtitle: 'CI · Critical',
      body: 'Step 4 failed: npm test',
      level: 'red',
      url: 'https://ci.example/run/9',
    });
    expect(event.card?.fields).toEqual([{ k: 'BRANCH', v: 'main' }]);
  });

  it('colour by hue: orange is yellow, blue is green', () => {
    expect(post({ embeds: [{ title: 'a', color: 0xe67e22 }] }).level).toBe('yellow');
    expect(post({ embeds: [{ title: 'a', color: 0x5865f2 }] }).level).toBe('green');
    expect(post({ embeds: [{ title: 'a', color: 0x808080 }] }).level).toBe('green');
  });
});

describe('Slack incoming webhook', () => {
  it('attachment: mrkdwn link and emphasis stripped, warning colour is yellow', () => {
    const event = post({
      text: 'Deploy finished',
      attachments: [
        {
          color: 'warning',
          title: 'Deploy finished',
          text: '*prod* at <https://x.example|v2.4>',
          fields: [{ title: 'Env', value: 'prod', short: true }],
        },
      ],
    });
    expect(event).toMatchObject({
      title: 'Deploy finished',
      subtitle: 'Slack · Warning',
      body: 'prod at v2.4',
      level: 'yellow',
    });
  });
});

describe('own scripts with a card', () => {
  it('keeps the valid keys, clamps the bar, drops the http image and sanitises the path', () => {
    const event = post({
      title: 'Backup',
      subtitle: 'NAS · nightly',
      body: 'finished',
      level: 'green',
      url: 'https://nas.example/logs',
      open_path: '/jobs/12',
      card: {
        template: 'metric',
        badge: 'ok',
        label: 'SIZE',
        value: '12.4 GB',
        fields: [{ k: 'duration', v: '5 min 18 s' }],
        image: 'http://insecure.example/x.png',
        bar: { value: 300, min: 0, max: 100 },
      },
    });
    expect(event).toMatchObject({
      title: 'Backup',
      subtitle: 'NAS · nightly',
      body: 'finished',
      level: 'green',
      url: 'https://nas.example/logs',
      openPath: '/jobs/12',
    });
    expect(event.card).toMatchObject({ template: 'metric', badge: 'OK', label: 'SIZE', value: '12.4 GB' });
    expect(event.card?.bar).toEqual({ value: 100, min: 0, max: 100 });
    expect(event.card?.image).toBeUndefined();
    expect(event.card?.fields).toEqual([{ k: 'DURATION', v: '5 min 18 s' }]);
  });

  it('a bad open_path (no leading slash, protocol-relative, backslash) is dropped', () => {
    expect(post({ message: 'm', open_path: 'jobs/12' }).openPath).toBeNull();
    expect(post({ message: 'm', open_path: '//evil.example' }).openPath).toBeNull();
    expect(post({ message: 'm', open_path: '/a\\b' }).openPath).toBeNull();
  });
});

describe('generic JSON', () => {
  it('name and status make the title, the rest becomes fields, the secret keys are dropped', () => {
    const event = post({
      job: 'backup',
      status: 'ok',
      size_gb: 12.4,
      duration_s: 318,
      host: 'nas',
      id: '9f2c4b6e-1d2a-4c3b-9a8f-0123456789ab',
      api_key: 'sk-live-abc',
      token: 'x',
      session_id: 's1',
      created_at: '2026-12-28T17:20:00Z',
      payload_hash: 'a'.repeat(40),
    });
    expect(event).toMatchObject({
      title: 'backup ok',
      subtitle: 'Home server · OK',
      body: '12.4 GB · 5 min 18 s · nas',
      level: 'green',
    });
    expect(event.card).toMatchObject({ template: 'data', badge: 'OK' });
    expect(event.card?.fields).toEqual([
      { k: 'SIZE', v: '12.4 GB' },
      { k: 'DURATION', v: '5 min 18 s' },
      { k: 'HOST', v: 'nas' },
      { k: 'CREATED AT', v: '2026-12-28 17:20 UTC', at: 1798478400 },
    ]);
    expect(JSON.stringify(event)).not.toContain('9f2c4b6e');
    expect(JSON.stringify(event)).not.toContain('sk-live');
  });

  it('bare numbers in the text keep their label', () => {
    expect(post({ temperature: 21.5, humidity: 40 }).body).toBe('temperature 21.5 · humidity 40');
    expect(post({ status: 'error' })).toMatchObject({ body: 'error', level: 'red' });
  });

  it('a time with an explicit offset keeps the sender offset', () => {
    const event = post({ job: 'sync', status: 'ok', finished_at: '2026-12-28T18:20:00+01:00' });
    expect(event.card?.fields).toEqual([{ k: 'FINISHED AT', v: '2026-12-28 18:20 +01:00', at: 1798478400 }]);
  });

  it('unix seconds under a time key become UTC text', () => {
    const unix = 1_766_943_600;
    const iso = new Date(unix * 1000).toISOString();
    const event = post({ job: 'sync', status: 'ok', finished_at: unix });
    expect(event.card?.fields).toEqual([{ k: 'FINISHED AT', v: `${iso.slice(0, 10)} ${iso.slice(11, 16)} UTC`, at: unix }]);
  });

  it('a nested object is flattened one level', () => {
    const event = post({ job: 'sync', status: 'ok', host: { name: 'nas', load_pct: 42 } });
    expect(event.card?.fields).toEqual([
      { k: 'HOST NAME', v: 'nas' },
      { k: 'HOST LOAD', v: '42%' },
    ]);
  });
});
