import test from 'node:test';
import assert from 'node:assert/strict';
import { analyzeClause, correctText, detectSubjects, foldVietnamese, parseTime, splitClauses } from '../src/vi-nlu.mjs';
import { L } from './fake-supabase.mjs';

const NOW = L(19, 20, 0);  // Saturday 19/12/2026, 20:00 Asia/Ho_Chi_Minh
const ranges = text => parseTime(correctText(foldVietnamese(text)), NOW).ranges.map(r => [r.label, new Date(r.start).toISOString(), new Date(r.end).toISOString()]);
const subjects = text => detectSubjects(correctText(foldVietnamese(text)));

test('calendar periods use Asia/Ho_Chi_Minh boundaries', () => {
  assert.deepEqual(ranges('hôm nay'), [['hôm nay', '2026-12-18T17:00:00.000Z', '2026-12-19T13:00:00.000Z']]);
  assert.deepEqual(ranges('hôm qua'), [['hôm qua', '2026-12-17T17:00:00.000Z', '2026-12-18T17:00:00.000Z']]);
  assert.deepEqual(ranges('tuần này')[0].slice(0, 2), ['tuần này', '2026-12-13T17:00:00.000Z']);       // Monday 14/12
  assert.deepEqual(ranges('tuần trước')[0], ['tuần trước', '2026-12-06T17:00:00.000Z', '2026-12-13T17:00:00.000Z']);
  assert.deepEqual(ranges('tháng này')[0].slice(0, 2), ['tháng này', '2026-11-30T17:00:00.000Z']);
  assert.deepEqual(ranges('tháng 11')[0], ['tháng trước', '2026-10-31T17:00:00.000Z', '2026-11-30T17:00:00.000Z']);
  assert.deepEqual(ranges('năm nay')[0].slice(0, 2), ['năm nay', '2025-12-31T17:00:00.000Z']);
  assert.deepEqual(ranges('năm 2025')[0].slice(0, 2), ['năm ngoái', '2024-12-31T17:00:00.000Z']);
  assert.deepEqual(ranges('3 ngày qua')[0], ['3 ngày qua', '2026-12-16T17:00:00.000Z', '2026-12-19T13:00:00.000Z']);
  assert.deepEqual(ranges('24 giờ qua')[0], ['24 giờ qua', '2026-12-18T13:00:00.000Z', '2026-12-19T13:00:00.000Z']);
  assert.deepEqual(ranges('chiều hôm qua')[0], ['chiều hôm qua', '2026-12-18T06:00:00.000Z', '2026-12-18T11:00:00.000Z']);
  assert.deepEqual(ranges('tối qua')[0], ['tối qua', '2026-12-18T11:00:00.000Z', '2026-12-18T17:00:00.000Z']);
  assert.deepEqual(ranges('từ 8h đến 10h hôm qua')[0], ['8h–10h hôm qua', '2026-12-18T01:00:00.000Z', '2026-12-18T03:00:00.000Z']);
  assert.deepEqual(ranges('từ 1/12 đến 5/12')[0], ['từ ngày 01/12 đến ngày 05/12', '2026-11-30T17:00:00.000Z', '2026-12-05T17:00:00.000Z']);
  assert.deepEqual(ranges('thứ hai tuần trước')[0].slice(0, 2), ['ngày 07/12', '2026-12-06T17:00:00.000Z']);
  assert.deepEqual(ranges('hôm nay so với hôm qua').map(r => r[0]), ['hôm nay', 'hôm qua']);
  assert.equal(parseTime('ngay 31/11', NOW).invalid, true);
  assert.equal(parseTime('ngay mai', NOW).future, true);
});

test('accent-only collisions and chit-chat do not create home subjects', () => {
  assert.deepEqual(subjects('nhà của tôi'), []);                   // của ≠ cửa
  assert.deepEqual(subjects('từ hôm qua đến nay'), []);            // đến ≠ đèn
  assert.deepEqual(subjects('bạn ơi'), []);                        // ơi ≠ oi bức
  assert.deepEqual(subjects('ăn gà không'), []);                   // gà ≠ ga
  assert.deepEqual(subjects('lựa chọn nào tốt'), []);              // lựa ≠ lửa
  assert.deepEqual(subjects('quạt chạy bao lâu'), ['fan']);        // chạy ≠ cháy
  assert.deepEqual(subjects('có báo cháy không'), ['fire']);
  assert.deepEqual(subjects('đèn sân và đèn phòng'), ['porch_light', 'light']);
  assert.deepEqual(subjects('đèn xăng còn bật không'), ['porch_light']);
});

test('abbreviations, telex leftovers and swapped letters are repaired', () => {
  assert.equal(correctText(foldVietnamese('nd hqua ko')), 'nhiet do hom qua khong');
  assert.equal(correctText(foldVietnamese('quatj dangg chay')), 'quat dang chay');
  assert.equal(correctText(foldVietnamese('qaut bat mấy lần')), 'quat bat may lan');
  assert.equal(correctText(foldVietnamese('Nhiệt đồ bnhieu')), 'nhiet do bao nhieu');
});

test('multiple intents and follow-up cues are recognised', () => {
  assert.deepEqual(splitClauses('bat den va quat roi cho biet nhiet do'), ['bat den va quat', 'cho biet nhiet do']);
  const clause = analyzeClause('Thế còn quạt?', NOW);
  assert.equal(clause.cue, true);
  assert.deepEqual(clause.subjects, ['fan']);
  assert.equal(analyzeClause('bật quạt', NOW).control, true);
  assert.equal(analyzeClause('quạt bật chưa', NOW).control, false);
  assert.equal(analyzeClause('lần cuối bật quạt lúc nào', NOW).control, false);
  assert.equal(analyzeClause('thời tiết Hà Nội hôm nay', NOW).outdoor, true);
  assert.equal(analyzeClause('trong nhà nóng không, ngoài trời thì sao', NOW).outdoor, false);
});
