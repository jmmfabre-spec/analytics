// BAND-STATE NIGHT EDGES — corroboration, never a source.
//
// Gen5/MG R18 body 60 bits 4-5 carry the band's own coarse envelope:
// 0 wake, 1 still, 2 sleep, 3 up ("up" only after sleep, "still" only between
// wake and sleep). No stages, lags onset, so it never creates or stages a night.
// One use: when the band reports SLEEP for the LAST time inside our window and
// then stays awake (UP/WAKE), continuously observed, for the rest of it, the
// remainder was a lie-in. Never "first UP": mid-night UP runs of 16-28 min that
// return to SLEEP are normal. STILL in the tail means re-settling — refuse.
//
// The START mirrors it ([bandTrimmedOnsetSec]): when the band reports WAKE (or
// UP) continuously observed at the start of our window, before its FIRST
// SLEEP, that stretch was quiet wake our own stager can score as sleep (a still
// wrist reads asleep, and heart rate alone does not separate them). The band's
// SLEEP lags true onset by ~10 min, so the new start is never later than ten
// minutes before the band's first SLEEP, and never later than the end of the
// band's last WAKE before it: the STILL run in between, where true onset sits,
// is always kept. Pulse corroborates: the cut stretch must not run slower than
// the first half hour after the new start, or the band's WAKE is doubted.
//
// Two shapes exist for the same signal in this package: this POSITIONAL
// List<int> (1:1 with the 1 Hz arrays, -1 absent) and
// AdvancedSleepStager.detectSleep's [ts, state] pairs. Same codes.

import '../util.dart' show lowerBoundInt;

const int kBandStateSleep = 2;
const int kBandStateStill = 1;
const int kMinBandStateCoveragePct = 80;
const int kMinBandTailCoveragePct = 95;
const int kMaxBandTailGapSec = 300;
const int kMaxBandTailStillSec = 60;
const int kMinBandOffsetTrimSec = 600;

/// Shortest leading stretch the start rule removes. Same as the end rule.
const int kMinBandOnsetTrimSec = 600;

/// How far the band's SLEEP may lag true onset. The new start is never later
/// than this before the band's first SLEEP second.
const int kBandSleepOnsetLagSec = 600;

/// Seconds after the new start whose heart rate the cut stretch is compared
/// against.
const int kBandOnsetHrRefSec = 1800;

/// The night's new end (same convention as the chosen group's `end`), or null.
///
/// [tsSec] ascending, 1:1 with [bandState]; a state outside 0..3 is ABSENT.
int? bandTrimmedOffsetSec({
  required int startSec,
  required int endSec,
  required List<int> tsSec,
  required List<int> bandState,
  int minNightSec = 3 * 3600,
}) {
  if (endSec <= startSec || tsSec.length != bandState.length) return null;
  bool known(int s) => s >= 0 && s <= 3;

  final first = lowerBoundInt(tsSec, startSec);

  var knownSec = 0;
  int? lastSleepSec;
  int? lastCounted; // tsSec is ascending: count each distinct second once
  for (var k = first; k < tsSec.length && tsSec[k] < endSec; k++) {
    if (!known(bandState[k])) continue;
    if (tsSec[k] != lastCounted) {
      knownSec++;
      lastCounted = tsSec[k];
    }
    if (bandState[k] == kBandStateSleep) lastSleepSec = tsSec[k];
  }
  if (lastSleepSec == null) return null;
  if (knownSec * 100 < (endSec - startSec) * kMinBandStateCoveragePct) return null;

  final newEnd = lastSleepSec + 1;
  final tailSec = endSec - newEnd;
  if (tailSec < kMinBandOffsetTrimSec) return null;
  if (newEnd - startSec < minNightSec) return null;

  // The tail must be continuously observed awake: coverage, longest hole
  // (leading, internal and trailing all count) and no re-settling.
  var tailKnown = 0, stillSec = 0, maxGap = 0;
  var prevKnownTs = lastSleepSec; // the last SLEEP second itself was observed
  int? lastTailCounted, lastStillCounted;
  for (var k = first; k < tsSec.length && tsSec[k] < endSec; k++) {
    final t = tsSec[k];
    if (t < newEnd || !known(bandState[k])) continue;
    if (bandState[k] == kBandStateStill && t != lastStillCounted) {
      stillSec++;
      lastStillCounted = t;
    }
    if (t == lastTailCounted) continue;
    lastTailCounted = t;
    tailKnown++;
    final gap = t - prevKnownTs - 1;
    if (gap > maxGap) maxGap = gap;
    prevKnownTs = t;
  }
  final trailingGap = endSec - 1 - prevKnownTs;
  if (trailingGap > maxGap) maxGap = trailingGap;
  if (tailKnown * 100 < tailSec * kMinBandTailCoveragePct) return null;
  if (maxGap > kMaxBandTailGapSec) return null;
  if (stillSec > kMaxBandTailStillSec) return null;
  return newEnd;
}

