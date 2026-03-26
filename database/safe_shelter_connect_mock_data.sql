-- SAFE-SHELTER CONNECT — Extra mock data and test scenarios (run after safe_shelter_connect.sql)

USE safe_shelter_connect;

-- =============================================================
--  PASSWORDS (bcrypt hash of "password123" for all test users)
--  In production, use sp_enregistrer_distribution + real hashes
-- =============================================================
-- UPDATE responsables SET mot_de_passe =
--   '$2b$12$EixZaYVK1fsbw1ZfbX3OXePaWxn96p36zLa5eWjnPt9S1UfKGlq5i'
-- WHERE email IN (
--    'karim.benali@safeshelter.ma',
--    'fatima.zahra@safeshelter.ma',
--    'youssef.idri@safeshelter.ma',
--    'sara.oukil@safeshelter.ma');

-- =============================================================
--  CASE 1 — Zone going from actif → plein → actif again
--  Tests: trg_update_zone_statut fires both ways
-- =============================================================

-- Fill Zone D to max (400) → trigger sets statut = 'plein'
UPDATE zones SET capacite_actuelle = 400 WHERE zone_id = 4;

-- Verify: SELECT statut FROM zones WHERE zone_id = 4; → should be 'plein'

-- Some people leave → trigger sets statut back to 'actif'
UPDATE zones SET capacite_actuelle = 380 WHERE zone_id = 4;

-- Verify: SELECT statut FROM zones WHERE zone_id = 4; → should be 'actif'

-- =============================================================
--  CASE 2 — Zone manually closed (ferme)
--  Tests: statut = 'ferme', excluded from sp_capacite_zones
-- =============================================================
UPDATE zones SET statut = 'ferme', notes = 'Fermée suite à instabilité du terrain'
WHERE zone_id = 5;

-- =============================================================
--  CASE 3 — Stock completely empty (quantite_disponible = 0)
--  Tests: v_alertes_stock shows niveau = 'epuise'
--         dashboard progress bar = 0%
-- =============================================================
UPDATE stocks SET quantite_disponible = 0
WHERE zone_id = 3 AND type_article = 'eau';

-- =============================================================
--  CASE 4 — Multiple distributions on the same zone (Zone A)
--  Tests: v_historique_distributions aggregates correctly
--         stock_logs builds up a real history
-- =============================================================

-- Distribution 3 — morning Zone A (small)
CALL sp_enregistrer_distribution(
    1, 2,
    '[{"stock_id":1,"qte":100,"benef":30},{"stock_id":3,"qte":2,"benef":30}]',
    'Distribution Zone A — après-midi'
);

-- Distribution 4 — Zone B medical focus
CALL sp_enregistrer_distribution(
    2, 3,
    '[{"stock_id":4,"qte":150,"benef":40},{"stock_id":6,"qte":2,"benef":40}]',
    'Distribution médicale Zone B'
);

-- Distribution 5 — Zone D large morning run
CALL sp_enregistrer_distribution(
    4, 1,
    '[{"stock_id":10,"qte":300,"benef":80},{"stock_id":11,"qte":8,"benef":80},{"stock_id":12,"qte":5,"benef":80}]',
    'Grande distribution Zone D — matin'
);

-- =============================================================
--  CASE 5 — Cancelled distribution
--  Tests: PUT /api/distributions/<id>/annuler
--         statut = 'annule' visible in history view
-- =============================================================

-- First insert a distribution, then cancel it
INSERT INTO distributions (zone_id, responsable_id, notes, statut)
VALUES (3, 1, 'Distribution Zone C — tentative annulée', 'en_cours');

-- Cancel it (simulate the API call)
UPDATE distributions
SET statut = 'annule'
WHERE zone_id = 3 AND statut = 'en_cours'
ORDER BY distribution_id DESC
LIMIT 1;

-- =============================================================
--  CASE 6 — Resupply operations (reappro)
--  Tests: sp_reapprovisionner_stock
--         stock_logs shows type_operation = 'reapprovisionnement'
--         stock_pct goes back up on dashboard
-- =============================================================

-- Restock Zone B kit_medical (was critical at 8 units)
CALL sp_reapprovisionner_stock(6, 40, 1);

-- Restock Zone C eau (was at 0 — epuise)
CALL sp_reapprovisionner_stock(7, 3000, 2);

-- Restock Zone A eau (getting lower after multiple distributions)
CALL sp_reapprovisionner_stock(1, 2000, 1);

-- =============================================================
--  CASE 7 — Mixed log history on one stock item (stock_id = 1)
--  Tests: GET /api/stocks/1/historique returns varied operations
--         Log shows: distribution → distribution → reappro → distribution
-- =============================================================

-- One more distribution on Zone A eau after the restock
CALL sp_enregistrer_distribution(
    1, 4,
    '[{"stock_id":1,"qte":50,"benef":15}]',
    'Distribution Zone A — soir'
);

-- =============================================================
--  CASE 8 — Insufficient stock error test
--  This is intentionally commented out — running it would
--  raise SQLSTATE 45000 and rollback. Uncomment to test the
--  trigger error handling in your backend (expect 422 response).
-- =============================================================

-- CALL sp_enregistrer_distribution(
--     3, 1,
--     '[{"stock_id":9,"qte":9999,"benef":10}]',
--     'TEST — should fail with stock insuffisant'
-- );

-- =============================================================
--  CASE 9 — Zone E reactivated (was set to 'ferme' in case 2)
--  Simulates a zone reopening mid-disaster
-- =============================================================
UPDATE zones
SET statut = 'actif', capacite_actuelle = 60,
    notes = 'Réouverte après inspection — capacité réduite à 100'
WHERE zone_id = 5;

UPDATE zones SET capacite_max = 100 WHERE zone_id = 5;

-- =============================================================
--  VERIFICATION QUERIES — uncomment to check each case
-- =============================================================

-- -- CASE 1: Zone D statut after capacity changes
-- SELECT zone_id, nom, capacite_actuelle, capacite_max, statut FROM zones WHERE zone_id = 4;

-- -- CASE 2: Zone E ferme then reactivated
-- SELECT zone_id, nom, statut, capacite_max, notes FROM zones WHERE zone_id = 5;

-- -- CASE 3: Empty stock visible in alerts
-- SELECT * FROM v_alertes_stock WHERE niveau = 'epuise';

-- -- CASE 4: Multiple distributions per zone
-- SELECT * FROM v_historique_distributions;

-- -- CASE 5: Cancelled distribution in history
-- SELECT distribution_id, zone_id, statut, notes FROM distributions WHERE statut = 'annule';

-- -- CASE 6: Restock in logs
-- SELECT * FROM stock_logs WHERE type_operation = 'reapprovisionnement';

-- -- CASE 7: Full mixed history for stock 1
-- SELECT * FROM stock_logs WHERE stock_id = 1 ORDER BY log_date;

-- -- FULL DASHBOARD CHECK
-- SELECT * FROM v_dashboard_zones;
-- SELECT * FROM v_alertes_stock;
-- CALL sp_capacite_zones();
-- CALL sp_stocks_zone(0);
