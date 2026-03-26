-- SAFE-SHELTER CONNECT — Database schema, logic and sample data (MySQL 8.0)

DROP DATABASE IF EXISTS safe_shelter_connect;
CREATE DATABASE safe_shelter_connect CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE safe_shelter_connect;

-- ENUM-like fields for zone statut, type_article, role

-- =============================================================
--  TABLE 1 — RESPONSABLES
--  Operators / managers who oversee distributions
-- =============================================================
CREATE TABLE responsables (
    responsable_id   INT           NOT NULL AUTO_INCREMENT,
    nom_complet      VARCHAR(120)  NOT NULL,
    telephone        VARCHAR(20)   NOT NULL,
    email            VARCHAR(120)  UNIQUE,
    role             ENUM('coordinateur','logisticien','medecin','benevole') NOT NULL DEFAULT 'benevole',
    actif            BOOLEAN       NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (responsable_id)
);

-- =============================================================
--  TABLE 2 — ZONES
--  Shelter / regroupement zones around Agadir
-- =============================================================
CREATE TABLE zones (
    zone_id          INT           NOT NULL AUTO_INCREMENT,
    nom              VARCHAR(120)  NOT NULL,
    localisation     VARCHAR(255)  NOT NULL,          -- human-readable address
    latitude         DECIMAL(10,7) NOT NULL,
    longitude        DECIMAL(10,7) NOT NULL,
    capacite_max     INT           NOT NULL CHECK (capacite_max > 0),
    capacite_actuelle INT          NOT NULL DEFAULT 0 CHECK (capacite_actuelle >= 0),
    statut           ENUM('actif','plein','ferme') NOT NULL DEFAULT 'actif',
    responsable_id   INT,                             -- zone manager (optional FK)
    notes            TEXT,
    created_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (zone_id),
    CONSTRAINT fk_zone_responsable FOREIGN KEY (responsable_id)
        REFERENCES responsables(responsable_id) ON DELETE SET NULL
);

-- =============================================================
--  TABLE 3 — STOCKS
--  One row per (zone, type_article) — inventory per zone
-- =============================================================
CREATE TABLE stocks (
    stock_id             INT       NOT NULL AUTO_INCREMENT,
    zone_id              INT       NOT NULL,
    type_article         ENUM('eau','tente','kit_medical') NOT NULL,
    quantite_disponible  INT       NOT NULL DEFAULT 0 CHECK (quantite_disponible >= 0),
    quantite_initiale    INT       NOT NULL DEFAULT 0,   -- baseline for % calculations
    unite                VARCHAR(20) NOT NULL DEFAULT 'unité', -- ex: 'litre', 'unité'
    seuil_alerte         INT       NOT NULL DEFAULT 10,  -- triggers low-stock flag
    mis_a_jour           TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (stock_id),
    UNIQUE KEY uq_zone_article (zone_id, type_article),  -- one row per type per zone
    CONSTRAINT fk_stock_zone FOREIGN KEY (zone_id)
        REFERENCES zones(zone_id) ON DELETE CASCADE
);

-- =============================================================
--  TABLE 4 — DISTRIBUTIONS
--  One row per distribution event (linked to a zone)
-- =============================================================
CREATE TABLE distributions (
    distribution_id  INT           NOT NULL AUTO_INCREMENT,
    zone_id          INT           NOT NULL,
    responsable_id   INT           NOT NULL,
    date_distribution TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    statut           ENUM('en_cours','termine','annule') NOT NULL DEFAULT 'en_cours',
    notes            TEXT,
    created_at       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (distribution_id),
    CONSTRAINT fk_dist_zone FOREIGN KEY (zone_id)
        REFERENCES zones(zone_id) ON DELETE RESTRICT,
    CONSTRAINT fk_dist_responsable FOREIGN KEY (responsable_id)
        REFERENCES responsables(responsable_id) ON DELETE RESTRICT
);

-- =============================================================
--  TABLE 5 — DISTRIBUTION_ITEMS
--  Line items: what was distributed in each event
--  INSERT here → trigger fires → stock is auto-deducted
-- =============================================================
CREATE TABLE distribution_items (
    item_id              INT  NOT NULL AUTO_INCREMENT,
    distribution_id      INT  NOT NULL,
    stock_id             INT  NOT NULL,
    quantite_distribuee  INT  NOT NULL CHECK (quantite_distribuee > 0),
    nb_beneficiaires     INT  NOT NULL DEFAULT 1 CHECK (nb_beneficiaires >= 0),
    PRIMARY KEY (item_id),
    CONSTRAINT fk_item_distribution FOREIGN KEY (distribution_id)
        REFERENCES distributions(distribution_id) ON DELETE CASCADE,
    CONSTRAINT fk_item_stock FOREIGN KEY (stock_id)
        REFERENCES stocks(stock_id) ON DELETE RESTRICT
);

