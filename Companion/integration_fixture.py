"""Local-only simulator fixture; no network source downloads or NVIDIA required."""
import argparse
import json
import contextlib
import io
import re
from pathlib import Path
import shutil
import ssl
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest.mock import patch
from urllib.parse import urlencode

import companion as pc


def main(intro_ui=False, tracks_ui=False, matroska=False, opus=False, language_defaults=False):
    tracks_ui = tracks_ui or language_defaults
    with tempfile.TemporaryDirectory(prefix='animebox-fixture-') as temporary:
        root = Path(temporary)
        fixture = root / ('sample.mkv' if matroska else 'sample.mp4')
        command = ['ffmpeg', '-v', 'error', '-f', 'lavfi', '-i', 'testsrc2=size=320x180:rate=24']
        if tracks_ui:
            subtitles = root / 'tracks.srt'
            subtitles.write_text('1\n00:00:00,500 --> ' + ('00:00:17,500' if matroska else '00:01:10,000') + '\n' + ('ترجمة عربية للتجربة' if language_defaults else 'Prototype subtitle') + '\n')
            command += ['-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000',
                        '-f', 'lavfi', '-i', 'sine=frequency=880:sample_rate=48000', '-i', str(subtitles),
                        '-t', '18' if matroska else '72', '-map', '0:v:0', '-map', '1:a:0', '-map', '2:a:0', '-map', '3:s:0',
                        '-c:a', 'libopus' if opus else 'aac', '-c:s', 'ass' if matroska else 'mov_text', '-metadata:s:a:0', 'language=eng' if language_defaults else 'language=jpn',
                        '-metadata:s:a:1', 'language=jpn' if language_defaults else 'language=eng', '-metadata:s:s:0', 'language=ara' if language_defaults else 'language=eng']
        elif intro_ui:
            command += ['-t', '72']  # Silent clip isolates the UI test from simulator audio hardware.
        else:
            command += ['-f', 'lavfi', '-i', 'sine=frequency=440:sample_rate=48000', '-t', '18', '-c:a', 'aac']
        subprocess.run(command + ['-c:v', 'libx264', '-preset', 'ultrafast', str(fixture)], check=True)
        if matroska:
            assert abs(pc.probe(shutil.which('ffprobe'), fixture)[0] - 18) < .1, 'Fixture duration must be 18 seconds'
        cert, key, fingerprint, token = pc.saved_identity(root / "pairing")
        app = pc.Companion(shutil.which('ffmpeg'), shutil.which('ffprobe'), root, software=True)
        app.token = token
        app.progressive = True
        blocked_session = None
        original_segment = pc.Session.segment

        def segment(session, index, *args, **kwargs):
            nonlocal blocked_session
            if intro_ui and kwargs.get('warming') and session.episode == 'ui-second':
                if blocked_session is None:
                    blocked_session = session.id
                    print('Speculative intro transfers are unavailable for the cold session.', flush=True)
                if blocked_session == session.id:
                    raise pc.WarmBusy('Fixture: no headroom for background intro preparation.')
            return original_segment(session, index, *args, **kwargs)

        api = ThreadingHTTPServer(('127.0.0.1', 47993), pc.Handler)
        api.app = app
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(cert, key)
        api.socket = context.wrap_socket(api.socket, server_side=True)
        link = 'animebox-pc://pair?' + urlencode(dict(host='127.0.0.1', port=47993,
                                                       fingerprint=fingerprint, token=app.token))

        class Control(BaseHTTPRequestHandler):
            def log_message(self, *_): pass

            def do_GET(self):
                if self.path.split('?', 1)[0] == '/sample.mp4':
                    if '?' in self.path and self.headers.get('X-AnimeBox-Fixture') != 'selected, alternate':
                        print('Protected test media rejected a missing or malformed header.', flush=True)
                        self.send_error(403)
                        return
                    content = fixture.read_bytes()
                    size = len(content)
                    requested = re.fullmatch(r'bytes=(\d+)-(\d*)', self.headers.get('Range', ''))
                    start = int(requested[1]) if requested else 0
                    end = min(size - 1, int(requested[2])) if requested and requested[2] else size - 1
                    if start >= size or end < start:
                        self.send_error(416)
                        return
                    body = content[start:end + 1]
                    self.send_response(206 if requested else 200)
                    self.send_header('Content-Type', 'video/x-matroska' if matroska else 'video/mp4')
                    self.send_header('Content-Length', str(len(body)))
                    self.send_header('Accept-Ranges', 'bytes')
                    if requested:
                        self.send_header('Content-Range', f'bytes {start}-{end}/{size}')
                    self.end_headers()
                    with contextlib.suppress(BrokenPipeError, ConnectionResetError):
                        self.wfile.write(body)
                    return
                if self.path != '/pairing':
                    self.send_error(404)
                    return
                body = json.dumps({'link': link, 'expectedAudioIndex': '1' if language_defaults else '0'}).encode()
                self.send_response(200)
                self.send_header('Content-Length', str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        def validate(source):
            if source != 'https://example.invalid/sample.mp4':
                raise ValueError('The fixture only serves its generated test clip.')

        def download(source, destination, cancelled, progress=None):
            validate(source)
            shutil.copyfile(fixture, destination)

        @contextlib.contextmanager
        def source_request(source, headers, **_options):
            validate(source)
            match = re.fullmatch(r'bytes=(\d+)-(\d+)', headers.get('Range', ''))
            start, end = map(int, match.groups())
            data = fixture.read_bytes()
            class Response:
                status = 206
                body = io.BytesIO(data[start:end + 1])
                def getheader(self, name, default=None):
                    return {'Content-Range': f'bytes {start}-{end}/{len(data)}', 'ETag': '"fixture"'}.get(name, default)
                def read(self, amount): return self.body.read(amount)
            class Connection: sock = None
            yield Response(), source, Connection()

        control = ThreadingHTTPServer(('127.0.0.1', 47990), Control)
        with patch.object(pc, 'public_source', side_effect=validate), patch.object(pc, 'source_request', side_effect=source_request), patch.object(pc, 'download_source', side_effect=download), patch.object(pc.Companion, 'check_space'), patch.object(pc.Session, 'segment', segment):
            threading.Thread(target=api.serve_forever, daemon=True).start()
            print('Local simulator fixture ready (software transport test only).', flush=True)
            try:
                control.serve_forever()
            except KeyboardInterrupt:
                pass
            finally:
                api.shutdown()
                api.server_close()
                control.server_close()
                if app.session:
                    app.session.stop()


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument("--intro-ui", action="store_true")
    parser.add_argument("--tracks-ui", action="store_true")
    parser.add_argument("--matroska", action="store_true")
    parser.add_argument("--opus", action="store_true")
    parser.add_argument("--language-defaults", action="store_true")
    options = parser.parse_args()
    main(options.intro_ui, options.tracks_ui, options.matroska, options.opus, options.language_defaults)
