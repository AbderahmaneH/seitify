import 'formats.dart';

/// YouTube sends picture and sound as separate files above 360p. A DASH manifest tells the player
/// where both are, and where each file's index sits, so it can stream them together and switch
/// between picture sizes as the connection changes.
///
/// Throws a [StateError] when the streams lack the byte ranges a manifest needs.
String dashManifest(LinkInfo info, {required int maxHeight}) {
  bool streamable(MediaFormat f) => f.url.isNotEmpty && f.initRange.isNotEmpty && f.indexRange.isNotEmpty;
  final pictures = info.formats.where((f) => f.hasVideo && !f.hasAudio && streamable(f)).toList();
  // H.264 plays on every phone. Other codecs only fill in when it is missing.
  var video = pictures.where((f) => f.ext == 'mp4' && f.isH264 && f.height <= maxHeight).toList();
  if (video.isEmpty) video = pictures.where((f) => f.ext == 'mp4' && f.height <= maxHeight).toList();
  if (video.isEmpty) video = pictures.where((f) => f.ext == 'mp4').take(1).toList();
  final sounds = info.formats.where((f) => f.hasAudio && !f.hasVideo && streamable(f)).toList()
    ..sort((a, b) => b.kbps.compareTo(a.kbps));
  final audio = sounds.where((f) => f.ext == 'm4a').take(1).toList();
  if (audio.isEmpty) audio.addAll(sounds.take(1));
  if (video.isEmpty || audio.isEmpty) throw StateError('No streams with an index');
  video.sort((a, b) => a.height.compareTo(b.height));

  final buffer = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" '
        'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011" type="static" '
        'mediaPresentationDuration="PT${info.duration.inSeconds}S" minBufferTime="PT2S">')
    ..writeln('<Period>')
    ..writeln('<AdaptationSet mimeType="video/${video.first.ext}" subsegmentAlignment="true">');
  for (final f in video) {
    _representation(buffer, f, video: true);
  }
  buffer
    ..writeln('</AdaptationSet>')
    ..writeln('<AdaptationSet mimeType="audio/${audio.first.ext == 'm4a' ? 'mp4' : audio.first.ext}" '
        'subsegmentAlignment="true">');
  _representation(buffer, audio.first, video: false);
  buffer
    ..writeln('</AdaptationSet>')
    ..writeln('</Period>')
    ..writeln('</MPD>');
  return buffer.toString();
}

void _representation(StringBuffer out, MediaFormat f, {required bool video}) {
  final codec = video ? f.videoCodec : f.audioCodec;
  final size = video ? ' width="${f.width}" height="${f.height}"${f.fps > 0 ? ' frameRate="${f.fps}"' : ''}' : '';
  out
    ..writeln('<Representation id="${f.id}" codecs="${_escape(codec)}" '
        'bandwidth="${(f.kbps * 1000).round()}"$size>')
    ..writeln('<BaseURL>${_escape(f.url)}</BaseURL>')
    ..writeln('<SegmentBase indexRange="${f.indexRange}"><Initialization range="${f.initRange}"/></SegmentBase>')
    ..writeln('</Representation>');
}

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');
