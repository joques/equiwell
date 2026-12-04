const std = @import("std");
const Cors = @import("cors.zig").Cors;
const net_os = @import("net_os.zig");
const NetOs = net_os.NetOs;

pub const SOCKET = net_os.SOCKET;
pub const SOCKET_ERROR = net_os.SOCKET_ERROR;

/// HTTP Response writer with cross-platform socket transport, standardized formatting, and metrics tracking hooks.
pub const Response = struct {
    socket: SOCKET,
    allocator: std.mem.Allocator,
    status_code_ptr: ?*u16 = null,
    bytes_sent_ptr: ?*usize = null,
    request_id: []const u8 = "eqw-req-0",
    rate_limit: u32 = 0,
    rate_remaining: u32 = 0,
    rate_reset_sec: u32 = 0,
    suppress_body: bool = false,

    pub fn writeAll(self: Response, data: []const u8) !void {
        var total_sent: usize = 0;
        while (total_sent < data.len) {
            const chunk = data[total_sent..];
            const sent = NetOs.send(self.socket, chunk);
            if (sent <= 0) {
                return error.SocketSendFailed;
            }
            total_sent += @intCast(sent);
        }
        if (self.bytes_sent_ptr) |ptr| {
            ptr.* += total_sent;
        }
    }

    pub fn sendRaw(self: Response, status_code: u16, status_text: []const u8, content_type: []const u8, body: []const u8) !void {
        if (self.status_code_ptr) |ptr| {
            ptr.* = status_code;
        }
        const header = if (self.rate_limit > 0)
            try std.fmt.allocPrint(
                self.allocator,
                "HTTP/1.1 {d} {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nX-Request-ID: {s}\r\nX-RateLimit-Limit: {d}\r\nX-RateLimit-Remaining: {d}\r\nX-RateLimit-Reset: {d}\r\n{s}Connection: close\r\n\r\n",
                .{ status_code, status_text, content_type, body.len, self.request_id, self.rate_limit, self.rate_remaining, self.rate_reset_sec, Cors.headers },
            )
        else
            try std.fmt.allocPrint(
                self.allocator,
                "HTTP/1.1 {d} {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nX-Request-ID: {s}\r\n{s}Connection: close\r\n\r\n",
                .{ status_code, status_text, content_type, body.len, self.request_id, Cors.headers },
            );
        defer self.allocator.free(header);

        try self.writeAll(header);
        if (body.len > 0 and !self.suppress_body) {
            try self.writeAll(body);
        }
    }

    pub fn ok(self: Response, json_body: []const u8) !void {
        try self.sendRaw(200, "OK", "application/json", json_body);
    }

    pub fn created(self: Response, json_body: []const u8) !void {
        try self.sendRaw(201, "Created", "application/json", json_body);
    }

    pub fn accepted(self: Response, json_body: []const u8) !void {
        try self.sendRaw(202, "Accepted", "application/json", json_body);
    }

    pub fn noContent(self: Response) !void {
        try self.sendRaw(204, "No Content", "text/plain", "");
    }

    pub fn badRequest(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Bad Request\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(400, "Bad Request", "application/json", body);
    }

    pub fn unauthorized(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Unauthorized\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(401, "Unauthorized", "application/json", body);
    }

    pub fn forbidden(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Forbidden\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(403, "Forbidden", "application/json", body);
    }

    pub fn notFound(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Not Found\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(404, "Not Found", "application/json", body);
    }

    pub fn payloadTooLarge(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Payload Too Large\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(413, "Payload Too Large", "application/json", body);
    }

    pub fn tooManyRequests(self: Response, message: []const u8, retry_after_sec: u32, limit: u32) !void {
        if (self.status_code_ptr) |ptr| {
            ptr.* = 429;
        }
        const body = try std.fmt.allocPrint(
            self.allocator,
            "{{\"error\":\"Too Many Requests\",\"message\":\"{s}\",\"retry_after_seconds\":{d}}}",
            .{ message, retry_after_sec },
        );
        defer self.allocator.free(body);

        const header = try std.fmt.allocPrint(
            self.allocator,
            "HTTP/1.1 429 Too Many Requests\r\nContent-Type: application/json\r\nContent-Length: {d}\r\nX-Request-ID: {s}\r\nRetry-After: {d}\r\nX-RateLimit-Limit: {d}\r\nX-RateLimit-Remaining: 0\r\nX-RateLimit-Reset: {d}\r\n{s}Connection: close\r\n\r\n",
            .{ body.len, self.request_id, retry_after_sec, limit, retry_after_sec, Cors.headers },
        );
        defer self.allocator.free(header);

        try self.writeAll(header);
        try self.writeAll(body);
    }

    pub fn requestHeaderFieldsTooLarge(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Request Header Fields Too Large\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(431, "Request Header Fields Too Large", "application/json", body);
    }

    pub fn internalError(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Internal Server Error\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(500, "Internal Server Error", "application/json", body);
    }

    pub fn serviceUnavailable(self: Response, message: []const u8) !void {
        const body = try std.fmt.allocPrint(self.allocator, "{{\"error\":\"Service Unavailable\",\"message\":\"{s}\"}}", .{message});
        defer self.allocator.free(body);
        try self.sendRaw(503, "Service Unavailable", "application/json", body);
    }
};
