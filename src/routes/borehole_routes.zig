const std = @import("std");
const BoreholeService = @import("../services/borehole_service.zig").BoreholeService;
const Request = @import("../server/request.zig").Request;
const Response = @import("../server/response.zig").Response;
const Borehole = @import("../models/borehole.zig").Borehole;
const BoreholeStatus = @import("../models/borehole.zig").BoreholeStatus;
const PumpType = @import("../models/borehole.zig").PumpType;
const Middleware = @import("../server/middleware.zig").Middleware;
const Rbac = @import("../auth/rbac.zig").Rbac;
const Validation = @import("../utils/validation.zig").Validation;
const pagination_mod = @import("../utils/pagination.zig");
const Pagination = pagination_mod.Pagination;
const PageParams = pagination_mod.PageParams;

fn compareBoreholes(params: PageParams, a: Borehole, b: Borehole) bool {
    const sb = params.sort_by orelse "id";
    const cmp: std.math.Order = if (std.mem.eql(u8, sb, "yield_lph"))
        std.math.order(a.yield_lph, b.yield_lph)
    else if (std.mem.eql(u8, sb, "depth_m"))
        std.math.order(a.depth_m, b.depth_m)
    else if (std.mem.eql(u8, sb, "name"))
        std.mem.order(u8, a.name, b.name)
    else if (std.mem.eql(u8, sb, "implemented_date"))
        std.mem.order(u8, a.implemented_date, b.implemented_date)
    else if (std.mem.eql(u8, sb, "status"))
        std.mem.order(u8, a.status.toString(), b.status.toString())
    else
        std.mem.order(u8, a.id, b.id);

    return if (params.order == .desc) cmp == .gt else cmp == .lt;
}

/// GET /boreholes
pub fn handleGetBoreholes(service: *const BoreholeService, req: *const Request, res: *const Response) !void {
    const page_params = Pagination.parse(req) catch {
        return try res.badRequest("Invalid pagination or sorting parameters. Expected limit (1..500), offset (>=0), page (>=1), order (asc|desc).");
    };

    const status_str = req.getQueryParam("status");
    const pump_str = req.getQueryParam("pump_type");

    var status_filter: ?BoreholeStatus = null;
    if (status_str) |s| {
        status_filter = BoreholeStatus.fromString(s) orelse {
            return try res.badRequest("Invalid status query parameter. Valid values: working, broken, maintenance_required.");
        };
    }

    var pump_filter: ?PumpType = null;
    if (pump_str) |p| {
        pump_filter = PumpType.fromString(p) orelse {
            return try res.badRequest("Invalid pump_type query parameter. Valid values: solar, diesel, hand_pump, hybrid.");
        };
    }

    const is_staff = if (req.user) |u| Rbac.isMaintenanceOrAdmin(u) else false;

    const raw_boreholes = try service.getBoreholes(res.allocator, status_filter, pump_filter, is_staff);
    defer res.allocator.free(raw_boreholes);

    var filtered: std.ArrayList(Borehole) = .empty;
    defer filtered.deinit(res.allocator);

    for (raw_boreholes) |b| {
        if (page_params.search) |q| {
            if (!Pagination.containsIgnoreCase(b.id, q) and
                !Pagination.containsIgnoreCase(b.name, q) and
                !Pagination.containsIgnoreCase(b.water_quality, q))
            {
                continue;
            }
        }
        try filtered.append(res.allocator, b);
    }

    if (page_params.sort_by != null or page_params.order == .desc) {
        std.mem.sort(Borehole, filtered.items, page_params, compareBoreholes);
    }

    const total_matching = filtered.items.len;
    const paged_slice = Pagination.slicePage(Borehole, filtered.items, page_params);

    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(res.allocator);
    try buf.appendSlice(res.allocator, "[");
    for (paged_slice, 0..) |b, i| {
        if (i > 0) try buf.appendSlice(res.allocator, ",");
        const item = try std.fmt.allocPrint(res.allocator, "{{\"id\":\"{s}\",\"name\":\"{s}\",\"lat\":{d:.4},\"lng\":{d:.4},\"depth_m\":{d:.1},\"pump_type\":\"{s}\",\"yield_lph\":{d},\"status\":\"{s}\",\"water_quality\":\"{s}\",\"implemented_date\":\"{s}\",\"last_maintained\":\"{s}\",\"is_visible\":{s}}}", .{
            b.id,
            b.name,
            b.lat,
            b.lng,
            b.depth_m,
            b.pump_type.toString(),
            b.yield_lph,
            b.status.toString(),
            b.water_quality,
            b.implemented_date,
            b.last_maintained,
            if (b.is_visible) "true" else "false",
        });
        defer res.allocator.free(item);
        try buf.appendSlice(res.allocator, item);
    }
    try buf.appendSlice(res.allocator, "]");

    const final_body = try Pagination.formatResponse(res.allocator, buf.items, total_matching, page_params);
    defer res.allocator.free(final_body);

    try res.ok(final_body);
}