-- =============================================================
--  TABLE 6 — STOCK_LOGS
--  Audit trail — auto-populated by trigger, never written manually
-- =============================================================
CREATE TABLE stock_logs (
    log_id             INT       NOT NULL AUTO_INCREMENT,
    stock_id           INT       NOT NULL,
    distribution_id    INT,                          -- NULL for manual adjustments
    type_operation     ENUM('distribution','reapprovisionnement','ajustement') NOT NULL DEFAULT 'distribution',
    ancienne_quantite  INT       NOT NULL,
    nouvelle_quantite  INT       NOT NULL,
    delta              INT       NOT NULL,           -- negative = deducted, positive = added
    effectue_par       INT,                          -- responsable_id (optional)
    log_date           TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (log_id),
    CONSTRAINT fk_log_stock FOREIGN KEY (stock_id)
        REFERENCES stocks(stock_id) ON DELETE CASCADE,
    CONSTRAINT fk_log_distribution FOREIGN KEY (distribution_id)
        REFERENCES distributions(distribution_id) ON DELETE SET NULL,
    CONSTRAINT fk_log_responsable FOREIGN KEY (effectue_par)
        REFERENCES responsables(responsable_id) ON DELETE SET NULL
);

-- =============================================================
--  INDEXES — for dashboard queries (map, low stock, logs)
-- =============================================================
CREATE INDEX idx_zones_statut        ON zones(statut);
CREATE INDEX idx_zones_coords        ON zones(latitude, longitude);
CREATE INDEX idx_stocks_zone         ON stocks(zone_id);
CREATE INDEX idx_stocks_alerte       ON stocks(quantite_disponible, seuil_alerte);
CREATE INDEX idx_distributions_zone  ON distributions(zone_id);
CREATE INDEX idx_distributions_date  ON distributions(date_distribution);
CREATE INDEX idx_stock_logs_stock    ON stock_logs(stock_id);
CREATE INDEX idx_stock_logs_date     ON stock_logs(log_date);

-- =============================================================
--  TRIGGER 1 — trg_deduire_stock
--  Fires AFTER INSERT on distribution_items
--  → Deducts quantite_distribuee from the matching stock row
--  → Writes an entry in stock_logs
--  → Raises an error if stock would go negative
-- =============================================================
DELIMITER $$

CREATE TRIGGER trg_deduire_stock
AFTER INSERT ON distribution_items
FOR EACH ROW
BEGIN
    DECLARE v_ancienne_qte   INT;
    DECLARE v_nouvelle_qte   INT;
    DECLARE v_responsable_id INT;

    -- Fetch current stock level
    SELECT quantite_disponible INTO v_ancienne_qte
    FROM stocks
    WHERE stock_id = NEW.stock_id
    FOR UPDATE;  -- row-level lock for concurrency safety

    -- Guard: prevent negative stock
    IF v_ancienne_qte < NEW.quantite_distribuee THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Stock insuffisant pour cette distribution.';
    END IF;

    SET v_nouvelle_qte = v_ancienne_qte - NEW.quantite_distribuee;

    -- Deduct stock
    UPDATE stocks
    SET quantite_disponible = v_nouvelle_qte
    WHERE stock_id = NEW.stock_id;

    -- Fetch responsible from parent distribution
    SELECT responsable_id INTO v_responsable_id
    FROM distributions
    WHERE distribution_id = NEW.distribution_id;

    -- Write audit log
    INSERT INTO stock_logs (
        stock_id, distribution_id, type_operation,
        ancienne_quantite, nouvelle_quantite, delta, effectue_par
    ) VALUES (
        NEW.stock_id, NEW.distribution_id, 'distribution',
        v_ancienne_qte, v_nouvelle_qte,
        -NEW.quantite_distribuee, v_responsable_id
    );
END$$

