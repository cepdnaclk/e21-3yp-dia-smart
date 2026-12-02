-- =============================================================================
-- Dia-Smart local demo data
--
-- Runs once, after the schema files (01-05), when the postgres volume is first
-- created. Reset to reload:  docker compose ... down -v  &&  docker compose ... up -d
--
-- All history is relative to the moment the database is created (the last 14
-- days up to "now", in Sri Lanka time). Reset the database shortly before the
-- exhibition so the charts end on the exhibition day.
--
-- Demo logins (password for all: DiaSmart@2026) - see docs/local-hosting/database.md
--   admin@diasmart.local      ADMIN
--   patient@diasmart.local    PATIENT    (patient_id 1, Sunil Perera)
--   caregiver@diasmart.local  CAREGIVER  (daughter, linked to patient 1)
--   doctor@diasmart.local     DOCTOR     (linked to patient 1, can edit prescriptions)
--
-- Kits:
--   KIT-DEMO-0001  real hardware (DS-OUTER-0001 ...), already activated for patient 1.
--                  The firmware sends PATIENT_ID 1, so patient 1 must stay patient 1.
--   KIT-DEMO-0002  spare, not activated - for showing kit activation live.
-- =============================================================================

BEGIN;

-- Same pseudo-random values on every reset.
SELECT setseed(0.2026);

