"""A CalDAV client for any server: calendars, events in a range, adding and deleting, and task lists with
their open tasks, adding and completing.

The source gives the address, the Authorization header and how its calendars are found; a server that
expands repeating events itself is asked to, others get them expanded here.
"""

import datetime
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from xml.sax.saxutils import escape

import icalendar

from .core import (
    CalendarError,
    complete,
    describe,
    describe_task,
    document_of,
    fill_task,
    occurrences,
    without_occurrence,
)

DAV = "DAV:"
CALDAV = "urn:ietf:params:xml:ns:caldav"
APPLE = "http://apple.com/ns/ical/"
NS = {"d": DAV, "c": CALDAV, "a": APPLE}
TIMEOUT = 15
XML = "application/xml; charset=utf-8"
ICS = "text/calendar; charset=utf-8"


DEFAULT_PORTS = {"http": 80, "https": 443}


def origin(address: str) -> tuple[str, str, int | None]:
    """The scheme, host and port of an address, which a request may not leave; a port left out is the
    scheme's own, so https://host/ and https://host:443/ are the same server."""
    parts = urllib.parse.urlsplit(address)
    scheme = parts.scheme.lower()
    return scheme, parts.hostname or "", parts.port or DEFAULT_PORTS.get(scheme)


def parsed(reply: bytes) -> ET.Element:
    """A server's XML reply as a tree. Expat refuses the entity expansion attacks (billion laughs) and
    ElementTree never loads an external entity, so no defusedxml is needed for a server's reply."""
    return ET.fromstring(reply)  # noqa: S314


class SameServerRedirects(urllib.request.HTTPRedirectHandler):
    """Follows a redirect only on the same server over the same scheme: the Authorization header goes with
    it, so a redirect elsewhere, or to plain http, is an error rather than a leaked password."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if origin(newurl) != origin(req.full_url):
            return None
        return super().redirect_request(req, fp, code, msg, headers, newurl)


class CalDAV:
    """Requests to one CalDAV server for one account."""

    def __init__(
        self, base: str, authorization: str, account: str, rejected: str
    ) -> None:
        """
        base           the server's address; paths are resolved against it
        authorization  the Authorization header
        account        the account's key, which the shell keeps calendars under
        rejected       the message for a refused login
        """
        self.base = base.rstrip("/") + "/"
        self.authorization = authorization
        self.account = account
        self.rejected = rejected
        self.opener = urllib.request.build_opener(SameServerRedirects)

    def url(self, href: str) -> str:
        """Returns the absolute address of a path on the server. A reply names paths, and an address it names
        elsewhere is refused: the Authorization header goes with every request."""
        address = urllib.parse.urljoin(self.base, href)
        if origin(address) != origin(self.base):
            raise CalendarError(5, f"{href}: not on {self.base}")
        return address

    def request(
        self,
        method: str,
        href: str,
        body: bytes | None = None,
        headers: dict[str, str] | None = None,
    ) -> tuple[int, bytes, dict[str, str]]:
        """Sends a request and returns the status, body and headers."""
        # url() keeps every request on the server's own scheme and host.
        request = urllib.request.Request(  # noqa: S310
            self.url(href),
            data=body,
            method=method,
            headers={
                "Authorization": self.authorization,
                "User-Agent": "HyprDora",
                **(headers or {}),
            },
        )
        try:
            with self.opener.open(request, timeout=TIMEOUT) as response:
                return response.status, response.read(), dict(response.headers)
        except urllib.error.HTTPError as error:
            if error.code == 401:
                raise CalendarError(3, self.rejected) from error
            raise CalendarError(5, f"{method} {href}: HTTP {error.code}") from error
        except (urllib.error.URLError, TimeoutError, OSError) as error:
            raise CalendarError(4, f"{self.base}: {error}") from error

    def calendars(self, home: str, component: str = "VEVENT") -> list[dict]:
        """Lists the calendars in a home that hold a kind of entry: VEVENT for events, VTODO for tasks."""
        body = b"""<?xml version="1.0"?>
<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/">
  <d:prop><d:resourcetype/><d:displayname/><a:calendar-color/>
    <c:supported-calendar-component-set/><d:current-user-privilege-set/></d:prop>
