import assert from 'node:assert/strict';
import test from 'node:test';
import { createVoiceActivity } from '../../web/voice-activity.mjs';

const silence = new Float32Array(960);
const speech = new Float32Array(960).fill(0.03);

test('conversation waits for speech and sends after a natural pause', () => {
  const detect = createVoiceActivity();
  assert.equal(detect(speech), 'idle');
  assert.equal(detect(silence), 'idle');
  for (let i = 0; i < 30; i++) assert.equal(detect(silence), 'idle');
  assert.equal(detect(speech), 'idle');
  assert.equal(detect(speech), 'start');
  for (let i = 0; i < 10; i++) assert.equal(detect(silence), 'speech');
  assert.equal(detect(speech), 'speech');
  for (let i = 0; i < 11; i++) assert.equal(detect(silence), 'speech');
  assert.equal(detect(silence), 'end');
});

test('quiet speech can start a turn and quieter syllables keep it open', () => {
  const detect = createVoiceActivity();
  const roomNoise = new Float32Array(960).fill(0.002);
  const quietSpeech = new Float32Array(960).fill(0.006);
  const quietSyllable = new Float32Array(960).fill(0.0045);
  for (let i = 0; i < 40; i++) assert.equal(detect(roomNoise), 'idle');
  assert.equal(detect(quietSpeech), 'idle');
  assert.equal(detect(quietSpeech), 'start');
  for (let i = 0; i < 11; i++) assert.equal(detect(roomNoise), 'speech');
  assert.equal(detect(quietSyllable), 'speech');
  assert.equal(detect(roomNoise), 'speech');
});

test('longer utterances get an extra pause before sending', () => {
  const detect = createVoiceActivity();
  assert.equal(detect(speech), 'idle');
  assert.equal(detect(speech), 'start');
  for (let i = 0; i < 50; i++) assert.equal(detect(speech), 'speech');
  for (let i = 0; i < 15; i++) assert.equal(detect(silence), 'speech');
  assert.equal(detect(silence), 'end');
});
