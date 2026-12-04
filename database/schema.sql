-- ==============================================================================
-- EquiWell Enterprise Groundwater Management Platform
-- PostgreSQL Database Initialization & Seed Script
-- Target Database: equiwelldb
-- PostgreSQL Version: 18+
-- ==============================================================================

-- Drop tables in reverse dependency order if recreating
DROP TABLE IF EXISTS drilling_logs CASCADE;
DROP TABLE IF EXISTS siting_suggestions CASCADE;
DROP TABLE IF EXISTS community_requests CASCADE;
DROP TABLE IF EXISTS yield_history CASCADE;
DROP TABLE IF EXISTS maintenance_alerts CASCADE;
DROP TABLE IF EXISTS telemetry_records CASCADE;
DROP TABLE IF EXISTS usage_quotas CASCADE;
DROP TABLE IF EXISTS lab_tests CASCADE;
DROP TABLE IF EXISTS boreholes CASCADE;
DROP TABLE IF EXISTS users CASCADE;

-- ------------------------------------------------------------------------------
-- 1. USERS TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE users (
    id VARCHAR(50) PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    email VARCHAR(255) UNIQUE NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    role VARCHAR(50) NOT NULL CHECK (role IN ('admin', 'health_inspector', 'maintenance_crew', 'community_leader', 'viewer')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_users_role ON users(role);

-- ------------------------------------------------------------------------------
-- 2. BOREHOLES TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE boreholes (
    id VARCHAR(50) PRIMARY KEY,
    name VARCHAR(255) NOT NULL,
    lat DOUBLE PRECISION NOT NULL CHECK (lat >= -90.0 AND lat <= 90.0),
    lng DOUBLE PRECISION NOT NULL CHECK (lng >= -180.0 AND lng <= 180.0),
    depth_m DOUBLE PRECISION NOT NULL CHECK (depth_m > 0 AND depth_m <= 2000.0),
    pump_type VARCHAR(50) NOT NULL CHECK (pump_type IN ('solar', 'diesel', 'hand_pump', 'hybrid')),
    yield_lph INTEGER NOT NULL DEFAULT 0 CHECK (yield_lph >= 0),
    status VARCHAR(50) NOT NULL CHECK (status IN ('working', 'broken', 'maintenance_required')),
    water_quality VARCHAR(50) NOT NULL DEFAULT 'untested',
    implemented_date DATE NOT NULL,
    last_maintained DATE,
    is_visible BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE INDEX idx_boreholes_status ON boreholes(status);
CREATE INDEX idx_boreholes_pump_type ON boreholes(pump_type);
CREATE INDEX idx_boreholes_coords ON boreholes(lat, lng);
CREATE INDEX idx_boreholes_visible ON boreholes(is_visible);

-- ------------------------------------------------------------------------------
-- 3. LAB TESTS TABLE (Water Quality Certificates)
-- ------------------------------------------------------------------------------
CREATE TABLE lab_tests (
    id VARCHAR(50) PRIMARY KEY,
    borehole_id VARCHAR(50) NOT NULL REFERENCES boreholes(id) ON DELETE CASCADE,
    inspector_id VARCHAR(50) NOT NULL REFERENCES users(id),
    test_date DATE NOT NULL,
    e_coli_detected BOOLEAN NOT NULL DEFAULT FALSE,
    arsenic_mg_l DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    fluoride_mg_l DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    is_safe_for_consumption BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_lab_tests_borehole ON lab_tests(borehole_id);
CREATE INDEX idx_lab_tests_date ON lab_tests(test_date);

-- ------------------------------------------------------------------------------
-- 4. USAGE QUOTAS TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE usage_quotas (
    borehole_id VARCHAR(50) PRIMARY KEY REFERENCES boreholes(id) ON DELETE CASCADE,
    monthly_quota_liters BIGINT NOT NULL,
    current_usage_liters BIGINT NOT NULL DEFAULT 0,
    status VARCHAR(50) NOT NULL DEFAULT 'normal',
    billing_period VARCHAR(50) NOT NULL
);

-- ------------------------------------------------------------------------------
-- 5. TELEMETRY RECORDS TABLE (Smart Water Meters & IoT)
-- ------------------------------------------------------------------------------
CREATE TABLE telemetry_records (
    id VARCHAR(50) PRIMARY KEY,
    borehole_id VARCHAR(50) NOT NULL REFERENCES boreholes(id) ON DELETE CASCADE,
    drawdown_m DOUBLE PRECISION NOT NULL,
    recovery_time_mins INTEGER NOT NULL,
    solar_battery_level SMALLINT NOT NULL CHECK (solar_battery_level >= 0 AND solar_battery_level <= 100),
    flow_rate_lpm DOUBLE PRECISION NOT NULL,
    timestamp TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_telemetry_borehole_time ON telemetry_records(borehole_id, timestamp DESC);

-- ------------------------------------------------------------------------------
-- 6. MAINTENANCE ALERTS TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE maintenance_alerts (
    id SERIAL PRIMARY KEY,
    borehole_id VARCHAR(50) NOT NULL REFERENCES boreholes(id) ON DELETE CASCADE,
    borehole_name VARCHAR(255) NOT NULL,
    status VARCHAR(50) NOT NULL DEFAULT 'open',
    issue TEXT NOT NULL,
    reported_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    urgency VARCHAR(50) NOT NULL CHECK (urgency IN ('low', 'medium', 'high', 'critical'))
);

CREATE INDEX idx_maintenance_alerts_status ON maintenance_alerts(status);
CREATE INDEX idx_maintenance_alerts_urgency ON maintenance_alerts(urgency);

-- ------------------------------------------------------------------------------
-- 7. YIELD HISTORY TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE yield_history (
    id SERIAL PRIMARY KEY,
    borehole_id VARCHAR(50) NOT NULL REFERENCES boreholes(id) ON DELETE CASCADE,
    year SMALLINT NOT NULL,
    average_yield_lph INTEGER NOT NULL
);

-- ------------------------------------------------------------------------------
-- 8. COMMUNITY REQUESTS TABLE
-- ------------------------------------------------------------------------------
CREATE TABLE community_requests (
    id VARCHAR(50) PRIMARY KEY,
    community_name VARCHAR(255) NOT NULL,
    contact_person VARCHAR(255) NOT NULL,
    contact_phone VARCHAR(50) NOT NULL,
    issue TEXT NOT NULL,
    urgency VARCHAR(50) NOT NULL CHECK (urgency IN ('low', 'medium', 'high', 'critical')),
    status VARCHAR(50) NOT NULL DEFAULT 'under_review',
    submitted_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX idx_community_requests_status ON community_requests(status);
CREATE INDEX idx_community_requests_urgency ON community_requests(urgency);

-- ------------------------------------------------------------------------------
-- 9. SITING SUGGESTIONS TABLE (AI Recommendations)
-- ------------------------------------------------------------------------------
CREATE TABLE siting_suggestions (
    id VARCHAR(50) PRIMARY KEY,
    target_area VARCHAR(255) NOT NULL,
    status VARCHAR(50) NOT NULL DEFAULT 'complete',
    recommended_lat DOUBLE PRECISION NOT NULL,
    recommended_lng DOUBLE PRECISION NOT NULL,
    confidence_score SMALLINT NOT NULL CHECK (confidence_score >= 0 AND confidence_score <= 100),
    justification TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ------------------------------------------------------------------------------
-- 10. DRILLING LOGS TABLE (Empirical Geological Field Data)
-- ------------------------------------------------------------------------------
CREATE TABLE drilling_logs (
    id VARCHAR(50) PRIMARY KEY,
    borehole_code VARCHAR(50) NOT NULL,
    lat DOUBLE PRECISION NOT NULL,
    lng DOUBLE PRECISION NOT NULL,
    total_depth_m DOUBLE PRECISION NOT NULL,
    water_strike_depth_m DOUBLE PRECISION NOT NULL,
    tested_yield_lph INTEGER NOT NULL,
    static_water_level_m DOUBLE PRECISION NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ==============================================================================
-- KUNENE REGION SEED FIXTURES (Baseline Data)
-- ==============================================================================

-- 1. Seed Users (Unique per-user OWASP Argon2id PHC hashes: m=19456, t=2, p=1)
INSERT INTO users (id, name, email, password_hash, role, created_at) VALUES
('USR-001', 'Reinhold Ndevahoma', 'rndevahoma@equiwell.nam', '$argon2id$v=19$m=19456,t=2,p=1$ZXF3LXVzcjAwMS1zMjAyNg$KgSu6s4JSpuXQ8AtM8wEj1mNdj5Si9Os13tqjiTaKlM', 'admin', '2026-01-10T08:00:00Z'),
('USR-002', 'Maria Shikongo', 'mshikongo@health.nam.gov', '$argon2id$v=19$m=19456,t=2,p=1$ZXF3LXVzcjAwMi1zMjAyNg$fAC9PLiv6DCVVeNDvvk7rdrHVvKgERUjTv0kQ1Zw8yM', 'health_inspector', '2026-02-15T09:30:00Z'),
('USR-003', 'Kaveto Hango', 'khango@maint.equiwell.nam', '$argon2id$v=19$m=19456,t=2,p=1$ZXF3LXVzcjAwMy1zMjAyNg$8dXfLnui5Mzzu5QxtIyEhEE5s3W2nAPI+U2726CmSaI', 'maintenance_crew', '2026-03-01T11:00:00Z'),
('USR-004', 'Headman Tjambiru', 'tjambiru@kunene.gov.na', '$argon2id$v=19$m=19456,t=2,p=1$ZXF3LXVzcjAwNC1zMjAyNg$d/psnH/rnxcggmitLVYgpzGqjjfS6gYwA3TWOC+q11I', 'community_leader', '2026-04-12T14:15:00Z'),
('USR-005', 'Public Observer', 'viewer@equiwell.nam', '$argon2id$v=19$m=19456,t=2,p=1$ZXF3LXVzcjAwNS1zMjAyNg$AgpK2JZGi27PqL6cpzgbfdRIqAgn20HUiPW7I7LjcTY', 'viewer', '2026-05-01T10:00:00Z')
ON CONFLICT (id) DO NOTHING;

-- 2. Seed Boreholes (Kunene Region)
INSERT INTO boreholes (id, name, lat, lng, depth_m, pump_type, yield_lph, status, water_quality, implemented_date, last_maintained, is_visible) VALUES
('BH-1001', 'Opuwo Central Solar Well', -18.0583, 13.8402, 110.0, 'solar', 3200, 'working', 'potable', '2023-08-12', '2026-06-15', TRUE),
('BH-1002', 'Okangwati Community Well 1', -18.2341, 13.8821, 85.0, 'solar', 1500, 'working', 'potable', '2024-03-15', '2026-05-12', TRUE),
('BH-1003', 'Sesfontein Primary Borehole', -19.1215, 13.6198, 125.0, 'diesel', 0, 'broken', 'untested', '2021-11-20', '2025-10-04', TRUE),
('BH-1004', 'Epupa Falls Rural Handpump', -17.0012, 13.2456, 45.0, 'hand_pump', 450, 'broken', 'brackish', '2022-04-18', '2026-01-22', FALSE)
ON CONFLICT (id) DO NOTHING;

-- 3. Seed Lab Tests
INSERT INTO lab_tests (id, borehole_id, inspector_id, test_date, e_coli_detected, arsenic_mg_l, fluoride_mg_l, is_safe_for_consumption, created_at) VALUES
('LAB-2026-081', 'BH-1002', 'USR-002', '2026-07-20', FALSE, 0.0040, 1.10, TRUE, '2026-07-20T10:00:00Z')
ON CONFLICT (id) DO NOTHING;

-- 4. Seed Usage Quotas
INSERT INTO usage_quotas (borehole_id, monthly_quota_liters, current_usage_liters, status, billing_period) VALUES
('BH-1001', 2500000, 1850000, 'normal', '2026-09'),
('BH-1002', 1200000, 1150000, 'near_quota', '2026-09')
ON CONFLICT (borehole_id) DO NOTHING;

-- 5. Seed Maintenance Alerts
INSERT INTO maintenance_alerts (borehole_id, borehole_name, status, issue, reported_at, urgency) VALUES
('BH-1003', 'Sesfontein Primary Borehole', 'broken', 'Diesel engine cylinder head cracked; zero water delivery', '2026-08-18T14:30:00Z', 'critical'),
('BH-1004', 'Epupa Falls Rural Handpump', 'broken', 'Handpump mechanical lever arm sheared off', '2026-08-17T09:15:00Z', 'high');

-- 6. Seed Community Requests
INSERT INTO community_requests (id, community_name, contact_person, contact_phone, issue, urgency, status, submitted_at) VALUES
('COM-REQ-101', 'Otjondeka Village', 'Headman Tjambiru', '+264 81 555 1234', 'Primary well yield dropped below 100 L/h; pastoral livestock in critical distress.', 'critical', 'under_review', '2026-08-18T11:00:00Z')
ON CONFLICT (id) DO NOTHING;

-- 7. Seed Siting Suggestions
INSERT INTO siting_suggestions (id, target_area, status, recommended_lat, recommended_lng, confidence_score, justification, created_at) VALUES
('SUG-1001', 'Okangwati', 'complete', -18.2100, 13.8500, 92, 'High fracture lineament convergence and 800m proximity to underserved population.', '2026-08-19T06:00:00Z')
ON CONFLICT (id) DO NOTHING;

-- 8. Seed Yield History
INSERT INTO yield_history (borehole_id, year, average_yield_lph) VALUES
('BH-1001', 2023, 3400),
('BH-1001', 2024, 3350),
('BH-1001', 2025, 3250),
('BH-1002', 2024, 1600),
('BH-1002', 2025, 1520);
