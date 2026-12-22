// The band's own WAKE sets the START of a night (band_offset.dart
// bandTrimmedOnsetSec), the mirror of the end-of-night trim.
import 'dart:math' as math;
import 'package:test/test.dart';
import 'package:openstrap_analytics/onehz.dart';

const int _t0 = 1700000000;

/// Positional ts/band/hr arrays from (state, seconds, hr) runs. state -1 =
/// row present but band absent; state null = no row (a hole in tsSec).
({List<int> ts, List<int> band, List<double> hr, int end}) _night(
    List<(int?, int, double)> runs) {
  final ts = <int>[], band = <int>[], hr = <double>[];
  var t = _t0;
  for (final (s, n, h) in runs) {
    for (var i = 0; i < n; i++, t++) {
      if (s == null) continue;
      ts.add(t);
      band.add(s);
      hr.add(h);
    }
  }
  return (ts: ts, band: band, hr: hr, end: t);
}

int? _trim(({List<int> ts, List<int> band, List<double> hr, int end}) n) =>
    bandTrimmedOnsetSec(
        startSec: _t0, endSec: n.end, tsSec: n.ts, bandState: n.band, hr: n.hr);

const _m = 60;
const _h = 3600;

void main() {
  test('quiet wake, short settle, sleep: start is 10 min before first SLEEP',
      () {
    // WAKE 40 min, STILL 5 min, SLEEP 7 h. Last WAKE + 1 = 40 min; first
    // SLEEP - lag = 35 min; the earlier one wins.
    final n = _night([(0, 40 * _m, 66), (1, 5 * _m, 60), (2, 7 * _h, 55)]);
    expect(_trim(n), _t0 + 35 * _m);
  });

  test('long settle: start is the end of the last WAKE', () {
    // WAKE 40 min, STILL 12 min, SLEEP: last WAKE + 1 = 40 min < 52 - 10.
    final n = _night([(0, 40 * _m, 66), (1, 12 * _m, 60), (2, 7 * _h, 55)]);
    expect(_trim(n), _t0 + 40 * _m);
  });

  test('UP before the first SLEEP counts as awake too', () {
    final n = _night([(3, 30 * _m, 66), (1, 2 * _m, 60), (2, 7 * _h, 55)]);
    expect(_trim(n), _t0 + 22 * _m);
  });

  test('stretch shorter than 10 min: no trim', () {
    expect(_trim(_night([(0, 15 * _m, 66), (1, 2 * _m, 60), (2, 7 * _h, 55)])),
        isNull);
  });

  test('no WAKE before the first SLEEP: no trim', () {
    expect(_trim(_night([(1, 30 * _m, 60), (2, 7 * _h, 55)])), isNull);
  });

  test('band never SLEEP: no trim', () {
    expect(_trim(_night([(0, 30 * _m, 66), (1, 7 * _h, 55)])), isNull);
  });

  test('a short STILL that went back to WAKE is still awake', () {
    final n = _night([
      (0, 20 * _m, 66), (1, 6 * _m, 62), (0, 20 * _m, 66), //
      (1, 3 * _m, 60), (2, 7 * _h, 55),
    ]);
    expect(_trim(n), _t0 + 39 * _m);
  });

  test('a STILL run as long as the onset lag could hide a doze: no trim', () {
    final n = _night([
      (0, 20 * _m, 66), (1, 10 * _m, 60), (0, 20 * _m, 66), //
      (1, 3 * _m, 60), (2, 7 * _h, 55),
    ]);
    expect(_trim(n), isNull);
  });

  test('a hole over 5 min in the stretch: no trim', () {
    final n = _night([
      (0, 20 * _m, 66), (null, 6 * _m, 0), (0, 20 * _m, 66), //
      (1, 3 * _m, 60), (2, 7 * _h, 55),
    ]);
    expect(_trim(n), isNull);
  });

  test('the stretch runs slower than early sleep: band WAKE doubted', () {
    expect(_trim(_night([(0, 40 * _m, 52), (1, 5 * _m, 55), (2, 7 * _h, 55)])),
        isNull);
  });

  test('no heart rate in the stretch: no trim', () {
    expect(_trim(_night([(0, 40 * _m, 0), (1, 5 * _m, 60), (2, 7 * _h, 55)])),
        isNull);
  });

  test('would leave under 3 h: no trim', () {
    expect(_trim(_night([(0, 40 * _m, 66), (1, 5 * _m, 60), (2, 2 * _h, 55)])),
        isNull);
  });

  test('a mid-night WAKE never moves the start', () {
    final n = _night([
      (2, 3 * _h, 55), (0, 40 * _m, 70), (2, 4 * _h, 55),
    ]);
    expect(_trim(n), isNull);
  });

  group('segmentSleep', () {
    final midnight = _t0 - (_t0 % 86400);
    // 21:30 -> 09:00 UTC. Up and about until 22:00, then in bed: lying still
    // AWAKE 22:00-23:00 (HR 64, band WAKE), settling 23:00-23:10 (HR 60, band
    // STILL), asleep 23:10-07:00 (HR 52; the band commits to SLEEP at 23:20,
    // its usual lag), then up and moving.
    ({List<AccelSample> accel, List<double> hr, List<int> band}) quietWake() {
      final accel = <AccelSample>[], hr = <double>[], band = <int>[];
      final rnd = math.Random(11);
      final inBed = midnight - 2 * _h;
      final settle = midnight - _h;
      final bandSleep = settle + 20 * _m;
      final asleep = settle + 10 * _m;
      final up = midnight + 7 * _h;
      for (var t = midnight - 2 * _h - 30 * _m; t < midnight + 9 * _h; t++) {
        final still = t >= inBed && t < up;
        accel.add(AccelSample(
            t * 1000.0,
            still ? 0.01 * rnd.nextDouble() : 0.4 * math.cos(t / 2),
            0.0,
            still ? 1.0 : 1.0 + 0.3 * math.sin(t / 3)));
        hr.add((t < inBed
            ? 85
            : t < settle
                ? 64 + rnd.nextInt(3)
                : t < asleep
                    ? 60
                    : t < up
                        ? 52 + rnd.nextInt(3)
                        : 85).toDouble());
        band.add(t < settle
            ? 0
            : t < bandSleep
                ? 1
                : t < up
                    ? 2
                    : 3);
      }
      return (accel: accel, hr: hr, band: band);
    }

    test('without the band the quiet wake counts as sleep', () {
      final n = quietWake();
      final base = segmentSleep(n.accel, n.hr, tzOffsetSec: 0);
      expect(base.present, isTrue);
      expect(base.window!.onsetMs! ~/ 1000, lessThan(midnight - _h - 10 * _m));
      expect(base.bandOnsetTrimSec, isNull);
    });

    test('with the band the night starts when the band stops reading WAKE', () {
      final n = quietWake();
      final base = segmentSleep(n.accel, n.hr, tzOffsetSec: 0);
      final s =
          segmentSleep(n.accel, n.hr, tzOffsetSec: 0, bandSleepState: n.band);
      expect(s.present, isTrue);
      // 23:00, the end of the band's WAKE: the settling STILL run, where
      // true onset (23:10) sits, is kept.
      expect(s.window!.onsetMs, (midnight - _h) * 1000.0);
      expect(s.window!.onsetMs! ~/ 1000 - s.bandOnsetTrimSec!,
          base.window!.onsetMs! ~/ 1000); // untrimmed start recoverable
      expect(s.tstSec, lessThan(base.tstSec!));
      expect(s.toJson()['band_onset_trim_sec'], s.bandOnsetTrimSec);
    });
  });
}
