const std = @import("std");
const UserService = @import("../services/user_service.zig").UserService;
const Request = @import("../server/request.zig").Request;
const Response = @import("../server/response.zig").Response;
const User = @import("../models/user.zig").User;
const UserRole = @import("../models/user.zig").UserRole;
const Middleware = @import("../server/middleware.zig").Middleware;
const Rbac = @import("../auth/rbac.zig").Rbac;
const Validation = @import("../utils/validation.zig").Validation;
const pagination_mod = @import("../utils/pagination.zig");
const Pagination = pagination_mod.Pagination;
const PageParams = pagination_mod.PageParams;

fn compareUsers(params: PageParams, a: User, b: User) bool {
    const sb = params.sort_by orelse "id";
    const cmp: std.math.Order = if (std.mem.eql(u8, sb, "name"))
        std.mem.order(u8, a.name, b.name)
    else if (std.mem.eql(u8, sb, "email"))
        std.mem.order(u8, a.email, b.email)
    else if (std.mem.eql(u8, sb, "role"))
        std.mem.order(u8, a.role.toString(), b.role.toString())
    else
        std.mem.order(u8, a.id, b.id);

    return if (params.order == .desc) cmp == .gt else cmp == .lt;
}

/// POST /users/register
pub fn handleRegister(service: *const UserService, req: *const Request, res: *const Response) !void {
    const parsed = std.json.parseFromSlice(struct {
        name: []const u8,
        email: []const u8,
        password: []const u8,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid registration JSON payload.");
    };
    defer parsed.deinit();

    if (!Validation.isValidString(parsed.value.name, 1, 100)) {
        return try res.badRequest("Invalid name. Name must be between 1 and 100 characters.");
    }
    if (!Validation.isValidEmail(parsed.value.email)) {
        return try res.badRequest("Invalid email address format.");
    }
    if (!Validation.isValidPassword(parsed.value.password)) {
        return try res.badRequest("Invalid password. Password must be between 8 and 128 characters.");
    }

    const result = service.registerUser(res.allocator, parsed.value.name, parsed.value.email, parsed.value.password) catch |err| {
        return switch (err) {
            error.BadRequest => try res.badRequest("Invalid email format or password under 8 characters."),
            error.Conflict => try res.badRequest("A user with this email address already exists."),
            else => try res.internalError("Registration failed."),
        };
    };

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"User registered successfully.\",\"user_id\":\"{s}\"}}", .{result.user_id});
    defer res.allocator.free(json);

    try res.created(json);
}

/// POST /users/login
pub fn handleLogin(service: *const UserService, req: *const Request, res: *const Response) !void {
    const parsed = std.json.parseFromSlice(struct {
        email: []const u8,
        password: []const u8,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid login JSON payload.");
    };
    defer parsed.deinit();

    if (!Validation.isValidEmail(parsed.value.email) or !Validation.isValidString(parsed.value.password, 1, 128)) {
        return try res.badRequest("Invalid email or password format.");
    }

    const result = service.loginUser(res.allocator, parsed.value.email, parsed.value.password) catch |err| {
        return switch (err) {
            error.Unauthorized => try res.unauthorized("Invalid email or password credentials."),
            else => try res.internalError("Login failed."),
        };
    };

    const json = try std.fmt.allocPrint(res.allocator, "{{\"token\":\"{s}\",\"expires_in\":{d},\"role\":\"{s}\"}}", .{ result.token, result.expires_in, result.role });
    defer res.allocator.free(json);

    try res.ok(json);
}

/// GET /users
pub fn handleListUsers(service: *const UserService, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAdmin(req, res)) return;

    const page_params = Pagination.parse(req) catch {
        return try res.badRequest("Invalid pagination or sorting parameters. Expected limit (1..500), offset (>=0), page (>=1), order (asc|desc).");
    };

    var role_filter: ?UserRole = null;
    if (req.getQueryParam("role")) |r_str| {
        role_filter = UserRole.fromString(r_str) orelse {
            return try res.badRequest("Invalid role query parameter.");
        };
    }

    const raw_users = try service.listUsers(res.allocator);
    defer res.allocator.free(raw_users);

    var filtered: std.ArrayList(User) = .empty;
    defer filtered.deinit(res.allocator);

    for (raw_users) |u| {
        if (role_filter) |rf| {
            if (u.role != rf) continue;
        }
        if (page_params.search) |q| {
            if (!Pagination.containsIgnoreCase(u.id, q) and
                !Pagination.containsIgnoreCase(u.name, q) and
                !Pagination.containsIgnoreCase(u.email, q))
            {
                continue;
            }
        }
        try filtered.append(res.allocator, u);
    }

    if (page_params.sort_by != null or page_params.order == .desc) {
        std.mem.sort(User, filtered.items, page_params, compareUsers);
    }

    const total_matching = filtered.items.len;
    const paged_slice = Pagination.slicePage(User, filtered.items, page_params);

    var buf: std.ArrayList(u8) = .empty;
    defer buf.deinit(res.allocator);
    try buf.appendSlice(res.allocator, "[");
    for (paged_slice, 0..) |u, i| {
        if (i > 0) try buf.appendSlice(res.allocator, ",");
        const item = try std.fmt.allocPrint(res.allocator, "{{\"id\":\"{s}\",\"name\":\"{s}\",\"email\":\"{s}\",\"role\":\"{s}\"}}", .{ u.id, u.name, u.email, u.role.toString() });
        defer res.allocator.free(item);
        try buf.appendSlice(res.allocator, item);
    }
    try buf.appendSlice(res.allocator, "]");

    const final_body = try Pagination.formatResponse(res.allocator, buf.items, total_matching, page_params);
    defer res.allocator.free(final_body);

    try res.ok(final_body);
}

