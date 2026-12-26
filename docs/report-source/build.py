import html, re, subprocess, sys, os
from pathlib import Path

HERE = Path(__file__).parent
PROJ = Path.home() / "Documents/bloodbank"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
src = (HERE / "report.html").read_text()

# ---------- code snippets ----------
def lines(rel):
    return (PROJ / rel).read_text().split("\n")

def snip(rel, start, count=None, end=None):
    L = lines(rel)
    i = next(k for k, l in enumerate(L) if l.startswith(start) or l.strip().startswith(start))
    if end is not None:
        j = next(k for k in range(i, len(L)) if L[k].startswith(end))
        out = L[i:j + 1]
    else:
        out = L[i:i + count]
    return "<pre>" + html.escape("\n".join(out).rstrip()) + "</pre>"

S = {
    "rules": snip("backend/core.js", "const GROUPS =", 7),
    "elig": snip("backend/core.js", "function eligibility(d)", 13),
    "auth": "",
    "mask": snip("backend/core.js", "const maskName", 4),
    "issue": snip("backend/core.js", "route('POST', '/api/requests/:id/issue'", None, "});"),
    "worker": snip("backend/worker.js", "// Blood Bank API", 27),
    "dart": snip("app/lib/api.dart", "Future<dynamic> _send(", 31),
    "main": snip("app/lib/main.dart", "Future<void> main()", 5) ,
    "google": snip("backend/core.js", "async function verifyGoogle(", None, "}"),
    "push": snip("backend/core.js", "async function sendPush(userId", None, "}"),
    "pushapp": snip("app/lib/push.dart", "  Future<bool> register()", None, "  }"),
    "alert": "",
    "confirm": snip("backend/core.js", "async function answerDonation(", None, "}"),
    "schema": "<pre>" + html.escape((PROJ / "backend/schema.sql").read_text().rstrip()) + "</pre>",
}
# auth: token signing up to publicUser (includes the staff-by-email check)
L = lines("backend/core.js")
i = next(k for k, l in enumerate(L) if l.startswith("function signToken(user)"))
j = next(k for k, l in enumerate(L) if l.startswith("const publicUser"))
S["auth"] = "<pre>" + html.escape("\n".join(L[i:j]).rstrip()) + "</pre>"
# alerts: matchingDonors + alertDonors
i = next(k for k, l in enumerate(L) if l.startswith("async function matchingDonors("))
j = next(k for k, l in enumerate(L) if l.startswith("// ---------- Donation tracking"))
S["alert"] = "<pre>" + html.escape("\n".join(L[i:j]).rstrip()) + "</pre>"
# main.dart: main() + the login gate at the end of build()
M = lines("app/lib/main.dart")
a = next(k for k, l in enumerate(M) if l.startswith("Future<void> main()"))
b = next(k for k, l in enumerate(M) if "home: ListenableBuilder(" in l)
S["main"] = "<pre>" + html.escape("\n".join(M[a:a + 6] + ["// ... theme setup omitted ..."] + M[b:b + 17])) + "</pre>"
for k, v in S.items():
    src = src.replace(f"@@SNIP_{k}@@", v)

