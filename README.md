# Safe-Shelter Connect – Backend & Database

FastAPI backend + MySQL database for managing regroupment zones and emergency stocks after an earthquake in Souss-Massa.



## What this repo contains

- **database/** – SQL scripts to create the `safe_shelter_connect` database, tables, triggers, stored procedures, views and sample data.
- **app/** – FastAPI backend (Python) exposing REST endpoints for dashboard, zones, stocks and distributions.
- **requirements.txt** – Python dependencies for the backend.



## How to set up the database

1. Start MySQL 8 locally.
2. From the project root, run:
   ```bash
   mysql -u root -p < database/safe_shelter_connect.sql
   ```
3. Verify basic queries (optional):
   ```sql
   USE safe_shelter_connect;
   SELECT * FROM v_dashboard_zones;
   CALL sp_capacite_zones();
   CALL sp_stocks_zone(0);
   ```



## How to configure the backend

1. Create a `.env` file in the project root:
   ```env
   DB_HOST=127.0.0.1
   DB_PORT=3306
   DB_USER=root
   DB_PASSWORD=yourpassword
   DB_NAME=safe_shelter_connect
   API_HOST=0.0.0.0
   API_PORT=8000
   ```
2. (Optional) In `app/auth.py`, define demo API keys and roles:
   ```python
   ROLE_BY_API_KEY = {
       "COORD_KEY_DEMO": "coordinateur",
   }
   ```



## How to run the backend

1. Activate the virtualenv in this folder.
2. Install dependencies:
   ```bash
   pip install -r requirements.txt
   ```
3. Start the API (example):
   ```bash
   uvicorn app.main:app --reload --host 127.0.0.1 --port 8000
   ```
4. Open the interactive docs in your browser:
   - http://127.0.0.1:8000/docs



## How to quickly test

- `GET /health` – check service is up.
- `GET /dashboard/zones` – overview of zones and stocks.
- `GET /zones/capacity` – capacity stats per zone.
- `GET /stocks` – all stocks across zones.
- `POST /stocks/reapprovisionner` – requires header `X-API-Key: COORD_KEY_DEMO`.
- `POST /distributions` – create a distribution and trigger stock deduction.

These are enough to show a working DB + backend to your team; frontend can be added later as a separate project using these endpoints.