-- =============================================================
--  TRIGGER 2 — trg_update_zone_statut
--  Fires BEFORE UPDATE on zones (capacite_actuelle)
--  → Adjusts NEW.statut to 'plein' or back to 'actif' without
--    issuing a nested UPDATE on the same table (avoids error 1442)
-- =============================================================
CREATE TRIGGER trg_update_zone_statut
BEFORE UPDATE ON zones
FOR EACH ROW
BEGIN
    -- Do not override manual closure
    IF NEW.statut = 'ferme' THEN
        LEAVE BEGIN;
    END IF;

    IF NEW.capacite_actuelle >= NEW.capacite_max THEN
        SET NEW.statut = 'plein';
    ELSEIF NEW.capacite_actuelle < NEW.capacite_max AND OLD.statut = 'plein' THEN
        SET NEW.statut = 'actif';
    END IF;
END$$

-- =============================================================
--  TRIGGER 3 — trg_log_stock_ajustement
--  Fires AFTER UPDATE on stocks
--  → Logs any manual adjustment of quantite_disponible into stock_logs
--    (reapprovisionnements via procédure sont déjà tracés)
-- =============================================================
CREATE TRIGGER trg_log_stock_ajustement
AFTER UPDATE ON stocks
FOR EACH ROW
BEGIN
    IF NEW.quantite_disponible <> OLD.quantite_disponible THEN
        INSERT INTO stock_logs (
            stock_id,
            distribution_id,
            type_operation,
            ancienne_quantite,
            nouvelle_quantite,
            delta,
            effectue_par
        ) VALUES (
            NEW.stock_id,
            NULL,
            'ajustement',
            OLD.quantite_disponible,
            NEW.quantite_disponible,
            NEW.quantite_disponible - OLD.quantite_disponible,
            NULL
        );
    END IF;
END$$

DELIMITER ;

-- =============================================================
--  STORED PROCEDURE 1 — sp_capacite_zones
--  Returns real-time capacity stats for all active zones
--  Used by: dashboard map + capacity bars
-- =============================================================
DELIMITER $$

CREATE PROCEDURE sp_capacite_zones()
BEGIN
    SELECT
        z.zone_id,
        z.nom,
        z.localisation,
        z.latitude,
        z.longitude,
        z.capacite_max,
        z.capacite_actuelle,
        z.capacite_max - z.capacite_actuelle            AS places_restantes,
        ROUND(z.capacite_actuelle / z.capacite_max * 100, 1) AS taux_occupation_pct,
        z.statut,
        z.updated_at
    FROM zones z
    WHERE z.statut != 'ferme'
    ORDER BY taux_occupation_pct DESC;
END$$

-- =============================================================
--  STORED PROCEDURE 2 — sp_stocks_zone
--  Returns stock levels + alert flags for a given zone
--  Used by: dashboard stock progress bars
--  Pass zone_id = 0 to get ALL zones
-- =============================================================
CREATE PROCEDURE sp_stocks_zone(IN p_zone_id INT)
BEGIN
    SELECT
        s.stock_id,
        z.nom                                               AS zone_nom,
        s.zone_id,
        s.type_article,
        s.quantite_disponible,
        s.quantite_initiale,
        s.seuil_alerte,
        s.unite,
        ROUND(s.quantite_disponible / NULLIF(s.quantite_initiale, 0) * 100, 1) AS stock_pct,
        CASE
            WHEN s.quantite_disponible = 0                  THEN 'epuise'
            WHEN s.quantite_disponible <= s.seuil_alerte    THEN 'critique'
            WHEN s.quantite_disponible <= s.seuil_alerte * 2 THEN 'faible'
            ELSE                                                 'normal'
        END                                                 AS niveau_alerte,
        s.mis_a_jour
    FROM stocks s
    JOIN zones z ON z.zone_id = s.zone_id
    WHERE (p_zone_id = 0 OR s.zone_id = p_zone_id)
    ORDER BY s.zone_id, s.type_article;
END$$