</d:propfind>"""
        _, reply, _ = self.request(
            "PROPFIND", home, body, {"Depth": "1", "Content-Type": XML}
        )
        result = []
        for response in parsed(reply).findall("d:response", NS):
            prop = response.find("d:propstat/d:prop", NS)
            if prop is None or prop.find("d:resourcetype/c:calendar", NS) is None:
                continue
            components = [
                c.get("name")
                for c in prop.findall("c:supported-calendar-component-set/c:comp", NS)
            ]
            if components and component not in components:
                continue
            privileges = {
                p.tag.split("}")[-1]
                for p in prop.findall("d:current-user-privilege-set/d:privilege/*", NS)
            }
            color = (prop.findtext("a:calendar-color", "", NS) or "")[:7]
            result.append(
                {
                    "href": response.findtext("d:href", "", NS),
                    "name": prop.findtext("d:displayname", "", NS) or "",
                    "color": color,
                    "writable": bool(privileges & {"write", "write-content", "all"}),
                    "account": self.account,
                }
            )
        return result

    def events(
        self,
        calendar: dict,
        start: datetime.datetime,
        end: datetime.datetime,
        server_expands: bool,
    ) -> list[dict]:
        """Reads a calendar's events in a range, with repeating events expanded by the server or here."""
        stamp = "%Y%m%dT%H%M%SZ"
        begin = start.astimezone(datetime.UTC).strftime(stamp)
        finish = end.astimezone(datetime.UTC).strftime(stamp)
        expand = f'<c:expand start="{begin}" end="{finish}"/>' if server_expands else ""
        body = f"""<?xml version="1.0"?>
<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
  <d:prop><d:getetag/><c:calendar-data>{expand}</c:calendar-data></d:prop>
  <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">
    <c:time-range start="{begin}" end="{finish}"/></c:comp-filter></c:comp-filter></c:filter>
</c:calendar-query>""".encode()
        _, reply, _ = self.request(
            "REPORT", calendar["href"], body, {"Depth": "1", "Content-Type": XML}
        )
        result = []
        for response in parsed(reply).findall("d:response", NS):
            data = response.findtext("d:propstat/d:prop/c:calendar-data", "", NS)
            if not data:
                continue
            href = response.findtext("d:href", "", NS)
            etag = response.findtext("d:propstat/d:prop/d:getetag", "", NS)
            document = icalendar.Calendar.from_ical(data)
            found = (
                document.walk("VEVENT")
                if server_expands
                else occurrences(document, start, end)
            )
            for event in found:
                result.append(describe(event, calendar, href, etag))
        return result

    def tasks(self, task_list: dict) -> list[dict]:
        """Reads a task list's tasks not yet done."""
        body = b"""<?xml version="1.0"?>
<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
  <d:prop><d:getetag/><c:calendar-data/></d:prop>
  <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VTODO">
    <c:prop-filter name="COMPLETED"><c:is-not-defined/></c:prop-filter></c:comp-filter></c:comp-filter></c:filter>
</c:calendar-query>"""
        _, reply, _ = self.request(
            "REPORT", task_list["href"], body, {"Depth": "1", "Content-Type": XML}
        )
        result = []
        for response in parsed(reply).findall("d:response", NS):
            data = response.findtext("d:propstat/d:prop/c:calendar-data", "", NS)
            if not data:
                continue
            href = response.findtext("d:href", "", NS)
            etag = response.findtext("d:propstat/d:prop/d:getetag", "", NS)
            for todo in icalendar.Calendar.from_ical(data).walk("VTODO"):
                if str(todo.get("status", "")).upper() in {"COMPLETED", "CANCELLED"}:
                    continue
                result.append(describe_task(todo, task_list, href, etag))
        return result

    def make_task_list(self, href: str, name: str) -> None:
        """Makes a calendar that holds only tasks, a task list."""
        body = f"""<?xml version="1.0"?>
<c:mkcalendar xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
  <d:set><d:prop><d:displayname>{escape(name)}</d:displayname>
    <c:supported-calendar-component-set><c:comp name="VTODO"/></c:supported-calendar-component-set>
  </d:prop></d:set>
</c:mkcalendar>""".encode()
        self.request("MKCALENDAR", href, body, {"Content-Type": XML})

    def change(self, href: str, etag: str, edit) -> None:
        """Changes a task with a function of its document, unless it changed since it was read."""
        _, body, headers = self.request("GET", href)
        current = headers.get("ETag") or headers.get("Etag") or etag
        if etag and current != etag:
            raise CalendarError(5, f"{href}: changed since it was read")
        document = icalendar.Calendar.from_ical(body)
        edit(document)
        self.request(
            "PUT", href, document.to_ical(), {"Content-Type": ICS, "If-Match": current}
        )

    def complete(self, href: str, etag: str) -> None:
        """Marks a task done, unless it changed since it was read."""
        self.change(href, etag, complete)

    def edit_task(self, href: str, etag: str, task: dict) -> None:
        """Sets a task's title, notes, dates and parent, unless it changed since it was read."""

        def fill(document: icalendar.Calendar) -> None:
            for todo in document.walk("VTODO"):
                fill_task(todo, task)

        self.change(href, etag, fill)

    def put(self, calendar: str, uid: str, entry: icalendar.Component) -> None:
        """Adds an event or a task to a calendar, failing rather than replacing one with the same name."""
        href = calendar.rstrip("/") + f"/{uid}.ics"
        self.request(
            "PUT",
            href,
            document_of(entry),
            {"Content-Type": ICS, "If-None-Match": "*"},
        )

    def delete(self, href: str, etag: str, occurrence: str = "") -> None:
        """Removes an event, or one occurrence of a repeating one, unless it changed since it was read.

        An occurrence is removed by an exception date on the series, given as its original start
        (an ISO date, or date and time in UTC).
        """
        if not occurrence:
            self.request("DELETE", href, None, {"If-Match": etag} if etag else {})
            return
        _, body, headers = self.request("GET", href)
        current = headers.get("ETag") or headers.get("Etag") or etag
        document = icalendar.Calendar.from_ical(body)
        without_occurrence(document, occurrence)
        self.request(
            "PUT", href, document.to_ical(), {"Content-Type": ICS, "If-Match": current}
        )

    def addresses(self, principal: str) -> list[str]:
        """The principal's own addresses, such as mailto:someone@example.com."""
        body = b"""<?xml version="1.0"?>
<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
  <d:prop><c:calendar-user-address-set/></d:prop>
</d:propfind>"""
        _, reply, _ = self.request(
            "PROPFIND", principal, body, {"Depth": "0", "Content-Type": XML}
        )
        return [
            href.text or ""
            for href in parsed(reply).iterfind(
                ".//c:calendar-user-address-set/d:href", NS
            )
        ]


def add_attendees(entry: icalendar.Event, organizer: str, attendees: list[str]) -> None:
    """Makes the account the organizer and invites the attendees; the server sends the invitations."""
    entry.add("organizer", organizer)
    for address in attendees:
        entry.add(
            "attendee",
            f"mailto:{address}",
            parameters={
                "ROLE": "REQ-PARTICIPANT",
                "PARTSTAT": "NEEDS-ACTION",
                "RSVP": "TRUE",
            },
        )
