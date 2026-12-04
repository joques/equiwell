const std = @import("std");
const Database = @import("../database/database.zig").Database;
const Borehole = @import("../models/borehole.zig").Borehole;
const BoreholeStatus = @import("../models/borehole.zig").BoreholeStatus;
const PumpType = @import("../models/borehole.zig").PumpType;

pub const BoreholeRepository = struct {
    db: *Database,

    pub fn init(db: *Database) BoreholeRepository {
        return .{ .db = db };
    }

    pub fn findById(self: BoreholeRepository, id: []const u8) ?Borehole {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        for (self.db.boreholes.items) |b| {
            if (std.mem.eql(u8, b.id, id)) {
                return b;
            }
        }
        return null;
    }

    pub fn listAll(self: BoreholeRepository, allocator: std.mem.Allocator, status_filter: ?BoreholeStatus, pump_filter: ?PumpType, visible_only: bool) ![]Borehole {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        var matched: std.ArrayList(Borehole) = .empty;
        defer matched.deinit(allocator);

        for (self.db.boreholes.items) |b| {
            if (visible_only and !b.is_visible) continue;
            if (status_filter) |sf| {
                if (b.status != sf) continue;
            }
            if (pump_filter) |pf| {
                if (b.pump_type != pf) continue;
            }
            try matched.append(allocator, b);
        }

        const out = try allocator.alloc(Borehole, matched.items.len);
        @memcpy(out, matched.items);
        return out;
    }

    pub fn create(self: BoreholeRepository, borehole: Borehole) !Borehole {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        try self.db.ensureWritable();
        if (self.db.pg) |pg| {
            var lat_buf: [32]u8 = undefined;
            var lng_buf: [32]u8 = undefined;
            var depth_buf: [32]u8 = undefined;
            var yield_buf: [32]u8 = undefined;

            const lat_str = std.fmt.bufPrint(&lat_buf, "{d:.6}", .{borehole.lat}) catch "0.0";
            const lng_str = std.fmt.bufPrint(&lng_buf, "{d:.6}", .{borehole.lng}) catch "0.0";
            const depth_str = std.fmt.bufPrint(&depth_buf, "{d:.2}", .{borehole.depth_m}) catch "10.0";
            const yield_str = std.fmt.bufPrint(&yield_buf, "{d}", .{borehole.yield_lph}) catch "0";
            const vis_str = if (borehole.is_visible) "true" else "false";

            var res = pg.execParamsSlice(
                "INSERT INTO boreholes (id, name, lat, lng, depth_m, pump_type, yield_lph, status, water_quality, implemented_date, last_maintained, is_visible) VALUES ($1, $2, $3::float8, $4::float8, $5::float8, $6, $7::int4, $8, $9, $10::date, $11::date, $12::bool) ON CONFLICT (id) DO NOTHING;",
                &.{
                    borehole.id,
                    borehole.name,
                    lat_str,
                    lng_str,
                    depth_str,
                    borehole.pump_type.toString(),
                    yield_str,
                    borehole.status.toString(),
                    borehole.water_quality,
                    borehole.implemented_date,
                    borehole.last_maintained,
                    vis_str,
                },
            );
            defer res.deinit();
            if (!res.isOk()) return error.DatabaseUnavailable;
        }

        const heap_b: Borehole = .{
            .id = try self.db.allocator.dupe(u8, borehole.id),
            .name = try self.db.allocator.dupe(u8, borehole.name),
            .lat = borehole.lat,
            .lng = borehole.lng,
            .depth_m = borehole.depth_m,
            .pump_type = borehole.pump_type,
            .yield_lph = borehole.yield_lph,
            .status = borehole.status,
            .water_quality = try self.db.allocator.dupe(u8, borehole.water_quality),
            .implemented_date = try self.db.allocator.dupe(u8, borehole.implemented_date),
            .last_maintained = try self.db.allocator.dupe(u8, borehole.last_maintained),
            .is_visible = borehole.is_visible,
        };
        try self.db.boreholes.append(self.db.allocator, heap_b);
        return heap_b;
    }

    pub fn update(self: BoreholeRepository, id: []const u8, name: []const u8, depth_m: f64, pump_type: PumpType, yield_lph: u32, implemented_date: ?[]const u8) bool {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();
        if (self.db.isDegradedReadOnly()) return false;

        for (self.db.boreholes.items) |*b| {
            if (std.mem.eql(u8, b.id, id)) {
                const new_idate = implemented_date orelse b.implemented_date;
                if (self.db.pg) |pg| {
                    var depth_buf: [32]u8 = undefined;
                    var yield_buf: [32]u8 = undefined;
                    const depth_str = std.fmt.bufPrint(&depth_buf, "{d:.2}", .{depth_m}) catch "10.0";
                    const yield_str = std.fmt.bufPrint(&yield_buf, "{d}", .{yield_lph}) catch "0";

                    var res = pg.execParamsSlice(
                        "UPDATE boreholes SET name = $2, depth_m = $3::float8, pump_type = $4, yield_lph = $5::int4, implemented_date = $6::date WHERE id = $1;",
                        &.{ id, name, depth_str, pump_type.toString(), yield_str, new_idate },
                    );
                    defer res.deinit();
                    if (!res.isOk()) return false;
                }
                b.name = self.db.allocator.dupe(u8, name) catch b.name;
                b.depth_m = depth_m;
                b.pump_type = pump_type;
                b.yield_lph = yield_lph;
                if (implemented_date) |idate| {
                    b.implemented_date = self.db.allocator.dupe(u8, idate) catch b.implemented_date;
                }
                return true;
            }
        }
        return false;
    }

    pub fn patchStatus(self: BoreholeRepository, id: []const u8, status: ?BoreholeStatus, is_visible: ?bool) bool {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();
        if (self.db.isDegradedReadOnly()) return false;

        for (self.db.boreholes.items) |*b| {
            if (std.mem.eql(u8, b.id, id)) {
                const new_status = status orelse b.status;
                const new_vis = is_visible orelse b.is_visible;

                if (self.db.pg) |pg| {
                    const vis_str = if (new_vis) "true" else "false";
                    var res = pg.execParamsSlice(
                        "UPDATE boreholes SET status = $2, is_visible = $3::bool WHERE id = $1;",
                        &.{ id, new_status.toString(), vis_str },
                    );
                    defer res.deinit();
                    if (!res.isOk()) return false;
                }
                b.status = new_status;
                b.is_visible = new_vis;
                return true;
            }
        }
        return false;
    }

    pub fn delete(self: BoreholeRepository, id: []const u8) bool {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();
        if (self.db.isDegradedReadOnly()) return false;

        for (self.db.boreholes.items, 0..) |b, i| {
            if (std.mem.eql(u8, b.id, id)) {
                if (self.db.pg) |pg| {
                    var res = pg.execParamsSlice(
                        "DELETE FROM boreholes WHERE id = $1;",
                        &.{id},
                    );
                    defer res.deinit();
                    if (!res.isOk()) return false;
                }
                _ = self.db.boreholes.orderedRemove(i);
                return true;
            }
        }
        return false;
    }

    pub fn count(self: BoreholeRepository) usize {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();
        return self.db.boreholes.items.len;
    }

    pub fn countByStatus(self: BoreholeRepository, status: BoreholeStatus) usize {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        var cnt: usize = 0;
        for (self.db.boreholes.items) |b| {
            if (b.status == status) cnt += 1;
        }
        return cnt;
    }

    pub const SummaryStats = struct {
        total: usize,
        working: usize,
        broken: usize,
        maintenance_required: usize,
        latest_implemented_date: []const u8,
    };

    pub fn getSummaryStats(self: BoreholeRepository) SummaryStats {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        var working: usize = 0;
        var broken: usize = 0;
        var maintenance_required: usize = 0;
        var latest: []const u8 = "2024-03-15";

        for (self.db.boreholes.items) |b| {
            switch (b.status) {
                .working => working += 1,
                .broken => broken += 1,
                .maintenance_required => maintenance_required += 1,
            }
            if (b.implemented_date.len > 0 and std.mem.order(u8, b.implemented_date, latest) == .gt) {
                latest = b.implemented_date;
            }
        }

        return .{
            .total = self.db.boreholes.items.len,
            .working = working,
            .broken = broken,
            .maintenance_required = maintenance_required,
            .latest_implemented_date = latest,
        };
    }
};