# ---------- schema tables ----------
DESC = {
 "users": ("Accounts of everyone who logs in", {
   "id": "Unique account number", "full_name": "User's full name", "phone": "Login phone number (one account per phone)",
   "password_hash": "Not used since v1.6 (Google login only); always empty",
   "google_sub": "Google account ID for Google sign-in (one account per Google ID)", "email": "E-mail from Google",
   "address": "District and area given when completing a Google sign-up", "role": "'user' or 'admin' (staff)",
   "mode": "How the user uses the app: patient (I need blood), donor or both; empty until chosen", "created_at": "When the account was created"}),
 "donors": ("Donor profiles", {
   "id": "Unique donor number", "user_id": "Linked account (one profile per user); empty if staff registered the donor",
   "full_name": "Donor's full name (shown masked to others)", "phone": "Contact number, shared only with consent", "email": "Optional e-mail",
   "blood_group": "One of the 8 ABO/Rh groups", "gender": "Male, Female or Other (sets the donation gap)", "dob": "Date of birth (for age)",
   "weight_kg": "Body weight in kg", "district": "One of the 77 districts", "address": "Optional address", "last_donation": "Date of last donation (for the gap)",
   "medical_notes": "Notes for staff only", "emergency_contact": "Optional emergency contact", "available": "Donor is willing to donate now",
   "consent": "Donor agreed to be listed", "created_at": "When the profile was created"}),
 "requests": ("Requests for blood", {
   "id": "Unique request number", "user_id": "Account that posted the request", "patient_name": "Patient's name (masked to others)",
   "blood_group": "Patient's blood group", "units": "Units needed (1–20)", "component": "Whole blood, plasma, platelets, etc.", "hospital": "Hospital name",
   "district": "District of the hospital", "contact_name": "Family contact person", "contact_phone": "Family phone (private)",
   "urgency": "Normal, Urgent or Critical", "needed_by": "Date by which blood is needed", "reason": "Optional reason / notes",
   "status": "Open, Partially fulfilled, Fulfilled or Cancelled", "created_at": "When the request was posted",
   "alerted": "Number of matching donors who got a push alert when it was posted"}),
 "request_responses": ("A donor offering to help on a request", {
   "id": "Unique number", "request_id": "The request", "donor_id": "The donor who offered (once per request)", "message": "Optional message", "created_at": "When the offer was made",
   "family_said": "Family's answer: did this donor give blood? (yes / no)", "donor_said": "Donor's own answer (yes / no)",
   "donation_id": "The recorded donation, once both said yes or staff confirmed"}),
 "donations": ("Donations recorded by staff or confirmed by family and donor", {
   "id": "Unique number", "donor_id": "Donor who gave blood", "request_id": "Request it was given for (optional)", "donated_on": "Date of donation",
   "units": "Units donated", "location": "Where it was collected", "hemoglobin": "Haemoglobin reading (optional)", "recorded_by": "Staff member who recorded it (empty when family and donor confirmed)", "created_at": "When it was recorded",
   "verified": "'staff' or 'family+donor' (confirmed by both sides)"}),
 "stock_lots": ("Blood units held in stock, one row per lot", {
   "id": "Unique lot number", "blood_group": "Group of the units", "units": "Units left in the lot", "collected_on": "Collection date",
   "expires_on": "Expiry date (collection + 35 days)", "source": "Where the lot came from", "donation_id": "Donation that created it (optional)", "discarded": "Removed from use (expired or unsafe)"}),
 "stock_issues": ("Units given from stock to a request", {
   "id": "Unique number", "request_id": "Request that received the units", "lot_id": "Lot the units came from", "blood_group": "Group issued",
   "units": "Units issued", "issued_by": "Staff member", "issued_at": "When the units were issued"}),
 "push_tokens": ("Phones that receive push notifications", {
   "token": "Firebase Cloud Messaging registration token of one installed app", "user_id": "User logged in on that phone",
   "updated_at": "When the phone last sent its token"}),
 "donor_asks": ("A user asking one donor to donate", {
   "id": "Unique number", "requester_id": "User who asked", "donor_id": "Donor who was asked", "request_id": "Linked request (optional)",
   "message": "Where and when blood is needed", "status": "Pending, Accepted, Declined or Cancelled", "created_at": "When the ask was sent", "responded_at": "When the donor answered"}),
}
schema = (PROJ / "backend/schema.sql").read_text()
blocks = re.findall(r"CREATE TABLE IF NOT EXISTS (\w+) \((.*?)\n\);", schema, re.S)
added = {}
for t, col, rest in re.findall(r"ALTER TABLE (\w+) ADD COLUMN IF NOT EXISTS (\w+) (.*?);", schema):
    added.setdefault(t, []).append(f"  {col} {rest}")
