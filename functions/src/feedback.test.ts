import assert from 'node:assert/strict';
import { describe, test } from 'node:test';

import { deletionFeedbackCutoff } from './feedback.js';

describe('deletionFeedbackCutoff', () => {
  test('365일 전 같은 시각을 돌려준다', () => {
    assert.deepEqual(
      deletionFeedbackCutoff(new Date('2027-12-28T19:30:00Z')),
      new Date('2026-12-28T19:30:00Z'),
    );
  });
});
