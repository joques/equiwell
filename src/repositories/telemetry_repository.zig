const std = @import("std");
const Database = @import("../database/database.zig").Database;
const TelemetryRecord = @import("../models/telemetry.zig").TelemetryRecord;
const MaintenanceAlert = @import("../models/telemetry.zig").MaintenanceAlert;

pub const TelemetryRepository = struct {
    db: *Database,

    pub fn init(db: *Database) TelemetryRepository {
        return .{ .db = db };
    }

    pub fn createTelemetry(self: TelemetryRepository, rec: TelemetryRecord) !TelemetryRecord {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        try self.db.ensureWritable();
        if (self.db.pg) |pg| {
            var dd_buf: [32]u8 = undefined;
            var rec_buf: [32]u8 = undefined;
            var bat_buf: [32]u8 = undefined;
            var flow_buf: [32]u8 = undefined;

            const dd_str = std.fmt.bufPrint(&dd_buf, "{d:.2}", .{rec.drawdown_m}) catch "0.0";
            const rec_str = std.fmt.bufPrint(&rec_buf, "{d}", .{rec.recovery_time_mins}) catch "0";
            const bat_str = std.fmt.bufPrint(&bat_buf, "{d}", .{rec.solar_battery_level}) catch "100";
            const flow_str = std.fmt.bufPrint(&flow_buf, "{d:.2}", .{rec.flow_rate_lpm}) catch "0.0";

            var res = pg.execParamsSlice(
                "INSERT INTO telemetry_records (id, borehole_id, drawdown_m, recovery_time_mins, solar_battery_level, flow_rate_lpm, timestamp) VALUES ($1, $2, $3::float8, $4::int4, $5::int2, $6::float8, $7::timestamptz) ON CONFLICT (id) DO NOTHING;",
                &.{ rec.id, rec.borehole_id, dd_str, rec_str, bat_str, flow_str, rec.timestamp },
            );
            defer res.deinit();
            if (!res.isOk()) return error.DatabaseUnavailable;
        }

        const heap_rec: TelemetryRecord = .{
            .id = try self.db.allocator.dupe(u8, rec.id),
            .borehole_id = try self.db.allocator.dupe(u8, rec.borehole_id),
            .drawdown_m = rec.drawdown_m,
            .recovery_time_mins = rec.recovery_time_mins,
            .solar_battery_level = rec.solar_battery_level,
            .flow_rate_lpm = rec.flow_rate_lpm,
            .timestamp = try self.db.allocator.dupe(u8, rec.timestamp),
        };
        try self.db.telemetry_records.append(self.db.allocator, heap_rec);
        return heap_rec;
    }

    pub fn listAlerts(self: TelemetryRepository, allocator: std.mem.Allocator) ![]MaintenanceAlert {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        const out = try allocator.alloc(MaintenanceAlert, self.db.maintenance_alerts.items.len);
        @memcpy(out, self.db.maintenance_alerts.items);
        return out;
    }

    pub fn createAlert(self: TelemetryRepository, alert: MaintenanceAlert) !void {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        try self.db.ensureWritable();
        if (self.db.pg) |pg| {
            var res = pg.execParamsSlice(
                "INSERT INTO maintenance_alerts (borehole_id, borehole_name, status, issue, reported_at, urgency) VALUES ($1, $2, $3, $4, $5::timestamptz, $6);",
                &.{ alert.borehole_id, alert.borehole_name, alert.status, alert.issue, alert.reported_at, alert.urgency },
            );
            defer res.deinit();
            if (!res.isOk()) return error.DatabaseUnavailable;
        }

        const heap_alert: MaintenanceAlert = .{
            .borehole_id = try self.db.allocator.dupe(u8, alert.borehole_id),
            .borehole_name = try self.db.allocator.dupe(u8, alert.borehole_name),
            .status = try self.db.allocator.dupe(u8, alert.status),
            .issue = try self.db.allocator.dupe(u8, alert.issue),
            .reported_at = try self.db.allocator.dupe(u8, alert.reported_at),
            .urgency = try self.db.allocator.dupe(u8, alert.urgency),
        };
        try self.db.maintenance_alerts.append(self.db.allocator, heap_alert);
    }
};