blocks = [(n, b + "".join("\n" + c + "," for c in added.get(n, []) if not re.search(rf"^\s*{c.split()[0]}\s", b, re.M))) for n, b in blocks]
parts = []
for n, (name, body) in enumerate(blocks, 1):
    title, cols = DESC[name]
    rows = []
    for raw in body.strip().split("\n"):
        line = raw.strip().rstrip(",")
        if not line or line.startswith("--") or line.upper().startswith("UNIQUE"):
            continue
        m = re.match(r"(\w+)\s+([A-Z]+(?:\(\d+(?:,\d+)?\))?)\s*(.*)", line)
        col, typ, rest = m.groups()
        rest = re.sub(r"CHECK \(.*\)", "CHECK", rest)
        rest = rest.replace("REFERENCES ", "FK → ").replace("PRIMARY KEY", "PK")
        rest = re.sub(r"ON DELETE (SET NULL|CASCADE)", "", rest).strip()
        rest = re.sub(r"\s+", " ", rest).replace("DEFAULT now()", "DEFAULT now")
        rows.append(f"<tr><td><b>{col}</b></td><td>{typ}</td><td>{html.escape(rest)}</td><td>{html.escape(cols.get(col, ''))}</td></tr>")
    extra = re.search(r"UNIQUE \(([^)]*)\)", body)
    note = f"<tr><td colspan='4'><i>Unique ({extra.group(1)})</i></td></tr>" if extra else ""
    parts.append(f"""<h3>4.2.{n} Table: {name}</h3>
<table><thead><tr><th style="width:21%">Column</th><th style="width:17%">Type</th><th style="width:26%">Constraints</th><th>Description</th></tr></thead>
<tbody>{''.join(rows)}{note}</tbody></table>
<p class="cap">@@TAB_db_{name}@@ {name}: {title}</p>""")
src = src.replace("@@SCHEMA_TABLES@@", "\n".join(parts))

# ---------- API table ----------
API = [
 ("Auth & account", [
  ("GET", "/api/health", "Public", "Check API and database"),
  ("GET", "/api/meta", "Public", "Blood groups, compatibility, rules"),
  ("POST", "/api/auth/register", "Public", "Removed (v1.6): tells old app versions to update"),
  ("POST", "/api/auth/login", "Public", "Removed (v1.6): tells old app versions to update"),
  ("POST", "/api/auth/google", "Public", "Google sign-in: log in, or start sign-up"),
  ("POST", "/api/auth/google/complete", "Public*", "Finish Google sign-up (name, phone, address)"),
  ("POST", "/api/me/google", "User", "Connect a Google account"),
  ("GET", "/api/me", "User", "Own account, donor profile, donations to confirm"),
  ("PUT", "/api/me/mode", "User", "Choose: I need blood, I want to donate, or both"),
  ("PUT", "/api/me/donor", "User", "Create or update own donor profile"),
  ("PATCH", "/api/me/donor/availability", "User", "Turn availability on or off"),
  ("PUT", "/api/me/push-token", "User", "Save this phone's notification token"),
  ("DELETE", "/api/me/push-token?token=", "User", "Stop notifications on this phone"),
  ("DELETE", "/api/me/donor", "User", "Remove own donor profile"),
  ("DELETE", "/api/me", "User", "Delete own account and data")]),
 ("Donors & asks", [
  ("GET", "/api/donors", "User", "Search donors (masked for non-staff)"),
  ("GET", "/api/donors/:id", "Staff", "Full donor record with history"),
  ("POST", "/api/donors", "Staff", "Register a donor"),
  ("PUT", "/api/donors/:id", "Staff", "Edit a donor"),
  ("DELETE", "/api/donors/:id", "Staff", "Delete a donor"),
  ("POST", "/api/donors/:id/ask", "User", "Ask a donor to donate"),
  ("GET", "/api/asks", "User", "Incoming and sent asks"),
  ("POST", "/api/asks/:id/accept", "Donor", "Accept, share contacts"),
  ("POST", "/api/asks/:id/decline", "Donor", "Decline an ask"),
  ("DELETE", "/api/asks/:id", "User", "Cancel own pending ask")]),
 ("Requests", [
  ("GET", "/api/requests", "User", "List and filter requests"),
  ("POST", "/api/requests", "User", "Post a blood request and alert matching donors"),
  ("GET", "/api/requests/:id", "User", "Details, offers, matching donors"),
  ("POST", "/api/requests/:id/respond", "Donor", "Offer to help"),
  ("DELETE", "/api/requests/:id/respond", "Donor", "Withdraw offer"),
  ("POST", "/api/requests/:id/responses/:donor/donated", "Owner/Staff", "Family (or staff): this donor gave blood / did not"),
  ("POST", "/api/requests/:id/donated", "Donor", "Donor: I donated / I did not"),
  ("PATCH", "/api/requests/:id/status", "Owner/Staff", "Change status"),
  ("POST", "/api/requests/:id/issue", "Staff", "Issue units from stock")]),
 ("Stock, donations & staff", [
  ("GET", "/api/stats", "Public", "Dashboard numbers and stock"),
  ("POST", "/api/donations", "Staff", "Record a donation (adds stock)"),
  ("GET", "/api/donations", "Staff", "All donations and how each was confirmed"),
  ("GET", "/api/stock", "Staff", "Stock lots"),
  ("POST", "/api/stock", "Staff", "Add a stock lot"),
  ("DELETE", "/api/stock/:id", "Staff", "Discard a lot"),
  ("GET", "/api/users?q=", "Staff", "Search accounts by name, phone or e-mail"),
  ("PATCH", "/api/users/:id/role", "Staff", "Make or remove staff")]),
]
rows = []
for grp, items in API:
    rows.append(f"<tr><td colspan='4' style='background:#f6eaea'><b>{grp}</b></td></tr>")
    for m, p, who, d in items:
        rows.append(f"<tr><td><b>{m}</b></td><td><code>{html.escape(p)}</code></td><td>{who}</td><td>{d}</td></tr>")