-- =============================================================
--  STORED PROCEDURE 3 — sp_enregistrer_distribution
--  Creates a full distribution in one call:
--  1. Inserts into distributions
--  2. Inserts each item → triggers auto-deduct
--  Rolls back entirely on any error
--
--  Usage example (JSON items array):
--  CALL sp_enregistrer_distribution(1, 2,
--    '[{"stock_id":1,"qte":50,"benef":25},
--      {"stock_id":2,"qte":10,"benef":25}]',
--    'Distribution matinale');
-- =============================================================
CREATE PROCEDURE sp_enregistrer_distribution(
    IN p_zone_id        INT,
    IN p_responsable_id INT,
    IN p_items_json     JSON,    -- array of {stock_id, qte, benef}
    IN p_notes          TEXT
)
BEGIN
    DECLARE v_distribution_id INT;
    DECLARE v_i               INT DEFAULT 0;
    DECLARE v_len             INT;
    DECLARE v_stock_id        INT;
    DECLARE v_qte             INT;
    DECLARE v_benef           INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    INSERT INTO distributions (zone_id, responsable_id, notes, statut)
    VALUES (p_zone_id, p_responsable_id, p_notes, 'en_cours');

    SET v_distribution_id = LAST_INSERT_ID();
    SET v_len = JSON_LENGTH(p_items_json);

    WHILE v_i < v_len DO
        SET v_stock_id = JSON_UNQUOTE(JSON_EXTRACT(p_items_json, CONCAT('$[', v_i, '].stock_id')));
        SET v_qte      = JSON_UNQUOTE(JSON_EXTRACT(p_items_json, CONCAT('$[', v_i, '].qte')));
        SET v_benef    = JSON_UNQUOTE(JSON_EXTRACT(p_items_json, CONCAT('$[', v_i, '].benef')));

        INSERT INTO distribution_items (distribution_id, stock_id, quantite_distribuee, nb_beneficiaires)
        VALUES (v_distribution_id, v_stock_id, v_qte, v_benef);

        SET v_i = v_i + 1;
    END WHILE;

    UPDATE distributions SET statut = 'termine' WHERE distribution_id = v_distribution_id;

    COMMIT;

    -- Return the created distribution id
    SELECT v_distribution_id AS distribution_id;
END$$

-- =============================================================
--  STORED PROCEDURE 4 — sp_reapprovisionner_stock
--  Manually add stock (resupply) and log it
-- =============================================================
CREATE PROCEDURE sp_reapprovisionner_stock(
    IN p_stock_id       INT,
    IN p_quantite       INT,
    IN p_responsable_id INT
)
BEGIN
    DECLARE v_ancienne_qte INT;

    SELECT quantite_disponible INTO v_ancienne_qte
    FROM stocks WHERE stock_id = p_stock_id FOR UPDATE;

    UPDATE stocks
    SET quantite_disponible = quantite_disponible + p_quantite,
        quantite_initiale   = quantite_initiale + p_quantite
    WHERE stock_id = p_stock_id;

    INSERT INTO stock_logs (stock_id, type_operation, ancienne_quantite, nouvelle_quantite, delta, effectue_par)
    VALUES (p_stock_id, 'reapprovisionnement', v_ancienne_qte, v_ancienne_qte + p_quantite, p_quantite, p_responsable_id);
END$$

DELIMITER ;

-- =============================================================
--  VIEWS — ready-made queries for your backend API
-- =============================================================

-- Dashboard summary: all zones with stock status
CREATE VIEW v_dashboard_zones AS
SELECT
    z.zone_id,
    z.nom,
    z.localisation,
    z.latitude,
    z.longitude,
    z.capacite_max,
    z.capacite_actuelle,
    ROUND(z.capacite_actuelle / z.capacite_max * 100, 1) AS occupation_pct,
    z.statut,
    SUM(CASE WHEN s.type_article = 'eau'        THEN s.quantite_disponible END) AS stock_eau,
    SUM(CASE WHEN s.type_article = 'tente'      THEN s.quantite_disponible END) AS stock_tentes,
    SUM(CASE WHEN s.type_article = 'kit_medical' THEN s.quantite_disponible END) AS stock_kits,
    MAX(s.mis_a_jour) AS derniere_maj
FROM zones z
LEFT JOIN stocks s ON s.zone_id = z.zone_id
GROUP BY z.zone_id;

-- Low-stock alerts (for notification badge)
CREATE VIEW v_alertes_stock AS
SELECT
    s.stock_id,
    z.nom        AS zone_nom,
    z.zone_id,
    s.type_article,
    s.quantite_disponible,
    s.seuil_alerte,
    CASE
        WHEN s.quantite_disponible = 0                 THEN 'epuise'
        WHEN s.quantite_disponible <= s.seuil_alerte   THEN 'critique'
        ELSE 'faible'
    END AS niveau
FROM stocks s
JOIN zones z ON z.zone_id = s.zone_id
WHERE s.quantite_disponible <= s.seuil_alerte * 2
ORDER BY s.quantite_disponible ASC;