/// GET /boreholes/{id}
pub fn handleGetBoreholeById(service: *const BoreholeService, borehole_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!Validation.isValidString(borehole_id, 1, 50)) {
        return try res.badRequest("Invalid borehole ID parameter.");
    }
    const b = service.getBoreholeById(borehole_id) orelse return try res.notFound("Borehole not found.");
    if (!b.is_visible) {
        const is_staff = if (req.user) |u| Rbac.isMaintenanceOrAdmin(u) else false;
        if (!is_staff) {
            return try res.notFound("Borehole not found.");
        }
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"id\":\"{s}\",\"name\":\"{s}\",\"lat\":{d:.4},\"lng\":{d:.4},\"depth_m\":{d:.1},\"pump_type\":\"{s}\",\"yield_lph\":{d},\"status\":\"{s}\",\"water_quality\":\"{s}\",\"implemented_date\":\"{s}\",\"last_maintained\":\"{s}\",\"is_visible\":{s},\"installed_by\":\"EquiWell Field Team\"}}", .{
        b.id,
        b.name,
        b.lat,
        b.lng,
        b.depth_m,
        b.pump_type.toString(),
        b.yield_lph,
        b.status.toString(),
        b.water_quality,
        b.implemented_date,
        b.last_maintained,
        if (b.is_visible) "true" else "false",
    });
    defer res.allocator.free(json);

    try res.ok(json);
}

/// POST /boreholes
pub fn handleCreateBorehole(service: *const BoreholeService, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAuth(req, res)) return;
    if (!Rbac.isMaintenanceOrAdmin(req.user.?)) {
        return try res.forbidden("Only Admins or Maintenance Crew can create boreholes.");
    }

    const parsed = std.json.parseFromSlice(struct {
        name: []const u8,
        lat: f64,
        lng: f64,
        depth_m: f64,
        pump_type: []const u8,
        yield_lph: u32,
        implemented_date: ?[]const u8 = null,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid borehole creation JSON payload.");
    };
    defer parsed.deinit();

    if (!Validation.isValidString(parsed.value.name, 1, 100)) {
        return try res.badRequest("Invalid borehole name. Name must be between 1 and 100 characters.");
    }
    if (!Validation.isValidCoordinates(parsed.value.lat, parsed.value.lng)) {
        return try res.badRequest("Invalid GPS coordinates. Latitude must be in [-90, 90] and Longitude in [-180, 180].");
    }
    if (!Validation.isValidStrictPositiveFloat(parsed.value.depth_m, 2000.0)) {
        return try res.badRequest("Invalid borehole depth. Depth must be positive and <= 2000m.");
    }
    const pump_type = PumpType.fromString(parsed.value.pump_type) orelse {
        return try res.badRequest("Invalid pump type specified. Valid values: solar, diesel, hand_pump, hybrid.");
    };
    if (parsed.value.yield_lph > 1000000) {
        return try res.badRequest("Invalid yield. Must be <= 1,000,000 L/h.");
    }
    if (parsed.value.implemented_date) |d| {
        if (!Validation.isValidDate(d)) {
            return try res.badRequest("Invalid implemented_date format. Must be YYYY-MM-DD.");
        }
    }

    const result = try service.createBorehole(
        res.allocator,
        parsed.value.name,
        parsed.value.lat,
        parsed.value.lng,
        parsed.value.depth_m,
        pump_type,
        parsed.value.yield_lph,
        parsed.value.implemented_date,
    );

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"Borehole registered successfully.\",\"borehole_id\":\"{s}\",\"implemented_date\":\"{s}\"}}", .{ result.borehole_id, result.implemented_date });
    defer res.allocator.free(json);

    try res.created(json);
}