-- -----------------------------------------------------------------------------
-- Users (BCrypt via pgcrypto; Spring's BCryptPasswordEncoder accepts $2a$ hashes)
-- -----------------------------------------------------------------------------
INSERT INTO app_users (user_id, email, password_hash, role, display_name, contact_number, is_active)
VALUES
    (1, 'admin@diasmart.local',     crypt('DiaSmart@2026', gen_salt('bf', 10)), 'ADMIN',     'Dia-Smart Admin',     '0112000000', TRUE),
    (2, 'patient@diasmart.local',   crypt('DiaSmart@2026', gen_salt('bf', 10)), 'PATIENT',   'Sunil Perera',        '0771000001', TRUE),
    (3, 'caregiver@diasmart.local', crypt('DiaSmart@2026', gen_salt('bf', 10)), 'CAREGIVER', 'Nimali Perera',       '0771000002', TRUE),
    (4, 'doctor@diasmart.local',    crypt('DiaSmart@2026', gen_salt('bf', 10)), 'DOCTOR',    'Dr. Kumari Fernando', '0771000003', TRUE);

-- -----------------------------------------------------------------------------
-- Patient 1 (must be id 1: firmware PATIENT_ID)
-- -----------------------------------------------------------------------------
INSERT INTO patients (
    patient_id, nic, full_name, date_of_birth, gender, contact_number,
    emergency_contact_number, address, diabetes_type,
    target_glucose_min_mg_dl, target_glucose_max_mg_dl, notes
) VALUES (
    1, '195210301234', 'Sunil Perera', DATE '1952-04-12', 'MALE', '0771000001',
    '0771000002', '24 Temple Road, Kandy', 'TYPE_2',
    70, 180, 'Demo patient for the Dia-Smart exhibition.'
);

-- Access: what registration, relationship requests and the doctor link create in the app.
INSERT INTO user_patient_access (
    user_id, patient_id, access_role, relationship_label,
    can_view, can_acknowledge_alerts, can_edit_prescriptions, status
) VALUES
    (2, 1, 'SELF',      NULL,             TRUE, TRUE, FALSE, 'ACTIVE'),
    (3, 1, 'CAREGIVER', 'Daughter',       TRUE, TRUE, FALSE, 'ACTIVE'),
    (4, 1, 'DOCTOR',    'Endocrinologist', TRUE, TRUE, TRUE,  'ACTIVE');

INSERT INTO relationship_requests (
    requester_user_id, target_user_id, patient_id, relationship_role, status, message, created_at, responded_at
) VALUES
    (3, 2, 1, 'CAREGIVER', 'ACCEPTED', 'Hi Thaththa, please add me as your caregiver.',
        now() - INTERVAL '30 days', now() - INTERVAL '30 days' + INTERVAL '2 hours'),
    (4, 2, 1, 'DOCTOR',    'ACCEPTED', 'Request to monitor your insulin therapy.',
        now() - INTERVAL '29 days', now() - INTERVAL '29 days' + INTERVAL '5 hours');

INSERT INTO patient_alert_settings (patient_id) VALUES (1);

INSERT INTO notification_preferences (user_id) VALUES (2), (3), (4);

-- -----------------------------------------------------------------------------
-- Buyers, device kits and devices
-- -----------------------------------------------------------------------------
-- Buyer for the real kit. The schema already inserted buyer 'John Silva'
-- (NIC 991234567V), who owns the spare kit.
INSERT INTO buyers (full_name, nic, contact_number, address, purchase_date)
VALUES ('Sunil Perera', '195210301234', '0771000001', '24 Temple Road, Kandy', CURRENT_DATE - 30);

INSERT INTO device_kits (kit_uid, buyer_id, patient_id, purchase_date, status, activated_at)
VALUES
    ('KIT-DEMO-0001', (SELECT buyer_id FROM buyers WHERE nic = '195210301234'), 1,
        CURRENT_DATE - 30, 'ACTIVE', now() - INTERVAL '28 days'),
    ('KIT-DEMO-0002', (SELECT buyer_id FROM buyers WHERE nic = '991234567V'), NULL,
        CURRENT_DATE - 2, 'ACTIVE', NULL);

INSERT INTO devices (
    device_uid, mqtt_client_id, device_type, device_name, communication_type,
    firmware_version, buyer_id, patient_id, status, is_active, last_seen_at
)
SELECT d.uid, d.mqtt_client_id, d.device_type, d.device_name, d.comm,
       'v1.0.0', k.buyer_id, k.patient_id,
       CASE WHEN k.patient_id IS NULL THEN 'UNKNOWN' ELSE 'CONNECTED' END,
       TRUE,
       CASE WHEN k.patient_id IS NULL THEN NULL ELSE now() - INTERVAL '2 minutes' END
FROM (VALUES
    ('KIT-DEMO-0001', 'DS-OUTER-0001', 'DS-OUTER-0001', 'OUTER_GATEWAY', 'DiaSmart Outer Gateway', 'MQTTS'),
    ('KIT-DEMO-0001', 'DS-INNER-0001', NULL,            'INNER_UNIT',    'DiaSmart Inner Unit',    'ESP_NOW'),
    ('KIT-DEMO-0001', 'DS-CAP-0001',   NULL,            'DOSE_CAP',      'DiaSmart Pen Unit',      'BLE'),
    ('KIT-DEMO-0001', 'DS-GLU-0001',   NULL,            'GLUCOMETER',    'DiaSmart Glucose Meter', 'BLE'),
    ('KIT-DEMO-0002', 'DS-OUTER-0002', 'DS-OUTER-0002', 'OUTER_GATEWAY', 'DiaSmart Outer Gateway', 'MQTTS'),
    ('KIT-DEMO-0002', 'DS-INNER-0002', NULL,            'INNER_UNIT',    'DiaSmart Inner Unit',    'ESP_NOW'),
    ('KIT-DEMO-0002', 'DS-CAP-0002',   NULL,            'DOSE_CAP',      'DiaSmart Pen Unit',      'BLE'),
    ('KIT-DEMO-0002', 'DS-GLU-0002',   NULL,            'GLUCOMETER',    'DiaSmart Glucose Meter', 'BLE')
) AS d(kit_uid, uid, mqtt_client_id, device_type, device_name, comm)
JOIN device_kits k ON k.kit_uid = d.kit_uid;

INSERT INTO device_kit_devices (device_kit_id, device_id, kit_device_role)
SELECT k.device_kit_id, dv.device_id, dv.device_type
FROM devices dv
JOIN device_kits k
  ON k.kit_uid = CASE WHEN dv.device_uid LIKE '%-0001' THEN 'KIT-DEMO-0001' ELSE 'KIT-DEMO-0002' END;

-- -----------------------------------------------------------------------------
-- Insulin, prescription and dose schedule (premixed insulin twice a day)
-- -----------------------------------------------------------------------------
INSERT INTO insulin_products (
    product_name, manufacturer, insulin_type, concentration_u_per_ml, cartridge_capacity_ml, units_per_cartridge
) VALUES ('Mixtard 30 Penfill', 'Novo Nordisk', 'MIXED', 100, 3, 300);

INSERT INTO prescriptions (patient_id, insulin_product_id, prescribed_by_user_id, prescription_name, start_date, notes)
VALUES (1, (SELECT insulin_product_id FROM insulin_products WHERE product_name = 'Mixtard 30 Penfill'), 4,
        'Twice-daily premixed insulin', CURRENT_DATE - 28,
        'Inject 30 minutes before breakfast and dinner.');

INSERT INTO dose_schedules (
    prescription_id, patient_id, schedule_label, scheduled_time,
    window_start, target_time, window_end, dose_units
)
SELECT p.prescription_id, 1, s.label, s.t, s.ws, s.t, s.we, s.units
FROM prescriptions p
CROSS JOIN (VALUES
    ('Morning', TIME '07:30', TIME '06:30', TIME '09:30', 16.0),
    ('Evening', TIME '19:30', TIME '18:30', TIME '21:30', 18.0)
) AS s(label, t, ws, we, units)
WHERE p.patient_id = 1;

-- -----------------------------------------------------------------------------
-- History (Sri Lanka time). "day" 0 = today, -13 = 13 days ago.
-- -----------------------------------------------------------------------------
CREATE TEMP TABLE demo_ctx AS
SELECT (now() AT TIME ZONE 'Asia/Colombo')::date AS today,
       (SELECT device_id FROM devices WHERE device_uid = 'DS-OUTER-0001') AS outer_id,
       (SELECT device_id FROM devices WHERE device_uid = 'DS-INNER-0001') AS inner_id,
       (SELECT device_id FROM devices WHERE device_uid = 'DS-CAP-0001')   AS pen_id,
       (SELECT device_id FROM devices WHERE device_uid = 'DS-GLU-0001')   AS glu_id;

-- Dose events: mostly on time, one late, one early, one missed (2 days ago, evening).
INSERT INTO dose_events (
    patient_id, device_id, prescription_id, schedule_id, injected_at, dose_units,
    detection_method, angle_degrees, confidence_percent, event_status, dose_status
)
SELECT 1, c.pen_id, s.prescription_id, s.schedule_id, x.injected_at, s.dose_units,
       'AS5600', round((s.dose_units * 18 + random() * 6 - 3)::numeric, 2),
       round((92 + random() * 7)::numeric, 2), 'CONFIRMED',
       CASE WHEN x.offset_min < -s.allowed_early_minutes THEN 'TAKEN_EARLY'
            WHEN x.offset_min >  s.allowed_late_minutes  THEN 'TAKEN_LATE'
            ELSE 'TAKEN_WITHIN_WINDOW' END
FROM demo_ctx c
CROSS JOIN generate_series(-13, 0) AS day
JOIN dose_schedules s ON s.patient_id = 1
CROSS JOIN LATERAL (
    SELECT CASE
             WHEN day = -5 AND s.schedule_label = 'Morning' THEN 150   -- late
             WHEN day = -9 AND s.schedule_label = 'Evening' THEN -75   -- early
             ELSE (random() * 45 - 15)::int
           END AS offset_min
) o
CROSS JOIN LATERAL (
    SELECT o.offset_min,
           ((c.today + day) + s.scheduled_time + make_interval(mins => o.offset_min))
               AT TIME ZONE 'Asia/Colombo' AS injected_at
) x
WHERE NOT (day = -2 AND s.schedule_label = 'Evening')                     -- missed
  AND x.injected_at <= now();

-- Glucose: fasting each morning, before dinner each evening, bedtime every other day.
INSERT INTO glucose_readings (
    patient_id, device_id, measured_at, glucose_value_mg_dl, source, meal_context, glucometer_sequence_number
)
SELECT 1, c.glu_id, g.measured_at, g.value, 'BLE_GLUCOMETER', g.ctx,
       100 + row_number() OVER (ORDER BY g.measured_at)
FROM demo_ctx c
CROSS JOIN LATERAL (
    SELECT ((c.today + day) + TIME '06:50' + make_interval(mins => (random() * 20)::int))
               AT TIME ZONE 'Asia/Colombo' AS measured_at,
           CASE WHEN day = -6 THEN 64 ELSE round((100 + random() * 55)::numeric) END AS value,
           'FASTING' AS ctx
    FROM generate_series(-13, 0) AS day
    UNION ALL
    SELECT ((c.today + day) + TIME '19:00' + make_interval(mins => (random() * 20)::int))
               AT TIME ZONE 'Asia/Colombo',
           CASE WHEN day = -3 THEN 248 ELSE round((125 + random() * 60)::numeric) END,
           'BEFORE_MEAL'
    FROM generate_series(-13, 0) AS day
    UNION ALL
    SELECT ((c.today + day) + TIME '22:00' + make_interval(mins => (random() * 30)::int))
               AT TIME ZONE 'Asia/Colombo',
           round((130 + random() * 45)::numeric),
           'BEDTIME'
    FROM generate_series(-13, 0, 2) AS day
) g
WHERE g.measured_at <= now();

-- Insulin storage (inner unit) every 30 minutes: 4-6 C, one warm spell yesterday afternoon.
INSERT INTO storage_readings (
    patient_id, device_id, measured_at, temperature_c, humidity_percent,
    door_state, door_open_duration_seconds, temperature_status
)
SELECT 1, c.inner_id, t.ts, t.temp, round((45 + random() * 8)::numeric, 2),
       CASE WHEN t.door_open THEN 'OPEN' ELSE 'CLOSED' END,
       CASE WHEN t.door_open THEN 35 + (random() * 30)::int ELSE 0 END,
       CASE WHEN t.temp > 8 THEN 'HIGH' WHEN t.temp < 2 THEN 'LOW' ELSE 'SAFE' END
FROM demo_ctx c
CROSS JOIN LATERAL (
    SELECT ts,
           round(CASE
               WHEN (ts AT TIME ZONE 'Asia/Colombo') BETWEEN (c.today - 1) + TIME '14:00'
                                                         AND (c.today - 1) + TIME '15:30'
                   THEN 8.6 + random() * 0.8
               ELSE 5.0 + 0.8 * sin(extract(epoch FROM ts) / 43200.0 * pi()) + random() * 0.4
           END::numeric, 2) AS temp,
           to_char(ts AT TIME ZONE 'Asia/Colombo', 'HH24:MI') IN ('07:30', '19:30') AS door_open
    FROM generate_series(
        ((c.today - 13) + TIME '00:00') AT TIME ZONE 'Asia/Colombo',
        now(),
        INTERVAL '30 minutes') AS ts
) t;

-- Insulin left (inner unit load cell) every 2 hours. New cartridge 7 days ago;
-- now about 18 % left, which matches the open LOW_INVENTORY alert below.
INSERT INTO inventory_readings (
    patient_id, device_id, measured_at, pen_present, cartridge_present, weight_g,
    estimated_units_remaining, estimated_remaining_percent, inventory_status
)
SELECT 1, c.inner_id, i.ts, TRUE, TRUE,
       round((18.5 + i.units * 0.0101)::numeric, 3),
       round(i.units::numeric, 2),
       round((i.units / 3.0)::numeric, 2),
       CASE WHEN i.units / 3.0 > 20 THEN 'OK' WHEN i.units / 3.0 > 10 THEN 'LOW' ELSE 'CRITICAL' END
FROM demo_ctx c
CROSS JOIN LATERAL (
    SELECT ts,
           CASE WHEN ts >= now() - INTERVAL '7 days'
                THEN 300 - 246 * extract(epoch FROM ts - (now() - INTERVAL '7 days')) / (7 * 86400)
                ELSE 300 - 260 * extract(epoch FROM ts - (now() - INTERVAL '14 days')) / (7 * 86400)
           END AS units
    FROM generate_series(now() - INTERVAL '13 days', now(), INTERVAL '2 hours') AS ts
) i;

-- Device health every 6 hours for 2 days, per kit device.
INSERT INTO device_health_logs (
    device_id, measured_at, battery_percent, power_source, wifi_rssi_dbm, ble_rssi_dbm,
    free_heap_bytes, firmware_version, is_online, status
)
SELECT h.device_id, ts,
       CASE h.kind WHEN 'OUTER' THEN NULL
                   WHEN 'INNER' THEN round((90 + extract(epoch FROM now() - ts) / 86400)::numeric, 2)
                   WHEN 'PEN'   THEN round((64 + extract(epoch FROM now() - ts) / 86400 * 3)::numeric, 2)
                   ELSE 100 END,
       CASE h.kind WHEN 'OUTER' THEN 'ADAPTER' ELSE 'BATTERY' END,
       CASE h.kind WHEN 'OUTER' THEN -55 - (random() * 8)::int ELSE NULL END,
       CASE h.kind WHEN 'OUTER' THEN NULL ELSE -62 - (random() * 12)::int END,
       CASE h.kind WHEN 'OUTER' THEN 180000 + (random() * 20000)::int ELSE NULL END,
       'v1.0.0', TRUE, 'ONLINE'
FROM (
    SELECT outer_id AS device_id, 'OUTER' AS kind FROM demo_ctx
    UNION ALL SELECT inner_id, 'INNER' FROM demo_ctx
    UNION ALL SELECT pen_id,   'PEN'   FROM demo_ctx
    UNION ALL SELECT glu_id,   'GLU'   FROM demo_ctx
) h
CROSS JOIN generate_series(now() - INTERVAL '48 hours', now() - INTERVAL '5 minutes', INTERVAL '6 hours') AS ts;

-- Alerts: a mix of resolved / acknowledged history plus one open alert.
INSERT INTO alerts (
    patient_id, device_id, alert_type, severity, title, message, dedupe_key, status,
    first_detected_at, last_detected_at, created_at, updated_at,
    acknowledged_at, acknowledged_by, resolved_at, resolved_by, resolution_note
)
SELECT 1, a.device_id, a.alert_type, a.severity, a.title, a.message, a.dedupe_key, a.status,
       a.detected_at, a.detected_at, a.detected_at, COALESCE(a.resolved_at, a.ack_at, a.detected_at),
       a.ack_at, a.ack_by, a.resolved_at, a.resolved_by, a.note
FROM demo_ctx c
CROSS JOIN LATERAL (VALUES
    (c.glu_id, 'GLUCOSE_LOW', 'CRITICAL', 'Low blood glucose',
     'Fasting glucose was 64 mg/dL (target 70-180 mg/dL).', NULL, 'RESOLVED',
     ((c.today - 6) + TIME '07:05') AT TIME ZONE 'Asia/Colombo',
     ((c.today - 6) + TIME '07:12') AT TIME ZONE 'Asia/Colombo', 3,
     ((c.today - 6) + TIME '07:40') AT TIME ZONE 'Asia/Colombo', 3,
     'Called father, he had breakfast. Rechecked at 7:40: 112 mg/dL.'),
    (c.glu_id, 'GLUCOSE_HIGH', 'WARNING', 'High blood glucose',
     'Before-dinner glucose was 248 mg/dL (target 70-180 mg/dL).', NULL, 'ACKNOWLEDGED',
     ((c.today - 3) + TIME '19:10') AT TIME ZONE 'Asia/Colombo',
     ((c.today - 3) + TIME '19:25') AT TIME ZONE 'Asia/Colombo', 3,
     NULL::timestamptz, NULL::int, NULL),
    (c.pen_id, 'MISSED_DOSE', 'WARNING', 'Missed evening dose',
     'No insulin dose was detected for the 19:30 Evening schedule.', NULL, 'ACKNOWLEDGED',
     ((c.today - 2) + TIME '21:35') AT TIME ZONE 'Asia/Colombo',
     ((c.today - 2) + TIME '21:50') AT TIME ZONE 'Asia/Colombo', 2,
     NULL::timestamptz, NULL::int, NULL),
    (c.inner_id, 'TEMP_HIGH', 'WARNING', 'Insulin storage too warm',
     'Storage temperature reached 9.4 C (safe range 2-8 C).', NULL, 'RESOLVED',
     ((c.today - 1) + TIME '14:05') AT TIME ZONE 'Asia/Colombo',
     ((c.today - 1) + TIME '14:20') AT TIME ZONE 'Asia/Colombo', 3,
     ((c.today - 1) + TIME '15:35') AT TIME ZONE 'Asia/Colombo', 3,
     'Power cut at home; temperature back to normal after power returned.'),
    (c.inner_id, 'LOW_INVENTORY', 'WARNING', 'Insulin running low',
     'About 18% of the insulin cartridge is left. Please arrange a refill.', 'LOW_INVENTORY:patient:1', 'OPEN',
     now() - INTERVAL '3 hours',
     NULL::timestamptz, NULL::int, NULL::timestamptz, NULL::int, NULL)
) AS a(device_id, alert_type, severity, title, message, dedupe_key, status,
       detected_at, ack_at, ack_by, resolved_at, resolved_by, note)
WHERE a.detected_at <= now();

DROP TABLE demo_ctx;

-- -----------------------------------------------------------------------------
-- Explicit ids above: move the sequences past them.
-- -----------------------------------------------------------------------------
SELECT setval(pg_get_serial_sequence('app_users', 'user_id'), (SELECT max(user_id) FROM app_users));
SELECT setval(pg_get_serial_sequence('patients', 'patient_id'), (SELECT max(patient_id) FROM patients));

COMMIT;