-- Recent distribution history
CREATE VIEW v_historique_distributions AS
SELECT
    d.distribution_id,
    z.nom             AS zone_nom,
    r.nom_complet     AS responsable,
    d.date_distribution,
    d.statut,
    COUNT(di.item_id) AS nb_articles,
    SUM(di.nb_beneficiaires) AS total_beneficiaires
FROM distributions d
JOIN zones z          ON z.zone_id = d.zone_id
JOIN responsables r   ON r.responsable_id = d.responsable_id
LEFT JOIN distribution_items di ON di.distribution_id = d.distribution_id
GROUP BY d.distribution_id
ORDER BY d.date_distribution DESC;

-- =============================================================
--  SAMPLE DATA — Agadir shelter zones
-- =============================================================

INSERT INTO responsables (nom_complet, telephone, email, role) VALUES
('Karim Benali',     '+212661001001', 'karim.benali@safeshelter.ma',     'coordinateur'),
('Fatima Zahra',     '+212662002002', 'fatima.zahra@safeshelter.ma',     'logisticien'),
('Dr. Youssef Idri', '+212663003003', 'youssef.idri@safeshelter.ma',     'medecin'),
('Sara Oukil',       '+212664004004', 'sara.oukil@safeshelter.ma',       'benevole');

INSERT INTO zones (nom, localisation, latitude, longitude, capacite_max, capacite_actuelle, statut, responsable_id, notes) VALUES
('Zone A — Stade Adrar',    'Stade Adrar, Agadir',               30.4202, -9.5980, 500, 320, 'actif', 1, 'Zone principale, accès véhicules'),
('Zone B — Université Ibn Zohr', 'Université Ibn Zohr, Agadir',  30.4074, -9.5617, 300, 295, 'actif', 2, 'Proche hôpital Hassan II'),
('Zone C — Souk El Had',    'Souk El Had, Agadir',               30.4167, -9.5910, 200, 200, 'plein', 1, 'Capacité maximale atteinte'),
('Zone D — Plage Agadir',   'Corniche, Agadir',                  30.4000, -9.6100, 400, 150, 'actif', 3, 'Zone secondaire, air ouvert'),
('Zone E — Talborjt',       'Quartier Talborjt, Agadir',         30.4289, -9.5983, 250,  80, 'actif', 4, 'Quartier résidentiel');

INSERT INTO stocks (zone_id, type_article, quantite_disponible, quantite_initiale, unite, seuil_alerte) VALUES
-- Zone A
(1, 'eau',         8000, 10000, 'litre',  500),
(1, 'tente',        120,   150, 'unité',   15),
(1, 'kit_medical',   45,    60, 'unité',    8),
-- Zone B
(2, 'eau',         3000,  5000, 'litre',  300),
(2, 'tente',         80,   100, 'unité',   10),
(2, 'kit_medical',    8,    30, 'unité',   10),  -- critique
-- Zone C
(3, 'eau',          500,  4000, 'litre',  400),  -- critique
(3, 'tente',         60,    80, 'unité',    8),
(3, 'kit_medical',   20,    40, 'unité',    5),
-- Zone D
(4, 'eau',         9000, 10000, 'litre',  500),
(4, 'tente',        130,   160, 'unité',   15),
(4, 'kit_medical',   50,    60, 'unité',    8),
-- Zone E
(5, 'eau',         4500,  5000, 'litre',  300),
(5, 'tente',         70,    80, 'unité',    8),
(5, 'kit_medical',   30,    40, 'unité',    5);

-- Sample distribution using the stored procedure
CALL sp_enregistrer_distribution(
    1, 1,
    '[{"stock_id":1,"qte":200,"benef":50},{"stock_id":2,"qte":5,"benef":50},{"stock_id":3,"qte":3,"benef":50}]',
    'Distribution quotidienne — matin'
);

CALL sp_enregistrer_distribution(
    2, 2,
    '[{"stock_id":4,"qte":100,"benef":30},{"stock_id":5,"qte":3,"benef":30}]',
    'Distribution Zone B — midi'
);

-- =============================================================
--  QUICK VERIFICATION QUERIES (run these to test)
-- =============================================================

-- SELECT * FROM v_dashboard_zones;
-- SELECT * FROM v_alertes_stock;
-- SELECT * FROM v_historique_distributions;
-- CALL sp_capacite_zones();
-- CALL sp_stocks_zone(0);   -- all zones
-- CALL sp_stocks_zone(1);   -- zone 1 only
