// The transmitter repeats each line, so attaching mid-frame is normal.
async function readSerial(port, timeoutMs = 6000) {
  await port.open({baudRate: 115200});
  let reader;
  let timeout;
  try {
    if (!port.readable) throw new Error('Channel unavailable. Reconnect the board.');
    reader = port.readable.getReader();
    timeout = setTimeout(() => reader.cancel().catch(() => {}), timeoutMs);
    const decoder = new TextDecoder();
    let buffer = '';
    while (true) {
      const {value, done} = await reader.read();
      if (done) throw new Error('No complete record. Finish a run and check channel C.');
      buffer += decoder.decode(value);
      const frame = buffer.match(/@[0-9A-F]{34}\n/);
      if (frame) return frame[0].trim();
      buffer = buffer.slice(-35);
    }
  } finally {
    clearTimeout(timeout);
    reader?.releaseLock();
    await port.close();
  }
}

if (typeof module !== 'undefined') module.exports = {readSerial};