src = src.replace("@@API_TABLE@@", f"""<table><thead><tr><th style="width:11%">Method</th><th style="width:40%">Endpoint</th><th style="width:13%">Access</th><th>Purpose</th></tr></thead>
<tbody>{''.join(rows)}</tbody></table><p class="cap">@@TAB_api@@ REST API endpoints ({sum(len(i) for _, i in API)} routes; * needs the sign-up token)</p>""")

# ---------- integration tests (v1.7) ----------
INTEG = [
 ("Normal A+ request in Kathmandu", "Alert only nearby compatible eligible donors (2)"),
 ("Same request, saved row", "requests.alerted = 2"),
 ("Critical A+ request", "Alert donors in all districts (3, incl. Pokhara)"),
 ("AB- request in Chitwan, no donor there", "Widen to other districts (O- donor only)"),
 ("Needed-by date 5 days ago", "400, refused"),
 ("Find donors for AB+ patient", "Account in 'I need blood' mode is not listed"),
 ("Requests 'for me' as an A+ donor", "Only groups the donor can give to"),
 ("Another user confirms a donor on my request", "403"),
 ("Family says the donor gave blood", "Status 'waiting' for the donor"),
 ("Donor opens Home (/api/me)", "One 'did you donate?' item"),
 ("Donor opens the request", "my_donation = family_said_yes"),
 ("Donor says yes", "Status 'recorded'"),
 ("Donation row", "verified = family+donor"),
 ("Donor's last donation", "Set to today (90-day pause)"),
 ("Request with 2 units after 1 donation", "Partially fulfilled"),
 ("Donor confirms the same donation again", "422, refused"),
 ("Donor's history and eligibility", "1 donation; not eligible now"),
 ("Second donor says yes first", "Status 'waiting' for the family"),
 ("Family opens Home", "One 'please confirm' item"),
 ("Family says no", "Shown as 'disputed'"),
 ("Staff confirms the disputed donation", "Status 'recorded'"),
 ("Donation row", "verified = staff"),
 ("Request after 2 of 2 units", "Fulfilled (closes itself)"),
 ("PUT /api/me/mode with 'boss'", "400, refused"),
 ("PUT /api/me/mode with 'both'", "Mode saved"),
 ("Account search as a normal user", "403"),
 ("Account search 'ram' as staff", "1 account: Ram Thapa"),
 ("Old phone lookup used by app 1.6", "Still returns the account"),
 ("Staff donation list", "2 donations with patient names"),
 ("Donation list as a normal user", "403"),
 ("Donor profile with age 17", "400, 'at least 18'"),
 ("Public stats", "Counts 2 donations"),
 ("Old phone login route", "410, removed"),
]
src = src.replace("@@INTEG_TABLE@@", '<table><thead><tr><th style="width:7%">ID</th><th>Test</th><th style="width:36%">Expected and actual result</th><th style="width:8%">Status</th></tr></thead><tbody>'
    + "".join(f"<tr><td>I{n}</td><td>{html.escape(t)}</td><td>{html.escape(e)}</td><td>Pass</td></tr>" for n, (t, e) in enumerate(INTEG, 1)) + "</tbody></table>")