/// PUT /boreholes/{id}
pub fn handleUpdateBorehole(service: *const BoreholeService, borehole_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAdmin(req, res)) return;
    if (!Validation.isValidString(borehole_id, 1, 50)) {
        return try res.badRequest("Invalid borehole ID parameter.");
    }

    const parsed = std.json.parseFromSlice(struct {
        name: []const u8,
        depth_m: f64,
        pump_type: []const u8,
        yield_lph: u32,
        implemented_date: ?[]const u8 = null,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid update payload.");
    };
    defer parsed.deinit();

    if (!Validation.isValidString(parsed.value.name, 1, 100)) {
        return try res.badRequest("Invalid borehole name.");
    }
    if (!Validation.isValidStrictPositiveFloat(parsed.value.depth_m, 2000.0)) {
        return try res.badRequest("Invalid borehole depth. Depth must be positive and <= 2000m.");
    }
    const pump_type = PumpType.fromString(parsed.value.pump_type) orelse {
        return try res.badRequest("Invalid pump type specified. Valid values: solar, diesel, hand_pump, hybrid.");
    };
    if (parsed.value.yield_lph > 1000000) {
        return try res.badRequest("Invalid yield. Must be <= 1,000,000 L/h.");
    }
    if (parsed.value.implemented_date) |d| {
        if (!Validation.isValidDate(d)) {
            return try res.badRequest("Invalid implemented_date format. Must be YYYY-MM-DD.");
        }
    }

    if (!service.updateBorehole(borehole_id, parsed.value.name, parsed.value.depth_m, pump_type, parsed.value.yield_lph, parsed.value.implemented_date)) {
        return try res.notFound("Borehole not found.");
    }

    const imp_date = parsed.value.implemented_date orelse "2024-03-15";
    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"Borehole {s} updated successfully.\",\"implemented_date\":\"{s}\"}}", .{ borehole_id, imp_date });
    defer res.allocator.free(json);

    try res.ok(json);
}

/// PATCH /boreholes/{id}
pub fn handlePatchBorehole(service: *const BoreholeService, borehole_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAuth(req, res)) return;
    if (!Rbac.isMaintenanceOrAdmin(req.user.?)) {
        return try res.forbidden("Only Admins or Maintenance Crew can patch boreholes.");
    }
    if (!Validation.isValidString(borehole_id, 1, 50)) {
        return try res.badRequest("Invalid borehole ID parameter.");
    }

    const parsed = std.json.parseFromSlice(struct {
        status: ?[]const u8 = null,
        is_visible: ?bool = null,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid patch payload.");
    };
    defer parsed.deinit();

    if (parsed.value.status == null and parsed.value.is_visible == null) {
        return try res.badRequest("No patch fields provided.");
    }

    var new_status: ?BoreholeStatus = null;
    if (parsed.value.status) |st| {
        new_status = BoreholeStatus.fromString(st) orelse {
            return try res.badRequest("Invalid borehole status specified. Valid values: working, broken, maintenance_required.");
        };
    }

    if (!service.patchBorehole(borehole_id, new_status, parsed.value.is_visible)) {
        return try res.notFound("Borehole not found.");
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"Borehole {s} operational status patched.\"}}", .{borehole_id});
    defer res.allocator.free(json);

    try res.ok(json);
}

/// DELETE /boreholes/{id}
pub fn handleDeleteBorehole(service: *const BoreholeService, borehole_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAdmin(req, res)) return;
    if (!Validation.isValidString(borehole_id, 1, 50)) {
        return try res.badRequest("Invalid borehole ID parameter.");
    }

    if (!service.deleteBorehole(borehole_id)) {
        return try res.notFound("Borehole not found.");
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"Borehole {s} successfully removed from the system.\"}}", .{borehole_id});
    defer res.allocator.free(json);

    try res.ok(json);
}