/// GET /users/{id}
pub fn handleGetUserById(service: *const UserService, user_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAuth(req, res)) return;
    if (!Rbac.isAdmin(req.user.?) and !std.mem.eql(u8, req.user.?.sub, user_id)) {
        return try res.forbidden("Users may only view their own profile unless Administrator.");
    }
    if (!Validation.isValidString(user_id, 1, 50)) {
        return try res.badRequest("Invalid user ID parameter.");
    }
    const user = service.getUserById(user_id) orelse return try res.notFound("User not found.");

    const json = try std.fmt.allocPrint(res.allocator, "{{\"id\":\"{s}\",\"name\":\"{s}\",\"email\":\"{s}\",\"role\":\"{s}\"}}", .{ user.id, user.name, user.email, user.role.toString() });
    defer res.allocator.free(json);

    try res.ok(json);
}

/// PUT /users/{id}
pub fn handleUpdateUser(service: *const UserService, user_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAuth(req, res)) return;
    if (!Rbac.isAdmin(req.user.?) and !std.mem.eql(u8, req.user.?.sub, user_id)) {
        return try res.forbidden("Users may only update their own profile unless Administrator.");
    }
    if (!Validation.isValidString(user_id, 1, 50)) {
        return try res.badRequest("Invalid user ID parameter.");
    }

    const parsed = std.json.parseFromSlice(struct {
        name: ?[]const u8 = null,
        email: ?[]const u8 = null,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid update payload.");
    };
    defer parsed.deinit();

    if (parsed.value.name == null and parsed.value.email == null) {
        return try res.badRequest("No update fields provided.");
    }

    if (parsed.value.name) |nm| {
        if (!Validation.isValidString(nm, 1, 100)) {
            return try res.badRequest("Invalid name. Name must be between 1 and 100 characters.");
        }
    }
    if (parsed.value.email) |em| {
        if (!Validation.isValidEmail(em)) {
            return try res.badRequest("Invalid email address format.");
        }
    }

    if (!service.updateUserProfile(user_id, parsed.value.name, parsed.value.email)) {
        return try res.notFound("User not found.");
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"User {s} profile updated successfully.\"}}", .{user_id});
    defer res.allocator.free(json);

    try res.ok(json);
}

/// PATCH /users/{id}/role
pub fn handleUpdateUserRole(service: *const UserService, user_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAdmin(req, res)) return;
    if (!Validation.isValidString(user_id, 1, 50)) {
        return try res.badRequest("Invalid user ID parameter.");
    }

    const parsed = std.json.parseFromSlice(struct {
        role: []const u8,
    }, req.allocator, req.body, .{ .allocate = .alloc_always, .ignore_unknown_fields = true }) catch {
        return try res.badRequest("Invalid role payload.");
    };
    defer parsed.deinit();

    const new_role = UserRole.fromString(parsed.value.role) orelse {
        return try res.badRequest("Invalid role name specified.");
    };

    if (!service.updateUserRole(user_id, new_role)) {
        return try res.notFound("User not found.");
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"User {s} role updated to {s}.\"}}", .{ user_id, new_role.toString() });
    defer res.allocator.free(json);

    try res.ok(json);
}

/// DELETE /users/{id}
pub fn handleDeleteUser(service: *const UserService, user_id: []const u8, req: *const Request, res: *const Response) !void {
    if (!try Middleware.requireAdmin(req, res)) return;
    if (!Validation.isValidString(user_id, 1, 50)) {
        return try res.badRequest("Invalid user ID parameter.");
    }

    if (!service.deleteUser(user_id)) {
        return try res.notFound("User not found.");
    }

    const json = try std.fmt.allocPrint(res.allocator, "{{\"message\":\"User {s} deleted successfully.\"}}", .{user_id});
    defer res.allocator.free(json);

    try res.ok(json);
}
