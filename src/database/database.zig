const std = @import("std");
const User = @import("../models/user.zig").User;
const UserRole = @import("../models/user.zig").UserRole;
const Borehole = @import("../models/borehole.zig").Borehole;
const BoreholeStatus = @import("../models/borehole.zig").BoreholeStatus;
const PumpType = @import("../models/borehole.zig").PumpType;
const LabTest = @import("../models/health.zig").LabTest;
const TelemetryRecord = @import("../models/telemetry.zig").TelemetryRecord;
const MaintenanceAlert = @import("../models/telemetry.zig").MaintenanceAlert;
const CommunityRequest = @import("../models/community.zig").CommunityRequest;
const SitingSuggestion = @import("../models/ai.zig").SitingSuggestion;
const BoreholeDrillingLog = @import("../models/ai.zig").BoreholeDrillingLog;
const SeedData = @import("seed.zig").SeedData;
const PgClient = @import("postgres.zig").PgClient;

/// Lightweight atomic spinlock mutex for safe concurrent database access.
pub const Mutex = struct {
    state: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),

    pub fn lock(self: *Mutex) void {
        while (self.state.cmpxchgWeak(false, true, .acquire, .monotonic) != null) {
            std.atomic.spinLoopHint();
        }
    }

    pub fn unlock(self: *Mutex) void {
        self.state.store(false, .release);
    }
};

fn parseTrailingNumber(id: []const u8) ?usize {
    if (std.mem.lastIndexOfScalar(u8, id, '-')) |idx| {
        if (idx + 1 < id.len) {
            return std.fmt.parseInt(usize, id[idx + 1 ..], 10) catch null;
        }
    }
    return null;
}

