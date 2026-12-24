// Gaps are in half millimetres. One sample spans 50 ms of model time.
const NEVER = 255;

function gapAt(speed, brake, tick) {
  const slowing = Math.min(speed, Math.max(tick - brake, 0));
  const coast = Math.min(tick, brake) * speed * 10;
  return Math.max(0, 12000 - coast - 5 * slowing * (2 * speed - slowing));
}

function decisions(speed, mode, injected, tick) {
  const last = Math.max(0, injected - 1);
  const shared = mode >= 2 ? last : tick;
  const limit = 5 * speed * speed + 10 * speed;
  return [mode ? last : tick, shared, shared].map((sample, i) =>
    gapAt(speed, NEVER, sample) > limit + 40 - 20 * i);
}

function simulate(speed, fault, injected) {
  const log = {
    speed, fault: 0, injected: NEVER, ticks: 0, voter: NEVER, guard: NEVER,
    reason: 0, votes: 0, age: 0, mask: 0, cycles: 0, voteGap: 12000, guardGap: 12000,
  };
  for (let tick = 0; tick < 160; tick++) {
    const moving = (brake, gap) => gap > 0 && tick < brake + speed;
    if (!moving(log.voter, log.voteGap) && !moving(log.guard, log.guardGap)) return log;
    if (fault && tick === injected) {
      log.fault = fault;
      log.injected = tick;
    }
    const votes = decisions(speed, log.fault, injected, tick);
    const age = log.fault >= 2 ? tick - injected + 1 : 0;
    if (log.voter === NEVER && votes.filter(Boolean).length < 2) log.voter = tick;
    if (log.guard === NEVER && log.guardGap > 0) {
      log.mask = 0;
      for (let i = 0; i < 8; i++) {
        if (log.guardGap > 5 * speed * speed + 10 * speed * i) log.mask |= 1 << i;
      }
      const danger = log.fault !== 3 && !(log.mask & 2);
      if (age >= 3 || danger || log.voter === tick) {
        log.guard = tick;
        log.reason = age >= 3 ? log.fault : 1;
        log.votes = votes.reduce((bits, go) => bits * 2 + Number(go), 0);
        log.age = age;
        log.cycles = 1;
      }
    }
    log.ticks++;
    log.voteGap = gapAt(speed, log.voter, log.ticks);
    log.guardGap = gapAt(speed, log.guard, log.ticks);
  }
  throw new Error('Run exceeded the 160 tick limit.');
}

function decode(frame) {
  if (!/^@[0-9A-F]{34}$/.test(frame)) throw new Error('Expected one complete @ record.');
  const bytes = frame.slice(1).match(/../g).map(pair => parseInt(pair, 16));
  if (bytes.reduce((a, b) => a ^ b) !== 0) {
    const error = new Error('Checksum mismatch. Read the run again.');
    error.name = 'ChecksumError';
    throw error;
  }
  const [version, speed, fault, injected, ticks, voter, guard, reason, votes, age, mask, cycles] = bytes;
  if (version !== 1 || ![10, 20, 30].includes(speed) || fault > 3 || (fault && injected >= ticks)) {
    throw new Error('Unsupported board record. Check the design version.');
  }
  const log = {speed, fault, injected, ticks, voter, guard, reason, votes, age, mask, cycles,
    voteGap: bytes[12] * 256 + bytes[13], guardGap: bytes[14] * 256 + bytes[15]};
  const expected = simulate(speed, fault, injected);
  const mismatch = Object.keys(log).find(key => log[key] !== expected[key]);
  if (mismatch) throw new Error(`Board differs from the model at ${mismatch}. Save the raw record for inspection.`);
  return log;
}

function explain(run, tick) {
  const faultNames = ['', 'Controller A froze', 'The shared feed froze', 'The raw sensor stopped'];
  const seconds = step => `${(step * 0.05).toFixed(2)} s`;
  const event = tick >= run.injected ? `${faultNames[run.fault]} at ${seconds(run.injected)}.` : '';
  if (tick < run.guard) return event || 'The robots are receiving new samples.';

  const count = [1, 2, 4].filter(bit => run.votes & bit).length;
  const triggers = [];
  if (run.age >= 3) triggers.push(run.reason === 3 ? 'raw sensor timeout' : 'shared sample timeout');
  const rawLost = run.fault === 3 && run.injected <= run.guard;
  if (!rawLost && !(run.mask & 2)) triggers.push('distance limit');
  if (count < 2) triggers.push('majority STOP');
  const decision = `${count} of 3 voted GO. The monitor braked at ${seconds(run.guard)} (${triggers.join(' and ')}).`;
  if (event && run.injected > run.guard) return `${decision} ${event} Braking was already latched.`;
  const outcome = !run.guardGap && tick === run.ticks ? ' The brake came too late.' : '';
  let readings = '';
  if (run.fault && run.injected <= run.guard) {
    const cached = gapAt(run.speed, NEVER, Math.max(0, run.injected - 1)) / 20;
    const current = gapAt(run.speed, NEVER, run.guard) / 20;
    const feed = run.fault === 1 ? 'A' : 'all three controllers';
    const raw = rawLost ? 'the raw input was unavailable' : `the raw input read ${current} cm`;
    readings = ` At braking, ${feed} still read ${cached} cm and ${raw}.`;
  }
  return `${event} ${decision}${readings}${outcome}`.trim();
}

// UART output from check_pair in the accelerated Splash Kit testbench.
const simulatedPair = ['@0114023045FF310107020101000000C860', '@0114033046FF32030703000100000000AB'];

function isPreset(log, fault) {
  return log.speed === 20 && log.injected === 48 && log.fault === fault;
}

function decodePair(first, second) {
  const available = decode(first);
  const lost = decode(second);
  if (!isPreset(available, 2) || !isPreset(lost, 3)) {
    throw new Error('Expected shared freeze then raw loss, both at 2 m/s and 2.40 s.');
  }
  return {available, lost, ticks: Math.max(available.ticks, lost.ticks)};
}

if (typeof module !== 'undefined') {
  module.exports = {simulate, decode, gapAt, explain, simulatedPair, decodePair};
}