/// The night's new START (same convention as the chosen group's `start`), or
/// null when the rule does not apply.
///
/// [tsSec] ascending, 1:1 with [bandState] and [hr] (bpm, <= 0 absent); a band
/// state outside 0..3 is ABSENT. Never moves the start earlier, never past the
/// band's first SLEEP minus [kBandSleepOnsetLagSec], and leaves at least
/// [minNightSec] of window.
int? bandTrimmedOnsetSec({
  required int startSec,
  required int endSec,
  required List<int> tsSec,
  required List<int> bandState,
  required List<double> hr,
  int minNightSec = 3 * 3600,
}) {
  if (endSec <= startSec ||
      tsSec.length != bandState.length ||
      tsSec.length != hr.length) {
    return null;
  }
  bool known(int s) => s >= 0 && s <= 3;
  bool awake(int s) => s == 0 || s == 3; // WAKE or UP, never STILL

  final first = lowerBoundInt(tsSec, startSec);

  // Band coverage over the whole window, as for the end rule.
  var knownSec = 0;
  int? firstSleepSec;
  int? lastCounted;
  for (var k = first; k < tsSec.length && tsSec[k] < endSec; k++) {
    if (!known(bandState[k])) continue;
    if (tsSec[k] != lastCounted) {
      knownSec++;
      lastCounted = tsSec[k];
    }
    if (firstSleepSec == null && bandState[k] == kBandStateSleep) {
      firstSleepSec = tsSec[k];
    }
  }
  if (firstSleepSec == null) return null;
  if (knownSec * 100 < (endSec - startSec) * kMinBandStateCoveragePct) return null;

  // The band's last WAKE/UP second before its first SLEEP.
  int? lastAwakeSec;
  for (var k = first; k < tsSec.length && tsSec[k] < firstSleepSec; k++) {
    if (awake(bandState[k])) lastAwakeSec = tsSec[k];
  }
  if (lastAwakeSec == null) return null;

  final newStart = [lastAwakeSec + 1, firstSleepSec - kBandSleepOnsetLagSec]
      .reduce((a, b) => a < b ? a : b);
  final leadSec = newStart - startSec;
  if (leadSec < kMinBandOnsetTrimSec) return null;
  if (endSec - newStart < minNightSec) return null;

  // The lead must be continuously observed and read awake by the band, with
  // coverage and longest hole as for the end rule. A STILL run inside it that
  // went back to WAKE is fine, unless it lasted as long as the band's onset
  // lag: a doze that short of SLEEP would still be sleep.
  var leadKnown = 0, stillRun = 0, maxStillRun = 0, maxGap = 0;
  var prevKnownTs = startSec - 1;
  int? lastLeadCounted;
  final leadHr = <double>[];
  final refHr = <double>[];
  for (var k = first; k < tsSec.length && tsSec[k] < endSec; k++) {
    final t = tsSec[k];
    if (t >= newStart) {
      if (t < newStart + kBandOnsetHrRefSec && hr[k] > 0) refHr.add(hr[k]);
      if (t >= newStart + kBandOnsetHrRefSec) break;
      continue;
    }
    if (hr[k] > 0) leadHr.add(hr[k]);
    if (!known(bandState[k]) || t == lastLeadCounted) continue;
    lastLeadCounted = t;
    stillRun = bandState[k] == kBandStateStill && t == prevKnownTs + 1
        ? stillRun + 1
        : (bandState[k] == kBandStateStill ? 1 : 0);
    if (stillRun > maxStillRun) maxStillRun = stillRun;
    leadKnown++;
    final gap = t - prevKnownTs - 1;
    if (gap > maxGap) maxGap = gap;
    prevKnownTs = t;
  }
  final trailingGap = newStart - 1 - prevKnownTs;
  if (trailingGap > maxGap) maxGap = trailingGap;
  if (leadKnown * 100 < leadSec * kMinBandTailCoveragePct) return null;
  if (maxGap > kMaxBandTailGapSec) return null;
  if (maxStillRun >= kBandSleepOnsetLagSec) return null;

  // Pulse corroboration: awake in bed runs at least as fast as early sleep.
  // Too little heart rate on either side to compare: refuse.
  if (leadHr.length * 2 < leadSec || refHr.length * 2 < kBandOnsetHrRefSec) {
    return null;
  }
  if (_median(leadHr) < _median(refHr)) return null;
  return newStart;
}

double _median(List<double> v) {
  final s = [...v]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}