/// Thread-safe hybrid PostgreSQL + in-memory cache database engine for the EquiWell platform.
pub const Database = struct {
    allocator: std.mem.Allocator,
    mutex: Mutex = .{},
    pg: ?*PgClient = null,
    requires_durable_storage: bool = false,

    // Monotonic atomic counters for collision-free concurrent ID generation
    next_user_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(6),
    next_borehole_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(6),
    next_lab_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(82),
    next_telemetry_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(1),
    next_community_req_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(2),
    next_suggestion_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(2),
    next_drilling_log_seq: std.atomic.Value(usize) = std.atomic.Value(usize).init(1),

    users: std.ArrayList(User),
    boreholes: std.ArrayList(Borehole),
    lab_tests: std.ArrayList(LabTest),
    telemetry_records: std.ArrayList(TelemetryRecord),
    maintenance_alerts: std.ArrayList(MaintenanceAlert),
    community_requests: std.ArrayList(CommunityRequest),
    siting_suggestions: std.ArrayList(SitingSuggestion),
    drilling_logs: std.ArrayList(BoreholeDrillingLog),

    pub fn getNextUserIndex(self: *Database) usize {
        return self.next_user_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextBoreholeIndex(self: *Database) usize {
        return self.next_borehole_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextLabIndex(self: *Database) usize {
        return self.next_lab_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextTelemetryIndex(self: *Database) usize {
        return self.next_telemetry_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextCommunityReqIndex(self: *Database) usize {
        return self.next_community_req_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextSuggestionIndex(self: *Database) usize {
        return self.next_suggestion_seq.fetchAdd(1, .monotonic);
    }

    pub fn getNextDrillingLogIndex(self: *Database) usize {
        return self.next_drilling_log_seq.fetchAdd(1, .monotonic);
    }

    pub fn init(allocator: std.mem.Allocator) !*Database {
        return initWithPostgres(allocator, null);
    }

    pub fn initWithPostgres(allocator: std.mem.Allocator, pg_conninfo: ?[:0]const u8) !*Database {
        const self = try allocator.create(Database);
        var pg_client: ?*PgClient = null;

        if (pg_conninfo) |info| {
            const client = try allocator.create(PgClient);
            client.* = PgClient.init(allocator);
            if (client.connect(info)) |_| {
                pg_client = client;
            } else |err| {
                std.debug.print("[Database] PostgreSQL connection warning (falling back to in-memory store): {}\n", .{err});
                allocator.destroy(client);
            }
        }

        self.* = .{
            .allocator = allocator,
            .mutex = .{},
            .pg = pg_client,
            .requires_durable_storage = (pg_conninfo != null),
            .users = .empty,
            .boreholes = .empty,
            .lab_tests = .empty,
            .telemetry_records = .empty,
            .maintenance_alerts = .empty,
            .community_requests = .empty,
            .siting_suggestions = .empty,
            .drilling_logs = .empty,
        };

        if (self.pg) |pg| {
            try self.loadFromPostgres(pg);
        } else {
            try SeedData.seedUsers(allocator, &self.users);
            try SeedData.seedBoreholes(allocator, &self.boreholes);
            try SeedData.seedLabTests(allocator, &self.lab_tests);
            try SeedData.seedAlerts(allocator, &self.maintenance_alerts);
            try SeedData.seedCommunityRequests(allocator, &self.community_requests);
            try SeedData.seedSuggestions(allocator, &self.siting_suggestions);
        }

        return self;
    }

    /// Returns true if durable PostgreSQL storage was configured, but the PostgreSQL connection
    /// is offline/unavailable (operating in degraded read-only volatile fallback mode).
    pub fn isDegradedReadOnly(self: *const Database) bool {
        return self.requires_durable_storage and self.pg == null;
    }

    /// Enforces that state-mutating writes are rejected when running in degraded read-only fallback mode.
    pub fn ensureWritable(self: *const Database) !void {
        if (self.isDegradedReadOnly()) {
            return error.DatabaseUnavailable;
        }
    }

    fn loadFromPostgres(self: *Database, pg: *PgClient) !void {
        const alloc = self.allocator;

        // 1. Load Users
        {
            var res = pg.exec("SELECT id, name, email, password_hash, role, to_char(created_at, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM users ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 5;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const name = res.getValue(row, 1) orelse "";
                    const email = res.getValue(row, 2) orelse "";
                    const pw_hash = res.getValue(row, 3) orelse "";
                    const role_str = res.getValue(row, 4) orelse "viewer";
                    const created = res.getValue(row, 5) orelse "2026-01-01T00:00:00Z";

                    try self.users.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .name = try alloc.dupe(u8, name),
                        .email = try alloc.dupe(u8, email),
                        .password_hash = try alloc.dupe(u8, pw_hash),
                        .role = UserRole.fromString(role_str) orelse .viewer,
                        .created_at = try alloc.dupe(u8, created),
                    });

                    if (parseTrailingNumber(id)) |n| {
                        if (n > max_seq) max_seq = n;
                    }
                }
                self.next_user_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 2. Load Boreholes
        {
            var res = pg.exec("SELECT id, name, lat, lng, depth_m, pump_type, yield_lph, status, water_quality, implemented_date::text, COALESCE(last_maintained::text, ''), is_visible FROM boreholes ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 5;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const name = res.getValue(row, 1) orelse "";
                    const lat = res.getFloat(row, 2, f64) orelse 0.0;
                    const lng = res.getFloat(row, 3, f64) orelse 0.0;
                    const depth_m = res.getFloat(row, 4, f64) orelse 0.0;
                    const pump_str = res.getValue(row, 5) orelse "solar";
                    const yield_lph = res.getInt(row, 6, u32) orelse 0;
                    const status_str = res.getValue(row, 7) orelse "working";
                    const water_quality = res.getValue(row, 8) orelse "untested";
                    const imp_date = res.getValue(row, 9) orelse "2024-01-01";
                    const maint_date = res.getValue(row, 10) orelse "2026-01-01";
                    const is_vis = res.getBool(row, 11) orelse true;

                    try self.boreholes.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .name = try alloc.dupe(u8, name),
                        .lat = lat,
                        .lng = lng,
                        .depth_m = depth_m,
                        .pump_type = PumpType.fromString(pump_str) orelse .solar,
                        .yield_lph = yield_lph,
                        .status = BoreholeStatus.fromString(status_str) orelse .working,
                        .water_quality = try alloc.dupe(u8, water_quality),
                        .implemented_date = try alloc.dupe(u8, imp_date),
                        .last_maintained = try alloc.dupe(u8, maint_date),
                        .is_visible = is_vis,
                    });

                    if (parseTrailingNumber(id)) |n| {
                        const idx = if (n >= 1000) n - 1000 else n;
                        if (idx > max_seq) max_seq = idx;
                    }
                }
                self.next_borehole_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 3. Load Lab Tests
        {
            var res = pg.exec("SELECT id, borehole_id, inspector_id, test_date::text, e_coli_detected, arsenic_mg_l, fluoride_mg_l, is_safe_for_consumption FROM lab_tests ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 81;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const bh_id = res.getValue(row, 1) orelse "";
                    const insp_id = res.getValue(row, 2) orelse "";
                    const test_date = res.getValue(row, 3) orelse "";
                    const e_coli = res.getBool(row, 4) orelse false;
                    const arsenic = res.getFloat(row, 5, f64) orelse 0.0;
                    const fluoride = res.getFloat(row, 6, f64) orelse 0.0;
                    const is_safe = res.getBool(row, 7) orelse true;

                    try self.lab_tests.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .borehole_id = try alloc.dupe(u8, bh_id),
                        .inspector_id = try alloc.dupe(u8, insp_id),
                        .test_date = try alloc.dupe(u8, test_date),
                        .e_coli_detected = e_coli,
                        .arsenic_mg_l = arsenic,
                        .fluoride_mg_l = fluoride,
                        .is_safe_for_consumption = is_safe,
                    });

                    if (parseTrailingNumber(id)) |n| {
                        if (n > max_seq) max_seq = n;
                    }
                }
                self.next_lab_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 4. Load Telemetry Records
        {
            var res = pg.exec("SELECT id, borehole_id, drawdown_m, recovery_time_mins, solar_battery_level, flow_rate_lpm, to_char(timestamp, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM telemetry_records ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 0;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const bh_id = res.getValue(row, 1) orelse "";
                    const drawdown = res.getFloat(row, 2, f64) orelse 0.0;
                    const rec_mins = res.getInt(row, 3, u32) orelse 0;
                    const batt = res.getInt(row, 4, u8) orelse 100;
                    const flow = res.getFloat(row, 5, f64) orelse 0.0;
                    const ts = res.getValue(row, 6) orelse "2026-09-23T12:00:00Z";

                    try self.telemetry_records.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .borehole_id = try alloc.dupe(u8, bh_id),
                        .drawdown_m = drawdown,
                        .recovery_time_mins = rec_mins,
                        .solar_battery_level = batt,
                        .flow_rate_lpm = flow,
                        .timestamp = try alloc.dupe(u8, ts),
                    });

                    if (parseTrailingNumber(id)) |n| {
                        if (n > max_seq) max_seq = n;
                    }
                }
                self.next_telemetry_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 5. Load Maintenance Alerts
        {
            var res = pg.exec("SELECT borehole_id, borehole_name, status, issue, to_char(reported_at, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"'), urgency FROM maintenance_alerts ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                for (0..res.ntuples()) |row| {
                    const bh_id = res.getValue(row, 0) orelse continue;
                    const bh_name = res.getValue(row, 1) orelse "";
                    const status = res.getValue(row, 2) orelse "open";
                    const issue = res.getValue(row, 3) orelse "";
                    const rep_at = res.getValue(row, 4) orelse "2026-08-18T14:30:00Z";
                    const urgency = res.getValue(row, 5) orelse "high";

                    try self.maintenance_alerts.append(alloc, .{
                        .borehole_id = try alloc.dupe(u8, bh_id),
                        .borehole_name = try alloc.dupe(u8, bh_name),
                        .status = try alloc.dupe(u8, status),
                        .issue = try alloc.dupe(u8, issue),
                        .reported_at = try alloc.dupe(u8, rep_at),
                        .urgency = try alloc.dupe(u8, urgency),
                    });
                }
            }
        }

        // 6. Load Community Requests
        {
            var res = pg.exec("SELECT id, community_name, contact_person, contact_phone, issue, urgency, status, to_char(submitted_at, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM community_requests ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 1;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const cname = res.getValue(row, 1) orelse "";
                    const cperson = res.getValue(row, 2) orelse "";
                    const cphone = res.getValue(row, 3) orelse "";
                    const issue = res.getValue(row, 4) orelse "";
                    const urgency = res.getValue(row, 5) orelse "high";
                    const status = res.getValue(row, 6) orelse "under_review";
                    const sub_at = res.getValue(row, 7) orelse "2026-08-18T11:00:00Z";

                    try self.community_requests.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .community_name = try alloc.dupe(u8, cname),
                        .contact_person = try alloc.dupe(u8, cperson),
                        .contact_phone = try alloc.dupe(u8, cphone),
                        .issue = try alloc.dupe(u8, issue),
                        .urgency = try alloc.dupe(u8, urgency),
                        .status = try alloc.dupe(u8, status),
                        .submitted_at = try alloc.dupe(u8, sub_at),
                    });

                    if (parseTrailingNumber(id)) |n| {
                        const idx = if (n >= 100) n - 100 else n;
                        if (idx > max_seq) max_seq = idx;
                    }
                }
                self.next_community_req_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 7. Load Siting Suggestions
        {
            var res = pg.exec("SELECT id, target_area, status, recommended_lat, recommended_lng, confidence_score, justification, to_char(created_at, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM siting_suggestions ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 1;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const target = res.getValue(row, 1) orelse "";
                    const status = res.getValue(row, 2) orelse "complete";
                    const r_lat = res.getFloat(row, 3, f64) orelse 0.0;
                    const r_lng = res.getFloat(row, 4, f64) orelse 0.0;
                    const conf = res.getInt(row, 5, u8) orelse 90;
                    const just = res.getValue(row, 6) orelse "";
                    const created = res.getValue(row, 7) orelse "2026-08-19T06:00:00Z";

                    try self.siting_suggestions.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .target_area = try alloc.dupe(u8, target),
                        .status = try alloc.dupe(u8, status),
                        .recommended_lat = r_lat,
                        .recommended_lng = r_lng,
                        .confidence_score = conf,
                        .justification = try alloc.dupe(u8, just),
                        .created_at = try alloc.dupe(u8, created),
                    });

                    if (parseTrailingNumber(id)) |n| {
                        const idx = if (n >= 1000) n - 1000 else n;
                        if (idx > max_seq) max_seq = idx;
                    }
                }
                self.next_suggestion_seq.store(max_seq + 1, .monotonic);
            }
        }

        // 8. Load Drilling Logs
        {
            var res = pg.exec("SELECT id, borehole_code, lat, lng, total_depth_m, water_strike_depth_m, tested_yield_lph, static_water_level_m, to_char(created_at, 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') FROM drilling_logs ORDER BY id;");
            defer res.deinit();
            if (res.isOk()) {
                var max_seq: usize = 0;
                for (0..res.ntuples()) |row| {
                    const id = res.getValue(row, 0) orelse continue;
                    const code = res.getValue(row, 1) orelse "";
                    const lat = res.getFloat(row, 2, f64) orelse 0.0;
                    const lng = res.getFloat(row, 3, f64) orelse 0.0;
                    const total_d = res.getFloat(row, 4, f64) orelse 0.0;
                    const strike_d = res.getFloat(row, 5, f64) orelse 0.0;
                    const yield_lph = res.getInt(row, 6, u32) orelse 0;
                    const static_lvl = res.getFloat(row, 7, f64) orelse 0.0;
                    const created = res.getValue(row, 8) orelse "2026-09-23T12:00:00Z";

                    try self.drilling_logs.append(alloc, .{
                        .id = try alloc.dupe(u8, id),
                        .borehole_code = try alloc.dupe(u8, code),
                        .lat = lat,
                        .lng = lng,
                        .total_depth_m = total_d,
                        .water_strike_depth_m = strike_d,
                        .tested_yield_lph = yield_lph,
                        .static_water_level_m = static_lvl,
                        .created_at = try alloc.dupe(u8, created),
                    });

                    if (parseTrailingNumber(id)) |n| {
                        if (n > max_seq) max_seq = n;
                    }
                }
                self.next_drilling_log_seq.store(max_seq + 1, .monotonic);
            }
        }

        std.debug.print("[PostgreSQL] Loaded {d} users, {d} boreholes, {d} lab tests, {d} alerts from equiwelldb.\n", .{
            self.users.items.len,
            self.boreholes.items.len,
            self.lab_tests.items.len,
            self.maintenance_alerts.items.len,
        });
    }

    pub fn deinit(self: *Database) void {
        if (self.pg) |client| {
            client.deinit();
            self.allocator.destroy(client);
            self.pg = null;
        }
        self.users.deinit(self.allocator);
        self.boreholes.deinit(self.allocator);
        self.lab_tests.deinit(self.allocator);
        self.telemetry_records.deinit(self.allocator);
        self.maintenance_alerts.deinit(self.allocator);
        self.community_requests.deinit(self.allocator);
        self.siting_suggestions.deinit(self.allocator);
        self.drilling_logs.deinit(self.allocator);
        self.allocator.destroy(self);
    }
};
