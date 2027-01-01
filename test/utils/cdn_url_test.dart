import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cosov =
      'https://upos-sz-mirrorcosov.bilivideo.com/upgcxcode/01/video.m4s'
      '?os=cosovbv&upsig=cosov-signature';
  const akamai =
      'https://upos-hz-mirrorakam.akamaized.net/upgcxcode/01/video.m4s'
      '?os=akam&upsig=akamai-signature&hdnts=exp%3D123~hmac%3Dabc&x=one%2btwo';
  const mcdn = 'https://example.mcdn.bilivideo.cn:4483/v1/resource/video.m4s';

  setUp(() {
    VideoUtils.cdnService = CDNService.akamai;
    VideoUtils.disableAudioCDN = false;
  });

  const path = '/upgcxcode/01/stream.m4s?os=mcdn&x=%2b%2f&x=a+b';
  const relay = 'https://example.mcdn.bilivideo.cn:4483$path';
  const mirror = 'https://upos-sz-mirrorali.bilivideo.com$path';

  test('rewriting a relay drops its port for DASH audio and video', () {
    for (final service in [CDNService.backupUrl, CDNService.ali]) {
      for (final audio in [false, true]) {
        expect(
          VideoUtils.getCdnUrl(
            [relay],
            defaultCDNService: service,
            isAudio: audio,
          ),
          mirror,
        );
      }
    }
  });

  test('mirror replacement upgrades HTTP and preserves signed bytes', () {
    expect(
      VideoUtils.getCdnUrl(
        ['http://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/a?x=%2b&a=+'],
        defaultCDNService: CDNService.ali,
      ),
      'https://upos-sz-mirrorali.bilivideo.com/upgcxcode/01/a?x=%2b&a=+',
    );
  });

  test('unmodified primary and audio URLs retain their own port', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([relay], isAudio: true), relay);
    expect(
      VideoUtils.getCdnUrl([relay], defaultCDNService: CDNService.baseUrl),
      relay,
    );
  });

  test('retry skips failed endpoint, prefers signed mirror over relay', () {
    expect(
      VideoUtils.getCdnUrl([relay, cosov, akamai], failedUrl: '$cosov&old=1'),
      akamai,
    );
    expect(VideoUtils.getCdnUrl([relay, cosov], failedUrl: mirror), cosov);
    expect(VideoUtils.getCdnUrl([relay], failedUrl: mirror), relay);
    expect(VideoUtils.getCdnUrl([cosov], failedUrl: '$cosov&old=1'), cosov);
    expect(VideoUtils.cdnService, CDNService.akamai);
  });

  test('Akamai selects its signed backup without changing any bytes', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('Akamai keeps a signed primary URL', () {
    expect(VideoUtils.getCdnUrl([akamai, cosov]), akamai);
  });

  test('Akamai finds its backup after a relay URL', () {
    expect(VideoUtils.getCdnUrl([mcdn, cosov, akamai]), akamai);
  });

  test('missing Akamai backup preserves the original primary URL', () {
    expect(VideoUtils.getCdnUrl([cosov]), cosov);
    expect(VideoUtils.getCdnUrl([mcdn, cosov]), mcdn);
  });

  test('Akamai selects the signed audio backup too', () {
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), akamai);
  });

  test('disabled audio CDN still keeps the original audio mirror', () {
    VideoUtils.disableAudioCDN = true;
    expect(VideoUtils.getCdnUrl([cosov, akamai], isAudio: true), cosov);
    expect(VideoUtils.getCdnUrl([cosov, akamai]), akamai);
  });

  test('base and backup selection retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.baseUrl),
      mcdn,
    );
    expect(
      VideoUtils.getCdnUrl([
        mcdn,
        cosov,
        akamai,
      ], defaultCDNService: CDNService.backupUrl),
      cosov,
    );
  });

  test('other configured mirrors retain their existing behavior', () {
    expect(
      VideoUtils.getCdnUrl([cosov, akamai], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('UPOS mirror with explicit port keeps signed host for backup', () {
    const cosov4483 =
        'https://upos-sz-mirrorcosov.bilivideo.com:4483/upgcxcode/01/video.m4s'
        '?os=cosovbv&upsig=cosov-signature';
    expect(
      VideoUtils.getCdnUrl(
        [cosov4483],
        defaultCDNService: CDNService.backupUrl,
      ),
      cosov,
    );
    expect(
      VideoUtils.getCdnUrl([cosov4483], defaultCDNService: CDNService.ali),
      Uri.parse(cosov).replace(host: CDNService.ali.host).toString(),
    );
  });

  test('Akamai hostname must match exactly', () {
    const lookalike =
        'https://upos-hz-mirrorakam.akamaized.net.example.com/video.m4s';
    expect(VideoUtils.getCdnUrl([cosov, lookalike, akamai]), akamai);
    expect(VideoUtils.getCdnUrl([cosov, lookalike]), cosov);
  });
}
