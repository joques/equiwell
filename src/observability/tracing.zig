const std = @import("std");
const metrics_mod = @import("metrics.zig");

var global_req_seq: std.atomic.Value(u64) = std.atomic.Value(u64).init(0);

/// Request tracing identifier generator and distributed correlation context holder.
pub const Tracing = struct {
    pub fn generateRequestId(allocator: std.mem.Allocator, counter: u64) ![]const u8 {
        return try std.fmt.allocPrint(allocator, "req-{d}", .{counter});
    }

    /// Validates that a client-supplied X-Request-ID contains only safe printable tokens (no CR/LF injection).
    pub fn isSafeRequestId(val: []const u8) bool {
        if (val.len == 0 or val.len > 64) return false;
        for (val) |c| {
            const is_alnum = (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9');
            const is_symbol = (c == '-' or c == '_' or c == '.' or c == ':');
            if (!is_alnum and !is_symbol) return false;
        }
        return true;
    }

    /// Extracts an incoming X-Request-ID / X-Correlation-ID header if valid, or generates a unique correlation ID.
    pub fn resolveRequestId(allocator: std.mem.Allocator, headers: []const u8) ![]const u8 {
        var lines = std.mem.splitSequence(u8, headers, "\r\n");
        while (lines.next()) |line| {
            if (line.len > 13 and std.ascii.startsWithIgnoreCase(line[0..13], "x-request-id:")) {
                const candidate = std.mem.trim(u8, line[13..], " \t");
                if (isSafeRequestId(candidate)) {
                    return try allocator.dupe(u8, candidate);
                }
            } else if (line.len > 17 and std.ascii.startsWithIgnoreCase(line[0..17], "x-correlation-id:")) {
                const candidate = std.mem.trim(u8, line[17..], " \t");
                if (isSafeRequestId(candidate)) {
                    return try allocator.dupe(u8, candidate);
                }
            }
        }

        const seq = global_req_seq.fetchAdd(1, .monotonic) + 1;
        const ts: u64 = @intCast(@max(0, metrics_mod.getUnixTimestamp()));
        return try std.fmt.allocPrint(allocator, "eqw-{x}-{d}", .{ ts, seq });
    }
};
