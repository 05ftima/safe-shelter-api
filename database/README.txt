Safe-Shelter Connect — database files
=====================================

1) Save your full MySQL script here (any name is fine), for example:
   init.sql   OR   safe_shelter_connect.sql

2) Create the database IN MYSQL (the Python app does not run this file for you):
   - Start MySQL in XAMPP Control Panel
   - Open phpMyAdmin → tab "Importer" / Import
   - Choose your .sql file → Execute
   OR paste the script in the SQL tab and run it

3) Tell the API how to connect:
   - Copy ..\.env.example to ..\.env (in the project root)
   - Adjust DB_USER / DB_PASSWORD if your XAMPP MySQL user is not root with empty password

4) Start the API from the project root:
   python -m uvicorn app.main:app --reload --host 127.0.0.1 --port 8000

The "app" folder is enough for code; you still need: MySQL running + script executed once + .env file.


