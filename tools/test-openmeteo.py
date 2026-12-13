"""Open-Meteo for tools/nested-test.sh with OPENMETEO: answers as the test's body asks, and notes each request.

Usage: test-openmeteo.py FOLDER, which holds
    answer  what to answer: a time zone such as Asia/Tokyo, an HTTP status such as 503, "slow ZONE" for the
            zone after a second and a half, "hang" for no answer, or "text ..." for a body of its own
    asked   the requests, a line for each: the answer, then the query
    port    the port it listens on, written once it does
"""

import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

FOLDER = Path(sys.argv[1])


def forecast(zone):
    """Returns a forecast of one day, with what the weather reads, and the zone."""
    current = {"temperature_2m": 20, "apparent_temperature": 19, "weather_code": 0, "is_day": 1, "wind_speed_10m": 5, "relative_humidity_2m": 50}
    daily = {"time": ["2026-01-01"], "weather_code": [0], "temperature_2m_max": [22], "temperature_2m_min": [12], "precipitation_probability_max": [0]}
    daily |= {"sunrise": ["2026-01-01T07:00"], "sunset": ["2026-01-01T16:00"]}
    return json.dumps({"timezone": zone, "current": current, "daily": daily})


class Handler(BaseHTTPRequestHandler):
    """Answers every GET as the answer file says."""

    def log_message(self, *_args):
        """Keeps the requests out of the test's output."""

    def do_GET(self):
        """Notes the request and answers it."""
        answer = (FOLDER / "answer").read_text().strip()
        with (FOLDER / "asked").open("a") as asked:
            asked.write(f"{answer}: {self.path.partition('?')[2]}\n")
        kind, _, rest = answer.partition(" ")
        status, body = 200, ""
        if kind == "hang":
            time.sleep(60)
            return
        if kind == "text":
            body = rest
        elif kind.isdigit():
            status = int(kind)
        elif kind == "slow":
            time.sleep(1.5)
            body = forecast(rest)
        else:
            body = forecast(answer)
        try:
            self.send_response(status)
            self.end_headers()
            self.wfile.write(body.encode())
        except OSError:
            pass  # The shell let the request go.


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
(FOLDER / "port").write_text(str(server.server_port))
server.serve_forever()