# ---------- numbering ----------
# chapter of each position
def chapter_at(pos):
    c = None
    for p, k in [(m.start(), m.group(1)) for m in re.finditer(r"@@KEY_(ch\d|appA|appB|ref)@@", src)]:
        if p <= pos: c = k
    return {"ch1": "1", "ch2": "2", "ch3": "3", "ch4": "4", "ch5": "5", "ch6": "6", "appA": "A", "appB": "B"}.get(c, "0")

counters, labels, lof, lot = {}, {}, [], []
def number(kind, word):
    global src
    out, last = [], 0
    for m in re.finditer(rf"@@{kind}_(\w+)@@", src):
        ch = chapter_at(m.start())
        counters[(kind, ch)] = counters.get((kind, ch), 0) + 1
        num = f"{ch}.{counters[(kind, ch)]}"
        labels[m.group(1)] = num
        # caption text = rest of paragraph
        end = src.find("</p>", m.end())
        text = re.sub(r"<[^>]+>", "", src[m.end():end]).strip()
        key = f"{kind}_{m.group(1)}"
        out.append(src[last:m.start()] + f'<span class="mk">@@KEY_{key}@@</span>{word} {num}:')
        last = m.end()
        (lof if word in ("Figure", "Listing") else lot).append((key, f"{word} {num}: {text}"))
    out.append(src[last:])
    src = "".join(out)
number("FIG", "Figure"); number("TAB", "Table"); number("CODE", "Listing")
src = re.sub(r"@@TABREF_(\w+)@@", lambda m: labels[m.group(1)], src)

# ---------- headings -> markers + TOC ----------
toc = [("abs", "Abstract", 1), ("toc", "Table of Contents", 1), ("lof", "List of Figures", 1), ("lot", "List of Tables", 1), ("abbr", "List of Abbreviations", 1)]
chap_titles = {"ch1": "Chapter 1: Introduction", "ch2": "Chapter 2: Background Study and Literature Review", "ch3": "Chapter 3: System Analysis",
               "ch4": "Chapter 4: System Design", "ch5": "Chapter 5: Implementation and Testing", "ch6": "Chapter 6: Conclusion and Future Recommendations",
               "ref": "References", "appA": "Appendix A: Setup and Deployment Guide", "appB": "Appendix B: Database Schema"}
out, last, hn = [], 0, 0
for m in re.finditer(r"@@KEY_(ch\d|ref|appA|appB)@@|<h([23])>(.*?)</h\2>", src):
    if m.group(1):
        toc.append((m.group(1), chap_titles[m.group(1)], 1)); continue
    if not chapter_at(m.start()).isdigit() and chapter_at(m.start()) not in ("A",):
        continue
    level = int(m.group(2)); text = re.sub(r"<[^>]+>", "", m.group(3))
    if level == 3 and text.startswith("4.2.") : pass
    hn += 1; key = f"h{hn}"
    toc.append((key, text, level))
    out.append(src[last:m.start()] + f'<span class="mk">@@KEY_{key}@@</span>')
    last = m.start()
out.append(src[last:]); src = "".join(out)

