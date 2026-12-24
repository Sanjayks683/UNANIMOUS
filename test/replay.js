const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const {simulate, decode} = require('../web/model.js');

function lines(top) {
  return execFileSync('vvp', [`build/${top}.vvp`], {encoding: 'utf8', maxBuffer: 2000000}).split(/\r?\n/);
}
let cases = 0;
for (const line of lines('sweep')) {
  if (!/^\d/.test(line)) continue;
  const [speed, mode, when, ...expected] = line.split(' ').map(Number);
  const log = simulate(speed, mode, when);
  const fields = [log.ticks, log.fault, log.injected, log.voter, log.guard, log.reason,
    log.votes, log.age, log.mask, log.cycles, log.voteGap, log.guardGap];
  assert.deepEqual(fields, expected, `speed=${speed} mode=${mode} injection=${when}`);
  cases++;
}
assert.equal(cases, 8274);
const frames = lines('board_tb').filter(line => line.startsWith('@'));
assert.equal(frames.length, 4);
frames.forEach((frame, fault) => {
  assert.deepEqual(decode(frame), simulate(20, fault, 47));
  assert.throws(() => decode(frame.slice(1)));
  assert.throws(() => decode(frame.replace('@01', '@02')), /Checksum/);
});
const {readSerial} = require('../web/serial.js');
const {ReadableStream} = require('node:stream/web');

async function receive(chunks, end = true) {
  let closed = false;
  const port = {
    open: async options => assert.equal(options.baudRate, 115200),
    readable: new ReadableStream({
      start(controller) {
        for (const chunk of chunks) controller.enqueue(Buffer.from(chunk));
        if (end) controller.close();
      },
    }),
    close: async () => { closed = true; },
  };
  try {
    return await readSerial(port, decode, 100);
  } finally {
    assert.ok(closed && !port.readable.locked);
  }
}

async function serialTests() {
  const frame = frames[2];
  for (let split = 0; split <= frame.length; split++) {
    const chunks = [frame.slice(12) + '\n', frame.slice(0, split), frame.slice(split), '\n'];
    assert.equal(await receive(chunks), frame);
    assert.throws(() => decode(frame.slice(0, split + 1) + 'Z' + frame.slice(split + 2)));
  }
  await assert.rejects(receive([frame.slice(0, 20)]), /No complete/);
  await assert.rejects(receive([], false), /No complete/);
  assert.equal(await receive([frame + '\n']), frame);
  const corrupt = frame.replace('@01', '@02');
  assert.equal(await receive([`${corrupt}\n${frame}\n`]), frame);
  assert.equal(await receive([`${corrupt}\n`, `${frame}\n`]), frame);
  await assert.rejects(receive([`${corrupt}\n`]), /Checksum/);
  // A valid XOR with different clearances must surface the record for inspection.
  const mismatch = frame.replace('000000C8', '000100C9');
  assert.equal(await receive([`${mismatch}\n${frame}\n`]), mismatch);
  assert.throws(() => decode(mismatch), /differs/);
  console.log(`${cases} replay comparisons, four UART round trips and serial recovery passed`);
}
serialTests().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
