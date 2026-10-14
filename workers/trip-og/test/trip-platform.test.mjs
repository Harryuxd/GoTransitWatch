import assert from 'node:assert/strict';
import {
  isScheduledPlatform,
  platformDisplayLabel,
} from '../src/trip-platform-display.ts';
import { composePlatformToken } from '../src/metrolinx.ts';

assert.equal(platformDisplayLabel('27', false), 'Platform 27');
assert.equal(platformDisplayLabel('27', true), 'Gate 27');
assert.equal(platformDisplayLabel('5 · Scheduled', false), 'Platform 5');
assert.equal(isScheduledPlatform('5 · Scheduled'), true);
assert.equal(isScheduledPlatform('Platform 5'), false);
assert.equal(composePlatformToken('7', '5'), '7 · was 5');
console.log('ok trip-platform display');
