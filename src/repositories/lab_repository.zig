const std = @import("std");
const Database = @import("../database/database.zig").Database;
const LabTest = @import("../models/health.zig").LabTest;

pub const LabRepository = struct {
    db: *Database,

    pub fn init(db: *Database) LabRepository {
        return .{ .db = db };
    }

    pub fn listByBoreholeId(self: LabRepository, allocator: std.mem.Allocator, borehole_id: []const u8) ![]LabTest {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        var matched: std.ArrayList(LabTest) = .empty;
        defer matched.deinit(allocator);

        for (self.db.lab_tests.items) |t| {
            if (std.mem.eql(u8, t.borehole_id, borehole_id)) {
                try matched.append(allocator, t);
            }
        }

        const out = try allocator.alloc(LabTest, matched.items.len);
        @memcpy(out, matched.items);
        return out;
    }

    pub fn create(self: LabRepository, lab_test: LabTest) !LabTest {
        self.db.mutex.lock();
        defer self.db.mutex.unlock();

        try self.db.ensureWritable();
        if (self.db.pg) |pg| {
            var ars_buf: [32]u8 = undefined;
            var fl_buf: [32]u8 = undefined;
            const ars_str = std.fmt.bufPrint(&ars_buf, "{d:.4}", .{lab_test.arsenic_mg_l}) catch "0.0";
            const fl_str = std.fmt.bufPrint(&fl_buf, "{d:.4}", .{lab_test.fluoride_mg_l}) catch "0.0";
            const ecoli_str = if (lab_test.e_coli_detected) "true" else "false";
            const safe_str = if (lab_test.is_safe_for_consumption) "true" else "false";

            var res = pg.execParamsSlice(
                "INSERT INTO lab_tests (id, borehole_id, inspector_id, test_date, e_coli_detected, arsenic_mg_l, fluoride_mg_l, is_safe_for_consumption) VALUES ($1, $2, $3, $4::date, $5::bool, $6::float8, $7::float8, $8::bool) ON CONFLICT (id) DO NOTHING;",
                &.{
                    lab_test.id,
                    lab_test.borehole_id,
                    lab_test.inspector_id,
                    lab_test.test_date,
                    ecoli_str,
                    ars_str,
                    fl_str,
                    safe_str,
                },
            );
            defer res.deinit();
            if (!res.isOk()) return error.DatabaseUnavailable;
        }

        const heap_t: LabTest = .{
            .id = try self.db.allocator.dupe(u8, lab_test.id),
            .borehole_id = try self.db.allocator.dupe(u8, lab_test.borehole_id),
            .inspector_id = try self.db.allocator.dupe(u8, lab_test.inspector_id),
            .test_date = try self.db.allocator.dupe(u8, lab_test.test_date),
            .e_coli_detected = lab_test.e_coli_detected,
            .arsenic_mg_l = lab_test.arsenic_mg_l,
            .fluoride_mg_l = lab_test.fluoride_mg_l,
            .is_safe_for_consumption = lab_test.is_safe_for_consumption,
        };
        try self.db.lab_tests.append(self.db.allocator, heap_t);
        return heap_t;
    }
};