src = re.sub(r'</figure>\s*(<p class="cap">.*?</p>)', r'\1</figure>', src, flags=re.S)
src = re.sub(r'(<pre>(?:(?!</pre>).)*</pre>)\s*(<p class="codecap">.*?</p>)', lambda m: f'<div class="keep">{m.group(1)}{m.group(2)}</div>' if m.group(1).count("\\n") < 60 else m.group(0), src, flags=re.S)
src = re.sub(r'(<table>(?:(?!</table>).)*</table>)\s*(<p class="cap">.*?</p>)', lambda m: f'<div class="keep">{m.group(1)}{m.group(2)}</div>' if m.group(1).count("<tr") < 14 else m.group(0), src, flags=re.S)

def render(doc, pdf):
    p = HERE / "_tmp.html"; p.write_text(doc)
    subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--no-pdf-header-footer", "--no-sandbox",
                    f"--print-to-pdf={pdf}", "--virtual-time-budget=5000", p.as_uri()], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

def fill(doc, pages):
    body_start = pages.get("ch1", 99)
    def label(k):
        if k not in pages: return "?"
        n = pages[k]
        if n >= body_start: return str(n - body_start + 1)
        roman = ["", "i", "ii", "iii", "iv", "v", "vi", "vii", "viii", "ix", "x", "xi", "xii", "xiii", "xiv", "xv"]
        return roman[n] if n < len(roman) else str(n)
    def entries(items, cls):
        return "".join(f'<div class="{cls(l)}"><span class="t">{html.escape(t)}</span><span class="dots"></span><span class="n">{label(k)}</span></div>' for k, t, l in items)
    doc = doc.replace("@@TOC@@", entries(toc, lambda l: f"l{l}"))
    doc = doc.replace("@@LOF@@", entries([(k, t, 2) for k, t in lof], lambda l: "l0"))
    doc = doc.replace("@@LOT@@", entries([(k, t, 2) for k, t in lot], lambda l: "l0"))
    return doc

from pypdf import PdfReader
pdf1 = HERE / "_pass1.pdf"
render(fill(src, {}), pdf1)
pages = {}
for i, pg in enumerate(PdfReader(str(pdf1)).pages):
    for k in re.findall(r"@@KEY_(\w+?)@@", pg.extract_text() or ""):
        pages.setdefault(k, i)
missing = [k for k, _, _ in toc if k not in pages] + [k for k, _ in lof + lot if k not in pages]
print("pages:", len(PdfReader(str(pdf1)).pages), "ch1 at", pages.get("ch1"), "missing:", missing)

final = fill(src, pages)
final = re.sub(r'<span class="mk">@@KEY_\w+?@@</span>', "", final)
pdf2 = HERE / "_pass2.pdf"
render(final, pdf2)
(HERE / "final.html").write_text(final)
import json; json.dump({"body_start": pages.get("ch1")}, open(HERE / "_meta.json", "w"))

# ---------- page numbers + save ----------
import io
from pypdf import PdfWriter
from reportlab.pdfgen import canvas
body = pages.get("ch1")
roman = ["", "i","ii","iii","iv","v","vi","vii","viii","ix","x","xi","xii","xiii","xiv","xv"]
w = PdfWriter(clone_from=str(pdf2)); mm = 72 / 25.4
for i, pg in enumerate(w.pages):
    if i == 0: continue
    label = str(i - body + 1) if i >= body else roman[i]
    W, H = float(pg.mediabox.width), float(pg.mediabox.height)
    buf = io.BytesIO(); c = canvas.Canvas(buf, pagesize=(W, H)); c.setFont("Times-Roman", 11)
    c.drawCentredString((30 * mm + (W - 22 * mm)) / 2, 13 * mm, label); c.save()
    buf.seek(0); pg.merge_page(PdfReader(buf).pages[0])
w.add_metadata({"/Title": "Blood Bank: A Mobile Blood Donation and Management System - Final Year Project Report"})
OUT = PROJ / "Blood-Bank-Final-Year-Report.pdf"
w.write(str(OUT)); print("saved", OUT, len(w.pages), "pages")
