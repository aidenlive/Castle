#!/usr/bin/env node
// castle-sim: a reference CRP v1 receiver and a conformance runner.
//   castle-sim receiver [--port 47630] [--name "Castle Simulator"] [--ssdp] [--pin 1234]
//   castle-sim conformance --host <ip> [--port 47630] [--pin 1234] [--media-hls <url> --media-hls2 <url>]
import { parseArgs } from 'node:util';
import { createInterface } from 'node:readline/promises';
import { Receiver, lanAddress } from '../src/receiver.mjs';
import { runConformance, DEFAULT_MEDIA } from '../src/conformance.mjs';

const [command, ...rest] = process.argv.slice(2);
const { values } = parseArgs({
  args: rest,
  options: {
    host: { type: 'string' }, port: { type: 'string' }, name: { type: 'string' }, pin: { type: 'string' },
    ssdp: { type: 'boolean' }, 'media-hls': { type: 'string' }, 'media-hls2': { type: 'string' },
  },
});

if (command === 'receiver') {
  const host = lanAddress();
  const r = new Receiver({
    name: values.name ?? 'Castle Simulator',
    fixedPin: values.pin,
    onPin: (pin, s) => console.log(`\n  ${s.senderName} wants to cast. PIN: ${pin}\n`),
  });
  const port = await r.listen(Number(values.port ?? 47630));
  if (values.ssdp) r.startSsdp(host);
  console.log(`Castle Simulator listening on http://${host}:${port}/crp/v1/info`);
  console.log(`Pair by QR: ${r.pairUrl(host)}`);
  r.onCode = () => console.log(`Pair by QR: ${r.pairUrl(host)}`);
  const stop = async () => { await r.close(); process.exit(0); };
  process.on('SIGINT', stop); process.on('SIGTERM', stop);
} else if (command === 'conformance') {
  if (!values.host) { console.error('conformance needs --host <receiver ip>'); process.exit(2); }
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const askPin = async () => values.pin ?? (await rl.question('Enter the PIN shown on the receiver: ')).trim();
  const media = { hls: values['media-hls'] ?? DEFAULT_MEDIA.hls, hls2: values['media-hls2'] ?? DEFAULT_MEDIA.hls2 };
  const { failed } = await runConformance({ host: values.host, port: Number(values.port ?? 47630), askPin, media });
  rl.close();
  process.exit(failed ? 1 : 0);
} else {
  console.log('usage: castle-sim receiver [--port N] [--name S] [--ssdp] [--pin NNNN]\n       castle-sim conformance --host IP [--port N] [--pin NNNN] [--media-hls URL --media-hls2 URL]');
  process.exit(command ? 2 : 0);
}
