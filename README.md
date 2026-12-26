# Upravljanje apartmanima
Web aplikacija za upravitelja turističkog smještaja (kingdom.com.hr). Baza i prijava: Supabase. Objava: GitHub Actions šalje datoteke FTP-om na hosting.
- `index.html`: aplikacija; `config.js`: Supabase URL i javni ključ; `supabase.js`: biblioteka.
- `schema.sql`, `import-data.sql`: baza i početni podaci (pokreću se jednom u Supabase SQL Editoru).
- `gost.html`: javna stranica za goste (poveznica po apartmanu, `gost.html?k=...`) s informacijama i online prijavom gostiju za eVisitor; `drzave.js`: popis država (ISO alpha-3).
- `gosti.sql`: tablica `checkins` i funkcije `guest_info` / `guest_checkin` (pokreće se jednom u Supabase SQL Editoru).
- `vlasnik-blokade.sql`: zahtjevi vlasnika za blokadu termina (tablica `blockreq`; pokreće se jednom, nakon `vlasnik-vise.sql`).
