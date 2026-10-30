import 'package:flutter_test/flutter_test.dart';
import 'package:seitify/model/track.dart';
import 'package:seitify/net/lyrics.dart';

void main() {
  group('splitVideoTitle', () {
    test('splits artist and song and drops the noise', () {
      expect(splitVideoTitle('Daft Punk - One More Time (Official Video)', 'Daft Punk'),
          ('One More Time', 'Daft Punk'));
    });

    test('falls back to the channel without its Topic suffix', () {
      expect(splitVideoTitle('Nightcall', 'Kavinsky - Topic'), ('Nightcall', 'Kavinsky'));
    });

    test('spots titles written the other way round', () {
      expect(splitVideoTitle('Numb (Official Music Video) [4K UPGRADE] – Linkin Park', 'Linkin Park'),
          ('Numb', 'Linkin Park'));
      expect(splitVideoTitle('Halo - Beyoncé', 'Beyoncé - Topic'), ('Halo', 'Beyoncé'));
    });

    test('keeps brackets that are part of the song name', () {
      expect(splitVideoTitle('Song (Live in Paris)', 'Band'), ('Song (Live in Paris)', 'Band'));
    });
  });

  test('parseLrc reads timestamps and skips metadata lines', () {
    final lines = parseLrc('[ar:Someone]\n[00:12.34] first\n[01:02.5]second\n');
    expect(lines.map((l) => l.text), ['first', 'second']);
    expect(lines[0].time, const Duration(seconds: 12, milliseconds: 340));
    expect(lines[1].time, const Duration(minutes: 1, seconds: 2, milliseconds: 500));
  });

  test('formatDuration handles minutes and hours', () {
    expect(formatDuration(const Duration(seconds: 65)), '1:05');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });

  test('tracks survive a save and load, and files are told apart from online', () {
    const t = Track(id: 'yt:abc', uri: 'https://youtu.be/abc', title: 'T', artist: 'A');
    expect(Track.fromJson(t.toJson()), t);
    expect(t.isOnline, isTrue);
    expect(const Track(id: 'audio:1', uri: 'content://media/1', title: 'F').isOnline, isFalse);
  });
}
