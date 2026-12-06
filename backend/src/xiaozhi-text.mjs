import createEspeak from 'espeak-ng';

export async function synthesizeVietnamese(text) {
  const engine = await createEspeak({
    arguments: ['-v', 'vi', '-b', '1', '-s', '160', '-w', '/answer.wav', '--', text],
    print() {},
    printErr() {},
  });
  return Buffer.from(engine.FS.readFile('/answer.wav'));
}
