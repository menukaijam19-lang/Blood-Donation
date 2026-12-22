# Blood Bank

A blood donation system: donors register, people in need post requests, and the bank matches compatible eligible donors and tracks stock.

## Run
```bash
npm start        # http://localhost:3000
npm run dev      # restarts on file changes
```
Needs Node 22.5+ (uses the built-in `node:sqlite`, no `npm install` required).
Data is saved in `data/bloodbank.db`. Delete that file to start fresh (sample data is added only to an empty database).

## Features
- **Donor registry** – name, phone, email, blood group, gender, date of birth, weight, district/address, last donation, medical notes, emergency contact, availability, consent. Search, filter, edit, delete, export CSV.
- **Eligibility** – age 18–65, weight ≥ 45 kg, 90 days between donations (120 for women). Shows the next eligible date.
- **Find blood** – pick the patient's group; lists every compatible donor (e.g. A+ can receive A+, A-, O+, O-) with a call link, plus units in stock.
- **Requests** – patient, group, units, component, hospital, urgency, needed-by date. Ranks matching donors (same group and district first), records donations against a request, or issues units from stock (O- kept for last). Progress and status update automatically.
- **Stock** – every donation adds a unit that expires after 35 days; first-to-expire is issued first; expiring/expired lots are flagged.
- **Dashboard** – donors, eligible today, active/critical requests, stock by group, donors by group.
